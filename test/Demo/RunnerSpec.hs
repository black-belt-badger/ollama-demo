{-# LANGUAGE OverloadedStrings #-}

module Demo.RunnerSpec (spec) where

import Control.Monad.Except (runExceptT)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Demo.Fixture (localSettings)
import Demo.Runner
import Test.Hspec

spec :: Spec
spec = describe "workflow selection" $ do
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
