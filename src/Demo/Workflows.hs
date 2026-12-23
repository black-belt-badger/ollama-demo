{-# LANGUAGE OverloadedStrings #-}

-- | The workflow catalogue used by the Ollama Demo CLI.
module Demo.Workflows (workflows) where

import Data.Text (Text)
import qualified Demo.Inference as Inference
import qualified Demo.Models as Models
import Demo.Runner
import qualified Demo.Services as Services
import qualified Ollama.Native.Client as Client

-- | List all Demo workflows in CLI order with their supported targets,
-- prerequisites and opt-ins.
workflows :: [Workflow]
workflows =
  [ local "readiness" "running Ollama server" Models.readiness
  , both "catalogue" "public model catalogue" Models.catalogue
  , local "show" "--model installed locally" Models.inspectModel
  , local "running" "running Ollama server" Models.running
  , transfer "residency" Residency "--model supporting Generate keep-alive; /api/ps initially empty" Models.residency
  , inference "chat" "--model with Chat support" Inference.chat
  , inference "generate" "--model with Generate support" Inference.generate
  , local "native-inference" "--model supporting Chat and Generate; optional --runner" Inference.nativeInference
  , local "structured" "--model with schema-constrained output support" Inference.structured
  , inference "streaming" "--model supporting Chat and Generate streams (#6)" Inference.streaming
  , inference "thinking" "--thinking-model emitting thinking and answer text (#6)" Inference.thinking
  , inference "stream-tools" "--tool-model (or --model) supporting streamed tools (#6)" Inference.streamTools
  , local "tool-loop" "--tool-model (or --model) supporting tools; optional --max-turns (default 4)" Inference.toolkit
  , local "embeddings" "--embed-model supporting text embeddings" Services.embeddings
  , local "embed-runner" "--embed-model supporting text embeddings and local --runner" Services.embedWithRunner
  , inference "decision" "--decision-model supporting System One" Services.decision
  , transfer "pull" Mutation "--pull-model from an accessible registry; optional --runner" Models.pull
  , transfer "scratch-models" Mutation "--model installed locally; writable model store and temporary directory" Models.scratch
  , transfer "blobs" Mutation "writable model store; retains the uploaded blob" Models.blobs
  , transfer "push" Push "--push-model installed locally in a writable registry namespace" Models.push
  , accountBoth "usage" Services.usage
  , accountBoth "balance" Services.balance
  , (local "me" "configured server signed in" Services.account)
      { neededPermissions = const [ServerAccount] }
  , web "web-search" "account with web access; optional --search-query" Services.webSearch
  , web "web-fetch" "account with web access; optional --fetch-url" Services.webFetch
  , local "recommendations" "configured server supporting model recommendations" Services.recommend
  , accountChange "signout" "disposable signed-in server session" Services.signout
  , accountChange "disconnect" "deprecated sign-out alias; server ignores --disconnect-key and signs out its own disposable session" Services.disconnect
  ]

type Scenario = Settings -> Client.Client -> Check Text

local :: Text -> Text -> Scenario -> Workflow
local name requirements action = Workflow name [Local] requirements (const []) False False action

both :: Text -> Text -> Scenario -> Workflow
both name requirements action = Workflow name [Local, Cloud] requirements (const []) False False action

inference :: Text -> Text -> Scenario -> Workflow
inference name requirements action = (both name requirements action)
  { neededPermissions = \selected -> [CloudCost | selected == Cloud], cloudKeyRequired = True }

transfer :: Text -> Permission -> Text -> Scenario -> Workflow
transfer name permission requirements action = (local name requirements action)
  { neededPermissions = const [permission] }

accountBoth :: Text -> Scenario -> Workflow
accountBoth name action = (both name "signed-in account on the configured server or direct Cloud" action)
  { neededPermissions = \selected -> [ServerAccount | selected == Local], cloudKeyRequired = True }

web :: Text -> Text -> Scenario -> Workflow
web name requirements action = (inference name requirements action)
  { neededPermissions = \selected -> CloudCost : [ServerAccount | selected == Local] }

accountChange :: Text -> Text -> Scenario -> Workflow
accountChange name requirements action = (local name requirements action)
  { neededPermissions = const [ServerAccount, AccountChange], namedOnly = True }
