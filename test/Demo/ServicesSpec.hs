{-# LANGUAGE OverloadedStrings #-}

module Demo.ServicesSpec (spec) where

import Control.Monad (forM_)
import Control.Monad.Except (runExceptT)
import qualified Data.ByteString.Char8 as BS
import qualified Data.Text as Text
import Demo.Fixture
import Demo.Runner (Settings(runnerName, searchQuery))
import qualified Demo.Runner as Runner
import Demo.Services
import Test.Hspec

spec :: Spec
spec = describe "embedding and account workflows" $ do
  it "checks the deprecated sign-out alias acknowledgement on a disposable fixture" $ do
    let disposable = localSettings { Runner.disconnectKey = Just "Zml4dHVyZQ" }
    (result, requests) <- withAccountReplies ["null"] (runExceptT . disconnect disposable)
    result `shouldBe` Right "server acknowledged the sign-out alias"
    map requestLine requests `shouldBe` ["DELETE /api/user/keys/Zml4dHVyZQ HTTP/1.1"]

  it "surfaces typed modern embedding failures and still checks the empty batch and legacy vector" $ do
    let invalid =
          [ ("{\"embeddings\":[[1]]}", "EmbeddingCardinality 2 1")
          , ("{\"embeddings\":[[1],[]]}", "EmptyEmbeddingVector 1")
          ]
    forM_ invalid $ \(body, reason) -> do
      (result, requests) <- withReplies [catalogue, body, "{\"embeddings\":[]}", "{\"embedding\":[1]}"]
        (runExceptT . embeddings settings)
      result `shouldSatisfy` either (Text.isInfixOf reason) (const False)
      map requestLine requests `shouldBe`
        [tagsRoute, embedRoute, embedRoute, "POST /api/embeddings HTTP/1.1"]
    (legacy, _) <- withReplies [catalogue, vectors, "{\"embeddings\":[]}", "{\"embedding\":[]}"]
      (runExceptT . embeddings settings)
    legacy `shouldBe` Left "legacy embedding vector is empty"
  it "checks runner backing before embeddings and relies on the prepared decoder for vectors" $ do
    let remote = "selected runner is remote or has ambiguous backing; use a local runner"
        ambiguous = "runner discovery returned no usable model description"
    forM_ [("{\"remote_host\":\"https://ollama.com\"}", remote), ("{\"remote_model\":7}", remote), ("{}", ambiguous)] $
      \(description, reason) -> do
        (result, requests) <- withReplies [catalogue, description] (runExceptT . embedWithRunner settings)
        result `shouldBe` Left reason
        map requestLine requests `shouldBe` [tagsRoute, showRoute]
    let local = "{\"details\":{\"format\":\"gguf\"}}"
    (good, requests) <- withReplies [catalogue, local, vectors] (runExceptT . embedWithRunner settings)
    good `shouldBe` Right "runner-selected embedding returned two vectors"
    map requestLine requests `shouldBe` [tagsRoute, showRoute, embedRoute]
    forM_ (drop 1 requests) $ \request ->
      requestBody request `shouldSatisfy` BS.isInfixOf "\"runner\":\"ggml\""
    (bad, _) <- withReplies [catalogue, local, "{\"embeddings\":[[1],[]]}"] (runExceptT . embedWithRunner settings)
    bad `shouldSatisfy` either (Text.isInfixOf "EmptyEmbeddingVector 1") (const False)
  it "surfaces an actual embedding HTTP 401 as a failure" $ do
    let reply request = pure $ if requestLine request == embedRoute
          then (401, "{\"error\":\"unauthorized\"}")
          else if requestLine request == tagsRoute
            then (200, catalogue)
            else (200, "{\"embedding\":[1]}")
    (result, _) <- withServer reply $ \origin ->
      withClientAt origin (runExceptT . embeddings settings)
    result `shouldSatisfy` either (Text.isInfixOf "UnexpectedStatus 401") (const False)
  it "distinguishes missing balance data from an actual zero balance" $ do
    forM_ [("{}", False), ("{\"included\":{\"session\":{}},\"purchased\":{}}", False),
           ("{\"purchased\":{\"balance_usd\":0}}", True),
           ("{\"included\":{\"weekly\":{\"remaining_percent\":0}}}", True)] $
      \(body, available) -> do
        (result, _) <- withAccountReplies [body] (runExceptT . balance localSettings)
        result `shouldBe` Right (if available then "decoded account balance data" else "account balance unavailable in reply")
  it "rejects placeholder search hits and accepts usable partial hits and empty lists" $ do
    let search = runExceptT . webSearch (localSettings { searchQuery = "fixture" })
    forM_ [("{\"results\":[]}", Right "decoded 0 usable search results"),
           ("{\"results\":[{\"title\":\"hit\"}]}", Right "decoded 1 usable search results"),
           ("{\"results\":[{}]}", Left "web search returned an empty result entry"),
           ("{\"results\":[{\"title\":\"hit\"},{\"url\":\" \"}]}", Left "web search returned an empty result entry")] $
      \(body, expected) -> do
        (result, _) <- withAccountReplies [body] search
        result `shouldBe` expected
  it "surfaces typed failures when a usage reply changes the requested range or scope" $ do
    let reply range scope = "{\"range\":\"" <> range <> "\",\"scope\":\"" <> scope <> "\",\"granularity\":\"day\","
          <> "\"from\":\"2026-01-01T00:00:00Z\",\"until\":\"2026-01-08T12:00:00Z\","
          <> "\"totals\":{\"request_count\":0},\"buckets\":[" <> BS.intercalate "," (map bucket [1..8]) <> "]}"
        day n = "2026-01-0" <> BS.pack (show (n :: Int)) <> "T00:00:00Z"
        bucket n = "{\"from\":\"" <> day n <> "\",\"until\":\""
          <> (if n == 8 then "2026-01-08T12:00:00Z\",\"partial\":true" else day (n + 1) <> "\"")
          <> ",\"request_count\":0}"
    (good, requests) <- withAccountReplies [reply "7d" "self"] (runExceptT . usage localSettings)
    good `shouldBe` Right "decoded account usage for the requested range and scope"
    map requestLine requests `shouldBe` ["GET /api/usage?range=7d&scope=self HTTP/1.1"]
    forM_ [reply "7d" "team", reply "30d" "self"] $ \body -> do
      (bad, _) <- withAccountReplies [body] (runExceptT . usage localSettings)
      bad `shouldSatisfy` either (Text.isInfixOf "ProtocolFailed MalformedResponse") (const False)
  where
    settings = localSettings { Runner.embeddingModel = Just "fixture", runnerName = Just "ggml" }
    catalogue = "{\"models\":[{\"name\":\"fixture:latest\"}]}"
    vectors = "{\"embeddings\":[[1],[2]]}"
    tagsRoute = "GET /api/tags HTTP/1.1"
    embedRoute = "POST /api/embed HTTP/1.1"
    showRoute = "POST /api/show HTTP/1.1"
