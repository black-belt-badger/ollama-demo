{-# LANGUAGE OverloadedStrings #-}

module Demo.Fixture (Request(..), withReplies, withAccountReplies, withServer, withClientAt, localSettings) where

import Control.Concurrent.Async (link, replicateConcurrently_, withAsync)
import Control.Exception (bracket)
import Control.Monad (forever)
import qualified Data.ByteString.Char8 as BS
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Demo.Runner
import Network.Socket
import Network.Socket.ByteString (recv, sendAll)
import qualified Ollama.Native.Client as Client
import Test.Hspec (shouldBe)
import Text.Read (readMaybe)

data Request = Request { requestLine :: BS.ByteString, requestBody :: BS.ByteString }
  deriving (Eq, Show)

localSettings :: Settings
localSettings = Settings
  { target = Local, permissions = [], hasCloudKey = False
  , generationModel = Just "fixture", thinkingModel = Nothing, toolModel = Just "fixture"
  , embeddingModel = Nothing, decisionModel = Nothing, pullModel = Nothing, pushModel = Nothing
  , runnerName = Nothing, disconnectKey = Nothing, searchQuery = "", fetchUrl = "", turnLimit = 4
  }

withReplies :: [BS.ByteString] -> (Client.Client -> IO a) -> IO (a, [Request])
withReplies = repliesWith Client.DenyServerAccount

withAccountReplies :: [BS.ByteString] -> (Client.Client -> IO a) -> IO (a, [Request])
withAccountReplies = repliesWith Client.AllowServerAccount

repliesWith :: Client.AccountPolicy -> [BS.ByteString] -> (Client.Client -> IO a) -> IO (a, [Request])
repliesWith policy replies action = do
  pending <- newIORef replies
  let respond _ = atomicModifyIORef' pending $ \remaining -> case remaining of
        body:rest -> (rest, (200, body))
        [] -> ([], (500, "{\"error\":\"unexpected request\"}"))
  (result, requests) <- withServer respond (\origin -> withPolicy policy origin action)
  length requests `shouldBe` length replies
  pure (result, requests)

withClientAt :: Text -> (Client.Client -> IO a) -> IO a
withClientAt = withPolicy Client.DenyServerAccount

withPolicy :: Client.AccountPolicy -> Text -> (Client.Client -> IO a) -> IO a
withPolicy policy origin action = do
  config <- either (fail . show) pure $ do
    server <- Client.mkServerOrigin origin
    selected <- Client.setServer server Nothing policy Client.localConfig
    Client.setLimits (Client.defaultLimits { Client.overallTimeoutMicros = 3000000 }) selected
  Client.withClient config action

withServer :: (Request -> IO (Int, BS.ByteString)) -> (Text -> IO a) -> IO (a, [Request])
withServer respond action = bracket open close $ \listener -> do
  port <- socketPort listener
  let origin = "http://127.0.0.1:" <> shown (fromIntegral port :: Int)
  recorded <- newIORef []
  -- Let catalogue reads arrive even when a mutation response is held open.
  withAsync (replicateConcurrently_ 2 (forever (serve listener recorded))) $ \worker -> do
    link worker
    result <- action origin
    requests <- reverse <$> readIORef recorded
    pure (result, requests)
  where
    open = do
      listener <- socket AF_INET Stream defaultProtocol
      bind listener (SockAddrInet 0 (tupleToHostAddress (127, 0, 0, 1)))
      listen listener 4
      pure listener
    serve listener recorded = bracket (fst <$> accept listener) close $ \connection -> do
      request <- readRequest connection
      atomicModifyIORef' recorded (\requests -> (request : requests, ()))
      (status, body) <- respond request
      let payload = if "HEAD " `BS.isPrefixOf` requestLine request then "" else body
      sendAll connection ("HTTP/1.1 " <> BS.pack (show status) <> " Test\r\nConnection: close\r\nContent-Length: "
        <> BS.pack (show (BS.length payload)) <> "\r\n\r\n" <> payload)

readRequest :: Socket -> IO Request
readRequest connection = readHeaders ""
  where
    readHeaders bytes = case BS.breakSubstring "\r\n\r\n" bytes of
      (_, rest) | BS.null rest -> receive >>= readHeaders . (bytes <>)
      (headers, rest) -> case map (BS.takeWhile (/= '\r')) (BS.lines headers) of
        [] -> fail "empty request head"
        first:fields ->
          let lengths = [n | field <- fields, Just size <- [BS.stripPrefix "Content-Length: " field]
                         , Just n <- [readMaybe (BS.unpack size)]]
          in Request first <$> readBody (sum lengths) (BS.drop 4 rest)
    readBody size bytes
      | BS.length bytes >= size = pure (BS.take size bytes)
      | otherwise = receive >>= readBody size . (bytes <>)
    receive = do
      next <- recv connection 4096
      if BS.null next then fail "unexpected EOF in fixture request" else pure next
