# Ollama Demo architecture

## System context

The CLI user selects a workflow and a target. Ollama Demo runs the checks
against the configured local server by default, or directly against Ollama
Cloud with `--target cloud`. The [CLI guide](../../user/README.md) lists the
options and prerequisites.

![C4 system context showing the CLI user running Ollama Demo against either a local Ollama server or Ollama Cloud](context.svg)

[Editable context diagram](context.puml)

## Inside the executable

[`Main`](../../../app/Main.hs) parses arguments, configures the Client and
prints outcomes. The executable and Hspec suite both depend on the private
`demo-workflows` sublibrary. [`Demo.Workflows`](../../../src/Demo/Workflows.hs)
registers workflows and [`Demo.Runner`](../../../src/Demo/Runner.hs) checks
eligibility before dispatch. [`Demo.Inference`](../../../src/Demo/Inference.hs) supplies inputs,
collects stream output and asserts workflow-specific results. The Client
executes requests and manages streaming callbacks. The API supplies typed
contracts and pairs each prepared request with its response decoder.

![C4 components showing Main, workflow selection, inference assertions, Client execution and API contracts within the executable](components.svg)

[Editable component diagram](components.puml)

See the pinned [Ollama Client architecture](https://github.com/black-belt-badger/ollama-client/blob/5ae4cdf13c9db6b8bcf633b700b58c2f6c2d4728/docs/developer/architecture/README.md)
and [Ollama API architecture](https://github.com/black-belt-badger/ollama-api/blob/fb718dbacd25f9a1ae3507c7bc15da5aafd61962/docs/developer/architecture/README.md)
for library internals. The [coverage table](../coverage.md) maps registered
workflows to their targets and prepared operations. Model discovery and scratch
cleanup belong to [`Demo.Models`](../../../src/Demo/Models.hs).
[`Demo.Services`](../../../src/Demo/Services.hs) checks embeddings, decisions,
web and account replies. [`Demo.Exchange`](../../../src/Demo/Exchange.hs)
handles the bounded tool conversation.
The [release verifier](../../verification.md#source-distribution-verification)
checks the committed source, archive contents and installed CLI.

The ticker handler reads `ticker` from a decoded view of the validated
argument bytes. Demo shares byte extraction with tool display. The assistant message replays the original `CheckedObject`, which
preserves the argument's spacing and key order.

## Streaming workflow

`run streaming --model MODEL` selects `Demo.Inference.streaming`.
For `ConfiguredServer`, `Demo.Runner.localModel` checks the local catalogue
with `prepareTagsDiscovery` before dispatch, and `localInferenceModel` binds
the inference requests to the `:local` source. The direct `OllamaCloud`
path requires `--allow-cloud-cost` and `OLLAMA_API_KEY` and uses the supplied
model selector.

![Sequence of completed Chat and Generate streams and a separate Chat stream stopped by its progress callback, followed by the CLI outcome and summary](streaming.svg)

[Full-size streaming diagram](streaming.svg) · [Editable streaming sequence](streaming.puml)

The display workflows retain text, thinking and tool-call deltas in arrival
order, including the terminal record. Native Chat completion tracks whether
any nonblank answer text arrived. On the separate Chat stop probe, `collectChat`
saves the progress fragment before returning `Stop` on the first fragment
with nonblank answer text. Client returns `Right Stopped` and discards buffered
records. Client reports `Completed` or `Stopped` after response and
connection release. EOF without a terminal record after `Continue`
is `IncompleteStream`. The Demo checks that partial text was retained. A terminal reply
before the callback can stop the probe fails that check.

`Demo.Runner.independently` runs all three checks and combines their errors.
The CLI prints one `PASS streaming` or `FAIL streaming` for the workflow.
When a run finishes, `Main` prints the total passes, failures and skips. The
exit status is 0 if at least one workflow passed and none failed, or 1
otherwise. Selection can report a skip under `run all`, for example when
Cloud cost opt-in is missing. For a named workflow that exclusion is a
failure. Ctrl-C interrupts the CLI and exits 130. Interruption and cleanup
messages have a half-second write budget each.

For [opted-in local model checks](../../user/README.md#local-ollama), the
POSIX handler starts one monotonic ten-second deadline before sending
`UserInterrupt`. Delivery can wait while `finishStep` joins a worker.
The worker stays unmasked so Client deadlines can still fire. The first
interrupt starts a warning at 9.25 seconds if the CLI is still running.
A separate thread calls `exitImmediately` at 9.85 seconds, reserving 150 ms
for scheduling and exit. It never waits for output or finalizers. A forced
exit can leave the remote outcome unknown. The timer depends on the OS
and runtime scheduling the process.

## Regenerate the diagrams

Use Java, Graphviz `dot` and the [PlantUML 1.2025.10 release JAR](https://github.com/plantuml/plantuml/releases/tag/v1.2025.10).
The context and component sources use the C4-PlantUML library bundled in the
jar. Rendering runs locally. The checked-in SVGs were generated with Java 21,
Graphviz 2.42.4 and DejaVu Sans.

From the repository root, set `PLANTUML_JAR` to the jar's path and run the
following commands.

```bash
java -Djava.awt.headless=true -jar "$PLANTUML_JAR" \
  -charset UTF-8 -failfast2 -nometadata -tsvg docs/developer/architecture/*.puml
bash ci/check-doc-links.sh
```

Review each SVG and commit it alongside its `.puml` source. The
[offline verifier](../../verification.md#source-distribution-verification)
checks that both source archives include the diagrams and that the packaged
relative links resolve.
