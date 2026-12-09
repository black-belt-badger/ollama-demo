{-# LANGUAGE OverloadedStrings #-}

module Demo.Runner
  ( Target(..), Selection(..), Permission(..), Settings(..), Workflow(..)
  , Outcome(..), Check, runSelection, outcomeSucceeded, describeWorkflow
  , destination, need, input, ensure, single, completed, independently
  , installed, sameModel, localModel, localRegistryModel, localInferenceModel, localRunner
  , modelRequired, message, shown, nonBlank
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

data Target = Local | Cloud
  deriving (Eq, Show)

data Selection = All | Named Text
  deriving (Eq, Show)

data Permission = Mutation | Residency | Push | CloudCost | ServerAccount | AccountChange
  deriving (Eq, Show)

data Settings = Settings
  { target :: Target
  , permissions :: [Permission]
  , hasCloudKey :: Bool
  , generationModel :: Maybe Text
  , thinkingModel :: Maybe Text
  , toolModel :: Maybe Text
  , embeddingModel :: Maybe Text
  , decisionModel :: Maybe Text
  , pullModel :: Maybe Text
  , pushModel :: Maybe Text
  , runnerName :: Maybe Text
  , disconnectKey :: Maybe Text
  , searchQuery :: Text
  , fetchUrl :: Text
  , turnLimit :: Int
  }

type Check = ExceptT Text IO

data Workflow = Workflow
  { workflowName :: Text
  , supportedTargets :: [Target]
  , prerequisites :: Text
  , neededPermissions :: Target -> [Permission]
  , cloudKeyRequired :: Bool
  , namedOnly :: Bool
  , workflowCheck :: Settings -> Client.Client -> Check Text
  }

data Outcome = Pass Text | Fail Text | Skip Text
  deriving (Eq, Show)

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

outcomeSucceeded :: [Outcome] -> Bool
outcomeSucceeded outcomes = any passed outcomes && not (any failed outcomes)
  where
    passed (Pass _) = True
    passed _ = False
    failed (Fail _) = True
    failed _ = False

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

destination :: Settings -> Destination
destination settings = case target settings of
  Local -> ConfiguredServer
  Cloud -> OllamaCloud

need :: Text -> Maybe a -> Check a
need reason = maybe (throwError reason) pure

input :: Text -> Either e a -> Check a
input reason = either (const (throwError reason)) pure

ensure :: Text -> Bool -> Check ()
ensure reason condition = unless condition (throwError reason)

single :: Client.Client -> Text -> PreparedSingle a -> Check a
single client label request = do
  result <- liftIO (Client.runSingle client request)
  either (throwError . ((label <> ": ") <>) . shown) pure result

completed :: Text -> Either Client.ClientError (Client.StreamResult a) -> Check a
completed label result = case result of
  Left problem -> throwError (label <> ": " <> shown problem)
  Right Client.Stopped -> throwError (label <> ": stopped before completion")
  Right (Client.Completed final) -> pure final

independently :: [Check ()] -> Check ()
independently checks = do
  results <- liftIO (mapM runExceptT checks)
  case [problem | Left problem <- results] of
    [] -> pure ()
    errors -> throwError (Text.intercalate " | " errors)

shown :: Show a => a -> Text
shown = Text.pack . show

nonBlank :: Text -> Bool
nonBlank = not . Text.null . Text.strip

-- Quote dynamic content on its own line so control characters in output
-- from a provider cannot add a spurious PASS/FAIL line or escape sequence.
message :: Text -> Text -> Check ()
message label value = liftIO (Text.putStrLn (label <> ": " <> shown value))

modelRequired :: Text -> Maybe Text -> Check Model
modelRequired flag value = need ("missing or invalid " <> flag) (value >>= mkModel)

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

installed :: Client.Client -> Check [AvailableModel]
installed client = replyValue <$> single client "GET /api/tags" (prepareTags ConfiguredServer)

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

-- Push parses its model as a registry name, where :local is a literal tag.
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

-- A tag can change after discovery. Bind Chat and Generate to Ollama's
-- local source on the wire, and keep the original tag for inventory checks.
localInferenceModel :: Model -> Check Model
localInferenceModel model =
  need "invalid local inference model" (mkModel (Text.strip (modelText model) <> ":local"))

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
