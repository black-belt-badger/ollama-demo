module Main (main) where

import Control.Monad (forM)
import Data.Char (toLower)
import Data.List (isPrefixOf)
import Data.Maybe (catMaybes)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import Network.URI (URI(..), escapeURIString, isAllowedInURI, parseURIReference, unEscapeString)
import System.Directory (canonicalizePath, doesPathExist, getCurrentDirectory)
import System.Exit (exitFailure)
import System.FilePath (addTrailingPathSeparator, takeDirectory, takeExtension, (</>))
import System.IO (hPutStrLn, stderr)
import System.Process (readProcess)
import Text.HTML.TagSoup (Tag(TagOpen), canonicalizeTags, parseTags)

main :: IO ()
main = do
  setLocaleEncoding utf8
  root <- getCurrentDirectory >>= canonicalizePath
  files <- lines <$> readFile "ci/sdist-files.txt"
  checks <- forM (filter ((== ".md") . takeExtension) files) $ \doc -> do
    tags <- readTags (root </> doc)
    let targets = [target | TagOpen tag attrs <- tags, key <- linkAttributes tag
                          , Just target <- [lookup key attrs]]
    and <$> mapM (checkLink root doc) targets
  if and checks then pure () else exitFailure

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
        if any (hasAnchor fragment) tags then pure True else failure "missing heading for"
  where
    targetIsNetworkPath = "//" `isPrefixOf` target
    failure reason = hPutStrLn stderr (doc ++ ": " ++ reason ++ " " ++ target) >> pure False
    hasAnchor fragment (TagOpen name attrs) = fragment `elem` catMaybes
      (lookup "id" attrs : [lookup "name" attrs | name == "a"])
    hasAnchor _ _ = False
