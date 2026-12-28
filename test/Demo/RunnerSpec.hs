{-# LANGUAGE OverloadedStrings #-}

module Demo.RunnerSpec (spec) where

import Control.Monad (forM_)
import Control.Monad.Except (runExceptT)
import qualified Data.ByteString.Char8 as ByteString
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (isPrefixOf, nub)
import Data.Maybe (listToMaybe)
import qualified Data.Text as Text
import Data.Text.Encoding (encodeUtf8)
import Demo.Fixture (localSettings)
import Demo.Runner
import Demo.Workflows (workflows)
import Markdown (readGfmTableTags)
import System.Exit (ExitCode(..))
import System.IO (hClose)
import System.IO.Temp (withSystemTempFile)
import System.Process (readProcessWithExitCode)
import Test.Hspec
import Text.HTML.TagSoup (Tag(..), innerText)
import Text.HTML.TagSoup.Tree (TagTree(..), flattenTree, tagTree, universeTree)

spec :: Spec
spec = describe "workflow selection" $ do
  it "lists the full workflow catalogue with prerequisites in registry order" $ do
    (code, listing, errors) <- readProcessWithExitCode "ollama-demo" ["list"] ""
    (code, errors) `shouldBe` (ExitSuccess, "")
    Text.pack listing `shouldBe` Text.unlines (map describeWorkflow workflows)
  forM_ [("local", Local), ("cloud", Cloud)] $ \(name, service) ->
    it ("lists workflows for --target " <> name <> " in registry order with full descriptions") $ do
      (code, listing, errors) <- readProcessWithExitCode "ollama-demo" ["list", "--target", name] ""
      (code, errors) `shouldBe` (ExitSuccess, "")
      let expected = [describeWorkflow w | w <- workflows, service `elem` supportedTargets w]
      Text.pack listing `shouldBe` Text.unlines expected
      let names = map (takeWhile (/= ' ')) (lines listing)
      names `shouldContain` ["chat"]
      case service of
        Local -> names `shouldContain` ["embeddings"]
        Cloud -> names `shouldNotContain` ["embeddings"]
  it "rejects an unknown list target without printing a catalogue" $
    forM_ ["remote", "Cloud"] $ \name -> do
      (code, listing, errors) <- readProcessWithExitCode "ollama-demo" ["list", "--target", name] ""
      (code, listing) `shouldBe` (ExitFailure 1, "")
      errors `shouldContain` "expected local or cloud"
  it "keeps a Cloud-only workflow in the full catalogue and out of the local list" $ do
    let names selected = map workflowName (workflowsFor selected cases)
    names Nothing `shouldBe` map workflowName cases
    names (Just Local) `shouldBe` ["write", "signout", "needs-model", "read"]
  it "keeps workflow identifiers in sync across list, the registry and the shipped table" $ do
    (code, listing, errors) <- readProcessWithExitCode "ollama-demo" ["list"] ""
    code `shouldBe` ExitSuccess
    errors `shouldBe` ""
    let registry = map workflowName workflows
        listed = map (Text.takeWhile (/= ' ')) (Text.lines (Text.pack listing))
    registry `shouldBe` nub registry
    listed `shouldBe` registry
    result <- tableIdentifiers workflowGuide
    case result of
      Left problem -> expectationFailure (workflowGuide ++ ": " ++ problem)
      Right identifiers -> identifiers `shouldMatchList` listed
  it "includes an extra single-cell row appended to the shipped capability table" $
    checkAppendedIdentifier "fixture-extra"
  it "includes a duplicate single-cell row appended to the shipped capability table" $
    checkAppendedIdentifier "chat"
  it "rejects malformed, misaligned and over-indented delimiters" $
    mapM_ (\delimiter -> fixtureIdentifiers [heading, delimiter, chat] `shouldReturn` missing)
      ["| --- |", "| --- | --- | --- |", "| --- | - - |", "    | --- | --- |"]
  it "rejects a capability table inside a fenced example" $
    fixtureIdentifiers (["```markdown"] ++ table [chat] ++ ["```"]) `shouldReturn` missing
  it "recognizes a capability table after prose with or without a blank line" $ do
    fixtureIdentifiers (["See the workflow capabilities below.", ""] ++ table [chat])
      `shouldReturn` Right ["chat"]
    fixtureIdentifiers (["See the workflow capabilities below."] ++ table [chat])
      `shouldReturn` Right ["chat"]
  it "rejects a table whose escaped header pipe prevents rendering" $
    fixtureIdentifiers ["| Workflow | Target \\| Effects |", "| --- | --- | --- |",
                        "| `chat` | Local | Reads a reply |"] `shouldReturn` missing
  it "requires a single rendered capability table" $
    fixtureIdentifiers (table [chat] ++ [""] ++ table [disconnect])
      `shouldReturn` Left "Found more than one rendered table with Workflow as its first column"
  it "excludes an indented code block from the rendered table" $ do
    fixtureIdentifiers (table [chat, disconnect]) `shouldReturn` Right ["chat", "disconnect"]
    fixtureIdentifiers (table [chat, "    " ++ disconnect])
      `shouldReturn` Right ["chat"]
  it "includes indented rows and retains duplicate identifiers from the capability table" $ do
    fixtureIdentifiers [heading, "| :--- | ---: |", chat, " " ++ chat, "  " ++ disconnect]
      `shouldReturn` Right ["chat", "chat", "disconnect"]
  it "uses all rendered rows including rows without an opening pipe" $
    fixtureIdentifiers (table [disconnect, "`disconnect` | Local |", "`fixture-extra` | Local |"]
      ++ ["", "| Unrelated table | Target |", rule, chat])
      `shouldReturn` Right ["disconnect", "disconnect", "fixture-extra"]
  it "excludes prose with workflow identifiers separated from the table by a blank line" $
    fixtureIdentifiers (table [chat] ++ ["", "`chat`", disconnect]) `shouldReturn` Right ["chat"]
  it "includes row headers in the Workflow column, preserving extra and duplicate identifiers" $ do
    fixtureIdentifiers (htmlTable [chatCell, rowHeader "disconnect"])
      `shouldReturn` Right ["chat", "disconnect"]
    fixtureIdentifiers (htmlTable [chatCell, rowHeader "fixture-extra"])
      `shouldReturn` Right ["chat", "fixture-extra"]
    fixtureIdentifiers (htmlTable [chatCell, rowHeader "chat"])
      `shouldReturn` Right ["chat", "chat"]
  it "rejects a Workflow cell spanning two rows and shifting the next identifier into Target" $
    fixtureIdentifiers (htmlTable
      [ "<tr><td rowspan=\"2\"><code>chat</code></td><td>Local</td></tr>"
      , "<tr><td><code>generate</code></td></tr>"
      ]) `shouldReturn` spanned
  it "rejects span attributes in headers and other columns" $ do
    fixtureIdentifiers
      [ "<table><thead><tr><th COLSPAN=2>Workflow</th></tr></thead>"
      , "<tbody>", chatCell, "</tbody></table>"
      ] `shouldReturn` spanned
    fixtureIdentifiers (htmlTable ["<tr><th>chat<td rowspan=0>Local", "<tr><th>generate"])
      `shouldReturn` spanned
  it "includes an extra identifier in an implicit body before an explicit tbody" $
    fixtureIdentifiers (htmlTableSections (rowHeader "fixture-extra" : explicitBody [chatCell]))
      `shouldReturn` Right ["fixture-extra", "chat"]
  it "includes a duplicate identifier in an implicit body after an explicit tbody" $
    fixtureIdentifiers (htmlTableSections (explicitBody [chatCell] ++ [rowHeader "chat"]))
      `shouldReturn` Right ["chat", "chat"]
  it "reads a table with only implicit body rows and excludes its footer" $
    fixtureIdentifiers (htmlTableSections [chatCell, "<tfoot>" ++ rowHeader "total" ++ "</tfoot>"])
      `shouldReturn` Right ["chat"]
  it "accepts all registry identifiers when body rows omit their end tags" $ do
    let names = map workflowName workflows
    fixtureIdentifiers (htmlTable (map (openRowHeader . Text.unpack) names))
      `shouldReturn` Right names
  it "includes extra and duplicate workflow rows with omitted end tags" $ do
    let names = map workflowName workflows
        rows = map (rowHeader . Text.unpack) names
    fixtureIdentifiers (htmlTable (openRowHeader "fixture-extra" : rows))
      `shouldReturn` Right ("fixture-extra" : names)
    fixtureIdentifiers (htmlTable (openRowHeader "chat" : rows))
      `shouldReturn` Right ("chat" : names)
    fixtureIdentifiers (htmlTable (rows ++ [openRowHeader "fixture-extra"]))
      `shouldReturn` Right (names ++ ["fixture-extra"])
    fixtureIdentifiers (htmlTable (rows ++ [openRowHeader "chat"]))
      `shouldReturn` Right (names ++ ["chat"])
  it "reads omitted cell, row and section end tags and excludes the footer" $
    fixtureIdentifiers
      [ "<table><thead><tr><th>Workflow<th>Target"
      , "<tbody><tr><th scope=\"row\"><code>chat</code><td>Local"
      , "<tfoot><tr><th>Total<td>1</table>"
      ] `shouldReturn` Right ["chat"]
  it "keeps nested table rows out of the workflow table body" $
    fixtureIdentifiers (htmlTable
      [ "<tr><th>chat<td><table><tr><td rowspan=2>nested</table>"
      , openRowHeader "disconnect"
      ]) `shouldReturn` Right ["chat", "disconnect"]
  it "rejects a body row with a missing or blank Workflow cell" $
    mapM_ (\row -> fixtureIdentifiers (htmlTable [chatCell, row]) `shouldReturn`
      Left "Workflow table body row 2 has no usable first cell")
      ["<tr></tr>", "<tr><td> </td><td>Local</td></tr>", rowHeader ""]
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
    heading = "| Workflow | Target |"
    rule = "| --- | --- |"
    chat = "| `chat` | Local |"
    disconnect = "| `disconnect` | Local |"
    table rows = heading : rule : rows
    htmlTable = htmlTableSections . explicitBody
    explicitBody rows = "<tbody>" : rows ++ ["</tbody>"]
    htmlTableSections sections =
      ["<table>", "<thead><tr><th>Workflow</th><th>Target</th></tr></thead>"]
      ++ sections ++ ["</table>"]
    chatCell = "<tr><td><code>chat</code></td><td>Local</td></tr>"
    rowHeader name = openRowHeader name ++ "</tr>"
    openRowHeader name = "<tr><th scope=\"row\"><code>" ++ name ++ "</code></th><td>Local</td>"
    missing = Left "No rendered table has Workflow as its first column"
    spanned = Left "Workflow table cells must not use rowspan or colspan"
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

workflowGuide :: FilePath
workflowGuide = "docs/user/workflows.md"

checkAppendedIdentifier :: Text.Text -> Expectation
checkAppendedIdentifier identifier = do
  guide <- ByteString.readFile workflowGuide
  let (prefix, finalRows) = break (ByteString.isPrefixOf "| `disconnect` |") (ByteString.lines guide)
  case finalRows of
    finalRow : rest -> do
      let addedRow = encodeUtf8 ("`" <> identifier <> "`")
          mutated = ByteString.unlines (prefix ++ [finalRow, addedRow] ++ rest)
          expected = map workflowName workflows ++ [identifier]
      fixtureGuideIdentifiers mutated `shouldReturn` Right expected
    [] -> expectationFailure ("Could not find the disconnect row in " ++ workflowGuide)

fixtureIdentifiers :: [String] -> IO (Either String [Text.Text])
fixtureIdentifiers = fixtureGuideIdentifiers . encodeUtf8 . Text.pack . unlines

fixtureGuideIdentifiers :: ByteString.ByteString -> IO (Either String [Text.Text])
fixtureGuideIdentifiers guide =
  withSystemTempFile "demo-workflows.md" $ \path handle -> do
    ByteString.hPutStr handle guide
    hClose handle
    tableIdentifiers path

tableIdentifiers :: FilePath -> IO (Either String [Text.Text])
tableIdentifiers path = do
  tags <- readGfmTableTags path
  let tables = [ sections
               | TagBranch "table" _ sections <- universeTree (tagTree (closeTableTags tags))
               , TagBranch "thead" _ header <- sections
               , [name | Just ("th", name) <- map firstCell (tableRows header)] == ["Workflow"]
               ]
  pure $ case tables of
    [] -> Left "No rendered table has Workflow as its first column"
    [sections]
      | any hasCellSpan sections ->
          Left "Workflow table cells must not use rowspan or colspan"
      | otherwise ->
          let rows = concatMap bodyRows sections
          in sequence (zipWith workflowIdentifier [1 :: Int ..] rows)
    _ -> Left "Found more than one rendered table with Workflow as its first column"
  where
    -- HTML renderers put direct table rows in an implicit tbody.
    bodyRows (TagBranch "tr" _ cells) = [cells]
    bodyRows (TagBranch "tbody" _ body) = tableRows body
    bodyRows _ = []
    tableRows section = [cells | TagBranch "tr" _ cells <- section]
    -- Spans can shift the first physical cell into another rendered column.
    hasCellSpan (TagBranch "table" _ _) = False
    hasCellSpan (TagBranch tag attributes children) =
      ((tag == "td" || tag == "th") && any ((`elem` ["rowspan", "colspan"]) . fst) attributes)
        || any hasCellSpan children
    hasCellSpan _ = False
    firstCell cells = listToMaybe
      [ (tag, Text.strip (Text.pack (innerText (flattenTree content))))
      | TagBranch tag _ content <- cells
      , tag == "td" || tag == "th"
      ]
    workflowIdentifier rowNumber cells = case firstCell cells of
      Just (_, name) | not (Text.null name) -> Right name
      _ -> Left ("Workflow table body row " ++ show rowNumber ++ " has no usable first cell")

-- TagSoup's tree needs explicit end tags for raw HTML tables.
-- A new section, row or cell closes siblings at its level and their children.
-- A nested table starts a new scope and leaves its enclosing cell open.
closeTableTags :: [Tag String] -> [Tag String]
closeTableTags = go []
  where
    go _ [] = []
    go open (tag : rest) = case tag of
      TagOpen "table" _ -> tag : go ("table" : open) rest
      TagOpen name _
        | not (null open), Just level <- tableLevel name ->
            let (omitted, parents) = span (atLeast level) open
            in map TagClose omitted ++ (tag : go (name : parents) rest)
      TagClose name
        | Just level <- tableLevel name
        , (omitted, parent : parents) <- span (atLeast (level + 1)) open
        , parent == name -> map TagClose omitted ++ (tag : go parents rest)
      _ -> tag : go open rest
    atLeast level name = maybe False (>= level) (tableLevel name)
    tableLevel :: String -> Maybe Int
    tableLevel name
      | name == "table" = Just 0
      | name `elem` ["thead", "tbody", "tfoot"] = Just 1
      | name == "tr" = Just 2
      | name `elem` ["th", "td"] = Just 3
      | otherwise = Nothing
