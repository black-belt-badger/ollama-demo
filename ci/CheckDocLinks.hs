{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (forM, forM_, unless, when)
import Data.Char (toLower)
import Data.List (isPrefixOf)
import Data.Maybe (catMaybes)
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.IO as Text
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import Network.URI (URI(..), escapeURIString, isAllowedInURI, parseURIReference, unEscapeString)
import System.Directory (canonicalizePath, doesDirectoryExist, doesFileExist, doesPathExist,
                         getCurrentDirectory, listDirectory)
import System.Environment (getArgs)
import System.Exit (die, exitFailure)
import System.FilePath (addTrailingPathSeparator, takeDirectory, takeExtension, (</>))
import System.IO (hPutStrLn, stderr)
import System.Process (readProcess)
import Text.HTML.TagSoup (Tag(TagOpen), canonicalizeTags, parseTags)

main :: IO ()
main = do
  setLocaleEncoding utf8
  args <- getArgs
  case args of
    [] -> checkMarkdown
    ["--check-haddock", directory] -> checkHaddock False directory
    ["--repair-haddock", directory] -> checkHaddock True directory
    _ -> die "Usage: check-doc-links [--check-haddock DIR | --repair-haddock DIR]"

checkMarkdown :: IO ()
checkMarkdown = do
  root <- getCurrentDirectory >>= canonicalizePath
  files <- lines <$> readFile "ci/sdist-files.txt"
  checks <- forM (filter ((== ".md") . takeExtension) files) $ \doc -> do
    tags <- readTags (root </> doc)
    let targets = [target | TagOpen tag attrs <- tags, key <- linkAttributes tag
                          , Just target <- [lookup key attrs]]
    and <$> mapM (checkLink root doc) targets
  if and checks then pure () else exitFailure

checkHaddock :: Bool -> FilePath -> IO ()
checkHaddock repair directory = do
  root <- canonicalizePath directory
  let modules = ["Exchange", "Inference", "Models", "Runner", "Services", "Workflows"]
      publicPages = map (\name -> "Demo-" ++ name ++ ".html") modules
  forM_ publicPages $ \page -> do
    let path = root </> page
    exists <- doesFileExist path
    unless exists (die ("Missing Haddock module page: " ++ page))
    when repair $ do
      original <- Text.readFile path
      let updated = repairInstanceMethods original
      when (updated /= original) (Text.writeFile path updated)
  pages <- htmlPages root ""
  checks <- forM pages $ \page -> do
    tags <- readTags (root </> page)
    let targets = Set.fromList
          [target | TagOpen tag attrs <- tags, key <- haddockAttributes tag
                  , Just target <- [lookup key attrs]]
    and <$> mapM (checkHaddockLink root page) (Set.toList targets)
  unless (and checks) exitFailure
  putStrLn ("Verified file and fragment links in " ++ show (length pages) ++
            " Haddock pages, including all six exposed Demo modules.")
  where
    haddockAttributes "link" = ["href"]
    haddockAttributes "script" = ["src"]
    haddockAttributes tag = linkAttributes tag
    -- Hackage serves dependency docs at these site paths. Check the package's
    -- own document tree here and exercise dependency links on the staged site.
    checkHaddockLink root page target
      | "/package/" `isPrefixOf` target = pure True
      | "file:" `isPrefixOf` map toLower target =
          hPutStrLn stderr (page ++ ": machine-local Haddock link " ++ target) >> pure False
      | otherwise = checkLink root page target

htmlPages :: FilePath -> FilePath -> IO [FilePath]
htmlPages root directory = do
  entries <- listDirectory (root </> directory)
  fmap concat $ forM entries $ \entry -> do
    let path = directory </> entry
    isDirectory <- doesDirectoryExist (root </> path)
    if isDirectory then htmlPages root path else pure [path | extension path == ".html"]

-- Haddock 2.31 emits bare method links for some instance signatures without
-- defining those anchors. Scope each missing target to the enclosing instance
-- and preserve the original HTML outside that signature.
repairInstanceMethods :: Text.Text -> Text.Text
repairInstanceMethods html =
  case Text.splitOn details html of
    before : instances -> Text.intercalate details (before : map repairInstance instances)
    [] -> html
  where
    details = "<details id=\"i:id:"
    methods = "<div class=\"subs methods\">"
    signature = "<p class=\"src\"><a href=\"#v:"
    anchors = Set.fromList (concatMap tagAnchors (parseTags (Text.unpack html)))
    repairInstance instanceHtml
      | (instanceId, quote) <- Text.breakOn "\"" instanceHtml
      , let (body, after) = Text.breakOn "</details>" instanceHtml
      , let (header, remainder) = Text.breakOn methods body
      , let (block, end) = Text.breakOn "</div>" remainder
      , not (any Text.null [instanceId, quote, after, block, end])
      , before : signatures <- Text.splitOn signature block =
          header <> before <> Text.concat (map (repairSignature instanceId) signatures) <> end <> after
      | otherwise = instanceHtml
    repairSignature instanceId chunk
      | (name, quote) <- Text.breakOn "\"" chunk
      , (declaration, rest) <- Text.breakOn "</p>" quote
      , let old = "v:" <> name
      , let new = "i:id:" <> instanceId <> ":" <> old
      , not (Text.null name || Text.null rest)
      , not (Text.unpack old `Set.member` anchors || Text.unpack new `Set.member` anchors) =
          "<p class=\"src\" id=\"" <> new <> "\"><a " <>
          Text.replace ("href=\"#" <> old <> "\"") ("href=\"#" <> new <> "\"")
            ("href=\"#" <> old <> declaration) <> rest
      | otherwise = signature <> chunk

linkAttributes :: String -> [String]
linkAttributes "a" = ["href"]
linkAttributes "img" = ["src"]
linkAttributes _ = []

-- Rendering first resolves reference and wrapped links, preserves raw HTML,
-- and keeps apparent links inside fenced or inline examples as text.
readTags :: FilePath -> IO [Tag String]
readTags path = case extension path of
  ".md" -> parseHTML <$> readProcess "pandoc" ["--from=gfm", "--to=html", path] ""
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
