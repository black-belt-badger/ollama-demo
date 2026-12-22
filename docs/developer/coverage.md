# Integration coverage

The [Stack plan](../../stack.yaml) pins [API
`0407103`](https://github.com/black-belt-badger/ollama-api/tree/04071035e1507f3568d776a8a88eb8ca30dff714)
and [Client
`f04752b`](https://github.com/black-belt-badger/ollama-client/tree/f04752b38fce45ad5f0b64bf877ca040028452ec).
This table follows the pinned Client's [46-builder, 57-destination-pair
inventory](https://github.com/black-belt-badger/ollama-client/blob/f04752b38fce45ad5f0b64bf877ca040028452ec/test/InventoryCases.hs).
Every entry executes through `Ollama.Native.Client`. See the
[workflow capability table](../user/workflows.md) for per-workflow target,
flag, effect and evidence details, and [verification](../verification.md)
for the dated receipts and checkout checks.

| Endpoint and public prepared operations | Workflow | Target and prerequisites | Assertion |
| --- | --- | --- | --- |
| GET and HEAD `/` (`prepareRoot`, `prepareRootHead`), GET and HEAD `/api/version` (`prepareVersion`, `prepareVersionHead`), HEAD `/api/tags` (`prepareTagsHead`), GET `/api/status` (`prepareStatus`) | `readiness` | Local server | Readiness text and version, decoded cloud status, successful empty HEAD bodies |
| GET `/api/tags` (`prepareTags`, `prepareNativeTags`, `prepareTagsDiscovery`) | `catalogue` | Local or public Cloud, anonymous | All three catalogue projections decode |
| POST `/api/show` (`prepareShow`, `prepareShowDiscovery`) | `show`, `native-inference`, `embed-runner` | Local model. Native inference and runner embedding check the manifest selected with `--runner` | Selected model's modelfile and discovery fields. Selected runners must provide a usable description with no remote backing markers |
| GET `/api/ps` (`preparePS`, `prepareNativePS`) | `running`, `residency` | Local. Residency requires an empty initial inventory, a completion `--model` and `--allow-residency` | Both projections decode. Before/load/unload observations report resident size and VRAM in bytes and context in tokens when supplied |
| POST `/api/chat` and `/api/generate` (`prepareChat`, `prepareGenerate`) | `chat`, `generate`, `residency` (Generate only) | Local or Cloud with `--model`. Cloud inference requires `OLLAMA_API_KEY` and `--allow-cloud-cost`. Residency is local | Nonempty complete text or the residency transition requested by keep-alive |
| POST `/api/chat` and `/api/generate` (`prepareChatStream`, `prepareGenerateStream`) | `streaming`, `thinking`, `stream-tools` | Local or opted-in authenticated Cloud. Completion model, `--thinking-model` or `--tool-model` with the required capability | Ordered text, thinking and tool-call deltas, terminal completion, and callback stop with retained partial text |
| POST `/api/chat` (`prepareChat`) | `tool-loop` | Local `--tool-model` (falls back to `--model`), optional `--max-turns`. In-process AAPL fixture | Ordered multi-turn history, returned IDs or unique application IDs, exact CIK digits after a tool call, handler error and turn exhaustion |
| POST `/api/chat` and `/api/generate` (`prepareNativeChat`, `prepareNativeChatStream`, `prepareNativeGenerate`, `prepareNativeGenerateStream`) | `native-inference` | Local `--model`, optional `--runner` | Native envelopes, complete text in both modes and available Generate context metadata |
| POST `/api/chat` and `/api/generate` (`runStructuredChat`, `runStructuredGenerate`) | `structured` | Local `--model` with schema support | Request uses the schema derived from a Haskell codec. Reply decodes to a required string and integer through the codec |
| POST `/api/embed` (`prepareEmbed`) | `embeddings` | Local with `--embed-model`, including an empty-batch probe | Two nonempty vectors for two inputs. Zero for the empty batch |
| POST `/api/embed` (`prepareEmbedWithRunner`), POST `/api/embeddings` (`prepareLegacyEmbeddings`) | `embed-runner`, `embeddings` | Local `--embed-model`. Runner selection also requires `--runner` | Cardinality and nonempty vectors, including legacy scalar output |
| POST `/v1/systemone` (`prepareSystemOne`, `prepareNativeSystemOne`) | `decision` | Local or opted-in authenticated Cloud with `--decision-model`. Native variant uses the local model’s default runner | Named typed probability for a submitted yes/no question |
| POST `/api/pull` (`preparePull`, `preparePullStream`) | `pull` | Local registry access, `--pull-model` and `--allow-mutations` | Each mode reports terminal success and a fresh catalogue contains the normalized tag, which may have been present before the pull |
| POST `/api/push` (`preparePush`, `preparePushStream`) | `push` | Local model and writable remote namespace, `--push-model` and `--allow-push` | A fresh catalogue confirms the model before each mode, and both modes report terminal success |
| POST `/api/create` (`prepareCreate`, `prepareCreateStream`), POST `/api/copy` (`prepareCopy`), DELETE `/api/delete` (`prepareDelete`) | `scratch-models` | Local installed `--model`, writable catalogue and temporary directory, and `--allow-mutations` | Newly named copies and creations appear, then disappear after deleting them |
| HEAD and POST `/api/blobs/{digest}` (`prepareBlobHead`, `prepareBlobUpload`) | `blobs` | Local writable store and `--allow-mutations` | Client verifies the payload digest, decodes upload status, and HEAD confirms presence |
| GET `/api/usage` (`prepareUsage`), GET `/api/balance` (`prepareBalance`) | `usage`, `balance` | Signed-in local server with `--allow-server-account`, or Cloud with `OLLAMA_API_KEY` | Typed usage for the requested range and scope, and balance data availability |
| POST `/api/me` (`prepareMe`) | `me` | Local signed-in server and `--allow-server-account` | Typed account details without printing personal data |
| POST `/api/signout` (`prepareSignout`), DELETE `/api/user/keys/{key}` (`prepareDisconnect`) | `signout`, `disconnect` | Local disposable signed-in session, explicit selection and both account flags. Disconnect requires `--disconnect-key` | Decoded session acknowledgement |
| POST `/api/web_search`, `/api/web_fetch` (`prepareWebSearch`, `prepareWebFetch`); POST `/api/experimental/web_search`, `/api/experimental/web_fetch` (`prepareWebSearchExperimental`, `prepareWebFetchExperimental`) | `web-search`, `web-fetch` | `--allow-cloud-cost` and either local signed-in server with `--allow-server-account` or Cloud with `OLLAMA_API_KEY`. Optional `--search-query` and `--fetch-url` | Search hits contain some nonblank result data, an empty hit list is valid, and fetched content is nonempty |
| GET `/api/experimental/model-recommendations` (`prepareModelRecommendations`) | `recommendations` | Local server implementing the experimental endpoint | Typed recommendation list, which can be empty |

## Scope of verification

- Text embeddings were verified with local Ollama using `all-minilm`.
  Direct Ollama Cloud embeddings remain unverified. The API and Client expose a
  portable text request for direct Cloud, whose provider behavior remains
  unverified. Local empty-batch, runner-selected and legacy embedding
  checks are outside that Cloud scope.
  [Release verification gap](../verification.md#cloud-embeddings)

- Ollama documents structured output on configured servers. Direct Cloud
  currently lacks this capability. Cloud also lacks the configured server's
  management and experimental proxy routes. [Structured outputs](https://docs.ollama.com/capabilities/structured-outputs)
- Live cases choose representative single, streaming, native and portable
  forms. Media inputs, suffix generation, model-specific logprobs, raw
  templates, deprecated context replay, alternative decision question/media
  forms, show-all-manifests and non-default account scopes require additional
  model profiles, source media or account privileges. Their codec branches
  belong to the pinned libraries' offline cases. [API compatibility guide](https://github.com/black-belt-badger/ollama-api/blob/04071035e1507f3568d776a8a88eb8ca30dff714/docs/developer/architecture/ollama-server-compatibility.md)
- The Demo uploads fixed bytes. Staged file uploads, wrong digests, redirect,
  transport retry, timeouts, framing limits, and callback exceptions use
  controlled peers and sources in Client CI. Demo additionally exercises
  terminal-delta ordering, callback stop, premature EOF, typed decode failure
  and raw tool history against loopback fixtures. [Client tests](https://github.com/black-belt-badger/ollama-client/tree/f04752b38fce45ad5f0b64bf877ca040028452ec/test)
- Tool-calling models may omit IDs. The Demo preserves supplied IDs and
  supplies its own for absent IDs. Tool results carry both name and ID.
  The live stream displays decoded tool names, arguments and available IDs.
  The in-process lookup handles the arguments. [Ollama tool calling](https://docs.ollama.com/capabilities/tool-calling)
