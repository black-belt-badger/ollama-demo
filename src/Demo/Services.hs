{-# LANGUAGE OverloadedStrings #-}

module Demo.Services (embeddings, embedWithRunner, decision, usage, balance, account, signout, disconnect, webSearch, webFetch, recommend) where

import Control.Monad (void)
import Control.Monad.Except (throwError)
import Data.List.NonEmpty (NonEmpty(..))
import Data.Text (Text)
import qualified Data.Text as Text
import Demo.Inference (modelFor)
import Demo.Runner
import qualified Ollama.Native.Client as Client
import Ollama.Native.Contracts hiding (embeddingModel)
import Ollama.Native.Operations

embeddings :: Settings -> Client.Client -> Check Text
embeddings settings client = do
  model <- modelFor settings client "--embed-model" (embeddingModel settings)
  request <- input "invalid embedding batch" $
    embedInput model (TextInput (TextBatch ("red" :| ["blue"]))) defaultEmbedOptions
  let run mode prepared expected = do
        operation <- input (mode <> ": invalid embedding request") prepared
        result <- replyValue <$> single client mode operation
        ensure (mode <> ": vector cardinality mismatch") $
          length (vectors result) == expected && all (not . null) (vectors result)
      portable = run "POST /api/embed" (prepareEmbed (PortableEmbed (destination settings)) request) 2
  case target settings of
    Cloud -> portable
    Local -> independently
      [ portable
      , do
          empty <- input "invalid empty embedding batch" (embedInput model EmptyBatch defaultEmbedOptions)
          run "POST /api/embed (local empty batch)" (prepareEmbed LocalEmbedExtensions empty) 0
      , do
          result <- replyValue <$> single client "POST /api/embeddings"
            (prepareLegacyEmbeddings (LegacyEmbeddingsRequest model Nothing "red" Nothing Nothing))
          ensure "legacy embedding vector is empty" (not (null (legacyEmbedding result)))
      ]
  pure "embedding replies have the expected vector counts and nonempty vectors for text"

embedWithRunner :: Settings -> Client.Client -> Check Text
embedWithRunner settings client = do
  model <- modelFor settings client "--embed-model" (embeddingModel settings)
  runner <- need "missing or invalid --runner" (runnerName settings >>= nonEmptyText)
  request <- input "invalid embedding batch" $
    embedInput model (TextInput (TextBatch ("red" :| ["blue"]))) defaultEmbedOptions
  prepared <- input "invalid runner embedding request" (prepareEmbedWithRunner runner request)
  result <- replyValue <$> single client "POST /api/embed (runner)" prepared
  ensure "runner embedding vector cardinality mismatch" $
    length (vectors result) == 2 && all (not . null) (vectors result)
  pure "runner-selected embedding returned two vectors"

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

usage :: Settings -> Client.Client -> Check Text
usage settings client = do
  let query = UsageQuery Days7 Self False
  result <- replyValue <$> single client "GET /api/usage" (prepareUsage (destination settings) query)
  ensure "usage scope or range differs from request" (usageRange result == Days7 && usageScope result == Self)
  pure "decoded account usage for the requested range and scope"

balance :: Settings -> Client.Client -> Check Text
balance settings client = do
  void (single client "GET /api/balance" (prepareBalance (destination settings)))
  pure "decoded account balance"

account :: Settings -> Client.Client -> Check Text
account _ client = do
  void (single client "POST /api/me" prepareMe)
  pure "decoded signed-in account details"

signout :: Settings -> Client.Client -> Check Text
signout _ client = do
  single client "POST /api/signout" prepareSignout
  pure "server confirmed sign-out"

disconnect :: Settings -> Client.Client -> Check Text
disconnect settings client = do
  key <- need "missing --disconnect-key" (disconnectKey settings)
  operation <- input "invalid encoded --disconnect-key" (prepareDisconnect key)
  single client "DELETE /api/user/keys/{key}" operation
  pure "server confirmed disconnect"

webSearch :: Settings -> Client.Client -> Check Text
webSearch settings client = do
  request <- input "invalid --search-query" (mkSearchRequest (searchQuery settings) (Just 2))
  let operation = case target settings of
        Local -> prepareWebSearchExperimental
        Cloud -> prepareWebSearch
  results <- replyValue <$> single client "web search" (operation request)
  pure ("decoded " <> shown (length results) <> " search results")

webFetch :: Settings -> Client.Client -> Check Text
webFetch settings client = do
  request <- input "invalid --fetch-url" (mkFetchRequest (fetchUrl settings))
  let operation = case target settings of
        Local -> prepareWebFetchExperimental
        Cloud -> prepareWebFetch
  FetchResult _ content _ <- replyValue <$> single client "web fetch" (operation request)
  ensure "web fetch returned no content" (maybe False (not . Text.null . Text.strip) content)
  pure "decoded fetched content"

recommend :: Settings -> Client.Client -> Check Text
recommend _ client = do
  result <- replyValue <$> single client "GET /api/experimental/model-recommendations" prepareModelRecommendations
  pure ("decoded " <> shown (length (recommendations result)) <> " recommendations")
