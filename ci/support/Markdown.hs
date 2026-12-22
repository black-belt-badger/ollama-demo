module Markdown (readGfmTags) where

import Control.Monad (unless)
import System.Exit (ExitCode(..))
import System.IO (hGetContents', hSetEncoding, utf8)
import System.Process (CreateProcess(std_out), StdStream(CreatePipe), proc,
                       waitForProcess, withCreateProcess)
import Text.HTML.TagSoup (Tag, canonicalizeTags, parseTags)

-- Use the same rendered document for link and capability table checks.
readGfmTags :: FilePath -> IO [Tag String]
readGfmTags path =
  withCreateProcess pandoc $ \_ output _ process -> do
    handle <- maybe (ioError (userError "Pandoc stdout pipe is missing")) pure output
    hSetEncoding handle utf8
    html <- hGetContents' handle
    status <- waitForProcess process
    unless (status == ExitSuccess) $
      ioError (userError ("Pandoc failed to render " ++ path ++ ": " ++ show status))
    pure (canonicalizeTags (parseTags html))
  where
    pandoc = (proc "pandoc" ["--from=gfm", "--to=html", path]) { std_out = CreatePipe }
