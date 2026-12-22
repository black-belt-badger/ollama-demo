{-# LANGUAGE OverloadedStrings #-}

module Demo.RunnerSpec (spec) where

import Control.Monad.Except (runExceptT)
import qualified Data.ByteString as ByteString
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (isPrefixOf, nub)
import Data.Maybe (fromMaybe)
import qualified Data.Text as Text
import Data.Text.Encoding (decodeUtf8)
import Demo.Fixture (localSettings)
import Demo.Runner
import Demo.Workflows (workflows)
import System.Exit (ExitCode(..))
import System.Process (readProcessWithExitCode)
import Test.Hspec

spec :: Spec
spec = describe "workflow selection" $ do
  it "keeps workflow identifiers in sync across list, the registry and the shipped table" $ do
    (code, listing, errors) <- readProcessWithExitCode "ollama-demo" ["list"] ""
    code `shouldBe` ExitSuccess
    errors `shouldBe` ""
    let registry = map workflowName workflows
        listed = map (Text.takeWhile (/= ' ')) (Text.lines (Text.pack listing))
    registry `shouldBe` nub registry
    listed `shouldBe` registry
    guide <- ByteString.readFile "docs/user/workflows.md"
    case tableIdentifiers (decodeUtf8 guide) of
      Left problem -> expectationFailure problem
      Right identifiers -> identifiers `shouldMatchList` map (\name -> "`" <> name <> "`") registry
  it "rejects a capability table whose delimiter has the wrong number of columns" $ do
    let guide delimiter = Text.unlines
          [ "| Workflow | Target |"
          , delimiter
          , "| `chat` | Local |"
          ]
        problem = Left "The capability table header and delimiter have different column counts"
    tableIdentifiers (guide "| --- |") `shouldBe` problem
    tableIdentifiers (guide "| --- | --- | --- |") `shouldBe` problem
  it "rejects a capability table with a malformed delimiter cell" $ do
    let guide = Text.unlines
          [ "| Workflow | Target |"
          , "| --- | - - |"
          , "| `chat` | Local |"
          ]
    tableIdentifiers guide `shouldBe` Left "The capability table has an invalid delimiter"
  it "rejects an over-indented capability table delimiter" $ do
    let guide = Text.unlines
          [ "| Workflow | Target |"
          , "    | --- | --- |"
          , "| `chat` | Local |"
          ]
    tableIdentifiers guide `shouldBe` Left "The capability table has an invalid delimiter"
  it "includes indented rows and retains duplicate identifiers from the capability table" $ do
    let guide = Text.unlines
          [ "| Workflow | Target |"
          , "| :--- | ---: |"
          , "| `chat` | Local, Cloud |"
          , " | `chat` | Local, Cloud |"
          , "  | `embeddings` | Local |"
          ]
    tableIdentifiers guide `shouldBe` Right ["`chat`", "`chat`", "`embeddings`"]
  it "retains an appended duplicate identifier from a row without an opening pipe" $ do
    let guide = Text.unlines
          [ "| Workflow | Target |"
          , "| --- | --- |"
          , "| `disconnect` | Local |"
          , "`disconnect` | Local |"
          ]
    tableIdentifiers guide `shouldBe` Right ["`disconnect`", "`disconnect`"]
  it "includes an extra identifier from a row without an opening pipe" $ do
    let guide = Text.unlines
          [ "| Workflow | Target |"
          , "| --- | --- |"
          , "| `disconnect` | Local |"
          , "`fixture-extra` | Local |"
          , ""
          , "| Unrelated table | Target |"
          , "| --- | --- |"
          ]
    tableIdentifiers guide `shouldBe` Right ["`disconnect`", "`fixture-extra`"]
  it "continues through a single-cell row without any pipes" $ do
    let guide = Text.unlines
          [ "| Workflow | Target |"
          , "| --- | --- |"
          , "| `chat` | Local |"
          , "`chat`"
          , "| `disconnect` | Local |"
          ]
    tableIdentifiers guide `shouldBe` Right ["`chat`", "`chat`", "`disconnect`"]
  it "fails an explicitly incompatible workflow without executing it" $ do
    runSelection quiet cases localSettings (Named "hosted") unexpected
      `shouldReturn` [Fail "incompatible with this target"]
  it "fails unknown names and explicit mutation requests without permission" $ do
    runSelection quiet cases localSettings (Named "typo") unexpected
      `shouldReturn` [Fail "unknown workflow (see list)"]
    runSelection quiet cases localSettings (Named "write") unexpected
      `shouldReturn` [Fail "requires --allow-mutations"]
  it "counts absent prerequisites as failures and continues through independent workflows" $ do
    dispatched <- newIORef []
    result <- runSelection quiet cases localSettings All $ \scenario -> do
      modifyIORef' dispatched (++ [workflowName scenario])
      either Fail Pass <$> runExceptT (action (workflowName scenario))
    result `shouldBe` [Skip "incompatible with this target", Skip "requires --allow-mutations",
      Skip "requires explicit selection", Fail "missing or invalid --model", Pass "verified"]
    readIORef dispatched `shouldReturn` ["needs-model", "read"]
    outcomeSucceeded result `shouldBe` False
  it "never attempts cloud authentication with a missing key" $ do
    let cloud = localSettings { target = Cloud }
    runSelection quiet cases cloud (Named "hosted") unexpected
      `shouldReturn` [Fail "missing OLLAMA_API_KEY"]
  it "fails an entirely skipped run and succeeds with a pass and skip" $ do
    result <- runSelection quiet (take 3 cases) localSettings All unexpected
    outcomeSucceeded result `shouldBe` False
    outcomeSucceeded (result ++ [Pass "ran"]) `shouldBe` True
  it "prints one result line and one summary for a multiline unknown selector" $ do
    (code, output, errors) <- readProcessWithExitCode "ollama-demo" ["run", "missing\nFAIL forged\r\ESC"] ""
    code `shouldBe` ExitFailure 1
    lines output `shouldBe`
      [ "FAIL \"missing\\nFAIL forged\\r\\ESC\": unknown workflow (see list)"
      , "Summary: 0 passed, 1 failed, 0 skipped"
      ]
    errors `shouldBe` ""
  it "lists embeddings as local and excludes them from both forms of Cloud selection" $ do
    (_, listing, _) <- readProcessWithExitCode "ollama-demo" ["list"] ""
    filter ("embeddings " `isPrefixOf`) (lines listing) `shouldBe`
      ["embeddings [local]  --embed-model supporting text embeddings"]
    let cloud = localSettings { target = Cloud, hasCloudKey = True, permissions = [CloudCost] }
    (code, output, _) <- readProcessWithExitCode "ollama-demo"
      ["run", "embeddings", "--target", "cloud", "--allow-cloud-cost"] ""
    code `shouldBe` ExitFailure 1
    lines output `shouldBe`
      ["FAIL embeddings: incompatible with this target", "Summary: 0 passed, 1 failed, 0 skipped"]
    let embeddingWorkflows = filter ((== "embeddings") . workflowName) workflows
    runSelection quiet embeddingWorkflows cloud All unexpected
      `shouldReturn` [Skip "incompatible with this target"]
  it "requires a separate residency opt-in even when other mutations are allowed" $ do
    let selected = filter ((== "residency") . workflowName) workflows
        mutations = localSettings { permissions = [Mutation] }
    runSelection quiet selected mutations All unexpected
      `shouldReturn` [Skip "requires --allow-residency"]
    runSelection quiet selected mutations (Named "residency") unexpected
      `shouldReturn` [Fail "requires --allow-residency"]
    runSelection quiet selected (mutations { permissions = [Residency] }) (Named "residency")
      (const (pure (Pass "dispatched"))) `shouldReturn` [Pass "dispatched"]
  where
    quiet _ _ = pure ()
    unexpected _ = expectationFailure "ineligible workflow executed" >> pure (Fail "unexpected execution")
    action "needs-model" = modelRequired "--model" Nothing >> pure "verified"
    action _ = pure "verified"
    cases =
      [ workflow "hosted" [Cloud] [] True False
      , workflow "write" [Local] [Mutation] False False
      , workflow "signout" [Local] [] False True
      , workflow "needs-model" [Local] [] False False
      , workflow "read" [Local] [] False False
      ]
    workflow name targets required key explicit =
      Workflow name targets "" (const required) key explicit (\_ _ -> action name)

tableIdentifiers :: Text.Text -> Either String [Text.Text]
tableIdentifiers guide =
  case dropWhile (not . isHeader) (Text.lines guide) of
    header : delimiter : body
      | length (cells header) /= length (cells delimiter) ->
          Left "The capability table header and delimiter have different column counts"
      | not (tableIndent delimiter && all delimiterCell (cells delimiter)) ->
          Left "The capability table has an invalid delimiter"
      -- The guide separates its capability table from the next block with a blank line.
      | otherwise -> Right (map firstCell (takeWhile (not . Text.null . Text.strip) body))
    _ -> Left "The capability table header or delimiter is missing"
  where
    isHeader line = tableIndent line && "| Workflow |" `Text.isPrefixOf` dropIndent line
    tableIndent line = Text.length indent <= 3 && Text.all (== ' ') indent
      where
        indent = Text.takeWhile (\c -> c == ' ' || c == '\t') line
    dropIndent = Text.dropWhile (\c -> c == ' ' || c == '\t')
    cells = map Text.strip . Text.splitOn "|" . dropSuffix "|" . dropPrefix "|" . Text.strip
    delimiterCell cell = not (Text.null dashes) && Text.all (== '-') dashes
      where
        dashes = dropSuffix ":" (dropPrefix ":" cell)
    firstCell = Text.strip . Text.takeWhile (/= '|') . dropPrefix "|" . dropIndent
    dropPrefix prefix value = fromMaybe value (Text.stripPrefix prefix value)
    dropSuffix suffix value = fromMaybe value (Text.stripSuffix suffix value)
