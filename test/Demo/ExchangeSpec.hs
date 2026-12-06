module Demo.ExchangeSpec (spec) where

import Demo.Exchange
import Test.Hspec

spec :: Spec
spec = describe "scripted ticker lookup" $ do
  it "runs the tool and returns its result to the conversation" $ do
    let stages = take 5 (iterate advance Question)
        cik = Just "0000320193"
    stages `shouldBe` [Question, ToolCall, ToolResult cik, Answer cik, Answer cik]
    last (transcript (Answer cik)) `shouldBe` "Assistant: Apple's CIK is 0000320193"
  it "handles a missing ticker" $
    lookupCik "UNKNOWN" `shouldBe` Nothing
