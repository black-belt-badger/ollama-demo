module Markdown (readMarkdownTags, readGfmTableTags) where

import Control.Monad (unless)
import System.Exit (ExitCode(..))
import System.IO (hGetContents', hSetEncoding, utf8)
import System.Process (CreateProcess(std_out), StdStream(CreatePipe), proc,
                       waitForProcess, withCreateProcess)
import Text.HTML.TagSoup (Tag, canonicalizeTags, parseTags)

-- Pandoc supplies the generated heading IDs used by the link checker.
readMarkdownTags :: FilePath -> IO [Tag String]
readMarkdownTags = renderTags "pandoc" ["--from=gfm", "--to=html"]

-- Preserve raw HTML tables for inspection. TagSoup reads the output as data.
readGfmTableTags :: FilePath -> IO [Tag String]
readGfmTableTags = renderTags "cmark-gfm"
  [ "--to", "html", "--unsafe", "--extension", "table"
  , "--extension", "strikethrough", "--extension", "autolink"
  , "--extension", "tagfilter", "--extension", "tasklist"
  ]

renderTags :: String -> [String] -> FilePath -> IO [Tag String]
renderTags renderer options path =
  withCreateProcess command $ \_ output _ process -> do
    handle <- maybe (ioError (userError (renderer ++ " stdout pipe is missing"))) pure output
    hSetEncoding handle utf8
    html <- hGetContents' handle
    status <- waitForProcess process
    unless (status == ExitSuccess) $
      ioError (userError (renderer ++ " failed to render " ++ path ++ ": " ++ show status))
    pure (canonicalizeTags (parseTags html))
  where
    command = (proc renderer (options ++ [path])) { std_out = CreatePipe }
