# Run Ollama Demo

New to the three Haskell packages? Start with the
[Chat walkthrough](chat-walkthrough.md) for checkout and installed commands
and an explanation of how API, Client and Demo fit together.

Follow the [installation steps](chat-walkthrough.md#install-and-run-the-cli)
to put `ollama-demo` on PATH. The executable verifies real Ollama
installations and reports `PASS`, `FAIL` or `SKIP` for each selected workflow.

```bash
ollama-demo --help
ollama-demo list
ollama-demo run --help
```

## List workflows

Plain `list` shows every workflow. With the CLI built from this checkout,
filter by the service you plan to use. The published
[`0.1.0.0`](https://hackage.haskell.org/package/ollama-demo-0.1.0.0)
supports only the unfiltered list.

```bash
ollama-demo list --target local
ollama-demo list --target cloud
```

Listing works offline without a server or API key. The filter keeps the
catalogue order and full descriptions, including opt-ins for each supported
target. For example, both lists include `chat`, while only the local list
includes `embeddings`. Use lowercase `local` or `cloud`. An unknown target
prints an error and exits with status 1.

Use the [workflow table](workflows.md) to choose inputs and opt-ins and see
what tests and live runs establish. It explains
[selection, outcomes and exit codes](workflows.md#select-a-workflow).

## Local Ollama

Start Ollama and choose installed models with the capabilities shown by
`list`. The default origin is `http://127.0.0.1:11434`. Use `--endpoint`
for another HTTPS origin or numeric loopback HTTP address. The example
uses Ollama 0.40.17 or later with the `ggml` runner. Run residency on a
dedicated or otherwise idle server. Residency requires `--allow-residency`
and an empty initial `/api/ps` inventory. Different model tags can share
a resident runner.

Local Chat and Generate requests require local model backing at dispatch.
In local model workflows, `qwen3:local` selects `qwen3:latest` and
`qwen3:0.6b:local` selects `qwen3:0.6b`. These workflows use the verified
registry, namespace, model name and tag. A model name can end in `-cloud`
when its tag and backing are local. If a local catalogue name can also
resolve as a manifest digest, use a distinct tag. Fully qualified registry
selectors can include a scheme such as `https://`. Catalogue checks treat
`ollama.com` and `registry.ollama.ai` as the same public registry. Pull and
Push send the supplied selector. For `--push-model`, `:local` is a literal
registry tag.
`native-inference` and `embed-runner` also check the selected manifest when
you supply `--runner`. A remote-backed runner or an inconclusive description
fails before inference. Use the Cloud target and its cost opt-in to test hosted inference.

```bash
ollama pull qwen3:0.6b
ollama pull all-minilm:latest
ollama pull tev1:latest
ollama-demo run all --target local \
  --model qwen3:0.6b --thinking-model qwen3:0.6b \
  --tool-model qwen3:0.6b --embed-model all-minilm:latest \
  --decision-model tev1:latest --runner ggml
```

A cold `tev1:latest` run timed out waiting for response headers during rehearsal.
The named retry below passed. The 480-second setting records that run and
does not guarantee a response time.

```bash
ollama-demo run decision --decision-model tev1:latest --timeout 600 --headers-timeout 480 --idle-timeout 480
```

These example models occupy roughly 5 GB of disk before the server allocates
runtime memory. Choose a smaller subset by naming individual workflows if
storage or memory is limited. The `tool-loop` uses an in-process AAPL
lookup fixture, submits its result to a real model and checks for the exact
CIK digits in the final answer. It requests thinking off to leave the token
budget available for the call and answer. The `streaming`
workflow completes Chat and Generate streams and stops a separate Chat
stream through a callback after receiving text. The completion checks fail if
Ollama reports `done_reason: length` and identify the route and mode. The
callback stop probe succeeds with partial text. `thinking` checks for
separate thinking and answer text. `stream-tools` checks the structured
AAPL lookup in the first streamed reply. The default `--max-turns` is
four Chat calls per normal tool loop.
Use `--timeout`, `--headers-timeout` and `--idle-timeout` to change the
per-call deadlines in seconds.

On POSIX, the first Ctrl-C starts a **single ten-second shutdown budget**
for local `scratch-models --allow-mutations` and `residency --allow-residency`
runs. This also applies throughout a local `run all` with either opt-in.
Further Ctrl-Cs are ignored. The in-flight operation, cleanup, status
checks and messages all share that budget, regardless of `--timeout`.
The CLI exits 130 as soon as shutdown finishes.

If time runs out, the CLI exits 130 even if a request is still in flight.
It tries to warn you before exiting. A blocked or closed stream can lose
messages. The server may finish an operation later. Check the printed
scratch tag or running models before retrying. Exit 130 alone does not
confirm cleanup.

| Opt-in | Effect and prerequisites |
| --- | --- |
| `--allow-residency` | Allows the residency workflow to load a model for up to one minute and request unload when the initial running inventory is empty. After Ctrl-C the CLI waits for a pending load, then attempts unload and checks the inventory while time remains. A load that commits after cleanup expires on its keep-alive timer. |
| `--allow-mutations` | Enables `pull`, `scratch-models` and `blobs`. Supply `--pull-model` for a registry download. Pull checks terminal success and tag presence after each mode. Scratch checks create random temporary tags and attempt to delete them. The CLI prints the tag before dispatch. After Ctrl-C it waits for the current mutation and attempts cleanup while time remains. The digest-verified blob upload retains a small blob. Use a disposable store if you need to avoid leaving changes on the server. |
| `--allow-push` | Enables `push` in single and streaming modes. Supply `--push-model` for an installed tag in a registry namespace you can write to. Both modes can publish or overwrite the remote tag. |
| `--allow-server-account` | Lets the configured server use its own signed-in account for usage, balance, and account details. Web routes also require `--allow-cloud-cost`. |
| `--allow-server-account --allow-account-changes` | Enables a **named** `signout` or `disconnect` run on a disposable signed-in server. Supply the encoded `--disconnect-key` for `disconnect`. The deprecated disconnect route requires the path segment but ignores its value and signs out the configured server’s own session. An all-workflows run always skips them. |

For a scratch copy/create/delete check on a test server, for example:

```bash
ollama-demo run scratch-models --target local \
  --endpoint http://127.0.0.1:18434 --model qwen3:0.6b --allow-mutations
```

## Ollama Cloud

Set `OLLAMA_API_KEY` in the environment for authenticated workflows. The
direct Cloud target uses `https://ollama.com`; `--endpoint` applies to the
local target. Cloud inference and web requests require `--allow-cloud-cost`.
They can consume quota or incur charges. Use models from the provider
catalogue and set separate model flags when capabilities differ.

```bash
ollama-demo run catalogue --target cloud
ollama-demo run chat --target cloud \
  --model gpt-oss:20b --allow-cloud-cost
```

For a broader run, use `run all --target cloud --allow-cloud-cost` with
`--model`, `--thinking-model`, `--tool-model` and `--decision-model` chosen
for the hosted routes. Text embeddings were verified with local Ollama using
`all-minilm`. Direct Ollama Cloud embeddings remain unverified.
[Cloud embeddings verification](../verification.md#cloud-embeddings)

Cloud account routes use the environment key. The public catalogue
works anonymously. The Demo reports account route outcomes without
printing credentials or account details. Use `--search-query` and
`--fetch-url` to change the web probes, which send those inputs to the
provider.

See the [coverage table](../developer/coverage.md) for destination support
and known provider limitations. [Ollama Cloud](https://docs.ollama.com/cloud)
