{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (forM, forM_, unless, when)
import Data.Char (toLower)
import Data.List (isPrefixOf, stripPrefix)
import Data.Maybe (catMaybes)
import qualified Data.Set as Set
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import Markdown (readMarkdownTags)
import Network.URI (URI(..), escapeURIString, isAllowedInURI, parseURIReference, unEscapeString)
import System.Directory (canonicalizePath, doesDirectoryExist, doesFileExist, doesPathExist,
                         getCurrentDirectory, listDirectory)
import System.Environment (getArgs)
import System.Exit (die, exitFailure)
import System.FilePath (addTrailingPathSeparator, takeDirectory, takeExtension, takeFileName, (</>))
import System.IO (hPutStrLn, stderr)
import Text.HTML.TagSoup (Tag(TagOpen), canonicalizeTags, parseTags)

main :: IO ()
main = do
  setLocaleEncoding utf8
  args <- getArgs
  case args of
    [] -> checkMarkdown
    ["--check-haddock", directory] -> checkHaddock directory
    _ -> die "Usage: check-doc-links [--check-haddock DIR]"

checkMarkdown :: IO ()
checkMarkdown = do
  root <- getCurrentDirectory >>= canonicalizePath
  files <- lines <$> readFile "ci/sdist-files.txt"
  checkMarkdownPages root (filter ((== ".md") . extension) files)

checkMarkdownPages :: FilePath -> [FilePath] -> IO ()
checkMarkdownPages root pages = do
  checks <- forM pages $ \page -> do
    tags <- readTags (root </> page)
    mapM (checkLink root page) (pageTargets linkAttributes tags)
  unless (and (concat checks)) exitFailure

checkHaddock :: FilePath -> IO ()
checkHaddock directory = do
  root <- canonicalizePath directory
  package <- maybe (die "Expected a package-version-docs directory") pure $
    reverse <$> stripPrefix (reverse "-docs") (reverse (takeFileName root))
  let component = "ollama-demo"
      mainPage = component </> "Main.html"
  forM_ ["README.md", "docs/user/chat-walkthrough.md", mainPage,
         component </> "doc-index.html", component </> "src" </> "Main.html"] $ \page -> do
    exists <- doesFileExist (root </> page)
    unless exists (die ("Missing Haddock bundle file: " ++ page))
  mainTags <- readTags (root </> mainPage)
  forM_ [("/package/" ++ package, "Contents"), ("src/Main.html", "Source"),
         ("src/Main.html#main", "main source"), ("doc-index.html", "Index")] $ \(target, label) ->
    unless (any (linksTo target) mainTags) $
      die (mainPage ++ ": missing " ++ label ++ " link to " ++ target)
  pages <- pagesWithExtension ".html" root ""
  forM_ pages $ \page ->
    when ("Demo-" `isPrefixOf` takeFileName page) $
      die ("Unexpected private workflow page: " ++ page)
  checks <- forM pages $ \page -> do
    tags <- readTags (root </> page)
    let targets = Set.fromList (pageTargets haddockAttributes tags)
    and <$> mapM (checkHaddockLink root page) (Set.toList targets)
  unless (and checks) exitFailure
  markdown <- pagesWithExtension ".md" root ""
  checkMarkdownPages root markdown
  putStrLn ("Verified file and fragment links in " ++ show (length pages) ++
            " Haddock pages for the ollama-demo executable.")
  putStrLn ("Verified links in " ++ show (length markdown) ++ " bundled Markdown files.")
  where
    linksTo target (TagOpen "a" attrs) = lookup "href" attrs == Just target
    linksTo _ _ = False
    haddockAttributes "link" = ["href"]
    haddockAttributes "script" = ["src"]
    haddockAttributes tag = linkAttributes tag
    -- Hackage supplies the Contents landing page and dependency documentation.
    checkHaddockLink root page target
      | "/package/" `isPrefixOf` target = pure True
      | "file:" `isPrefixOf` map toLower target =
          hPutStrLn stderr (page ++ ": machine-local Haddock link " ++ target) >> pure False
      | otherwise = checkLink root page target

pagesWithExtension :: String -> FilePath -> FilePath -> IO [FilePath]
pagesWithExtension suffix root directory = do
  entries <- listDirectory (root </> directory)
  fmap concat $ forM entries $ \entry -> do
    let path = directory </> entry
    isDirectory <- doesDirectoryExist (root </> path)
    if isDirectory then pagesWithExtension suffix root path else pure [path | extension path == suffix]

pageTargets :: (String -> [String]) -> [Tag String] -> [String]
pageTargets attributes tags =
  [ target | TagOpen tag attrs <- tags, key <- attributes tag
           , Just target <- [lookup key attrs] ]

linkAttributes :: String -> [String]
linkAttributes "a" = ["href"]
linkAttributes "img" = ["src"]
linkAttributes _ = []

-- Rendering first resolves reference and wrapped links, preserves raw HTML,
-- and keeps apparent links inside fenced or inline examples as text.
readTags :: FilePath -> IO [Tag String]
readTags path = case extension path of
  ".md" -> readMarkdownTags path
  ".svg" -> parseTags <$> readFile path
  _ -> parseHTML <$> readFile path
  where parseHTML = canonicalizeTags . parseTags

extension :: FilePath -> String
extension = map toLower . takeExtension

checkLink :: FilePath -> FilePath -> String -> IO Bool
checkLink root doc target = case parseURIReference (escapeURIString isAllowedInURI target) of
  Nothing -> failure "invalid package link target"
  Just link | not (null (uriScheme link)) || targetIsNetworkPath -> pure True
  Just link -> do
    let path = unEscapeString (uriPath link)
        fragment = unEscapeString (drop 1 (uriFragment link))
        destination = if null path then root </> doc else root </> takeDirectory doc </> path
    exists <- doesPathExist destination
    resolved <- canonicalizePath destination
    if not exists || (resolved /= root && not (addTrailingPathSeparator root `isPrefixOf` resolved))
      then failure "missing package link target"
      else if null fragment then pure True else do
        tags <- if extension resolved `elem` [".md", ".html", ".htm", ".svg"]
          then readTags resolved else pure []
        if any (elem fragment . tagAnchors) tags then pure True else failure "missing heading for"
  where
    targetIsNetworkPath = "//" `isPrefixOf` target
    failure reason = hPutStrLn stderr (doc ++ ": " ++ reason ++ " " ++ target) >> pure False

tagAnchors :: Tag String -> [String]
tagAnchors (TagOpen name attrs) =
  catMaybes (lookup "id" attrs : [lookup "name" attrs | name == "a"])
tagAnchors _ = []
