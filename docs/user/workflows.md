# Workflow capabilities

Run `ollama-demo list` (or `stack run ollama-demo -- list` in a checkout)
to see the [workflow registry](../../src/Demo/Workflows.hs) in execution order.
The [target filter](README.md#list-workflows) shows which workflows support a service,
including those that require an opt-in or explicit selection.
The table gives the inputs, effects and evidence behind each listed workflow.

## Select a workflow

- **Local** is the default target for `run` and uses the configured Ollama server.
  Start a compatible server. For workflows that use an installed model,
  prepare a locally backed model with the required capability. `pull` can
  install a new tag with `--pull-model`. Local inference can load a runner
  and use CPU, GPU and memory.
  See the [local setup and deadlines](README.md#local-ollama).
- **Cloud** means `--target cloud`, direct to Ollama Cloud. **Key** means
  `OLLAMA_API_KEY` for the Cloud account. **Cost** means `--allow-cloud-cost`
  and permission to consume quota or incur charges. **Account** means a
  signed-in configured server and `--allow-server-account`. See
  [Cloud setup](README.md#ollama-cloud).
- `run WORKFLOW` selects the exact identifier. An unknown name, incompatible
  target or missing opt-in fails. `run all` (also plain `run`) considers the
  registry in order, skips incompatible, opted-out and explicit-selection-only
  checks, and continues after failures. An eligible check with a missing
  required model, key or other input fails.
- **PASS** means the workflow's assertions passed. **FAIL** means selection,
  a prerequisite, a request or an assertion failed. **SKIP** means a bulk
  run excluded the workflow for the stated reason. Exit status is 0 when
  at least one check passes and none fail, and 1 when any fails or all are
  skipped. Ctrl-C exits 130. The streaming callback's deliberate stop with
  retained text is a workflow assertion and can contribute to a PASS.

## What each workflow checks

The offline column identifies the relevant [Demo fixtures][demo] or
the pinned [Client endpoint inventory][client]. Client entries establish
request and response contracts at the library boundary. Demo fixtures
use controlled replies and exercise selection, workflow assertions or
CLI reporting. The live column records outcomes from the dated
replacement-archive receipts below.

| Workflow | Target | Required inputs and prerequisites | Effects | Offline evidence | Live receipt |
| --- | --- | --- | --- | --- | --- |
| `readiness` | Local | Running server with readiness, version and status routes | Reads status and issues HEAD probes | Client: status/version decoding and HEAD replies | [Local][local] |
| `catalogue` | Local, Cloud | Public catalogue on chosen target, anonymous on Cloud | Reads three projections of model metadata | Client: portable, native and discovery replies and public Cloud routing | [Local][local], [Cloud][cloud] |
| `show` | Local | `--model`, installed locally | Reads the modelfile and discovery description | [Models][models]: qualified local selector and both Show requests | [Local][local] |
| `running` | Local | Running server with `/api/ps` | Reads portable and native inventories | Client: both reply projections | [Local][local] |
| `residency` | Local | `--model` supporting Generate keep-alive, `--allow-residency`, initially empty `/api/ps` | Loads a runner for up to one minute, then requests unload and checks absence while time remains after Ctrl-C | Models: cold transition, occupied inventory rejection and interrupted cleanup | [Local][local]: load and unload, with [observed inventory][earlier-local] |
| `chat` | Local, Cloud | `--model` with Chat support. Cloud needs Key and Cost | Sends a short prompt and checks for complete, nonblank text | [Inference][inference]: CLI success and HTTP 404, plus truncation and local-source checks | [Local][local], [Cloud][cloud] |
| `generate` | Local, Cloud | `--model` with Generate support. Cloud needs Key and Cost | Sends a short prompt and checks for complete, nonblank text | Inference: single completion, truncation and local-source checks | [Local][local], [Cloud][cloud] |
| `native-inference` | Local | `--model` with Chat and Generate support. Optional `--runner` with verified local backing | Runs single and streamed Chat and Generate. Reports context token count when supplied for single Generate | Inference: all four request shapes, runner discovery and truncated output | [Local][local]: `ggml` |
| `structured` | Local | `--model` supporting schema-constrained Chat and Generate | Sends a derived schema and checks a typed string and integer on each route | Inference: both requests carry the schema, valid output decodes and malformed content fails independently | [Local][local] |
| `streaming` | Local, Cloud | `--model` supporting streamed Chat and Generate. Cloud needs Key and Cost | Completes Chat and Generate, then stops a separate Chat stream via callback after text arrives | Inference: ordered deltas, terminal record, partial output on callback stop and EOF failure | [Local][local], [Cloud][cloud] |
| `thinking` | Local, Cloud | `--thinking-model` that emits thinking and answer text within the token budget. Cloud needs Key and Cost | Requests thinking, displays quoted deltas and checks completion | Inference: collector separates and retains thinking and answer deltas | [Local][local], [Cloud][cloud] |
| `stream-tools` | Local, Cloud | `--tool-model` (falls back to `--model`) supporting streamed tools. Cloud needs Key and Cost | Submits an AAPL lookup tool schema and checks a decoded call in the stream | Inference: captures the tool prompt and accepts the expected structured ticker call | [Local][local], [Cloud][cloud] |
| `tool-loop` | Local | `--tool-model` (falls back to `--model`) supporting tools. Optional `--max-turns` (default 4, range 2–20) | Sends tool history and in-process AAPL fixture results back to the model. Separate exchanges probe failure and turn exhaustion | [Exchange][exchange] and Inference: IDs and ordered history, exact CIK, handler failure and turn bounds | [Local][local]: exact CIK and [failure-path probes](../verification.md#demo-36-candidate-results) |
| `embeddings` | Local | `--embed-model` supporting text embeddings | Checks two text vectors, a local empty batch and a legacy single-input vector | [Services][services]: vector cardinality failure, continued empty and legacy probes, and HTTP 401 failure | [Local][local]: `all-minilm:latest` |
| `embed-runner` | Local | `--embed-model` with text embedding support and required `--runner` with verified local backing | Sends a two-input batch to the selected runner | Services: runner verification before dispatch and vector decoding | [Local][local]: `all-minilm:latest` with `ggml` |
| `decision` | Local, Cloud | `--decision-model` supporting System One. Cloud needs Key and Cost | Sends a fixed yes/no question and checks a typed probability. Local also checks the native reply | Client: portable local/Cloud and native local typed probability | [Local][local]: `tev1:latest`. [Cloud][cloud]: `clef:27b` |
| `pull` | Local | `--pull-model` accessible from server, writable model store, `--allow-mutations`. Optional `--runner` | Installs or refreshes a tag in single and streamed modes, checking catalogue presence after each | Models: selector normalization and separate post-transfer catalogue checks | [Local][local]: both modes with `smollm2:135m` on a disposable store |
| `scratch-models` | Local | Installed `--model`, writable catalogue and client temporary directory, `--allow-mutations` | Creates random temporary tags via Copy and both Create modes, deletes them and checks absence. Cleanup can fail | Models: interrupted cleanup, failed Delete, late Copy and scratch directory failure | [Local][local]: scratch tags removed on the disposable server |
| `blobs` | Local | Writable model store, `--allow-mutations` | Verifies digest, uploads fixed bytes and leaves the blob in the store. A later run can reuse it | Client: HEAD and digest-verified upload with controlled bytes | [Local][local]: upload, with [reuse observed earlier](../verification.md#demo-36-candidate-results) |
| `push` | Local | `--push-model` installed locally, writable registry namespace and `--allow-push` | Can publish or overwrite the remote tag via both modes | Models: exact registry identity and preflight before each mode | Skipped locally: writable registry and publication permission required |
| `usage` | Local, Cloud | Local Account or Cloud Key | Reads current account usage for the last seven days | Services: source range and scope validation. Client: both targets | [Cloud][cloud]. Local skipped: signed-in server needed |
| `balance` | Local, Cloud | Local Account or Cloud Key | Reads balance. A valid reply can report unavailable data | Services: distinguishes missing data from zero. Client: both targets | [Cloud][cloud]. Local skipped: signed-in server needed |
| `me` | Local | Account | Reads typed account details without printing them | Client: signed-in request and typed reply | Skipped locally: signed-in server needed |
| `web-search` | Local, Cloud | Account and Cost locally, Key and Cost on Cloud. Optional `--search-query` | Sends query to provider and checks usable returned hits. Empty results are allowed | Services: usable, empty and placeholder hits. Client: both routes | [Cloud][cloud]. Local skipped: signed-in server and cost opt-in needed |
| `web-fetch` | Local, Cloud | Account and Cost locally, Key and Cost on Cloud. Optional `--fetch-url` | Sends URL to provider and requires nonblank fetched content | Client: configured-server proxy and direct Cloud request and reply | [Cloud][cloud]. Local skipped: signed-in server and cost opt-in needed |
| `recommendations` | Local | Server supporting experimental model recommendations | Reads a typed list, which can be empty | Models: continues to a passing recommendation check after scratch failure. Client: typed entries | [Local][local] |
| `signout` | Local | Explicit selection, disposable Account and `--allow-account-changes` | Ends the server session and checks acknowledgement | Client: signed-in route and acknowledged reply. [Runner][runner]: explicit-selection exclusion | Skipped locally: disposable session and explicit selection needed |
| `disconnect` | Local | Explicit selection, disposable Account, `--allow-account-changes` and encoded `--disconnect-key` | Deprecated sign-out alias. The server ignores the path value and signs out its own session | Client: encoded key path and acknowledged reply. Runner: explicit-selection exclusion | Skipped locally: disposable session and key, plus explicit selection needed |

## Live evidence and release wording

The 2026-12-12 replacement archives used API `9b4e5e9`, Client `f9d6d06`
and Demo `4a3151b`. [Local][local] recorded 20 distinct passes across
Ollama 0.40.17 and a disposable store, using `qwen3:0.6b`,
`all-minilm:latest`, `tev1:latest` and `ggml` where applicable.
[Cloud][cloud] recorded 11 passes, zero failures and 17 skips, with
`gpt-oss:20b` for inference and tools and `clef:27b` for decisions.
The receipts apply to those archives, models and environments. See
[verification](../verification.md#live-verification) for further detail and the
[developer operation map](../developer/coverage.md) for prepared operations.

**Text embeddings were verified with local Ollama using `all-minilm`.
Direct Ollama Cloud embeddings remain unverified.** Both embedding
workflows are local. The [2026-12-12 Cloud probe][probe] found no
recognizable hosted embedding model in the catalogue. The direct
`/api/embed` probe returned HTTP 401 for `all-minilm:latest` while a Chat
control with the same credential returned HTTP 200. This is the
[announcement wording recorded for release][announcement].

[demo]: ../../test/Demo/
[models]: ../../test/Demo/ModelsSpec.hs
[inference]: ../../test/Demo/InferenceSpec.hs
[exchange]: ../../test/Demo/ExchangeSpec.hs
[services]: ../../test/Demo/ServicesSpec.hs
[runner]: ../../test/Demo/RunnerSpec.hs
[client]: https://github.com/black-belt-badger/ollama-client/blob/5ae4cdf13c9db6b8bcf633b700b58c2f6c2d4728/test/InventoryCases.hs
[local]: https://github.com/black-belt-badger/ollama-demo/issues/55#issuecomment-7649056028
[cloud]: https://github.com/black-belt-badger/ollama-demo/issues/55#issuecomment-7649071644
[earlier-local]: https://github.com/black-belt-badger/ollama-demo/issues/49#issuecomment-7634435147
[probe]: https://github.com/black-belt-badger/ollama-demo/issues/50#issuecomment-7651491641
[announcement]: https://github.com/black-belt-badger/ollama-demo/issues/50#issuecomment-7651599483
