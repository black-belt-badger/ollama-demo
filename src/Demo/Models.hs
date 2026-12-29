{-# LANGUAGE OverloadedStrings #-}

-- | Checks for local server readiness, model discovery and model lifecycle
-- operations.
module Demo.Models (catalogue, readiness, inspectModel, running, residency, pull, push, scratch, blobs) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (wait, withAsyncWithUnmask)
import Control.Exception (mask, mask_, onException, uninterruptibleMask_)
import Control.Monad (void, when)
import Control.Monad.Except (ExceptT(..), catchError, runExceptT, throwError)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (encode, object, (.=))
import qualified Data.ByteString.Lazy as Lazy
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Maybe (catMaybes)
import Data.Text (Text)
import qualified Data.Text as Text
import Demo.Runner
import qualified Ollama.Native.Client as Client
import Ollama.Native.Contracts hiding (pullModel, pushModel)
import Ollama.Native.Operations
import System.FilePath (takeFileName)
import System.IO (stderr, stdout)
import System.IO.Error (catchIOError, ioeGetErrorString, tryIOError)
import System.IO.Temp (withSystemTempDirectory)

-- | Probe readiness, version, status and the supported HEAD routes on the
-- configured server.
readiness :: Settings -> Client.Client -> Check Text
readiness _ client = do
  independently
    [ do
        reply <- single client "GET /" prepareRoot
        ensure "unexpected Ollama readiness text" (Text.strip (readinessText reply) == "Ollama is running")
    , void (single client "HEAD /" prepareRootHead)
    , do
        reply <- single client "GET /api/version" prepareVersion
        let ServerVersion version = replyValue reply
        ensure "empty version" (not (Text.null (Text.strip version)))
        message "Ollama version" version
    , void (single client "HEAD /api/version" prepareVersionHead)
    , void (single client "HEAD /api/tags" prepareTagsHead)
    , void (single client "GET /api/status" prepareStatus)
    ]
  pure "readiness, version, status and HEAD probes decoded"

-- | Decode portable, native and discovery views of the selected target's model
-- catalogue.
catalogue :: Settings -> Client.Client -> Check Text
catalogue settings client = do
  let dest = destination settings
      count label request = do
        supplied <- replyValue <$> single client label request
        message label (shown (length supplied) <> " entries")
  independently
    [ count "GET /api/tags" (prepareTags dest)
    , count "GET /api/tags (native)" (prepareNativeTags dest)
    , count "GET /api/tags (discovery)" (prepareTagsDiscovery dest)
    ]
  pure "portable, native and discovery catalogues decoded"

-- | Resolve an installed local model and check its modelfile and discovery
-- description.
inspectModel :: Settings -> Client.Client -> Check Text
inspectModel settings client = do
  model <- modelRequired "--model" (generationModel settings) >>= localModel client
  let request = defaultShowInput model False
  independently
    [ do
        result <- replyValue <$> single client "POST /api/show" (prepareShow request)
        case result of
          ShowModel description ->
            ensure "model description has no modelfile" (maybe False (not . Text.null) (showModelfile description))
          ShowAllManifests _ -> throwError "expected one model description"
    , do
        result <- replyValue <$> single client "POST /api/show (discovery)" (prepareShowDiscovery request)
        case result of
          ShowDiscoveryModel description -> case showDiscoveryCapabilities description of
            DiscoveryMalformed -> throwError "invalid model capabilities"
            field -> message "Capabilities" (shown field)
          ShowDiscoveryAllManifests _ -> throwError "expected one discovery description"
    ]
  pure "model and discovery descriptions decoded"

-- | Decode portable and native running-model inventories on the configured
-- server.
running :: Settings -> Client.Client -> Check Text
running _ client = do
  independently
    [ do
        models <- replyValue <$> single client "GET /api/ps" preparePS
        message "Running models" (shown (length models))
    , do
        models <- replyValue <$> single client "GET /api/ps (native)" prepareNativePS
        message "Native running models" (shown (length models))
    ]
  pure "portable and native running-model lists decoded"

-- | Require an empty initial running-model inventory, then observe the local
-- model after load and confirm its absence after unload. Attempt cleanup
-- after an attempted load, including during interruption.
residency :: Settings -> Client.Client -> Check Text
residency settings client = do
  model <- modelRequired "--model" (generationModel settings) >>= localModel client
  requestModel <- localInferenceModel model
  before <- observe
  -- Distinct tags can share a runner, and /api/ps does not expose its key.
  ensure "residency requires an empty running-model inventory (/api/ps)" (null before)
  memory "Before load" before
  attempted <- liftIO (newIORef False)
  let load = do
        ExceptT $ finishStep $ do
          liftIO (writeIORef attempted True)
          keepAlive requestModel (KeepAliveString "1m") "load"
        waitFor model True 40 >>= memory "After load"
      cleanup = do
        started <- liftIO (readIORef attempted)
        when started $ do
          keepAlive requestModel UnloadImmediately "unload"
          void (waitFor model False 40)
          ExceptT (cleanupLine stdout "After unload: \"not resident\"")
  withCleanup ("Residency cleanup failed for " <> shown (modelText model)) load cleanup
  pure "model observed resident after load and absent after unload"
  where
    observe = replyValue <$> single client "GET /api/ps" preparePS
    waitFor :: Model -> Bool -> Int -> Check [RunningModel]
    waitFor model expected retries = do
      runningModels <- observe
      let entries = [entry | entry <- runningModels, any (sameModel (modelText model)) $
            catMaybes [runningName entry, runningModel entry]]
      if (not (null entries)) == expected
        then pure entries
        else if retries == 0
          then throwError "running-model inventory did not converge"
          else liftIO (threadDelay 250000) >> waitFor model expected (retries - 1)
    keepAlive model policy label = do
      let inference = defaultInferenceOptions { inferenceKeepAlive = Just policy }
          request = generateInput model "" "" defaultGenerateOptions { generateInferenceOptions = inference }
      result <- single client ("keep-alive " <> label) (prepareGenerate ConfiguredServer request)
      ensure ("unexpected keep-alive finish reason for " <> label) $
        maybe True (== label) (doneReason (generateMetrics result))
    memory label entries = case entries of
      [] -> message label "not resident"
      _ -> mapM_ (\entry -> message label $
        "size bytes " <> numeric (runningSize entry) <> ", VRAM bytes "
          <> numeric (runningVRAM entry) <> ", context tokens " <> numeric (runningContext entry)) entries
    numeric = maybe "unreported" shown

-- | Exercise single and streamed Pull and confirm the requested model tag in a
-- fresh catalogue after each successful transfer.
pull :: Settings -> Client.Client -> Check Text
pull settings client = do
  model <- modelRequired "--pull-model" (pullModel settings)
  runner <- traverse (need "invalid --runner" . nonEmptyText) (runnerName settings)
  let request = PullInput model runner False
      tag = pullCatalogueName (modelText model)
      confirm label = do
        catalog <- installed client
        ensure (label <> ": pulled model missing from catalogue") (hasModel tag catalog)
  independently
    [ do
        lifecycleSingle client "pull (single)" (preparePull request)
        confirm "pull (single)"
    , do
        lifecycleStream client "pull (stream)" (preparePullStream request)
        confirm "pull (stream)"
    ]
  pure "both pull modes reported terminal success; the requested tag was present after each"

-- Mirror Ollama's NormalizePullName for the installed tag. The request
-- carries the caller's selector so Ollama can resolve its source.
pullCatalogueName :: Text -> Text
pullCatalogueName raw
  | Text.null prefix = name
  | suffix == "local" = base
  | suffix == "cloud" = base <> cloudTag
  | "-cloud" `Text.isSuffixOf` suffix, not ("/" `Text.isInfixOf` suffix) =
      prefix <> Text.strip tag
  | otherwise = name
  where
    name = Text.strip raw
    (prefix, tag) = Text.breakOnEnd ":" name
    base = Text.dropEnd 1 prefix
    suffix = Text.toCaseFold (Text.strip tag)
    cloudTag = if ":" `Text.isInfixOf` snd (Text.breakOnEnd "/" base) then "-cloud" else ":cloud"

-- | Confirm the installed registry identity before each Push mode, then check
-- terminal success. Push can publish to the requested registry.
push :: Settings -> Client.Client -> Check Text
push settings client = do
  model <- modelRequired "--push-model" (pushModel settings)
  -- Confirm the installed identity and send the caller's selector in both modes.
  localRegistryModel client model
  let request = PushInput model False
  independently
    [ lifecycleSingle client "push (single)" (preparePush request)
    , do
        localRegistryModel client model
        lifecycleStream client "push (stream)" (preparePushStream request)
    ]
  pure "single and streaming pushes reported success"

-- | Check Copy and both Create modes with temporary model names, and attempt
-- deletion of each scratch model during cleanup.
scratch :: Settings -> Client.Client -> Check Text
scratch settings client = do
  source <- modelRequired "--model" (generationModel settings) >>= localModel client
  config <- input "invalid scratch model creation config" $ parseCreateConfig $
    Lazy.toStrict (encode (object ["from" .= modelText source]))
  independently
    [ withScratch client "copy"
        (Client.runSingle client . prepareCopy . CopyRequest source) (const (pure ()))
    , withScratch client "create (single)"
        (\name -> Client.runSingle client (prepareCreate name config)) (success "create (single)")
    , withScratch client "create (stream)"
        (\name -> Client.runStream client (prepareCreateStream name config) (const (pure Client.Continue)))
        (\result -> completed "create (stream)" (Right result) >>= success "create (stream)")
    ]
  pure "copy and both create modes installed scratch models; delete removed each one"

withScratch :: Client.Client -> Text -> (Model -> IO (Either Client.ClientError a))
  -> (a -> Check ()) -> Check ()
withScratch client label mutate verify = ExceptT $
  catchIOError (do
    -- Only the fresh name is needed. Release the empty directory before
    -- network work so a forced Ctrl-C exit cannot strand it on a stalled call.
    tag <- withSystemTempDirectory "ollama-demo-" $ \directory ->
      pure (Text.pack (takeFileName directory) <> ":latest")
    result <- tryIOError (runExceptT (lifecycle tag))
    pure $ either (ioFailure ("scratch lifecycle for " <> shown tag)) id result)
    (pure . ioFailure "scratch directory")
  where
    ioFailure step problem = Left (step <> ": " <> Text.pack (ioeGetErrorString problem))
    lifecycle tag = do
      name <- modelRequired "generated scratch name" (Just tag)
      before <- installed client
      ensure "generated scratch name is already in use" (not (hasModel tag before))
      request <- need "invalid scratch deletion request" (mkDeleteRequest tag)
      uncertain <- liftIO (newIORef False)
      let creation = do
            message "Scratch model" tag
            ExceptT $ finishStep $ do
              liftIO (writeIORef uncertain True)
              result <- liftIO (mutate name)
              case result of
                Left problem -> do
                  liftIO (writeIORef uncertain (Client.remoteOutcome problem /= Client.Unsent))
                  throwError (label <> ": " <> shown problem)
                Right reply -> do
                  verify reply
                  liftIO (writeIORef uncertain False)
            after <- installed client
            ensure "scratch model missing after mutation" (hasModel tag after)
          cleanup = do
            current <- installed client
            if hasModel tag current
              then do
                single client "delete scratch model" (prepareDelete request)
                remaining <- installed client
                ensure "scratch model remains after delete" (not (hasModel tag remaining))
              else do
                pending <- liftIO (readIORef uncertain)
                ensure "mutation completion is uncertain; the scratch tag may appear after cleanup" (not pending)
      withCleanup ("Scratch cleanup failed for " <> shown tag) creation cleanup

withCleanup :: Text -> Check () -> Check () -> Check ()
withCleanup label action cleanup = ExceptT $ mask $ \restore -> do
  let check = ExceptT $ catchIOError (runExceptT cleanup) $
        pure . Left . Text.pack . ioeGetErrorString
      finish = finishStep $ check `catchError` \problem -> do
        let reason = label <> ": "
        -- Report before the waiter can receive a pending Ctrl-C.
        printed <- liftIO (cleanupLine stderr (reason <> shown problem))
        let outputFailure err = " | could not write cleanup diagnostic: " <> err
        throwError (reason <> problem <> either outputFailure (const "") printed)
  outcome <- restore (runExceptT action) `onException` void finish
  cleaned <- finish
  runExceptT (independently [either throwError pure outcome, either throwError pure cleaned])

-- A dispatched mutation must reach its reply or deadline before cleanup
-- reads the catalogue. Keep Client calls unmasked so their deadlines fire.
finishStep :: Check () -> IO (Either Text ())
finishStep step = mask_ $
  withAsyncWithUnmask (\unmask -> unmask (runExceptT step)) (uninterruptibleMask_ . wait)

hasModel :: Text -> [AvailableModel] -> Bool
hasModel tag = any (any (sameModel tag) . names)
  where names entry = catMaybes [availableName entry, availableModel entry]

lifecycleSingle :: Client.Client -> Text -> PreparedSingle (Reply Progress) -> Check ()
lifecycleSingle client label operation = single client label operation >>= success label

lifecycleStream :: Client.Client -> Text -> PreparedStream (Reply Progress) (Reply Progress) -> Check ()
lifecycleStream client label operation = do
  result <- liftIO (Client.runStream client operation (const (pure Client.Continue)))
  completed label result >>= success label

success :: Text -> Reply Progress -> Check ()
success label reply =
  ensure (label <> ": expected terminal success") (progressStatus (replyValue reply) == "success")

-- | Upload a fixed digest-verified blob and use HEAD to confirm its presence.
-- The blob is retained in the configured store.
blobs :: Settings -> Client.Client -> Check Text
blobs _ client = do
  digest <- input "invalid fixed digest" $
    parseBlobDigest "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  before <- single client "HEAD blob" (prepareBlobHead digest)
  uploaded <- liftIO (Client.runUpload client (prepareBlobUpload digest) (Client.Bytes "abc"))
  verdict <- either (throwError . ("verified blob upload: " <>) . shown) pure uploaded
  after <- single client "HEAD uploaded blob" (prepareBlobHead digest)
  ensure "uploaded blob is absent" (after == BlobPresent)
  message "Blob before upload" (shown before)
  pure ("digest verified, upload decoded as " <> shown verdict <> ", and HEAD confirmed presence")
