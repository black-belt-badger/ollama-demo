{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Chat, Generate and tool-calling checks built on the public Ollama Client.
module Demo.Inference
  ( chat, generate, nativeInference, structured, streaming, thinking, streamTools, toolkit
  , modelFor, ChatDeltas(..), collectChat
  ) where

import Autodocodec (HasCodec(..), object, requiredField', (.=))
import Control.Monad (forM_, unless)
import Control.Monad.Except (throwError)
import Control.Monad.IO.Class (liftIO)
import qualified Data.ByteString.Lazy as ByteString
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Text.Encoding (decodeUtf8')
import Demo.Exchange
import Demo.Runner
import qualified Ollama.Native.Client as Client
import Ollama.Native.Contracts
import Ollama.Native.Operations

-- | Validate the configured model using the flag name for diagnostics. On the
-- local target, also resolve it through the local catalogue.
modelFor :: Settings -> Client.Client -> Text -> Maybe Text -> Check Model
modelFor settings client flag configured = do
  model <- modelRequired flag configured
  case target settings of
    Local -> localModel client model
    Cloud -> pure model

inferenceModelFor :: Settings -> Client.Client -> Text -> Maybe Text -> Check Model
inferenceModelFor settings client flag configured = do
  model <- modelFor settings client flag configured
  case target settings of
    Local -> localInferenceModel model
    Cloud -> pure model

-- | Check that a single Chat reply contains nonblank text and reports no
-- token-limit truncation.
chat :: Settings -> Client.Client -> Check Text
chat settings client = do
  model <- inferenceModelFor settings client "--model" (generationModel settings)
  options <- chatOptions Nothing []
  let request = chatInput model [userMessage shortPrompt] options
  reply <- single client "POST /api/chat" (prepareChat (destination settings) request)
  requireUntruncated "POST /api/chat (single)" (chatMetrics reply)
  ensure "Chat returned empty text" (nonBlank (chatContent (finalMessage reply)))
  pure "decoded a complete Chat response with text"

-- | Check that a single Generate reply contains nonblank text and reports no
-- token-limit truncation.
generate :: Settings -> Client.Client -> Check Text
generate settings client = do
  model <- inferenceModelFor settings client "--model" (generationModel settings)
  options <- generateOptions
  reply <- single client "POST /api/generate" $
    prepareGenerate (destination settings) (generateInput model shortPrompt "" options)
  requireUntruncated "POST /api/generate (single)" (generateMetrics reply)
  ensure "Generate returned empty text" (nonBlank (generateContent (finalOutput reply)))
  pure "decoded a complete Generate response with text"

-- | Check native Chat and Generate in single and streamed modes for a local
-- model. Validate the selected runner if one is supplied.
nativeInference :: Settings -> Client.Client -> Check Text
nativeInference settings client = do
  catalogueModel <- modelRequired "--model" (generationModel settings) >>= localModel client
  runner <- traverse (need "invalid --runner" . nonEmptyText) (runnerName settings)
  forM_ runner (localRunner client catalogueModel)
  model <- localInferenceModel catalogueModel
  options <- chatOptions Nothing []
  genOptions <- generateOptions
  let controls = defaultInferenceControls { inferenceRunner = runner }
      chatRequest = chatInput model [userMessage shortPrompt] options
      generateRequest = generateInput model shortPrompt "" genOptions
      assertChat result = do
        requireUntruncated "POST /api/chat (native single)" (chatMetrics result)
        ensure "native Chat returned empty text" (nonBlank (chatContent (finalMessage result)))
      assertGenerate result = do
        requireUntruncated "POST /api/generate (native single)" (generateMetrics result)
        ensure "native Generate returned empty text" (nonBlank (generateContent (finalOutput result)))
  independently
    [ single client "native Chat" (prepareNativeChat controls Nothing chatRequest)
        >>= assertChat . inferenceReplyValue
    , do
        (hasText, result) <- liftIO $
          foldChat client (prepareNativeChatStream controls Nothing chatRequest)
            inferenceReplyValue (finalMessage . inferenceReplyValue) (const False)
            (\seen part -> seen || nonBlank (chatContent part)) False
        let label = "POST /api/chat (native streaming)"
        final <- completed label result
        requireUntruncated label (chatMetrics (inferenceReplyValue final))
        ensure "native Chat stream returned empty text" hasText
    , do
        reply <- single client "native Generate" $
          prepareNativeGenerate controls Nothing Nothing generateRequest
        assertGenerate (nativeGenerateCompletion (inferenceReplyValue reply))
        message "Native Generate context token count" $
          maybe "unreported" (shown . length) (generateContext (inferenceReplyValue reply))
    , collectGenerate client "POST /api/generate (native streaming)"
        (prepareNativeGenerateStream controls Nothing Nothing generateRequest)
        inferenceReplyValue (nativeGenerateCompletion . inferenceReplyValue)
    ]
  pure "native Chat and Generate completed in single and streamed modes"

data Observation = Observation { subject :: Text, count :: Int }

instance HasCodec Observation where
  codec = object "Observation" $
    Observation <$> requiredField' "subject" .= subject <*> requiredField' "count" .= count

-- | Check that local Chat and Generate can decode a schema-constrained reply
-- into a required string and integer.
structured :: Settings -> Client.Client -> Check Text
structured settings client = do
  model <- inferenceModelFor settings client "--model" (generationModel settings)
  options <- chatOptions Nothing []
  genOptions <- generateOptions
  let prompt = "Return a JSON object about a fruit with subject (its name as a string) and count (a quantity as an integer)."
      verify :: Text -> IO (Either Client.StructuredOutputError Observation) -> Check ()
      verify label run = do
        result <- liftIO run
        either (throwError . ((label <> ": ") <>) . shown) (const (pure ())) result
  independently
    [ verify "typed Chat" $ Client.runStructuredChat client ConfiguredServer $
        chatInput model [userMessage prompt] options
    , verify "typed Generate" $ Client.runStructuredGenerate client ConfiguredServer $
        generateInput model prompt "" genOptions
    ]
  pure "Chat and Generate decoded a string subject and integer count with the Observation codec"

-- | Parts retained by 'collectChat' up to completion, stop or failure.
data ChatDeltas = ChatDeltas
  { deltaText :: Text       -- ^ Concatenated answer text.
  , deltaThinking :: Text   -- ^ Concatenated thinking text.
  , deltaCalls :: [ToolCall] -- ^ Decoded tool calls in stream order.
  }

-- | Collect Chat content, thinking and tool calls in stream order, including
-- the terminal record. The two projections extract Chat parts from progress
-- and terminal records. The stop predicate runs after retaining each progress
-- part. Return the retained deltas even when the stream stops or fails.
collectChat :: Client.Client -> PreparedStream part final -> (part -> ChatPart) -> (final -> ChatPart)
  -> (ChatPart -> Bool) -> IO (ChatDeltas, Either Client.ClientError (Client.StreamResult final))
collectChat client request progress terminal stopAfter = do
  (ChatFragments text thinkingParts calls, result) <-
    foldChat client request progress terminal stopAfter remember (ChatFragments [] [] [])
  pure (ChatDeltas (Text.concat (reverse text)) (Text.concat (reverse thinkingParts))
    (concat (reverse calls)), result)
  where
    remember (ChatFragments text thinkingParts calls) part =
      let !content = chatContent part
          !thought = fromMaybe "" (chatThinking part)
          !tools = chatToolCalls part
      in ChatFragments
        (if Text.null content then text else content : text)
        (if Text.null thought then thinkingParts else thought : thinkingParts)
        (if null tools then calls else tools : calls)

data ChatFragments = ChatFragments ![Text] ![Text] ![[ToolCall]]

foldChat :: Client.Client -> PreparedStream part final -> (part -> ChatPart) -> (final -> ChatPart)
  -> (ChatPart -> Bool) -> (a -> ChatPart -> a) -> a
  -> IO (a, Either Client.ClientError (Client.StreamResult final))
foldChat client request progress terminal stopAfter accumulate initial = do
  fragments <- newIORef initial
  let remember part = modifyIORef' fragments (`accumulate` part)
  result <- Client.runStreamWithTerminal client request
    (\record -> do
      let part = progress record
      remember part
      pure (if stopAfter part then Client.Stop else Client.Continue))
    (\final -> remember (terminal final) >> pure final)
  retained <- readIORef fragments
  pure (retained, result)

-- | Check completion of Chat and Generate streams, then stop a separate Chat
-- stream through its callback and check that partial text was retained.
streaming :: Settings -> Client.Client -> Check Text
streaming settings client = do
  model <- inferenceModelFor settings client "--model" (generationModel settings)
  options <- chatOptions Nothing []
  genOptions <- generateOptions
  let dest = destination settings
      request prompt = prepareChatStream dest (chatInput model [userMessage prompt] options)
  independently
    [ do
        (deltas, result) <- liftIO $
          collectChat client (request shortPrompt) id finalMessage (const False)
        display deltas
        checkChatCompletion "POST /api/chat (streaming)" result
        ensure "completed Chat stream returned empty text" (nonBlank (deltaText deltas))
    , collectGenerate client "POST /api/generate (streaming)"
        (prepareGenerateStream dest (generateInput model shortPrompt "" genOptions)) id id
    , do
        (deltas, result) <- liftIO $ collectChat client
          (request "List the numbers 1 through 30, one number per line.") id finalMessage
          (nonBlank . chatContent)
        display deltas
        case result of
          Right Client.Stopped ->
            ensure "stopped Chat stream returned no partial text" (nonBlank (deltaText deltas))
          Right (Client.Completed _) -> throwError "Chat completed before a text callback could stop it"
          Left problem -> throwError ("Chat interruption: " <> shown problem)
    ]
  pure "Chat and Generate completed, and a separate Chat stream stopped with partial text"

-- | Check that a completed Chat stream contains separate nonblank thinking and
-- answer text.
thinking :: Settings -> Client.Client -> Check Text
thinking settings client = do
  model <- inferenceModelFor settings client "--thinking-model" (thinkingModel settings)
  options <- chatOptions (Just (ThinkEnabled True)) []
  let request = prepareChatStream (destination settings) (chatInput model
        [userMessage "What is 1 plus 1? Think briefly, then give the answer."] options)
  (deltas, result) <- liftIO (collectChat client request id finalMessage (const False))
  display deltas
  checkChatCompletion "POST /api/chat (thinking stream)" result
  ensure "missing thinking deltas" (nonBlank (deltaThinking deltas))
  ensure "missing answer text (try a model that finishes within the token budget)" (nonBlank (deltaText deltas))
  pure "completed Chat with separate thinking and answer text"

-- | Check that a completed Chat stream contains a decoded AAPL ticker tool
-- call.
streamTools :: Settings -> Client.Client -> Check Text
streamTools settings client = do
  model <- inferenceModelFor settings client "--tool-model or --model" (toolModel settings)
  tool <- tickerTool
  options <- chatOptions Nothing [tool]
  let prompt = "Call lookup_cik with ticker AAPL to look up Apple's SEC CIK. Once the tool answers, reply with the CIK from the tool."
      request = prepareChatStream (destination settings) (chatInput model [userMessage prompt] options)
  (deltas, result) <- liftIO (collectChat client request id finalMessage (const False))
  display deltas
  checkChatCompletion "POST /api/chat (tool stream)" result
  ensure "completed stream contains no ticker tool call" $
    any ((== Right "0000320193") . lookupCik) (deltaCalls deltas)
  pure "completed Chat with a decoded ticker tool call"

-- | Run the local AAPL tool exchange and check the exact final CIK. Exercise
-- handler failure and turn exhaustion in separate exchanges.
toolkit :: Settings -> Client.Client -> Check Text
toolkit settings client = do
  model <- inferenceModelFor settings client "--tool-model or --model" (toolModel settings)
  tool <- tickerTool
  options <- chatOptions (Just (ThinkEnabled False)) [tool]
  let ask history = do
        let label = "POST /api/chat (tool loop single)"
        reply <- single client label (prepareChat ConfiguredServer (chatInput model history options))
        requireUntruncated label (chatMetrics reply)
        pure (finalMessage reply)
  independently
    [ do
        result <- liftIO (runToolLoop (turnLimit settings) ask lookupCik)
        reply <- either (throwError . shown) pure result
        message "Ticker answer" (answer reply)
        ensure "expected at least one lookup and an exact final answer of 0000320193" $
          handledCalls reply > 0 && Text.strip (answer reply) == "0000320193"
    , do
        result <- liftIO (runToolLoop (turnLimit settings) ask (const (Left "fixture handler failure")))
        case result of
          Left (HandlerFailed _ "fixture handler failure") -> pure ()
          _ -> throwError ("expected handler failure, received " <> shown result)
    , do
        result <- liftIO (runToolLoop 1 ask lookupCik)
        ensure ("expected turn limit, received " <> shown result) (result == Left TurnLimitReached)
    ]
  pure "ticker lookup finished with its tool result; handler failure and turn limit stopped separate loops"

shortPrompt :: Text
shortPrompt = "Say hello in one short sentence."

boundedOptions :: Check InferenceOptions
boundedOptions = do
  modelOptions <- input "invalid fixed inference options" $
    validateObject "{\"temperature\":0,\"num_predict\":512}"
  pure defaultInferenceOptions { inferenceModelOptions = Just modelOptions }

chatOptions :: Maybe ThinkSetting -> [ToolDefinition] -> Check ChatOptions
chatOptions think tools = do
  options <- boundedOptions
  pure (ChatOptions options { inferenceThinking = think } tools)

generateOptions :: Check GenerateOptions
generateOptions = do
  options <- boundedOptions
  pure defaultGenerateOptions { generateInferenceOptions = options }

display :: ChatDeltas -> Check ()
display deltas = do
  unless (Text.null (deltaText deltas)) (message "Text" (deltaText deltas))
  unless (Text.null (deltaThinking deltas)) (message "Thinking" (deltaThinking deltas))
  mapM_ (message "Tool call" . describeCall) (deltaCalls deltas)
  where
    describeCall call = toolCallName call <> maybe "" (" id=" <>) (toolCallId call)
      <> " " <> either (const "<invalid UTF-8>") id (decodeUtf8' (ByteString.toStrict (argumentBytes call)))

requireUntruncated :: Text -> Metrics -> Check ()
requireUntruncated label metrics =
  ensure (label <> ": output truncated at token limit (done_reason=length)")
    (doneReason metrics /= Just "length")

checkChatCompletion :: Text -> Either Client.ClientError (Client.StreamResult ChatFinal) -> Check ()
checkChatCompletion label result =
  completed label result >>= requireUntruncated label . chatMetrics

collectGenerate :: Client.Client -> Text -> PreparedStream part final -> (part -> GeneratePart)
  -> (final -> GenerateFinal) -> Check ()
collectGenerate client label request progress terminal = do
  fragments <- liftIO (newIORef [])
  let remember part = modifyIORef' fragments (generateContent part :)
  result <- liftIO $ Client.runStreamWithTerminal client request
    (\part -> remember (progress part) >> pure Client.Continue) (\final -> remember (finalOutput (terminal final)) >> pure final)
  text <- liftIO (Text.concat . reverse <$> readIORef fragments)
  message "Generate text" text
  final <- completed label result
  requireUntruncated label (generateMetrics (terminal final))
  ensure "completed Generate stream returned empty text" (nonBlank text)
