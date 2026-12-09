{-# LANGUAGE OverloadedStrings #-}

module Demo.InferenceSpec (spec) where

import Control.Monad.Except (runExceptT)
import qualified Data.ByteString as BS
import Data.IORef (newIORef, readIORef, writeIORef)
import qualified Data.Text as Text
import Demo.Fixture
import Demo.Inference
import Demo.Runner (Settings(..))
import Ollama.Native.Client (StreamResult(..), Failure(..), failure)
import Ollama.Native.Contracts
import Ollama.Native.Operations (prepareChatStream)
import Test.Hspec

spec :: Spec
spec = describe "inference workflows" $ do
  it "accumulates text, thinking and tool calls in order, including the terminal delta once" $ do
    ((deltas, result), _) <- stream [first <> terminal] (const False)
    deltaText deltas `shouldBe` "partial and final"
    deltaThinking deltas `shouldBe` "thinking done"
    map toolCallName (deltaCalls deltas) `shouldBe` ["first", "last"]
    fmap eraseFinal result `shouldBe` Right (Completed ())
  it "stops with partial results even when a terminal record is buffered" $ do
    ((deltas, result), _) <- stream [first <> terminal] (const True)
    partial deltas
    fmap eraseFinal result `shouldBe` Right Stopped
  it "retains partial results and reports unexpected EOF as a failure" $ do
    ((deltas, result), _) <- stream [first] (const False)
    partial deltas
    either (Just . failure) (const Nothing) result `shouldBe` Just IncompleteStream
  it "rejects a remote or ambiguous runner before dispatching any native inference" $ do
    let remoteOrMalformed =
          [ "{\"remote_host\":\"https://ollama.com\",\"remote_model\":\"fixture-remote\"}"
          , "{\"remote_model\":7}"
          ]
    mapM_ (\description -> do
      (result, requests) <- withReplies [catalogue, description] (runExceptT . nativeInference withRunner)
      result `shouldBe` Left "selected runner is remote or has ambiguous backing; use a local runner"
      requests `shouldBe` [Request "GET /api/tags HTTP/1.1" "", runnerShow]) remoteOrMalformed
  it "uses a discovered local runner and an explicit local source in all four native requests" $ do
    (result, requests) <- withReplies
      [ catalogue, "{}", terminal, terminal, generated, generated ]
      (runExceptT . nativeInference withRunner)
    result `shouldBe` Right "native Chat and Generate completed in single and streamed modes"
    take 2 requests `shouldBe` [Request "GET /api/tags HTTP/1.1" "", runnerShow]
    let inference = drop 2 requests
    map requestLine inference `shouldBe`
      [ "POST /api/chat HTTP/1.1", "POST /api/chat HTTP/1.1"
      , "POST /api/generate HTTP/1.1", "POST /api/generate HTTP/1.1"
      ]
    mapM_ (\(request, streamingMode) -> do
      localSource request `shouldBe` True
      requestBody request `shouldSatisfy` BS.isInfixOf "\"runner\":\"mlx\""
      requestBody request `shouldSatisfy` BS.isInfixOf
        (if streamingMode then "\"stream\":true" else "\"stream\":false"))
      (zip inference [False, True, False, True])
  it "blocks cloud proxying when a tag is replaced after catalogue lookup" $ do
    mapM_ (\(workflow, route) -> do
      replaced <- newIORef False
      let respond request
            | requestLine request == "GET /api/tags HTTP/1.1" = do
                -- Return the old row and replace its backing before dispatch.
                writeIORef replaced True
                pure (200, catalogue)
            | otherwise = do
                remote <- readIORef replaced
                pure $ if remote
                  then if localSource request then (404, "{\"error\":\"local model missing\"}")
                    else (403, "{\"error\":\"would proxy to cloud\"}")
                  else (200, if route == "POST /api/chat HTTP/1.1" then terminal else generated)
      (result, requests) <- withServer respond $ \origin ->
        withClientAt origin (runExceptT . workflow localSettings)
      result `shouldSatisfy` either (Text.isInfixOf "UnexpectedStatus 404") (const False)
      map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1", route]
      map localSource (drop 1 requests) `shouldBe` [True])
      [(chat, "POST /api/chat HTTP/1.1"), (generate, "POST /api/generate HTTP/1.1")]
  it "sends a derived schema to both endpoints and rejects invalid Chat content independently" $ do
    (result, requests) <- withReplies
      [ "{\"models\":[{\"name\":\"fixture:latest\"}]}"
      , "{\"message\":{\"role\":\"assistant\",\"content\":\"{\\\"subject\\\":\\\"apple\\\"}\"},\"done\":true}"
      , "{\"response\":\"{\\\"subject\\\":\\\"apple\\\",\\\"count\\\":2}\",\"done\":true}"
      ] (runExceptT . structured localSettings)
    result `shouldBe` Left "typed Chat: StructuredContentDecodeFailed"
    case requests of
      [_, chatRequest, generateRequest] -> do
        map requestLine [chatRequest, generateRequest] `shouldBe`
          ["POST /api/chat HTTP/1.1", "POST /api/generate HTTP/1.1"]
        mapM_ (\request -> mapM_ (\field -> requestBody request `shouldSatisfy` BS.isInfixOf field)
          ["\"format\"", "\"required\"", "\"subject\"", "\"count\""]) [chatRequest, generateRequest]
      _ -> expectationFailure "expected catalogue, Chat and Generate requests"
  where
    catalogue = "{\"models\":[{\"name\":\"fixture:latest\"}]}"
    generated = "{\"response\":\"hello\",\"done\":true}\n"
    withRunner = localSettings { runnerName = Just "mlx" }
    runnerShow = Request "POST /api/show HTTP/1.1" "{\"model\":\"registry.ollama.ai/library/fixture:latest\",\"verbose\":false,\"runner\":\"mlx\"}"
    localSource = BS.isInfixOf "\"model\":\"registry.ollama.ai/library/fixture:latest:local\"" . requestBody

    eraseFinal (Completed _) = Completed ()
    eraseFinal Stopped = Stopped

    stream replies stop = withReplies replies $ \client -> do
      model <- maybe (fail "invalid fixture model") pure (mkModel "fixture")
      let operation = prepareChatStream ConfiguredServer (chatInput model [userMessage "prompt"] defaultChatOptions)
      collectChat client operation id finalMessage stop

    partial deltas = do
      deltaText deltas `shouldBe` "partial"
      deltaThinking deltas `shouldBe` "thinking"
      map toolCallName (deltaCalls deltas) `shouldBe` ["first"]

first, terminal :: BS.ByteString
first = "{\"message\":{\"role\":\"assistant\",\"content\":\"partial\",\"thinking\":\"thinking\","
  <> "\"tool_calls\":[{\"function\":{\"name\":\"first\",\"arguments\":{}}}]},\"done\":false}\n"
terminal = "{\"message\":{\"role\":\"assistant\",\"content\":\" and final\",\"thinking\":\" done\","
  <> "\"tool_calls\":[{\"function\":{\"name\":\"last\",\"arguments\":{}}}]},\"done\":true}\n"
