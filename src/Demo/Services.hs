{-# LANGUAGE OverloadedStrings #-}

-- | Checks for embeddings, decision, account, web and recommendation routes.
module Demo.Services (embeddings, embedWithRunner, decision, usage, balance, account, signout, disconnect, webSearch, webFetch, recommend) where

import Control.Monad (void)
import Control.Monad.Except (throwError)
import Data.List.NonEmpty (NonEmpty(..))
import Data.Maybe (catMaybes, isJust)
import Data.Text (Text)
import qualified Data.Text as Text
import Demo.Inference (modelFor)
import Demo.Runner
import qualified Ollama.Native.Client as Client
import Ollama.Native.Contracts hiding (embeddingModel)
import Ollama.Native.Operations

-- | Check local text embeddings with a batch, an empty batch and the legacy
-- single-input endpoint.
embeddings :: Settings -> Client.Client -> Check Text
embeddings settings client = do
  model <- modelFor settings client "--embed-model" (embeddingModel settings)
  request <- input "invalid embedding batch" $
    embedInput model (TextInput (TextBatch ("red" :| ["blue"]))) defaultEmbedOptions
  let run mode prepared = do
        operation <- input (mode <> ": invalid embedding request") prepared
        void (single client mode operation)
  independently
    [ run "POST /api/embed" (prepareEmbed (PortableEmbed ConfiguredServer) request)
    , do
        empty <- input "invalid empty embedding batch" (embedInput model EmptyBatch defaultEmbedOptions)
        run "POST /api/embed (local empty batch)" (prepareEmbed LocalEmbedExtensions empty)
    , do
        result <- replyValue <$> single client "POST /api/embeddings"
          (prepareLegacyEmbeddings (LegacyEmbeddingsRequest model Nothing "red" Nothing Nothing))
        ensure "legacy embedding vector is empty" (not (null (legacyEmbedding result)))
    ]
  pure "embedding replies have the expected vector counts and nonempty vectors for text"

-- | Check a two-input embedding batch with an explicitly selected local runner.
embedWithRunner :: Settings -> Client.Client -> Check Text
embedWithRunner settings client = do
  model <- modelFor settings client "--embed-model" (embeddingModel settings)
  runner <- need "missing or invalid --runner" (runnerName settings >>= nonEmptyText)
  localRunner client model runner
  request <- input "invalid embedding batch" $
    embedInput model (TextInput (TextBatch ("red" :| ["blue"]))) defaultEmbedOptions
  prepared <- input "invalid runner embedding request" (prepareEmbedWithRunner runner request)
  void (single client "POST /api/embed (runner)" prepared)
  pure "runner-selected embedding returned two vectors"

-- | Check a typed yes/no probability from System One. Also check the native
-- reply on the local target.
decision :: Settings -> Client.Client -> Check Text
decision settings client = do
  model <- modelFor settings client "--decision-model" (decisionModel settings)
  state <- need "invalid decision state" (mkState "Draft reviewed and approved for release.")
  questions <- input "invalid questions" $
    parseQuestions "{\"ready\":{\"type\":\"noul\",\"instructions\":\"Is the draft approved?\"}}"
  let request = mkSystemOneRequest model state questions [] Nothing
      portable = do
        result <- single client "POST /v1/systemone" (prepareSystemOne (destination settings) request)
        case systemOneAnswers result of
          [("ready", NoulAnswer confidence)] -> ensure "probability outside [0,1]" $
            confidence >= 0 && confidence <= 1
          _ -> throwError "expected a typed yes/no probability for ready"
      native = do
        result <- replyValue <$> single client "native /v1/systemone"
          (prepareNativeSystemOne Nothing (nativeSystemOneFromRequest request))
        case nativeDecisionAnswers result of
          [("ready", NativeNoulAnswer confidence)] -> ensure "native probability outside [0,1]" $
            confidence >= 0 && confidence <= 1
          _ -> throwError "expected a native yes/no probability for ready"
  case target settings of
    Local -> independently [portable, native]
    Cloud -> portable
  pure "decoded the requested answer as a typed probability"

-- | Decode the selected target's usage for the current account over the last
-- seven days.
usage :: Settings -> Client.Client -> Check Text
usage settings client = do
  let query = UsageQuery Days7 Self False
  void (single client "GET /api/usage" (prepareUsage (destination settings) query))
  pure "decoded account usage for the requested range and scope"

-- | Decode the selected target's account balance and report whether it includes
-- available balance data.
balance :: Settings -> Client.Client -> Check Text
balance settings client = do
  Balance included purchased <- replyValue <$> single client "GET /api/balance" (prepareBalance (destination settings))
  pure $ if isJust purchased || hasIncludedBalance included
    then "decoded account balance data"
    else "account balance unavailable in reply"
  where
    hasIncludedBalance (IncludedCredits remaining allowance _) = isJust remaining || isJust allowance
    hasIncludedBalance (IncludedLegacy session weekly) = any hasPercentage (catMaybes [session, weekly])
    hasIncludedBalance IncludedUnavailable = False
    hasPercentage (LegacyLimit remaining _) = isJust remaining

-- | Decode the configured server's signed-in account details without displaying
-- them.
account :: Settings -> Client.Client -> Check Text
account _ client = do
  void (single client "POST /api/me" prepareMe)
  pure "decoded signed-in account details"

-- | Sign out the configured server's session and require acknowledgement.
signout :: Settings -> Client.Client -> Check Text
signout _ client = do
  single client "POST /api/signout" prepareSignout
  pure "server confirmed sign-out"

-- | Exercise the deprecated sign-out alias. The server ignores the required
-- path segment and signs out its own session.
disconnect :: Settings -> Client.Client -> Check Text
disconnect settings client = do
  key <- need "missing --disconnect-key" (disconnectKey settings)
  operation <- input "invalid encoded --disconnect-key" (prepareDisconnect key)
  single client "DELETE /api/user/keys/{key}" operation
  pure "server acknowledged the sign-out alias"

-- | Check the selected target's web search using the configured query and
-- require usable data in each returned hit.
webSearch :: Settings -> Client.Client -> Check Text
webSearch settings client = do
  request <- input "invalid --search-query" (mkSearchRequest (searchQuery settings) (Just 2))
  let operation = case target settings of
        Local -> prepareWebSearchExperimental
        Cloud -> prepareWebSearch
  results <- replyValue <$> single client "web search" (operation request)
  ensure "web search returned an empty result entry" (all usable results)
  pure ("decoded " <> shown (length results) <> " usable search results")
  where
    usable (SearchResult title url content) = any nonBlank (catMaybes [title, url, content])

-- | Check the selected target's web fetch using the configured URL and require
-- nonblank content.
webFetch :: Settings -> Client.Client -> Check Text
webFetch settings client = do
  request <- input "invalid --fetch-url" (mkFetchRequest (fetchUrl settings))
  let operation = case target settings of
        Local -> prepareWebFetchExperimental
        Cloud -> prepareWebFetch
  FetchResult _ content _ <- replyValue <$> single client "web fetch" (operation request)
  ensure "web fetch returned no content" (maybe False (not . Text.null . Text.strip) content)
  pure "decoded fetched content"

-- | Decode model recommendations from the configured server's experimental
-- endpoint.
recommend :: Settings -> Client.Client -> Check Text
recommend _ client = do
  result <- replyValue <$> single client "GET /api/experimental/model-recommendations" prepareModelRecommendations
  pure ("decoded " <> shown (length (recommendations result)) <> " recommendations")
