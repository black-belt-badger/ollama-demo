# Run Ollama Demo

New to the three Haskell packages? Start with the
[Chat walkthrough](chat-walkthrough.md) for checkout and installed commands
and an explanation of how API, Client and Demo fit together.

Use Stack 3.11.1 from the checkout. The first build may download the locked
compiler and Haskell dependencies. The executable verifies real Ollama
installations and reports `PASS`, `FAIL` or `SKIP` for each selected workflow.

```bash
stack run ollama-demo -- --help
stack run ollama-demo -- list
stack run ollama-demo -- run --help
```

`run WORKFLOW` selects one workflow. `run all` (also `run` with no workflow
name) reports exclusions and continues past independent failures. Missing
prerequisites fail applicable workflows. Selecting an incompatible workflow
or omitting its opt-in flags in a named run fails with a reason. Exit status
is nonzero if any workflow fails or every workflow is skipped. Ctrl-C ends
the run with status 130.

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
stack run ollama-demo -- run all --target local \
  --model qwen3:0.6b --thinking-model qwen3:0.6b \
  --tool-model qwen3:0.6b --embed-model all-minilm:latest \
  --decision-model tev1:latest --runner ggml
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

| Opt-in | Effect and prerequisites |
| --- | --- |
| `--allow-residency` | Allows the residency workflow to load a model for up to one minute and request unload when the initial running inventory is empty. Ctrl-C waits for an in-flight load to reach its reply or deadline, then attempts unload and checks the running inventory before exiting. A load that commits after cleanup expires on its keep-alive timer. |
| `--allow-mutations` | Enables `pull`, `scratch-models` and `blobs`. Supply `--pull-model` for a registry download. Pull checks terminal success and tag presence after each mode. Scratch checks create random temporary tags and attempt to delete them. On Ctrl-C, the CLI waits for any in-flight scratch mutation to finish or reach its deadline, then attempts cleanup within the configured per-call timeouts before exiting. Cleanup errors identify the affected tag, including when a mutation may commit after the cleanup read. The digest-verified blob upload retains a small blob. Use a disposable store if you need to avoid leaving changes on the server. |
| `--allow-push` | Enables `push` in single and streaming modes. Supply `--push-model` for an installed tag in a registry namespace you can write to. Both modes can publish or overwrite the remote tag. |
| `--allow-server-account` | Lets the configured server use its own signed-in account for usage, balance, and account details. Web routes also require `--allow-cloud-cost`. |
| `--allow-server-account --allow-account-changes` | Enables a **named** `signout` or `disconnect` run on a disposable signed-in server. Supply the encoded `--disconnect-key` for `disconnect`. Both routes can end the signed-in session. An all-workflows run always skips them. |

For a scratch copy/create/delete check on a test server, for example:

```bash
stack run ollama-demo -- run scratch-models --target local \
  --endpoint http://127.0.0.1:18434 --model qwen3:0.6b --allow-mutations
```

## Ollama Cloud

Set `OLLAMA_API_KEY` in the environment for authenticated workflows. The
direct Cloud target uses `https://ollama.com`; `--endpoint` applies to the
local target. Cloud inference and web requests require `--allow-cloud-cost`.
They can consume quota or incur charges. Use models from the provider
catalogue and set separate model flags when capabilities differ.

```bash
stack run ollama-demo -- run catalogue --target cloud
stack run ollama-demo -- run chat --target cloud \
  --model gpt-oss:20b --allow-cloud-cost
```

For a broader run, use `run all --target cloud --allow-cloud-cost` with
`--model`, `--thinking-model`, `--tool-model` and `--decision-model` chosen
for the hosted routes. Embedding workflows are local. A named Cloud
embedding run fails as incompatible and a Cloud all-workflows run skips
these checks. Direct Cloud embeddings remain unverified.
[Cloud embeddings verification](../verification.md#cloud-embeddings)

Cloud account routes use the environment key. The public catalogue
works anonymously. The Demo reports account route outcomes without
printing credentials or account details. Use `--search-query` and
`--fetch-url` to change the web probes, which send those inputs to the
provider.

See the [coverage table](../developer/coverage.md) for destination support
and known provider limitations. [Ollama Cloud](https://docs.ollama.com/cloud)
