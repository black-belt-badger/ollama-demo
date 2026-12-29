{-# LANGUAGE OverloadedStrings #-}

-- | Workflow selection, prerequisite checks and helpers for interpreting public
-- Client operations.
module Demo.Runner
  ( Target(..), Selection(..), Permission(..), Settings(..), Workflow(..)
  , Outcome(..), Check, runSelection, outcomeSucceeded, workflowsFor, describeWorkflow
  , destination, need, input, ensure, single, completed, independently
  , installed, sameModel, localModel, localRegistryModel, localInferenceModel, localRunner
  , modelRequired, message, cleanupLine, shown, nonBlank
  ) where

import Control.Monad (guard, unless, void)
import Control.Monad.Except (ExceptT, runExceptT, throwError)
import Control.Monad.IO.Class (liftIO)
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isHexDigit)
import Data.List (find)
import Data.Maybe (catMaybes, fromMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.IO as Text
import qualified Ollama.Native.Client as Client
import Ollama.Native.Contracts
import Ollama.Native.Operations (PreparedSingle, prepareShowDiscovery, prepareTags, prepareTagsDiscovery)
import System.IO (Handle, hFlush)
import System.IO.Error (ioeGetErrorString, tryIOError)
import System.Timeout (timeout)

-- | Which Ollama service receives the workflow's requests.
data Target
  = Local -- ^ The configured Ollama server.
  | Cloud -- ^ The direct Ollama Cloud service.
  deriving (Eq, Show)

-- | How the caller selects workflows from the catalogue.
data Selection
  = All        -- ^ Consider every workflow in catalogue order.
  | Named Text -- ^ Select a workflow by its exact name.
  deriving (Eq, Show)

-- | Explicit opt-ins checked before a workflow runs.
data Permission
  = Mutation      -- ^ Allow changes to the configured model store.
  | Residency     -- ^ Allow loading and unloading a local model.
  | Push          -- ^ Allow publication to a registry.
  | CloudCost     -- ^ Allow requests that can consume quota or incur charges.
  | ServerAccount -- ^ Allow use of the configured server's signed-in account.
  | AccountChange -- ^ Allow changes to that server's account session.
  deriving (Eq, Show)

-- | Settings shared by selection and individual workflow checks.
data Settings = Settings
  { target :: Target            -- ^ Service selected for this run.
  , permissions :: [Permission] -- ^ Opt-ins granted by the caller.
  , hasCloudKey :: Bool          -- ^ Whether a Cloud key is configured.
  , generationModel :: Maybe Text -- ^ Model for general inference and local lifecycle checks.
  , thinkingModel :: Maybe Text -- ^ Model for the thinking stream.
  , toolModel :: Maybe Text     -- ^ Model for tool streaming and the bounded exchange.
  , embeddingModel :: Maybe Text -- ^ Local model for embedding checks.
  , decisionModel :: Maybe Text -- ^ Model for System One.
  , pullModel :: Maybe Text     -- ^ Source selector for Pull.
  , pushModel :: Maybe Text     -- ^ Registry selector for Push.
  , runnerName :: Maybe Text    -- ^ Runner selector for native inference, embedding or Pull.
  , disconnectKey :: Maybe Text -- ^ Required path segment ignored by the sign-out alias.
  , searchQuery :: Text         -- ^ Query submitted to web search.
  , fetchUrl :: Text            -- ^ URL submitted to web fetch.
  , turnLimit :: Int            -- ^ Maximum Chat turns in the tool exchange.
  }

-- | An effectful check with a text diagnostic on failure.
type Check = ExceptT Text IO

-- | A named integration check and its selection requirements.
data Workflow = Workflow
  { workflowName :: Text        -- ^ Name accepted by the CLI.
  , supportedTargets :: [Target] -- ^ Services on which this check can run.
  , prerequisites :: Text      -- ^ Human-readable requirements for listing.
  , neededPermissions :: Target -> [Permission] -- ^ Required opt-ins for each target.
  , cloudKeyRequired :: Bool   -- ^ Whether selecting Cloud requires a configured key.
  , namedOnly :: Bool          -- ^ Whether the check requires explicit selection.
  , workflowCheck :: Settings -> Client.Client -> Check Text -- ^ Check action and success summary.
  }

-- | A reported workflow result.
data Outcome
  = Pass Text -- ^ The check passed with the given summary.
  | Fail Text -- ^ Selection or execution failed with the given reason.
  | Skip Text -- ^ The workflow did not run for the given reason.
  deriving (Eq, Show)

-- | Execute eligible workflows in supplied order, or the first workflow
-- with the requested name. Report each outcome as it is produced.
-- Incompatible targets and missing permissions fail a named selection
-- and skip an all-workflows selection.
runSelection :: (Text -> Outcome -> IO ()) -> [Workflow] -> Settings -> Selection
  -> (Workflow -> IO Outcome) -> IO [Outcome]
runSelection report workflows settings selection execute = case selection of
  All -> mapM run workflows
  Named name -> case find ((== name) . workflowName) workflows of
    Just workflow -> (:[]) <$> run workflow
    Nothing -> (:[]) <$> emit name (Fail "unknown workflow (see list)")
  where
    run workflow = do
      result <- case eligibility workflow of
        Just result -> pure result
        Nothing -> execute workflow
      emit (workflowName workflow) result
    emit name result = result <$ report name result
    eligibility workflow
      | target settings `notElem` supportedTargets workflow =
          Just (excluded "incompatible with this target")
      | namedOnly workflow, selection == All =
          Just (Skip "requires explicit selection")
      | missing@(_:_) <- filter (`notElem` permissions settings) (neededPermissions workflow (target settings)) =
          Just (excluded ("requires " <> Text.intercalate ", " (map permissionFlag missing)))
      | target settings == Cloud, cloudKeyRequired workflow, not (hasCloudKey settings) =
          Just (Fail "missing OLLAMA_API_KEY")
      | otherwise = Nothing
    excluded = case selection of
      All -> Skip
      Named _ -> Fail

-- | Return true when at least one check passed and no check failed.
outcomeSucceeded :: [Outcome] -> Bool
outcomeSucceeded outcomes = any passed outcomes && not (any failed outcomes)
  where
    passed (Pass _) = True
    passed _ = False
    failed (Fail _) = True
    failed _ = False

-- | Filter the catalogue by target support alone, preserving listing order.
workflowsFor :: Maybe Target -> [Workflow] -> [Workflow]
workflowsFor Nothing = id
workflowsFor (Just selected) = filter (\workflow -> selected `elem` supportedTargets workflow)

-- | Render a workflow listing entry with targets, opt-ins and prerequisites.
describeWorkflow :: Workflow -> Text
describeWorkflow workflow =
  workflowName workflow <> " [" <> Text.intercalate "; " (map describe (supportedTargets workflow))
    <> "]  " <> prerequisites workflow <> if namedOnly workflow then "; explicit selection only" else ""
  where
    describe selected = Text.intercalate ", " $
      (case selected of Local -> "local"; Cloud -> "cloud") :
      map permissionFlag (neededPermissions workflow selected) ++
      ["OLLAMA_API_KEY" | selected == Cloud && cloudKeyRequired workflow]

permissionFlag :: Permission -> Text
permissionFlag Mutation = "--allow-mutations"
permissionFlag Residency = "--allow-residency"
permissionFlag Push = "--allow-push"
permissionFlag CloudCost = "--allow-cloud-cost"
permissionFlag ServerAccount = "--allow-server-account"
permissionFlag AccountChange = "--allow-account-changes"

-- | Choose the configured server or the direct Ollama Cloud destination.
destination :: Settings -> Destination
destination settings = case target settings of
  Local -> ConfiguredServer
  Cloud -> OllamaCloud

-- | Raise a check failure with the supplied message when a value is absent.
need :: Text -> Maybe a -> Check a
need reason = maybe (throwError reason) pure

-- | Use the supplied diagnostic when input validation fails.
input :: Text -> Either e a -> Check a
input reason = either (const (throwError reason)) pure

-- | Fail the check with the supplied diagnostic if the assertion is false.
ensure :: Text -> Bool -> Check ()
ensure reason condition = unless condition (throwError reason)

-- | Execute a prepared single operation and label any Client error.
single :: Client.Client -> Text -> PreparedSingle a -> Check a
single client label request = do
  result <- liftIO (Client.runSingle client request)
  either (throwError . ((label <> ": ") <>) . shown) pure result

-- | Return the terminal value of a completed stream, or fail with a labelled
-- diagnostic.
completed :: Text -> Either Client.ClientError (Client.StreamResult a) -> Check a
completed label result = case result of
  Left problem -> throwError (label <> ": " <> shown problem)
  Right Client.Stopped -> throwError (label <> ": stopped before completion")
  Right (Client.Completed final) -> pure final

-- | Run every check in order and combine their reported failures into one
-- diagnostic.
independently :: [Check ()] -> Check ()
independently checks = do
  results <- liftIO (mapM runExceptT checks)
  case [problem | Left problem <- results] of
    [] -> pure ()
    errors -> throwError (Text.intercalate " | " errors)

-- | Render a value using its 'Show' instance as strict text.
shown :: Show a => a -> Text
shown = Text.pack . show

-- | Test whether the text contains a non-whitespace character.
nonBlank :: Text -> Bool
nonBlank = not . Text.null . Text.strip

-- | Print a labelled message on its own line. Quote dynamic content so
-- control characters cannot add a result line or terminal escape sequence.
message :: Text -> Text -> Check ()
message label value = liftIO (Text.putStrLn (label <> ": " <> shown value))

-- | A slow or absent reader must not hold up cleanup or replace Ctrl-C.
-- Bound only this write, never the mutation whose result determines cleanup.
cleanupLine :: Handle -> Text -> IO (Either Text ())
cleanupLine handle line = do
  result <- timeout 500000 (tryIOError (Text.hPutStrLn handle line >> hFlush handle))
  pure $ case result of
    Nothing -> Left "output timed out"
    Just (Left err) -> Left (Text.pack (ioeGetErrorString err))
    Just (Right ()) -> Right ()

-- | Validate a configured model name, using the flag name in failure
-- diagnostics.
modelRequired :: Text -> Maybe Text -> Check Model
modelRequired flag value = need ("missing or invalid " <> flag) (value >>= mkModel)

-- | Compare parsed model names after normalizing default components and public
-- registry aliases.
sameModel :: Text -> Text -> Bool
sameModel left right = case modelKey <$> modelIdentity left of
  Nothing -> False
  identity -> (modelKey <$> modelIdentity right) == identity

type ModelIdentity = (Text, Text, Text, Text)

defaultRegistry :: Text
defaultRegistry = "registry.ollama.ai"

modelKey :: ModelIdentity -> ModelIdentity
modelKey (host, namespace, model, tag) =
  (registryKey, Text.toLower namespace, Text.toLower model, Text.toLower tag)
  where
    -- Ollama stores both public registry spellings under the same identity.
    registryKey = case Text.toLower host of
      "ollama.com" -> defaultRegistry
      registry -> registry

-- Ollama reads the namespace and registry from the right. With three
-- path components even "library" is an explicit registry host.
modelIdentity :: Text -> Maybe ModelIdentity
modelIdentity name = do
  (host, namespace, modelTag) <- case Text.splitOn "://" name of
    [path] -> case Text.splitOn "/" path of
      [base] -> Just (defaultRegistry, "library", base)
      [ns, base] -> Just (defaultRegistry, ns, base)
      components -> qualified components
    [scheme, path] | validScheme scheme -> qualified (Text.splitOn "/" path)
    _ -> Nothing
  (model, tag) <- case Text.splitOn ":" modelTag of
    [base] -> Just (base, "latest")
    [base, version] -> Just (base, version)
    _ -> Nothing
  guard (validPart 350 "-.:" host && validPart 80 "-" namespace
    && validPart 80 "-." model && validPart 80 "-." tag)
  pure (host, namespace, model, tag)
  where
    qualified [registry, ns, base] = Just (registry, ns, base)
    qualified _ = Nothing
    validScheme value = case Text.uncons value of
      Just (first, rest) -> letter first && Text.all (\c -> letter c || isDigit c || c `elem` ("+-." :: String)) rest
      Nothing -> False
    validPart :: Int -> String -> Text -> Bool
    validPart limit extra value = case Text.uncons value of
      Just (first, rest) ->
        Text.length value <= limit && initial first && Text.all (\c -> initial c || c `elem` extra) rest
      Nothing -> False
    letter c = isAsciiLower c || isAsciiUpper c
    initial c = letter c || isDigit c || c == '_'

-- Ollama can resolve even a qualified default tag as a manifest blob.
-- The catalogue cannot establish whether a digest prefix will resolve.
mayResolveAsDigest :: ModelIdentity -> Bool
mayResolveAsDigest identity =
  host == defaultRegistry && namespace == "library" && tag == "latest"
    && Text.length hex >= 12 && Text.length hex <= 64
    && Text.all isHexDigit hex
  where
    (host, namespace, model, tag) = modelKey identity
    hex = fromMaybe model (Text.stripPrefix "sha256-" model)

-- | Read the portable installed-model catalogue from the configured server.
installed :: Client.Client -> Check [AvailableModel]
installed client = replyValue <$> single client "GET /api/tags" (prepareTags ConfiguredServer)

-- | Resolve a model against the local discovery catalogue and return its
-- qualified registry name. Accept an explicit @:local@ source selector and
-- reject remote-backed or ambiguous catalogue identities.
localModel :: Client.Client -> Model -> Check Model
localModel client requested = do
  let base = stripLocalSource (Text.strip (modelText requested))
  ensure "conflicting model source suffixes" (stripLocalSource base == base)
  (host, namespace, model, tag) <- localCatalogueModel client base
  -- Qualifying the name avoids interpreting a digest-shaped tag as a runner alias.
  need "invalid local catalogue model name" $
    mkModel (Text.intercalate "/" [host, namespace, model <> ":" <> tag])
  where
    stripLocalSource name = case Text.breakOnEnd ":" name of
      (prefix, suffix)
        | not (Text.null prefix), Text.toLower (Text.strip suffix) == "local" -> Text.dropEnd 1 prefix
      _ -> name

-- | Validate an installed model for Push, which treats @:local@ as a
-- literal registry tag.
localRegistryModel :: Client.Client -> Model -> Check ()
localRegistryModel client = void . localCatalogueModel client . modelText

localCatalogueModel :: Client.Client -> Text -> Check ModelIdentity
localCatalogueModel client requested = do
  identity <- need "invalid model name" (modelIdentity requested)
  let key = modelKey identity
      names entry = map modelIdentity (catMaybes [tagDiscoveryName entry, tagDiscoveryModel entry])
  models <- replyValue <$> single client "GET /api/tags (discovery)" (prepareTagsDiscovery ConfiguredServer)
  let matches = [(name, entry) | entry <- models, name <- take 1 (matchingNames entry)]
      matchingNames = filter ((== key) . modelKey) . catMaybes . names
  selected@(_, _, _, tag) <- need "required model is absent from the local catalogue" $
    case matches of
      [] -> Nothing
      _ -> Just (minimum (map fst matches))
  ensure "local catalogue entry has conflicting model names" $
    all (all ((== Just key) . fmap modelKey) . names . snd) matches
  let tagKey = Text.toLower tag
      localBacking (_, entry) =
        all (== DiscoveryUnknown) [tagDiscoveryRemoteHost entry, tagDiscoveryRemoteModel entry]
  ensure "required model is remote or has ambiguous backing; use an installed local model" $
    all localBacking matches
      && tagKey /= "cloud" && not ("-cloud" `Text.isSuffixOf` tagKey)
  ensure "local catalogue name can resolve as a manifest digest; select an unambiguous tag" $
    not (mayResolveAsDigest selected)
  pure selected

-- | Add Ollama's @:local@ source selector to the qualified model name
-- for Chat and Generate. Use the original name for inventory checks.
localInferenceModel :: Model -> Check Model
localInferenceModel model =
  need "invalid local inference model" (mkModel (Text.strip (modelText model) <> ":local"))

-- | Require a usable discovery description with no remote backing markers for
-- the selected runner.
localRunner :: Client.Client -> Model -> NonEmptyText -> Check ()
localRunner client model runner = do
  let request = (defaultShowInput model False) { showSelection = SelectRunner (nonEmptyTextValue runner) }
  result <- replyValue <$> single client "POST /api/show (runner discovery)" (prepareShowDiscovery request)
  case result of
    ShowDiscoveryModel description -> do
      ensure "selected runner is remote or has ambiguous backing; use a local runner" $
        all (== DiscoveryUnknown)
          [showDiscoveryRemoteHost description, showDiscoveryRemoteModel description]
      ensure "runner discovery returned no usable model description" $
        hasCapabilities (showDiscoveryCapabilities description)
          || maybe False hasDetails (showDiscoveryDetails description)
    ShowDiscoveryAllManifests _ -> throwError "expected one runner discovery description"
  where
    hasCapabilities (DiscoveryPresent capabilities) = any nonBlank capabilities
    hasCapabilities _ = False
    hasDetails details = any nonBlank $ catMaybes
      [ parentModel details, modelFormat details, modelFamily details
      , parameterSize details, quantizationLevel details
      ]
      ++ fromMaybe [] (modelFamilies details)
