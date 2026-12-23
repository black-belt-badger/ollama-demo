{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (forM, forM_, unless, when)
import qualified Data.ByteString.Char8 as Bytes
import Data.Char (isAlphaNum, toLower)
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
import Text.HTML.TagSoup (Tag(TagOpen, TagText), canonicalizeTags, innerText, parseTags)

main :: IO ()
main = do
  setLocaleEncoding utf8
  args <- getArgs
  case args of
    [] -> checkMarkdown
    ["--check-haddock", directory] -> checkHaddock directory
    ["--prepare-haddock", directory] -> do
      repairSourceAnchors (directory </> "ollama-demo" </> "src")
      checkHaddock directory
    _ -> die "Usage: check-doc-links [--check-haddock DIR]"

-- Haddock assigns a type and its same-named constructor the same source
-- fragment. Keep existing inbound links on the declaration and retarget
-- the constructor's own link. Preserve all unrelated markup byte for byte.
repairSourceAnchors :: FilePath -> IO ()
repairSourceAnchors directory = do
  pages <- listDirectory directory
  forM_ pages $ \file -> when (takeExtension file == ".html") $ do
    let path = directory </> file
    original <- Bytes.readFile path
    let repaired = Bytes.concat (rewrite file Set.empty original)
    when (original /= repaired) (Bytes.writeFile path repaired)
  where
    marker = "<span id=\""
    rewrite file seen input =
      case Bytes.breakSubstring marker input of
        (before, rest) | Bytes.null rest -> [before]
        (before, rest) ->
          let (key, suffix) = Bytes.break (== '"') (Bytes.drop (Bytes.length marker) rest)
              link = "\"><span class=\"annot\"><a href=\"" <> Bytes.pack file <> "#"
              (target, after)
                | Set.member key seen = (key <> "-constructor", redirect link key suffix)
                | otherwise = (key, suffix)
          in before : marker : target : rewrite file (Set.insert key seen) after
    redirect link key suffix =
      case Bytes.stripPrefix (link <> key <> "\"") suffix of
        Just trailing -> link <> key <> "-constructor\"" <> trailing
        Nothing -> suffix

checkMarkdown :: IO ()
checkMarkdown = do
  root <- getCurrentDirectory >>= canonicalizePath
  files <- lines <$> readFile "ci/sdist-files.txt"
  checkMarkdownPages root (filter ((== ".md") . extension) files)

checkMarkdownPages :: FilePath -> [FilePath] -> IO ()
checkMarkdownPages root pages = do
  checks <- forM pages $ \page -> do
    tags <- readTags (root </> page)
    mapM (checkMarkdownLink root page) (pageTargets linkAttributes tags)
  unless (and (concat checks)) exitFailure

checkHaddock :: FilePath -> IO ()
checkHaddock directory = do
  root <- canonicalizePath directory
  package <- maybe (die "Expected a package-version-docs directory") pure $
    reverse <$> stripPrefix (reverse "-docs") (reverse (takeFileName root))
  let component = "ollama-demo"
      mainPage = component </> "Main.html"
      pathsModule = "Paths_ollama_demo.html"
      pathsSource = component </> "src" </> pathsModule
      workflows = ["Exchange", "Inference", "Models", "Runner", "Services", "Workflows"]
      sources = ["src" </> "Demo" </> name ++ ".hs" | name <- workflows]
  forM_ (["README.md", "docs/user/chat-walkthrough.md", mainPage,
         component </> "doc-index.html", component </> "src" </> "Main.html", pathsSource] ++ sources) $ \page -> do
    exists <- doesFileExist (root </> page)
    unless exists (die ("Missing Haddock bundle file: " ++ page))
  mainTags <- readTags (root </> mainPage)
  forM_ [("/package/" ++ package, "Contents"), ("src/Main.html", "Source"),
         ("src/Main.html#main", "main source"), ("doc-index.html", "Index")] $ \(target, label) ->
    unless (any (linksTo target) mainTags) $
      die (mainPage ++ ": missing " ++ label ++ " link to " ++ target)
  members <- bundleMembers root ""
  forM_ members $ \member -> do
    content <- Bytes.readFile (root </> member)
    when (machineLocal content) (localPathFailure member)
  indexTags <- readTags (root </> component </> "doc-index.html")
  unless (any (linksTo (pathsModule ++ "#v:getBinDir")) indexTags) $
    die "Missing Paths symbol-index entry"
  pathsTags <- readTags (root </> pathsSource)
  -- Cabal emits these directory defaults as absolute Haskell string literals.
  -- Reject arbitrary build prefixes too, even when they are outside a home.
  let installs = [literal | (TagOpen "span" attrs, TagText ('"':'/':literal)) <- zip pathsTags (drop 1 pathsTags)
                          , lookup "class" attrs == Just "hs-string"]
  unless (length installs >= 6 && all ("usr/local/" `isPrefixOf`) installs) $
    localPathFailure pathsSource
  let pages = filter ((== ".html") . extension) members
  forM_ pages $ \page ->
    when ("Demo-" `isPrefixOf` takeFileName page) $
      die ("Unexpected private workflow page: " ++ page)
  checks <- forM pages $ \page -> do
    tags <- readTags (root </> page)
    let attributes = [value | TagOpen _ attrs <- tags, (_, value) <- attrs]
    when (any (machineLocal . Bytes.pack) (innerText tags : map unEscapeString attributes)) $
      localPathFailure page
    let targets = Set.fromList (pageTargets haddockAttributes tags)
    and <$> mapM (checkHaddockLink root page) (Set.toList targets)
  unless (and checks) exitFailure
  let markdown = filter ((== ".md") . extension) members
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
      | "file:" `isPrefixOf` map toLower target = localPathFailure page
      | otherwise = checkLink root page target

-- Scan raw bytes as well as decoded HTML. Haddock's JavaScript mentions the
-- bare file scheme in help text, which carries no machine-specific location.
machineLocal :: Bytes.ByteString -> Bool
machineLocal bytes = any (\root -> occurs root rooted bytes) roots ||
  occurs "file:/" concreteFile (Bytes.map asciiLower bytes)
  where
    roots = ["/home/", "/Users/", "/tmp/", "/var/tmp/", "/private/tmp/", "/var/folders/", "/root/"]
    rooted before _ = maybe True (not . pathCharacter . snd) (Bytes.unsnoc before)
    pathCharacter c = isAlphaNum c || c `elem` ("._~%/-" :: String)
    asciiLower c | c >= 'A' && c <= 'Z' = toLower c
                 | otherwise = c
    concreteFile _ suffix | "//" `Bytes.isPrefixOf` suffix = True
    concreteFile _ suffix = case Bytes.uncons (Bytes.dropWhile (== '/') suffix) of
      Just (c, _) -> isAlphaNum c || c `elem` ("%._~-" :: String)
      Nothing -> False
    occurs needle match input =
      let (before, rest) = Bytes.breakSubstring needle input
          after = Bytes.drop (Bytes.length needle) rest
      in not (Bytes.null rest) && (match before after || occurs needle match after)

localPathFailure :: FilePath -> IO a
localPathFailure member = die (member ++ ": machine-local path in documentation")

bundleMembers :: FilePath -> FilePath -> IO [FilePath]
bundleMembers root directory = do
  entries <- listDirectory (root </> directory)
  fmap concat $ forM entries $ \entry -> do
    let path = directory </> entry
    isDirectory <- doesDirectoryExist (root </> path)
    if isDirectory then bundleMembers root path else pure [path]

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

readmeBase :: String
readmeBase = "https://github.com/black-belt-badger/ollama-demo/blob/3bc9c459cac0369983e4ae047e0bd2fba296c93c/"

checkMarkdownLink :: FilePath -> FilePath -> String -> IO Bool
checkMarkdownLink root "README.md" target
  | Just path <- stripPrefix readmeBase target = checkLink root "README.md" path
  | Just link <- parseURIReference (escapeURIString isAllowedInURI target)
  , null (uriScheme link), not (null (uriPath link)) =
      die ("Relative file link on Hackage: " ++ target)
checkMarkdownLink root doc target = checkLink root doc target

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
