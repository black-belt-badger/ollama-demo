# From a Chat request to a Demo result

| What you want to do | Package |
| --- | --- |
| Prepare requests and interpret response bytes in your own HTTP stack | [Ollama API manual][api] |
| Make HTTP calls from Haskell with scoped connections, timeouts and typed errors | [Ollama Client manual][client] |
| Run a named integration check and see whether it passed | Ollama Demo |

## Run from a checkout or install the CLI

From the Demo checkout, use Stack 3.11.1. The first build may fetch
GHC 9.10.3 and dependencies from the [locked plan](../../stack.yaml).
The following commands need no Ollama server, models or credentials.

```bash
stack run ollama-demo -- --help
stack run ollama-demo -- run --help
stack run ollama-demo -- list
stack run ollama-demo -- run chat
```

Top-level help describes `list` and `run`. Run help shows the model,
target and opt-in flags. The list includes a line starting with
`chat [local; cloud,`. Running `chat` without `--model` prints `FAIL chat: missing or invalid --model`, followed by
`Summary: 0 passed, 1 failed, 0 skipped`, and exits with status 1 before
making an HTTP request.

To install the locked checkout build and invoke it directly, run:

```bash
stack install ollama-demo --local-bin-path "$PWD/.stack-work/guide-bin"
"$PWD/.stack-work/guide-bin/ollama-demo" list
"$PWD/.stack-work/guide-bin/ollama-demo" run chat
```

Expect the same list and missing-model diagnostic. The absolute executable
path also works from outside the checkout. Once the packages are published,
use `cabal update` and `cabal install ollama-demo-0.1.0.0` with a supported
GHC (9.10.2 or 9.10.3) and Cabal on `PATH`. Then use `ollama-demo list`
from a shell with Cabal's executable directory on `PATH`. The
[package-index verification procedure](../verification.md#release-dependencies-from-the-package-index)
applies after publication.

For the live path, start local Ollama at the default
`http://127.0.0.1:11434` and install a locally backed Chat-capable model.
The [rehearsal receipt][rehearsal] used Ollama 0.40.17 and `qwen3:0.6b`.
`ollama pull qwen3:0.6b` downloads that model into the server's model store.
After it is installed, either entry point runs the same workflow:

```bash
stack run ollama-demo -- run chat --model qwen3:0.6b
"$PWD/.stack-work/guide-bin/ollama-demo" run chat --model qwen3:0.6b
```

On success the command exits with status 0 and prints:

```text
PASS chat: decoded a complete Chat response with text
Summary: 1 passed, 0 failed, 0 skipped
```

## Follow the single Chat call

1. **Demo chooses the model and destination.** [The CLI][main] parses
   `run chat`, builds the Client configuration and enters
   `Ollama.Native.Client.withClient`. The [workflow registry][workflows]
   dispatches `Demo.Inference.chat`. On the local target it checks
   `GET /api/tags` and uses a qualified model name with the `:local`
   source selector. `Demo.Runner.destination` selects `ConfiguredServer`.
2. **API prepares the request.** Demo creates
   `chatInput model [userMessage shortPrompt] options` using
   [`Ollama.Native.Contracts`][contracts]. It supplies a fixed greeting prompt
   and model options. In [`Ollama.Native.Operations`][operations],
   `prepareChat` pairs the head and JSON bytes for `POST /api/chat`
   (`"stream":false`) with the reply rules in a `PreparedSingle ChatFinal`.
   `singleRequest` exposes the head and bytes for a caller who owns transport.
3. **Client executes and API interprets.** [`Demo.Runner.single`][runner]
   calls the public `Ollama.Native.Client.runSingle`. The [Client runtime][runtime]
   reads `singleRequest`, routes the request within the Client scope and
   uses the actual response status with API's `singleResponse`.
   For HTTP 200 it reads the bounded body and calls API's `interpretBody`.
   A valid terminal reply returns `Right ChatFinal` to Demo.
4. **Demo checks the workflow result.** [`Demo.Inference.chat`][inference]
   uses `chatMetrics` to reject token-limit truncation and
   `chatContent (finalMessage reply)` to check for nonblank text.
   The CLI prints the success summary above. These checks do not test for
   a particular greeting.

If Ollama returns HTTP 404 at the Chat route, API's `singleResponse`
rejects the status. Client leaves the response body unread and returns a
`ClientError` whose `failure` is `UnexpectedStatus 404` and whose
`remoteOutcome` is `ReceivedStatus 404`. Demo labels it
`FAIL chat: POST /api/chat: …`; the line includes `UnexpectedStatus 404`,
the summary counts one failure, and the CLI exits with status 1.
Check the selected origin and installed model. A model can disappear or
change backing between catalogue lookup and dispatch.

The [offline Chat tests][fixture] exercise the actual executable against
loopback HTTP for success and this 404 failure. They check the request
route, local source selector and single-response JSON. The nearby
tag-replacement fixture also checks that the qualified request keeps
`:local` if backing changes after discovery. Fixture replies test the
request and reporting path. The [live rehearsal][rehearsal] establishes
that the workflow passed with the recorded local model and server.

## Exposed Demo modules

The [Cabal descriptor](../../ollama-demo.cabal) exposes these modules.
Use API and Client to build Haskell applications. Demo's documented entry
point is the CLI. The modules serve readers of the integration example and
contributors working with the workflow checks. Embedders can import them
today. The maintainer still needs to decide whether to support those imports
at first publication.

| Module | Intended audience and purpose |
| --- | --- |
| [`Demo.Workflows`][workflows] | CLI and catalogue readers looking up workflow names, targets and opt-ins. |
| [`Demo.Runner`][runner] | Workflow authors and embedders using Demo's settings, selection, outcomes and check helpers. |
| [`Demo.Inference`][inference] | Workflow authors studying Chat, Generate, typed output, stream collection and tool calls. |
| [`Demo.Exchange`][exchange] | Readers and testers of the bounded AAPL tool exchange and its failure paths. |
| [`Demo.Models`][models] | Workflow authors working with model discovery, residency, transfers and scratch cleanup. |
| [`Demo.Services`][services] | Workflow authors working with embeddings, decisions, accounts and web routes. |

All six remain importable. Hiding a module, dropping an exported symbol or
changing a public type would affect downstream imports. Review such a
change with the maintainer using a before-and-after caller example before
setting the first release's compatibility baseline.

[api]: https://github.com/black-belt-badger/ollama-api/blob/0e9f2cc1b613c1b806aa20c5392ccca761a56210/docs/user/public-api-guide.md
[client]: https://github.com/black-belt-badger/ollama-client/blob/9aec7c9626ae745797270f5bf19ae5e08d2cb678/docs/user/public-client-guide.md
[contracts]: https://github.com/black-belt-badger/ollama-api/blob/0e9f2cc1b613c1b806aa20c5392ccca761a56210/src/Ollama/Native/Contracts.hs
[operations]: https://github.com/black-belt-badger/ollama-api/blob/0e9f2cc1b613c1b806aa20c5392ccca761a56210/src/Ollama/Native/Operations.hs
[runtime]: https://github.com/black-belt-badger/ollama-client/blob/9aec7c9626ae745797270f5bf19ae5e08d2cb678/src/Ollama/Native/Client/Runtime.hs
[main]: ../../app/Main.hs
[workflows]: ../../src/Demo/Workflows.hs
[runner]: ../../src/Demo/Runner.hs
[inference]: ../../src/Demo/Inference.hs
[exchange]: ../../src/Demo/Exchange.hs
[models]: ../../src/Demo/Models.hs
[services]: ../../src/Demo/Services.hs
[fixture]: ../../test/Demo/InferenceSpec.hs
[rehearsal]: https://github.com/black-belt-badger/ollama-demo/issues/49#issuecomment-7634435147
