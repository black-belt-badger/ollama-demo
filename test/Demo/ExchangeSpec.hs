{-# LANGUAGE OverloadedStrings #-}

module Demo.ExchangeSpec (spec) where

import Control.Monad.Except (runExceptT)
import Control.Monad (forM_)
import Data.Aeson (Value, decodeStrict', object, (.=))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as Lazy
import Data.Text (Text)
import Demo.Exchange
import Demo.Fixture
import Demo.Inference (toolkit)
import Demo.Runner (single)
import Ollama.Native.Contracts
import Ollama.Native.Operations (prepareChat)
import Test.Hspec

spec :: Spec
spec = describe "ticker tool loop" $ do
  it "sends assistant calls and ordered tool results with preserved and synthesized IDs" $ do
    (result, requests) <- withReplies [withCalls, final "0000320193"] $ \client -> do
      model <- maybe (fail "invalid fixture model") pure (mkModel "fixture")
      tool <- runExceptT tickerTool >>= either (fail . show) pure
      let ask history = finalMessage <$>
            single client "fixture Chat" (prepareChat ConfiguredServer (chatInput model history
              defaultChatOptions { chatTools = [tool] }))
      runToolLoop 3 ask lookupCik
    result `shouldBe` Right (LoopResult "0000320193" 2)
    case requests of
      [_, followUp] -> do
        let sent = decodeStrict' (requestBody followUp) :: Maybe Value
            prompt = "Call lookup_cik with ticker AAPL to look up Apple's SEC CIK. Then reply with exactly the CIK digits from the tool, including leading zeros. Do not add any other text." :: Text
            expected = object
              [ "role" .= ("assistant" :: Text), "content" .= ("" :: Text)
              , "tool_calls" .= [callObject "provider-id", callObject "demo-1-2"]
              ]
            resultMessage callId = object
              [ "role" .= ("tool" :: Text), "content" .= ("0000320193" :: Text)
              , "tool_name" .= ("lookup_cik" :: Text), "tool_call_id" .= (callId :: Text)
              ]
        sent `shouldBe` Just (object
          [ "model" .= ("fixture" :: Text), "stream" .= False
          , "messages" .= [object ["role" .= ("user" :: Text), "content" .= prompt],
              expected, resultMessage "provider-id", resultMessage "demo-1-2"]
          , "tools" .= [object
              [ "type" .= ("function" :: Text)
              , "function" .= object
                [ "name" .= ("lookup_cik" :: Text)
                , "description" .= ("Look up the SEC CIK for the given stock ticker" :: Text)
                , "parameters" .= object
                  [ "type" .= ("object" :: Text)
                  , "properties" .= object ["ticker" .= object ["type" .= ("string" :: Text)]]
                  , "required" .= (["ticker"] :: [Text])
                  ]
                ]
              ]]
          ])
        requestBody followUp `shouldSatisfy` BS.isInfixOf rawTicker
      _ -> expectationFailure "expected two tool loop requests"
  it "inspects the ticker without changing the validated argument bytes" $ do
    arguments <- either fail pure (validateObject rawTicker)
    let call checked = ToolCall Nothing Nothing "lookup_cik" checked
    lookupCik (call arguments) `shouldBe` Right "0000320193"
    argumentBytes (call arguments) `shouldBe` Lazy.fromStrict rawTicker
    forM_ ["{}", "{\"ticker\":null}", "{\"ticker\":17}"] $ \raw -> do
      malformed <- either fail pure (validateObject raw)
      lookupCik (call malformed) `shouldBe` Left "ticker must be a string"
  it "covers live workflow termination, a handler error and a one-turn limit" $ do
    (result, requests) <- withReplies [catalogue, withCalls, final "0000320193", withCalls, withCalls] $
      runExceptT . toolkit localSettings
    result `shouldSatisfy` either (const False) (const True)
    map requestLine requests `shouldBe` "GET /api/tags HTTP/1.1" : replicate 4 "POST /api/chat HTTP/1.1"
  it "does not invoke handlers on the final allowed turn or ask again after handler failure" $ do
    arguments <- either fail pure (validateObject "{\"ticker\":\"UNKNOWN\"}")
    let part = ChatPart Assistant "" Nothing [ToolCall (Just "server-call") Nothing "lookup_cik" arguments] Nothing []
        ask _ = pure part
    original <- runToolLoop 4 ask lookupCik
    original `shouldBe` Left (HandlerFailed "server-call" "unknown ticker")
    result <- runToolLoop 1 ask (\_ -> error "handler ran after the turn budget")
    result `shouldBe` Left TurnLimitReached
  it "rejects duplicate call IDs before invoking a handler" $ do
    arguments <- either fail pure (validateObject "{}")
    let call = ToolCall (Just "same") Nothing "lookup_cik" arguments
        part = ChatPart Assistant "" Nothing [call, call] Nothing []
    result <- runToolLoop 3 (const (pure part)) (\_ -> error "duplicate ID reached handler")
    result `shouldBe` Left DuplicateCallId
  it "rejects a provider ID reused on a later assistant turn" $ do
    arguments <- either fail pure (validateObject "{\"ticker\":\"AAPL\"}")
    let call = ToolCall (Just "reused") Nothing "lookup_cik" arguments
        part = ChatPart Assistant "" Nothing [call] Nothing []
    result <- runToolLoop 4 (const (pure part)) lookupCik
    result `shouldBe` Left DuplicateCallId

callObject :: Text -> Value
callObject ident = object
  [ "id" .= ident
  , "function" .= object ["name" .= ("lookup_cik" :: Text), "arguments" .= object ["ticker" .= ("AAPL" :: Text)]]
  ]

catalogue :: BS.ByteString
catalogue = "{\"models\":[{\"name\":\"fixture:latest\"}]}"

withCalls :: BS.ByteString
withCalls = "{\"message\":{\"role\":\"assistant\",\"content\":\"\",\"tool_calls\":["
  <> "{\"id\":\"provider-id\",\"function\":{\"name\":\"lookup_cik\",\"arguments\":" <> rawTicker <> "}},"
  <> "{\"function\":{\"name\":\"lookup_cik\",\"arguments\":{\"ticker\":\"AAPL\"}}}]},\"done\":true}"

final :: BS.ByteString -> BS.ByteString
final reply = "{\"message\":{\"role\":\"assistant\",\"content\":\"" <> reply <> "\"},\"done\":true}"

rawTicker :: BS.ByteString
rawTicker = "{ \"ticker\" : \"AA\\u0050L\" }"
