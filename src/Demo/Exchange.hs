{-# LANGUAGE OverloadedStrings #-}

module Demo.Exchange
  ( LoopFailure(..), LoopResult(..), runToolLoop, tickerTool, tickerPrompt, lookupCik, argumentBytes
  ) where

import Control.Monad.Except (runExceptT)
import qualified Data.Aeson as JSON
import qualified Data.Aeson.Encoding as Encoding
import qualified Data.Aeson.KeyMap as KeyMap
import qualified Data.ByteString.Lazy as ByteString
import Data.List (mapAccumL)
import Data.Maybe (fromMaybe, mapMaybe)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import Demo.Runner (Check, input, need, shown)
import Ollama.JSON (objectEncoding)
import Ollama.Native.Contracts

data LoopFailure
  = ChatFailed Text
  | HandlerFailed Text Text
  | TurnLimitReached
  | TooManyToolCalls
  | DuplicateCallId
  deriving (Eq, Show)

data LoopResult = LoopResult
  { answer :: Text
  , handledCalls :: Int
  } deriving (Eq, Show)

tickerTool :: Check ToolDefinition
tickerTool = do
  name <- need "invalid ticker tool name" (nonEmptyText "lookup_cik")
  parameters <- input "invalid ticker tool schema" $
    validateObject "{\"type\":\"object\",\"properties\":{\"ticker\":{\"type\":\"string\"}},\"required\":[\"ticker\"]}"
  pure (ToolDefinition name (Just "Look up the SEC CIK for the given stock ticker") parameters)

tickerPrompt :: Text
tickerPrompt = "Call lookup_cik with ticker AAPL to look up Apple's SEC CIK. Once the tool answers, reply with the CIK from the tool."

lookupCik :: ToolCall -> Either Text Text
lookupCik call
  | toolCallName call /= "lookup_cik" = Left "unknown tool"
  | otherwise = case arguments >>= KeyMap.lookup "ticker" of
      Just (JSON.String ticker)
        | Text.toUpper ticker == "AAPL" -> Right "0000320193"
        | otherwise -> Left "unknown ticker"
      _ -> Left "ticker must be a string"
  where
    arguments = JSON.decode (argumentBytes call)

argumentBytes :: ToolCall -> ByteString.ByteString
argumentBytes = Encoding.encodingToLazyByteString . objectEncoding . toolCallArguments

-- Calls within an assistant turn are handled sequentially in wire order.
-- A failed handler ends the loop before another Chat request is sent.
runToolLoop :: Int -> ([Message] -> Check ChatPart) -> (ToolCall -> Either Text Text)
  -> IO (Either LoopFailure LoopResult)
runToolLoop limit ask handle = go 1 0 Set.empty [userMessage tickerPrompt]
  where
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
