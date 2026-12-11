{-# LANGUAGE OverloadedStrings #-}

-- | The bounded AAPL ticker exchange and its in-process tool fixture.
module Demo.Exchange
  ( LoopFailure(..), LoopResult(..), runToolLoop, tickerTool, lookupCik, argumentBytes
  ) where

import Control.Monad.Except (runExceptT)
import qualified Data.Aeson as JSON
import qualified Data.Aeson.Encoding as Encoding
import qualified Data.ByteString.Lazy as ByteString
import Data.List (mapAccumL)
import Data.Maybe (fromMaybe, mapMaybe)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import Demo.Runner (Check, input, need, shown)
import Ollama.JSON (objectEncoding, optionalValue)
import Ollama.Native.Contracts

-- | Why the exchange stopped before reaching a final answer.
data LoopFailure
  = ChatFailed Text         -- ^ The diagnostic from the Chat action.
  | HandlerFailed Text Text -- ^ The tool call ID and the handler diagnostic.
  | TurnLimitReached       -- ^ No Chat turn remains for a final answer.
  | TooManyToolCalls       -- ^ An assistant turn requested more than eight calls.
  | DuplicateCallId        -- ^ A supplied ID was already used in this exchange.
  deriving (Eq, Show)

-- | Final assistant reply and tool activity for a completed exchange.
data LoopResult = LoopResult
  { answer :: Text      -- ^ Content of the assistant turn with no tool calls.
  , handledCalls :: Int -- ^ Number of tool calls handled across the exchange.
  } deriving (Eq, Show)

-- | Build the @lookup_cik@ tool definition with one required string argument,
-- @ticker@.
tickerTool :: Check ToolDefinition
tickerTool = do
  name <- need "invalid ticker tool name" (nonEmptyText "lookup_cik")
  parameters <- input "invalid ticker tool schema" $
    validateObject "{\"type\":\"object\",\"properties\":{\"ticker\":{\"type\":\"string\"}},\"required\":[\"ticker\"]}"
  pure (ToolDefinition name (Just "Look up the SEC CIK for the given stock ticker") parameters)

-- | Resolve @AAPL@ case-insensitively to its zero-padded SEC CIK. Reject
-- unknown tools and invalid or unsupported tickers.
lookupCik :: ToolCall -> Either Text Text
lookupCik call
  | toolCallName call /= "lookup_cik" = Left "unknown tool"
  | otherwise = case JSON.decode (argumentBytes call) >>= optionalValue "ticker" of
      Just ticker
        | Text.toUpper ticker == "AAPL" -> Right "0000320193"
        | otherwise -> Left "unknown ticker"
      _ -> Left "ticker must be a string"

-- | Encode the decoded tool argument object as JSON.
argumentBytes :: ToolCall -> ByteString.ByteString
argumentBytes = Encoding.encodingToLazyByteString . objectEncoding . toolCallArguments

-- | Start with the AAPL prompt and run at most the given number of Chat
-- turns, passing the accumulated message history to the Chat action.
-- Handle each turn's calls in wire order and assign IDs to calls without
-- one. A handler failure ends the loop before the next Chat request.
runToolLoop :: Int -> ([Message] -> Check ChatPart) -> (ToolCall -> Either Text Text)
  -> IO (Either LoopFailure LoopResult)
runToolLoop limit ask handle = go 1 0 Set.empty [userMessage prompt]
  where
    prompt = "Call lookup_cik with ticker AAPL to look up Apple's SEC CIK. Then reply with exactly the CIK digits from the tool, including leading zeros. Do not add any other text."

    go turn count used history
      | turn > limit = pure (Left TurnLimitReached)
      | otherwise = do
          reply <- runExceptT (ask history)
          case reply of
            Left problem -> pure (Left (ChatFailed problem))
            Right part -> case chatToolCalls part of
              [] -> pure (Right (LoopResult (chatContent part) count))
              calls
                | turn == limit -> pure (Left TurnLimitReached)
                | length calls > 8 -> pure (Left TooManyToolCalls)
                | Set.size known /= Set.size used + length supplied ->
                    pure (Left DuplicateCallId)
                | otherwise -> case traverse runCall identified of
                    Left problem -> pure (Left problem)
                    Right results -> go (turn + 1) (count + length results) claimed
                      (history ++ (assistant part (map snd identified) : results))
                where
                  supplied = mapMaybe wireId calls
                  known = Set.union used (Set.fromList supplied)
                  (claimed, identified) = mapAccumL (identify turn) known (zip [1 :: Int ..] calls)

    identify turn claimed (position, call) =
      let fallback = "demo-" <> shown turn <> "-" <> shown position
          fresh = until (`Set.notMember` claimed) (<> "-") fallback
          callId = fromMaybe fresh (wireId call)
      in (Set.insert callId claimed, (callId, call { toolCallId = Just callId }))

    wireId call = toolCallId call >>= \value ->
      if Text.null (Text.strip value) then Nothing else Just value

    assistant part calls = Message Assistant (chatContent part) (chatThinking part) [] calls Nothing
    runCall (callId, call) = case handle call of
      Left problem -> Left (HandlerFailed callId problem)
      Right result -> Right $ Message Tool result Nothing [] []
        (Just (ToolResultRef (Just (toolCallName call)) (Just callId)))
