{-# LANGUAGE OverloadedStrings #-}

module Demo.ModelsSpec (spec) where

import Control.Concurrent (newEmptyMVar, putMVar, takeMVar, threadDelay, throwTo)
import Control.Concurrent.Async (Async, asyncThreadId, wait, withAsync)
import Control.Exception (AsyncException(UserInterrupt), bracket, finally, try)
import Control.Monad (forM_)
import Control.Monad.Except (runExceptT)
import Data.Aeson (Key, Value(Number), decodeStrict', encode, object, withObject, (.:), (.=))
import Data.Aeson.Types (parseMaybe)
import qualified Data.ByteString.Char8 as BS
import qualified Data.ByteString.Lazy as Lazy
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (find, isPrefixOf)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import Demo.Fixture
import Demo.Inference (chat, generate)
import Demo.Models (inspectModel, pull, push, residency, scratch)
import Demo.Runner (Settings(generationModel, pullModel, pushModel))
import GHC.Clock (getMonotonicTimeNSec)
import GHC.Conc (ThreadStatus(ThreadRunning), threadStatus)
import qualified Network.Socket as Socket
import GHC.IO.Handle (hDuplicate)
import GHC.IO.Handle.FD (fdToHandle)
import System.Environment (getEnvironment)
import System.Exit (ExitCode(..))
import System.IO (BufferMode(NoBuffering), hClose, hSetBuffering)
import System.IO.Temp (withSystemTempDirectory)
import System.Process
  ( CreateProcess(..), StdStream(CreatePipe, UseHandle), createPipe, getProcessExitCode, interruptProcessGroupOf
  , proc, readCreateProcessWithExitCode, waitForProcess, withCreateProcess
  )
import System.Timeout (timeout)
import Test.Hspec

spec :: Spec
spec = describe "local model workflows" $ do
  it "observes residency around empty-prompt keep-alive calls through the Client" $ do
    (result, requests) <- withReplies
      [ installedModel, "{\"models\":[]}", "{\"done\":true,\"done_reason\":\"load\"}"
      , "{\"models\":[{\"name\":\"fixture:latest\",\"size\":123,\"size_vram\":0}]}"
      , "{\"done\":true,\"done_reason\":\"unload\"}", "{\"models\":[]}"
      ] (runExceptT . residency localSettings)
    result `shouldBe` Right "model observed resident after load and absent after unload"
    map requestLine requests `shouldBe`
      [ "GET /api/tags HTTP/1.1", "GET /api/ps HTTP/1.1", "POST /api/generate HTTP/1.1"
      , "GET /api/ps HTTP/1.1", "POST /api/generate HTTP/1.1", "GET /api/ps HTTP/1.1"
      ]
    map (decodeStrict' . requestBody) (filter ((== "POST /api/generate HTTP/1.1") . requestLine) requests)
      `shouldBe` map (Just . keepAliveRequest) ["1m", Number 0]
  it "leaves an initially resident alias untouched" $ do
    (result, requests) <- withReplies [installedModel, catalogueBody ["ollama.com/library/FIXTURE"]]
      (runExceptT . residency localSettings)
    result `shouldBe` Left "residency requires an empty running-model inventory (/api/ps)"
    map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1", "GET /api/ps HTTP/1.1"]
  it "leaves a runner shared by distinct tags untouched" $ do
    let catalogue = "{\"models\":[{\"name\":\"fixture:latest\",\"digest\":\"shared\"},{\"name\":\"copy:latest\",\"digest\":\"shared\"}]}"
        initial = "{\"models\":[{\"name\":\"fixture:latest\",\"digest\":\"shared\"}]}"
    inventory <- newIORef initial
    let respond request = case requestLine request of
          "GET /api/tags HTTP/1.1" -> pure (200, catalogue)
          "GET /api/ps HTTP/1.1" -> (,) 200 <$> readIORef inventory
          "POST /api/generate HTTP/1.1" -> do
            writeIORef inventory "{\"models\":[]}"
            pure (500, "{}")
          _ -> fail "unexpected residency route"
        settings = localSettings { generationModel = Just "copy" }
    (result, requests) <- withServer respond $ \origin ->
      withClientAt origin (runExceptT . residency settings)
    result `shouldBe` Left "residency requires an empty running-model inventory (/api/ps)"
    map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1", "GET /api/ps HTTP/1.1"]
    readIORef inventory `shouldReturn` initial
  it "unloads its model when Ctrl-C arrives after load and before unload" $
    checkInterruptedResidency CreatePipe (pure ())
  it "unloads and exits 130 even if stdout stops accepting output after load" $
    withOutputBuffer checkInterruptedResidency
  it "fails before inference for remote-backed models and malformed backing metadata" $ do
    mapM_ (\catalog -> do
      (result, requests) <- withReplies [catalog] (runExceptT . chat localSettings)
      result `shouldBe` Left "required model is remote or has ambiguous backing; use an installed local model"
      map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1"])
      [ "{\"models\":[{\"model\":\"fixture:latest\",\"remote_host\":\"https://ollama.com\"}]}"
      , "{\"models\":[{\"model\":\"fixture:latest\",\"remote_host\":false}]}"
      ]
  it "checks all alias rows for conflicting backing regardless of catalogue order" $ do
    let local = "{\"name\":\"fixture:latest\"}"
        remote = "{\"model\":\"ollama.com/library/FIXTURE\",\"remote_model\":\"cloud-fixture\"}"
        alias = "{\"model\":\"ollama.com/library/FIXTURE\",\"name\":\"fixture:latest\"}"
        twoRows a b = "{\"models\":[" <> a <> "," <> b <> "]}"
        tagRoute = "GET /api/tags HTTP/1.1"
    forM_ [twoRows local remote, twoRows remote local] $ \body -> do
      (result, requests) <- withReplies [body] (runExceptT . chat localSettings)
      result `shouldBe` Left "required model is remote or has ambiguous backing; use an installed local model"
      map requestLine requests `shouldBe` [tagRoute]
    let answer = "{\"message\":{\"role\":\"assistant\",\"content\":\"Hello\"},\"done\":true}"
    forM_ [twoRows local alias, twoRows alias local] $ \body -> do
      (result, requests) <- withReplies [body, answer] (runExceptT . chat localSettings)
      result `shouldBe` Right "decoded a complete Chat response with text"
      map requestLine requests `shouldBe` [tagRoute, "POST /api/chat HTTP/1.1"]
      mapM (requestField "model") (drop 1 requests) `shouldReturn` ["registry.ollama.ai/library/fixture:latest:local"]
  it "binds Show, Chat and Generate to the underlying tag for an explicit local source" $ do
    checkLocalSelector "fixture:local" ["fixture:local", "fixture:latest"]
      "registry.ollama.ai/library/fixture:latest"
    checkLocalSelector "fixture:LoCaL" ["Fixture:latest"] "registry.ollama.ai/library/Fixture:latest"
    checkLocalSelector "registry.example:5000/team/fixture:1b:local"
      ["fixture:1b", "registry.example:5000/team/fixture:1b"] "registry.example:5000/team/fixture:1b"
  it "dispatches the qualified installed identity even if the catalogue omits the registry and namespace" $ do
    let tag = "ggml:6f76d4346c34ba89df6e137fb661b4bb4daf322c1151b6ef0dfda981070a851f"
        qualified = "registry.ollama.ai/library/" <> tag
    checkLocalSelector qualified [tag] qualified
  it "matches both public registry hosts and dispatches the verified local name" $ do
    forM_ (publicRegistrySelectors "fixture:latest") $ \selector ->
      checkLocalSelector selector ["fixture:latest"] "registry.ollama.ai/library/fixture:latest"
    checkLocalSelector "registry.ollama.ai/library/fixture:latest"
      ["ollama.com/library/fixture:latest"] "ollama.com/library/fixture:latest"
  it "accepts the scheme on a custom registry selector" $ do
    let custom = "registry.example:5000/team/fixture:1b"
    checkLocalSelector ("http://" <> custom <> ":local") [custom] custom
  it "blocks digest references at the default tag and preserves ordinary catalogue tags" $ do
    let digest = "6f76d4346c34ba89df6e137fb661b4bb4daf322c1151b6ef0dfda981070a851f"
        qualify model = "registry.ollama.ai/library/" <> model
        aliases =
          [ (qualify (digest <> ":latest"), digest <> ":latest")
          , ("https://" <> qualify (digest <> ":LATEST:local"), digest <> ":latest")
          ]
          ++ [(selector, "sha256-" <> Text.take 12 digest <> ":latest")
             | selector <- publicRegistrySelectors ("SHA256-" <> Text.toUpper (Text.take 12 digest))]
    forM_ aliases $ \(selector, tag) -> do
      let local = localSettings { generationModel = Just selector }
      forM_ [inspectModel, chat, generate] $ \workflow -> do
        (result, requests) <- withReplies [catalogueBody [tag]] (runExceptT . workflow local)
        result `shouldBe` Left "local catalogue name can resolve as a manifest digest; select an unambiguous tag"
        map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1"]
    checkLocalSelector (qualify (digest <> ":control")) [digest <> ":latest", digest <> ":control"]
      (qualify (digest <> ":control"))
    forM_ [qualify (Text.take 11 digest <> ":latest"), "registry.example/library/" <> digest <> ":latest"] $ \tag ->
      checkLocalSelector tag [tag] tag
  it "allows -cloud in a local model name with or without an explicit local source" $
    forM_ ["fixture-cloud", "fixture-cloud:local", "fixture-cloud:latest", "fixture-cloud:latest:local"] $ \selector ->
      checkLocalSelector selector ["fixture-cloud:latest"] "registry.ollama.ai/library/fixture-cloud:latest"
  it "rejects a cloud tag before dispatch even without remote catalogue metadata" $
    forM_ ["fixture:cloud", "fixture:1b-cloud"] $ \selector -> do
      let local = localSettings { generationModel = Just selector }
      (result, requests) <- withReplies [catalogueBody [selector]] (runExceptT . chat local)
      result `shouldBe` Left "required model is remote or has ambiguous backing; use an installed local model"
      map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1"]
  it "rejects a missing underlying tag or conflicting selector before dispatch" $ do
    let local = localSettings { generationModel = Just "fixture:local" }
    (missing, requests) <- withReplies [catalogueBody ["fixture:local"]] (runExceptT . inspectModel local)
    missing `shouldBe` Left "required model is absent from the local catalogue"
    map requestLine requests `shouldBe` ["GET /api/tags HTTP/1.1"]
    (conflict, _) <- withReplies [] (runExceptT . chat (local { generationModel = Just "fixture:local:local" }))
    conflict `shouldBe` Left "conflicting model source suffixes"
    (ambiguous, _) <- withReplies ["{\"models\":[{\"name\":\"fixture:latest\",\"model\":\"fixture:local\"}]}"]
      (runExceptT . chat local)
    ambiguous `shouldBe` Left "local catalogue entry has conflicting model names"
  it "reports terminal success and catalogue presence when streaming Pull leaves the catalogue unchanged" $ do
    let models =
          [ ("fixture:1b:cloud", "fixture:1b-cloud")
          , ("fixture:1b-cloud", "fixture:1b-cloud")
          , ("fixture:cloud", "fixture:cloud")
          , ("fixture:1b:local", "fixture:1b")
          , ("registry.example:5000/ns/fixture:cloud", "registry.example:5000/ns/fixture:cloud")
          , ("https://registry.ollama.ai/library/fixture:1b:cloud", "fixture:1b-cloud")
          ] ++ [(selector, "fixture:1b") | selector <- publicRegistrySelectors "fixture:1b"]
    forM_ models $ \(selector, tag) -> do
      (result, requests) <- withReplies
        (pullReplies [tag] [tag]) (runExceptT . pull (localSettings { pullModel = Just selector }))
      result `shouldBe` Right "both pull modes reported terminal success; the requested tag was present after each"
      map requestLine requests `shouldBe` concat (replicate 2 ["POST /api/pull HTTP/1.1", "GET /api/tags HTTP/1.1"])
      let payload streamed = object ["model" .= selector, "stream" .= streamed]
      map (decodeStrict' . requestBody) (filter ((== "POST /api/pull HTTP/1.1") . requestLine) requests)
        `shouldBe` map (Just . payload) [False, True]
  it "fails either pull mode when only the other mode leaves the requested identity installed" $ do
    let settings = localSettings { pullModel = Just "https://ollama.com/library/fixture:1b" }
        matching = ["fixture:1b"]
        wrongRegistry = ["ollama.com:5000/library/fixture:1b"]
    forM_ [("single", wrongRegistry, matching), ("stream", matching, wrongRegistry)] $ \(mode, first, second) -> do
      (result, _) <- withReplies (pullReplies first second) (runExceptT . pull settings)
      result `shouldBe` Left ("pull (" <> mode <> "): pulled model missing from catalogue")
  it "pushes the selected registry identity in both modes regardless of catalogue order" $ do
    let selected = "library/team/fixture:latest"
        other = "team/fixture:latest"
    forM_ [[other, selected], [selected, other]] $ \names ->
      checkPush selected names (Just selected)
    forM_ (publicRegistrySelectors "FIXTURE") $ \selector ->
      checkPush selector ["fixture:latest"] (Just selector)
    checkPush "https://registry.ollama.ai/library/FIXTURE"
      ["ollama.com/library/fixture:latest"] (Just "https://registry.ollama.ai/library/FIXTURE")
    checkPush "registry.example:5000/team/fixture:latest"
      ["team/fixture:latest", "registry.example:5000/team/fixture:latest"]
      (Just "registry.example:5000/team/fixture:latest")
    checkPush "fixture:local" ["fixture:latest", "fixture:local"] (Just "fixture:local")
  it "sends no push when the requested identity is absent or invalid" $ do
    checkPush "https://registry.example:5000/library/fixture:latest" ["fixture:latest"] Nothing
    checkPush "https://ollama.com:5000/library/fixture:latest" ["fixture:latest"] Nothing
    checkPush "https://ollama.com/library/fixture:latest"
      ["registry.example:5000/library/fixture:latest"] Nothing
    checkPush "library/team/fixture:latest" ["team/fixture:latest"] Nothing
    checkPush "https://library/team/fixture:latest" ["team/fixture:latest"] Nothing
    checkPush "https://team/fixture:latest" ["team/fixture:latest"] Nothing
    checkPush "https://registry.ollama.ai/library/sha256-abcdef123456:latest"
      ["sha256-abcdef123456:latest"] Nothing
    checkPush "team/fixture:latest" ["library/team/fixture:latest"] Nothing
    checkPush "fixture:" ["fixture:", "fixture:latest"] Nothing
    checkPush "/team/fixture" ["/team/fixture", "team/fixture:latest"] Nothing
    checkPush "fixture:local" ["fixture:latest"] Nothing
  it "does not dispatch streaming Push if the installed identity disappears after single Push" $ do
    let settings = localSettings { pushModel = Just "https://ollama.com/library/fixture:1b" }
    (result, requests) <- withReplies
      [ catalogueBody ["fixture:1b"], "{\"status\":\"success\"}"
      , catalogueBody ["ollama.com:5000/library/fixture:1b"]
      ] (runExceptT . push settings)
    result `shouldBe` Left "required model is absent from the local catalogue"
    map requestLine requests `shouldBe`
      ["GET /api/tags HTTP/1.1", "POST /api/push HTTP/1.1", "GET /api/tags HTTP/1.1"]
  it "waits for a dispatched scratch copy to commit and deletes it before exiting 130" $
    checkInterruptedScratch CreatePipe DuringCopy 200
  it "reports the tag and cleanup failure when Ctrl-C interrupts a scratch copy" $
    checkInterruptedScratch CreatePipe DuringCopy 500
  it "reports the tag and cleanup failure when Ctrl-C interrupts a scratch delete" $
    checkInterruptedScratch CreatePipe DuringDelete 500
  it "exits 130 when neither the cleanup error nor Ctrl-C can reach a full stderr" $
    withFullOutput $ \sink -> checkInterruptedScratch sink DuringDelete 500
  it "exits 130 when Ctrl-C alone cannot reach a full stderr" $
    withFullOutput $ \sink -> checkInterruptedScratch sink DuringDelete 200
  it "shares ten seconds from the first Ctrl-C across a pending Copy and a stalled Delete" $ do
    copying <- newEmptyMVar
    commit <- newEmptyMVar
    deleting <- newEmptyMVar
    tags <- newIORef ["fixture:latest"]
    let respond request = case requestLine request of
          "GET /api/tags HTTP/1.1" -> (,) 200 . catalogueBody <$> readIORef tags
          "POST /api/copy HTTP/1.1" -> do
            tag <- requestField "destination" request
            putMVar copying ()
            takeMVar commit
            modifyIORef' tags (tag :)
            pure (200, "")
          "DELETE /api/delete HTTP/1.1" -> do
            tag <- requestField "model" request
            putMVar deleting tag
            threadDelay 30000000
            pure (200, "")
          _ -> fail "unexpected scratch request"
    ((output, errors), requests) <- withServer respond $ \origin ->
      checkShutdownDeadline (scratchCommand origin []) CreatePipe (takeMVar copying) $ do
        threadDelay 2000000
        putMVar commit ()
        tag <- takeMVar deleting
        readIORef tags `shouldReturn` [tag, "fixture:latest"]
    [tag] <- mapM (requestField "destination") (filter ((== "POST /api/copy HTTP/1.1") . requestLine) requests)
    output `shouldSatisfy` BS.isInfixOf (BS.pack (show tag))
    errors `shouldSatisfy` BS.isInfixOf "cleanup unconfirmed"
    map requestLine requests `shouldBe`
      [ "GET /api/tags HTTP/1.1", "GET /api/tags HTTP/1.1", "POST /api/copy HTTP/1.1"
      , "GET /api/tags HTTP/1.1", "DELETE /api/delete HTTP/1.1"
      ]
  it "keeps the ten-second Ctrl-C deadline during a stalled load even with full stderr" $
    withFullOutput $ \sink -> do
      loading <- newEmptyMVar
      let respond request = case requestLine request of
            "GET /api/tags HTTP/1.1" -> pure (200, installedModel)
            "GET /api/ps HTTP/1.1" -> pure (200, "{\"models\":[]}")
            "POST /api/generate HTTP/1.1" -> do
              putMVar loading ()
              threadDelay 30000000
              pure (200, "{}")
            _ -> fail "unexpected residency request"
      (_, requests) <- withServer respond $ \origin ->
        checkShutdownDeadline (proc "ollama-demo" ["run", "residency", "--allow-residency",
          "--endpoint", Text.unpack origin, "--model", "fixture"]) sink (takeMVar loading) (threadDelay 2000000)
      map requestLine requests `shouldBe`
        ["GET /api/tags HTTP/1.1", "GET /api/ps HTTP/1.1", "POST /api/generate HTTP/1.1"]
  it "preserves exit 130 when the stderr reader has gone away" $
    bracket createPipe (hClose . snd) $ \(reader, writer) -> do
      hClose reader
      checkInterruptedScratch (UseHandle writer) DuringDelete 500
  it "reports an uncertain scratch tag when Copy commits after the cleanup snapshot" $ do
    tags <- newIORef ["fixture:latest"]
    snapshot <- newEmptyMVar
    committed <- newEmptyMVar
    readsSoFar <- newIORef (0 :: Int)
    let respond request = case requestLine request of
          "GET /api/tags HTTP/1.1" -> do
            number <- atomicModifyIORef' readsSoFar (\n -> (n + 1, n + 1))
            names <- readIORef tags
            if number == 3
              then putMVar snapshot () >> takeMVar committed >> pure (200, catalogueBody names)
              else pure (200, catalogueBody names)
          "POST /api/copy HTTP/1.1" -> do
            tag <- requestField "destination" request
            takeMVar snapshot
            modifyIORef' tags (tag :)
            putMVar committed ()
            pure (200, "")
          _ -> pure (500, "{}")
    (result, requests) <- withServer respond $ \origin -> timeout 7000000 $
      readCreateProcessWithExitCode (scratchCommand origin ["--timeout", "1"]) ""
    names <- readIORef tags
    case (result, names) of
      (Just (code, output, errors), [tag, "fixture:latest"]) -> do
        code `shouldBe` ExitFailure 1
        output `shouldContain` "TimedOut"
        output `shouldContain` "mutation completion is uncertain"
        errors `shouldContain` ("Scratch cleanup failed for " <> show tag)
        map requestLine requests `shouldNotContain` ["DELETE /api/delete HTTP/1.1"]
      _ -> expectationFailure ("expected a late scratch commit and failure, found " <> show (result, names))
  it "reports an I/O failure during lifecycle work with its scratch tag" $
    bracket createPipe (\(reader, writer) -> hClose reader `finally` hClose writer) $ \(reader, writer) -> do
      hClose reader
      tags <- newIORef ["fixture:latest"]
      let respond request = case requestLine request of
            "GET /api/tags HTTP/1.1" -> (\names -> (200, catalogueBody names)) <$> readIORef tags
            "POST /api/copy HTTP/1.1" -> do
              tag <- requestField "destination" request
              modifyIORef' tags (tag :)
              pure (200, "")
            _ -> pure (500, "{}")
      (result, _) <- withServer respond $ \origin -> timeout 6000000 $
        withCreateProcess (scratchCommand origin ["--timeout", "1"])
          { std_out = CreatePipe, std_err = UseHandle writer } $ \_ output _ child -> do
            waitForProcess child `shouldReturn` ExitFailure 1
            forM_ output $ \handle -> do
              content <- BS.hGetContents handle
              content `shouldSatisfy` BS.isInfixOf "FAIL scratch-models: Scratch cleanup failed for \"ollama-demo-"
              content `shouldSatisfy` BS.isInfixOf "could not write cleanup diagnostic:"
              content `shouldSatisfy` (not . BS.isInfixOf "scratch directory:")
      result `shouldBe` Just ()
  it "deletes a confirmed scratch copy when interrupted during normal cleanup" $ do
    tags <- newIORef ["fixture:latest"]
    copied <- newEmptyMVar
    cleaning <- newEmptyMVar
    resumeCleanup <- newEmptyMVar
    catalogueReads <- newIORef (0 :: Int)
    let respond request = case requestLine request of
          "POST /api/copy HTTP/1.1" -> do
            tag <- requestField "destination" request
            modifyIORef' tags (tag :)
            putMVar copied tag
            pure (200, "")
          "GET /api/tags HTTP/1.1" -> do
            modifyIORef' catalogueReads (+ 1)
            readsSoFar <- readIORef catalogueReads
            names <- readIORef tags
            if readsSoFar == 4
              then do
                putMVar cleaning names
                released <- timeout 2000000 (takeMVar resumeCleanup)
                released `shouldBe` Just ()
              else pure ()
            pure (200, catalogueBody names)
          "DELETE /api/delete HTTP/1.1" -> do
            tag <- requestField "model" request
            modifyIORef' tags (filter (/= tag))
            pure (200, "")
          _ -> fail ("unexpected request: " <> show request)
    ((tag, result), requests) <- withServer respond $ \origin ->
      withClientAt origin $ \client -> withAsync (try (runExceptT (scratch localSettings client))) $ \workflow -> do
        ready <- timeout 5000000 ((,) <$> takeMVar cleaning <*> takeMVar copied)
        case ready of
          Nothing -> fail "scratch workflow never reached the cleanup read"
          Just (names, tag) -> do
            names `shouldBe` [tag, "fixture:latest"]
            withAsync (throwTo (asyncThreadId workflow) UserInterrupt) $ \sender -> do
              waitForInterrupt sender `finally` putMVar resumeCleanup ()
              wait sender
            result <- wait workflow
            pure (tag, result)
    result `shouldBe` Left UserInterrupt
    map requestLine requests `shouldBe`
      [ "GET /api/tags HTTP/1.1", "GET /api/tags HTTP/1.1", "POST /api/copy HTTP/1.1"
      , "GET /api/tags HTTP/1.1", "GET /api/tags HTTP/1.1", "DELETE /api/delete HTTP/1.1"
      , "GET /api/tags HTTP/1.1"
      ]
    mapM (requestField "model") (filter ((== "DELETE /api/delete HTTP/1.1") . requestLine) requests)
      `shouldReturn` [tag]
    readIORef tags `shouldReturn` ["fixture:latest"]
  it "reports scratch directory failure and still runs recommendations and prints the CLI summary" $
    withSystemTempDirectory "ollama-demo-test-" $ \parent -> do
      environment <- getEnvironment
      let respond request = pure $ case requestLine request of
            "GET /api/tags HTTP/1.1" -> (200, installedModel)
            "GET /api/experimental/model-recommendations HTTP/1.1" -> (200, "{\"recommendations\":[]}")
            _ -> (500, "{\"error\":\"intentionally unavailable in fixture\"}")
      (result, requests) <- withServer respond $ \origin ->
        timeout 15000000 $ readCreateProcessWithExitCode
          (proc "ollama-demo" ["run", "all", "--endpoint", Text.unpack origin, "--model", "fixture",
            "--allow-mutations", "--timeout", "2"])
            { env = Just (("TMPDIR", parent <> "/missing") : filter ((/= "TMPDIR") . fst) environment) } ""
      case result of
        Just (exit, output, errors) -> do
          exit `shouldBe` ExitFailure 1
          errors `shouldBe` ""
          let expected = ["FAIL scratch-models: scratch directory:", "PASS recommendations:", "Summary:"]
          mapMaybe (\entry -> find (`isPrefixOf` entry) expected) (lines output) `shouldBe` expected
        Nothing -> expectationFailure "run all did not exit"
      map requestLine requests `shouldContain` ["GET /api/experimental/model-recommendations HTTP/1.1"]
      map requestLine requests `shouldSatisfy` all (\route ->
        not (any (`BS.isPrefixOf` route) ["POST /api/copy ", "POST /api/create ", "DELETE /api/delete "]))
  where
    checkInterruptedResidency :: StdStream -> IO () -> Expectation
    checkInterruptedResidency sink blockOutput = do
      observation <- newEmptyMVar
      release <- newEmptyMVar
      psCalls <- newIORef (0 :: Int)
      let respond request = case requestLine request of
            "GET /api/tags HTTP/1.1" -> pure (200, installedModel)
            "GET /api/ps HTTP/1.1" -> do
              number <- atomicModifyIORef' psCalls (\n -> (n + 1, n))
              if number == 1
                then putMVar observation () >> takeMVar release >> pure (200, installedModel)
                else pure (200, "{\"models\":[]}")
            "POST /api/generate HTTP/1.1" -> case decodeStrict' (requestBody request) of
              value | value == Just (keepAliveRequest "1m") -> pure (200, "{\"done\":true,\"done_reason\":\"load\"}")
                    | value == Just (keepAliveRequest (Number 0)) -> pure (200, "{\"done\":true,\"done_reason\":\"unload\"}")
              _ -> fail "unexpected residency request body"
            _ -> fail "unexpected residency route"
          command origin = (proc "ollama-demo" ["run", "residency", "--allow-residency",
            "--endpoint", Text.unpack origin, "--model", "fixture", "--timeout", "2"])
            { create_group = True, std_out = sink, std_err = CreatePipe }
      (result, requests) <- withServer respond $ \origin -> timeout 6000000 $
        withCreateProcess (command origin) $ \_ output errors child -> do
          timeout 3000000 (takeMVar observation) `shouldReturn` Just ()
          blockOutput
          (interruptProcessGroupOf child >> waitForProcess child) `finally` putMVar release ()
            >>= (`shouldBe` ExitFailure 130)
          forM_ output $ \handle -> do
            content <- BS.hGetContents handle
            content `shouldSatisfy` BS.isInfixOf "After unload:"
            content `shouldSatisfy` (not . BS.isInfixOf "PASS residency:")
          forM_ errors $ \handle -> do
            content <- BS.hGetContents handle
            case sink of
              UseHandle _ -> do
                content `shouldSatisfy` BS.isPrefixOf "Residency cleanup failed for "
                content `shouldSatisfy` BS.isSuffixOf "\"output timed out\"\nInterrupted by Ctrl-C\n"
              _ -> content `shouldBe` "Interrupted by Ctrl-C\n"
      result `shouldBe` Just ()
      map requestLine requests `shouldBe`
        [ "GET /api/tags HTTP/1.1", "GET /api/ps HTTP/1.1", "POST /api/generate HTTP/1.1"
        , "GET /api/ps HTTP/1.1", "POST /api/generate HTTP/1.1", "GET /api/ps HTTP/1.1"
        ]
    installedModel = "{\"models\":[{\"name\":\"fixture:latest\"}]}"
    keepAliveRequest :: Value -> Value
    keepAliveRequest keepAlive = object
      [ "model" .= ("registry.ollama.ai/library/fixture:latest:local" :: Text), "prompt" .= ("" :: Text), "system" .= ("" :: Text)
      , "stream" .= False, "keep_alive" .= keepAlive
      ]

publicRegistrySelectors :: Text -> [Text]
publicRegistrySelectors model =
  [scheme <> host <> "/library/" <> model
  | host <- ["registry.ollama.ai", "ollama.com"], scheme <- ["", "https://"]]

checkLocalSelector :: Text -> [Text] -> Text -> Expectation
checkLocalSelector selector tags boundTag = do
  let local = localSettings { generationModel = Just selector }
      catalogue = catalogueBody tags
      description = "{\"modelfile\":\"FROM fixture\",\"capabilities\":[\"completion\"]}"
      answer = "{\"message\":{\"role\":\"assistant\",\"content\":\"Hello\"},\"done\":true}"
      completion = "{\"response\":\"Hello\",\"done\":true}"
  (showResult, showRequests) <- withReplies [catalogue, description, description] (runExceptT . inspectModel local)
  showResult `shouldBe` Right "model and discovery descriptions decoded"
  map requestLine showRequests `shouldBe`
    ["GET /api/tags HTTP/1.1", "POST /api/show HTTP/1.1", "POST /api/show HTTP/1.1"]
  mapM (requestField "model") (drop 1 showRequests) `shouldReturn` [boundTag, boundTag]
  (chatResult, chatRequests) <- withReplies [catalogue, answer] (runExceptT . chat local)
  chatResult `shouldBe` Right "decoded a complete Chat response with text"
  map requestLine chatRequests `shouldBe` ["GET /api/tags HTTP/1.1", "POST /api/chat HTTP/1.1"]
  mapM (requestField "model") (drop 1 chatRequests) `shouldReturn` [boundTag <> ":local"]
  (generateResult, generateRequests) <- withReplies [catalogue, completion] (runExceptT . generate local)
  generateResult `shouldBe` Right "decoded a complete Generate response with text"
  map requestLine generateRequests `shouldBe` ["GET /api/tags HTTP/1.1", "POST /api/generate HTTP/1.1"]
  mapM (requestField "model") (drop 1 generateRequests) `shouldReturn` [boundTag <> ":local"]

data ScratchPhase = DuringCopy | DuringDelete
  deriving (Eq)

scratchCommand :: Text -> [String] -> CreateProcess
scratchCommand origin extra = proc "ollama-demo" $
  ["run", "scratch-models", "--endpoint", Text.unpack origin, "--model", "fixture", "--allow-mutations"] ++ extra

-- Measure the child from the first signal. A separate parent timeout also
-- catches a broken watchdog, including a reset on the second or third signal.
checkShutdownDeadline :: CreateProcess -> StdStream -> IO () -> IO () -> IO (BS.ByteString, BS.ByteString)
checkShutdownDeadline command sink ready advance = do
  result <- timeout 16000000 $ withCreateProcess
    command { create_group = True, std_out = CreatePipe, std_err = sink } $ \_ output errors child -> do
      ready
      start <- getMonotonicTimeNSec
      interruptProcessGroupOf child
      advance
      interruptProcessGroupOf child
      threadDelay 6000000
      getProcessExitCode child `shouldReturn` Nothing
      interruptProcessGroupOf child
      waitForProcess child `shouldReturn` ExitFailure 130
      end <- getMonotonicTimeNSec
      (end - start) `shouldSatisfy` (\ns -> ns >= 9000000000 && ns <= 10000000000)
      out <- maybe (fail "missing stdout") BS.hGetContents output
      out `shouldSatisfy` (not . BS.isInfixOf "PASS ")
      err <- maybe (pure BS.empty) BS.hGetContents errors
      pure (out, err)
  maybe (fail "interrupted CLI outlived the external watchdog") pure result

-- A connected socket lets us fill the child's output without assuming a
-- particular pipe capacity. Keep its peer alive but unread until after exit.
withFullOutput :: (StdStream -> Expectation) -> Expectation
withFullOutput action = withOutputBuffer $ \sink fill -> fill >> action sink

withOutputBuffer :: (StdStream -> IO () -> Expectation) -> Expectation
withOutputBuffer action =
  bracket (Socket.socketPair Socket.AF_UNIX Socket.Stream Socket.defaultProtocol)
    (\(reader, writer) -> Socket.close reader `finally` Socket.close writer) $ \(_, writer) -> do
      Socket.setSocketOption writer Socket.SendBuffer 65536
      fd <- Socket.socketToFd writer
      bracket (fdToHandle fd) hClose $ \handle -> do
        hSetBuffering handle NoBuffering
        -- The child can reset the shared file description to blocking mode.
        let fill = do
              Socket.setNonBlockIfNeeded fd
              timeout 200000 (BS.hPut handle (BS.replicate 1048576 'x')) `shouldReturn` Nothing
        bracket (hDuplicate handle) hClose $ \child -> action (UseHandle child) fill

checkInterruptedScratch :: StdStream -> ScratchPhase -> Int -> Expectation
checkInterruptedScratch sink interruptAt deleteStatus = do
  tags <- newIORef ["fixture:latest"]
  holding <- newEmptyMVar
  release <- newEmptyMVar
  let hold phase tag = if interruptAt == phase then putMVar holding tag >> takeMVar release else pure ()
      catalogueRequest = "GET /api/tags HTTP/1.1"
      deleteRequest = "DELETE /api/delete HTTP/1.1"
      respond request = case requestLine request of
        "POST /api/copy HTTP/1.1" -> do
          tag <- requestField "destination" request
          hold DuringCopy tag
          modifyIORef' tags (tag :)
          pure (200, "")
        route | route == catalogueRequest -> do
          names <- readIORef tags
          pure (200, catalogueBody names)
        route | route == deleteRequest -> do
          tag <- requestField "model" request
          hold DuringDelete tag
          if deleteStatus == 200
            then modifyIORef' tags (filter (/= tag)) >> pure (200, "")
            else pure (deleteStatus, "{\"error\":\"fixture refused to delete\"}")
        _ -> fail ("unexpected request: " <> show request)
      command origin = (scratchCommand origin ["--timeout", "2"])
        { create_group = True, std_out = CreatePipe, std_err = sink }
  (result, requests) <- withServer respond $ \origin -> timeout 6000000 $
    withCreateProcess (command origin) $ \_ output errors child -> do
      tag <- takeMVar holding
      let originalTags = ["fixture:latest"]
          expectedTags = if interruptAt == DuringCopy then originalTags else tag : originalTags
      readIORef tags `shouldReturn` expectedTags
      interruptProcessGroupOf child
      threadDelay 150000
      -- A second request must not bypass a pending deletion.
      if interruptAt == DuringDelete then interruptProcessGroupOf child else pure ()
      threadDelay 150000
      earlyExit <- getProcessExitCode child
      putMVar release ()
      earlyExit `shouldBe` Nothing
      -- After successful deletion the final Ctrl-C message is the only
      -- blocked write. A repeat here must still give a normal exit 130.
      case (sink, deleteStatus) of
        (UseHandle _, 200) -> threadDelay 100000 >> interruptProcessGroupOf child
        _ -> pure ()
      waitForProcess child `shouldReturn` ExitFailure 130
      forM_ output $ \handle -> do
        content <- BS.hGetContents handle
        content `shouldSatisfy` (not . BS.isInfixOf "PASS scratch-models:")
      forM_ errors $ \handle -> do
        content <- BS.hGetContents handle
        case (deleteStatus, BS.lines content) of
          (200, ["Interrupted by Ctrl-C"]) -> pure ()
          (500, [diagnostic, "Interrupted by Ctrl-C"]) -> do
            diagnostic `shouldSatisfy` BS.isPrefixOf (BS.pack ("Scratch cleanup failed for " <> show tag <> ":"))
            diagnostic `shouldSatisfy` BS.isInfixOf "delete scratch model:"
            diagnostic `shouldSatisfy` BS.isInfixOf "500"
          _ -> expectationFailure ("unexpected interruption output: " <> show content)
      pure tag
  case result of
    Nothing -> expectationFailure "interrupted scratch command did not exit"
    Just tag -> do
      map requestLine requests `shouldBe`
        [catalogueRequest, catalogueRequest, "POST /api/copy HTTP/1.1", catalogueRequest]
        ++ [catalogueRequest | interruptAt == DuringDelete]
        ++ [deleteRequest] ++ [catalogueRequest | deleteStatus == 200]
      mapM (requestField "model") (filter ((== deleteRequest) . requestLine) requests) `shouldReturn` [tag]
      readIORef tags `shouldReturn` ([tag | deleteStatus /= 200] ++ ["fixture:latest"])

-- Wait until throwTo has delivered the interrupt or is waiting for the
-- workflow to finish masked cleanup before releasing the held response.
waitForInterrupt :: Async () -> IO ()
waitForInterrupt sender = do
  status <- threadStatus (asyncThreadId sender)
  case status of
    ThreadRunning -> threadDelay 1000 >> waitForInterrupt sender
    _ -> pure ()

catalogueBody :: [Text] -> BS.ByteString
catalogueBody names = Lazy.toStrict (encode (object ["models" .= map row names]))
  where row name = object ["name" .= name, "model" .= name]

pullReplies :: [Text] -> [Text] -> [BS.ByteString]
pullReplies singleTags streamTags =
  ["{\"status\":\"success\"}", catalogueBody singleTags, "{\"status\":\"success\"}\n", catalogueBody streamTags]

requestField :: Key -> Request -> IO Text
requestField key request = case decodeStrict' (requestBody request) >>= parseMaybe field of
  Just value -> pure value
  Nothing -> fail ("missing field in " <> show request)
  where field = withObject "request" (.: key)

checkPush :: Text -> [Text] -> Maybe Text -> Expectation
checkPush selector names expected = do
  let respond request = pure $ case requestLine request of
        "GET /api/tags HTTP/1.1" -> (200, catalogueBody names)
        "POST /api/push HTTP/1.1" -> (200, "{\"status\":\"success\"}\n")
        _ -> (500, "{\"error\":\"unexpected request\"}")
  (result, requests) <- withServer respond $ \origin ->
    timeout 10000000 $ readCreateProcessWithExitCode
      (proc "ollama-demo" ["run", "push", "--endpoint", Text.unpack origin,
        "--push-model", Text.unpack selector, "--allow-push", "--timeout", "2"]) ""
  case (expected, result) of
    (Just model, Just (exit, output, errors)) -> do
      exit `shouldBe` ExitSuccess
      output `shouldContain` "PASS push:"
      errors `shouldBe` ""
      map requestLine requests `shouldBe`
        (concat (replicate 2 ["GET /api/tags HTTP/1.1", "POST /api/push HTTP/1.1"]))
      let payload streamed = object ["model" .= model, "stream" .= streamed]
      map (decodeStrict' . requestBody) (filter ((== "POST /api/push HTTP/1.1") . requestLine) requests)
        `shouldBe` map (Just . payload) [False, True]
    (Nothing, Just (exit, output, errors)) -> do
      exit `shouldBe` ExitFailure 1
      output `shouldContain` "FAIL push:"
      errors `shouldBe` ""
      map requestLine requests `shouldSatisfy` all (== "GET /api/tags HTTP/1.1")
    (_, Nothing) -> expectationFailure "run push did not exit"
