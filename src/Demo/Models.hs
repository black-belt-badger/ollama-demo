{-# LANGUAGE OverloadedStrings #-}

module Demo.Models (catalogue, readiness, inspectModel, running, residency, pull, push, scratch, blobs) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (wait, withAsyncWithUnmask)
import Control.Exception (mask, mask_, onException, uninterruptibleMask_)
import Control.Monad (void, when)
import Control.Monad.Except (ExceptT(..), catchError, runExceptT, throwError)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (encode, object, (.=))
import qualified Data.ByteString.Lazy as Lazy
import Data.Maybe (catMaybes)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.IO as Text
import Demo.Runner
import qualified Ollama.Native.Client as Client
import Ollama.Native.Contracts hiding (pullModel, pushModel)
import Ollama.Native.Operations
import System.FilePath (takeFileName)
import System.IO (stderr)
import System.IO.Error (catchIOError, ioeGetErrorString)
import System.IO.Temp (withSystemTempDirectory)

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

residency :: Settings -> Client.Client -> Check Text
residency settings client = do
  model <- modelRequired "--model" (generationModel settings) >>= localModel client
  requestModel <- localInferenceModel model
  before <- observe model
  memory "Before load" before
  keepAlive requestModel (KeepAliveString "1m") "load"
  independently
    [ waitFor model True 40 >>= memory "After load"
    , do
        keepAlive requestModel UnloadImmediately "unload"
        waitFor model False 40 >>= memory "After unload"
    ]
  pure "model observed resident after load and absent after unload"
  where
    observe model = do
      entries <- replyValue <$> single client "GET /api/ps" preparePS
      pure [entry | entry <- entries, any (sameModel (modelText model)) $
        catMaybes [runningName entry, runningModel entry]]
    waitFor :: Model -> Bool -> Int -> Check [RunningModel]
    waitFor model expected retries = do
      entries <- observe model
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
  pure "single and streaming pulls completed and the registry model is installed"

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

scratch :: Settings -> Client.Client -> Check Text
scratch settings client = do
  source <- modelRequired "--model" (generationModel settings) >>= localModel client
  config <- input "invalid scratch model creation config" $ parseCreateConfig $
    Lazy.toStrict (encode (object ["from" .= modelText source]))
  let checks = independently
        [ withScratch client $ \name -> void (single client "copy" (prepareCopy (CopyRequest source name)))
        , withScratch client $ \name -> lifecycleSingle client "create (single)" (prepareCreate name config)
        , withScratch client $ \name -> lifecycleStream client "create (stream)" (prepareCreateStream name config)
        ]
  ExceptT $ catchIOError (runExceptT checks) $ \problem ->
    pure (Left ("scratch directory: " <> Text.pack (ioeGetErrorString problem)))
  pure "copy and both create modes installed scratch models; delete removed each one"

withScratch :: Client.Client -> (Model -> Check ()) -> Check ()
withScratch client create = ExceptT $
  withSystemTempDirectory "ollama-demo-" $ \directory -> runExceptT $ do
    let tag = Text.pack (takeFileName directory) <> ":latest"
    name <- modelRequired "generated scratch name" (Just tag)
    before <- installed client
    ensure "generated scratch name is already in use" (not (hasModel tag before))
    request <- need "invalid scratch deletion request" (mkDeleteRequest tag)
    let creation = do
          message "Scratch model" tag
          ExceptT (finishScratchStep (create name))
          after <- installed client
          ensure "scratch model missing after mutation" (hasModel tag after)
        cleanup = do
          current <- installed client
          when (hasModel tag current) $ do
            single client "delete scratch model" (prepareDelete request)
            remaining <- installed client
            ensure "scratch model remains after delete" (not (hasModel tag remaining))
    ExceptT $ mask $ \restore -> do
      let finish = finishScratchStep $ cleanup `catchError` \problem -> do
            let reason = "Scratch cleanup failed for " <> shown tag <> ": "
            -- Report from the cleanup worker before the waiter can receive a pending Ctrl-C.
            liftIO (Text.hPutStrLn stderr (reason <> shown problem))
            throwError (reason <> problem)
      created <- restore (runExceptT creation) `onException` void finish
      cleaned <- finish
      runExceptT (independently [either throwError pure created, either throwError pure cleaned])

-- A dispatched mutation must reach its reply or deadline before cleanup
-- reads the catalogue. Keep Client calls unmasked so their deadlines fire.
finishScratchStep :: Check () -> IO (Either Text ())
finishScratchStep step = mask_ $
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
