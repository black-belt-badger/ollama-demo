module Demo.Exchange (Stage(..), advance, lookupCik, transcript) where

data Stage = Question | ToolCall | ToolResult (Maybe String) | Answer (Maybe String)
  deriving (Eq, Show)

lookupCik :: String -> Maybe String
lookupCik ticker = lookup ticker [("AAPL", "0000320193")]

advance :: Stage -> Stage
advance Question = ToolCall
advance ToolCall = ToolResult (lookupCik "AAPL")
advance (ToolResult cik) = Answer cik
advance done@(Answer _) = done

transcript :: Stage -> [String]
transcript stage = case stage of
  Question -> [question]
  ToolCall -> [question, call]
  ToolResult cik -> [question, call, result cik]
  Answer cik -> [question, call, result cik, maybe "Assistant: Unknown ticker." ("Assistant: Apple's CIK is " ++) cik]
  where
    question = "User: What is Apple's SEC CIK?"
    call = "Assistant -> lookupCik(AAPL)"
    result = maybe "Tool: no match" ("Tool: " ++)
