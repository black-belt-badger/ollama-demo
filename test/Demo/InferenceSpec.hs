{-# LANGUAGE OverloadedStrings #-}

module Demo.InferenceSpec (spec) where

import Control.Monad.Except (runExceptT)
import Control.Monad (forM_)
import qualified Data.ByteString as BS
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (isInfixOf, isPrefixOf)
import qualified Data.Text as Text
import Demo.Fixture
import Demo.Inference
import Demo.Runner (Settings(..))
import Ollama.Native.Client (StreamResult(..), Failure(..), failure)
import Ollama.Native.Contracts
import Ollama.Native.Operations (prepareChatStream)
import System.Exit (ExitCode(..))
import System.Process (readProcessWithExitCode)
import Test.Hspec

spec :: Spec
spec = describe "inference workflows" $ do
  forM_ [200, 404] $ \status ->
    it ("reports single Chat HTTP " <> show status <> " through the CLI") $ do
      let respond request = pure $
            if requestLine request == "GET /api/tags HTTP/1.1"
              then (200, catalogue)
              else (status, if status == 200 then terminal else "{\"error\":\"model missing\"}")
      ((exit, output, errors), requests) <- withServer respond $ \origin ->
        readProcessWithExitCode "ollama-demo"
          ["run", "chat", "--endpoint", Text.unpack origin, "--model", "fixture", "--timeout", "3"] ""
      putStr output
      putStrLn ("Loopback Chat HTTP " <> show status <> " returned " <> show exit)
      map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1", "POST /api/chat HTTP/1.1"]
      let sent = drop 1 requests
      map localSource sent `shouldBe` [True]
      map (BS.isInfixOf "\"stream\":false" . requestBody) sent `shouldBe` [True]
      errors `shouldBe` ""
      if status == 200
        then do
          exit `shouldBe` ExitSuccess
          lines output `shouldBe`
            [ "PASS chat: decoded a complete Chat response with text"
            , "Summary: 1 passed, 0 failed, 0 skipped"
            ]
        else do
          exit `shouldBe` ExitFailure 1
          case lines output of
            [diagnostic, summary] -> do
              diagnostic `shouldSatisfy` isPrefixOf "FAIL chat: POST /api/chat: "
              diagnostic `shouldSatisfy` isInfixOf "UnexpectedStatus 404"
              diagnostic `shouldSatisfy` isInfixOf "ReceivedStatus 404"
              summary `shouldBe` "Summary: 0 passed, 1 failed, 0 skipped"
            _ -> expectationFailure ("unexpected CLI output: " <> show output)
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
  it "rejects remote, malformed and empty runner discovery before dispatching native inference" $ do
    let remote = "selected runner is remote or has ambiguous backing; use a local runner"
        inconclusive = "runner discovery returned no usable model description"
        descriptions =
          [ ("{\"remote_host\":\"https://ollama.com\",\"remote_model\":\"fixture-remote\"}", remote)
          , ("{\"remote_model\":7}", remote)
          , ("{}", inconclusive)
          , ("{\"details\":{},\"capabilities\":[\" \"]}", inconclusive)
          ]
    forM_ descriptions $ \(description, expected) -> do
      (result, requests) <- withReplies [catalogue, description] (runExceptT . nativeInference withRunner)
      result `shouldBe` Left expected
      requests `shouldBe` [Request "GET /api/tags HTTP/1.1" "", runnerShow]
  it "uses a discovered local runner and an explicit local source in all four native requests" $ do
    (result, requests) <- withReplies
      [ catalogue, "{\"capabilities\":[\"completion\"]}", terminal, terminal, generated, generated ]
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
  forM_ ["stop", "length"] $ \reason -> do
    let final fields = "{" <> fields <> ",\"done\":true,\"done_reason\":\"" <> reason <> "\"}\n"
        chatText = "\"message\":{\"role\":\"assistant\",\"content\":\"hello\"}"
        generateText = "\"response\":\"hello\""
        progress fields = "{" <> fields <> ",\"done\":false}\n"
        chatStream = progress chatText <> final "\"message\":{\"role\":\"assistant\"}"
        generateStream = progress generateText <> final "\"response\":\"\""
        chatRoute = "POST /api/chat"
        generateRoute = "POST /api/generate"
        cases =
          [ ("chat", chat, [final chatText], [(chatRoute, "single")])
          , ("generate", generate, [final generateText], [(generateRoute, "single")])
          , ("streaming", streaming, [chatStream, generateStream, chatStream],
              [(chatRoute, "streaming"), (generateRoute, "streaming")])
          , ("native-inference", nativeInference,
              [final chatText, chatStream, final generateText, generateStream],
              [(chatRoute, "native single"), (chatRoute, "native streaming"),
               (generateRoute, "native single"), (generateRoute, "native streaming")])
          ]
    forM_ cases $ \(name, workflow, replies, modes) ->
      it ("checks terminal done_reason=" <> show reason <> " in " <> name) $ do
        (result, _) <- withReplies (catalogue : replies) (runExceptT . workflow localSettings)
        if reason == "stop"
          then result `shouldSatisfy` either (const False) (const True)
          else result `shouldBe` Left (Text.intercalate " | "
            [route <> " (" <> mode <> "): output truncated at token limit (done_reason=length)"
            | (route, mode) <- modes])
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
  it "accepts typed structured output describing a different fruit and quantity" $ do
    (result, _) <- withReplies
      [ catalogue
      , "{\"message\":{\"role\":\"assistant\",\"content\":\"{\\\"subject\\\":\\\"banana\\\",\\\"count\\\":0}\"},\"done\":true}"
      , "{\"response\":\"{\\\"subject\\\":\\\"pear\\\",\\\"count\\\":4}\",\"done\":true}"
      ] (runExceptT . structured localSettings)
    result `shouldBe` Right "Chat and Generate decoded a string subject and integer count with the Observation codec"
  it "prompts for the streamed ticker lookup and requires a structured tool call" $ do
    let typed = "{\"message\":{\"role\":\"assistant\",\"tool_calls\":[{\"id\":\"call-1\","
          <> "\"function\":{\"name\":\"lookup_cik\",\"arguments\":{\"ticker\":\"AAPL\"}}}]},\"done\":false}\n"
        plain = "{\"message\":{\"role\":\"assistant\",\"content\":\"{\\\"name\\\":\\\"lookup_cik\\\","
          <> "\\\"arguments\\\":{\\\"ticker\\\":\\\"AAPL\\\"}}\"},\"done\":false}\n"
        done = "{\"message\":{\"role\":\"assistant\"},\"done\":true}\n"
        prompt = "\"content\":\"Call lookup_cik with ticker AAPL to look up Apple's SEC CIK. Once the tool answers, reply with the CIK from the tool.\""
    forM_ [ (typed, Right "completed Chat with a decoded ticker tool call")
          , (plain, Left "completed stream contains no ticker tool call")
          ] $ \(delta, expected) -> do
      (result, requests) <- withReplies [catalogue, delta <> done] (runExceptT . streamTools localSettings)
      result `shouldBe` expected
      map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1", "POST /api/chat HTTP/1.1"]
      forM_ (drop 1 requests) $ \request -> do
        requestBody request `shouldSatisfy` BS.isInfixOf prompt
        requestBody request `shouldSatisfy` BS.isInfixOf "\"stream\":true"
        requestBody request `shouldSatisfy` BS.isInfixOf "\"tools\":["
  it "requires exactly the fixture CIK after a tool call" $ do
    let tool = "{\"message\":{\"role\":\"assistant\",\"tool_calls\":[{\"function\":{\"name\":\"lookup_cik\",\"arguments\":{\"ticker\":\"AAPL\"}}}]},\"done\":true}"
        answer content = "{\"message\":{\"role\":\"assistant\",\"content\":\"" <> content <> "\"},\"done\":true}"
        expected = "expected at least one lookup and an exact final answer of 0000320193"
    forM_ [(" 0000320193 ", True), ("00003201930", False), ("The answer is not 0000320193", False)] $
      \(content, accepted) -> do
        (result, requests) <- withReplies [catalogue, tool, answer content, tool, tool]
          (runExceptT . toolkit localSettings)
        if accepted
          then result `shouldBe` Right "ticker lookup finished with its tool result; handler failure and turn limit stopped separate loops"
          else result `shouldBe` Left expected
        forM_ (drop 1 requests) $ \request ->
          requestBody request `shouldSatisfy` BS.isInfixOf "\"think\":false"
        requestBody (requests !! 2) `shouldSatisfy` BS.isInfixOf "\"content\":\"0000320193\""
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
