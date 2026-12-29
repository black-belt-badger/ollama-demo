# From a Chat request to a Demo result

| What you want to do | Package |
| --- | --- |
| Prepare requests and interpret response bytes in your own HTTP stack | [Ollama API manual][api] |
| Make HTTP calls from Haskell with scoped connections, timeouts and typed errors | [Ollama Client manual][client] |
| Run a named integration check and see whether it passed | Ollama Demo |

## Install and run the CLI

To install [the published 0.1.1.0 CLI](https://hackage.haskell.org/package/ollama-demo-0.1.1.0),
use `cabal update` and
`cabal install ollama-demo-0.1.1.0` with a supported GHC (9.10.2 or
9.10.3) and Cabal on PATH. Add Cabal's executable directory to PATH.
The [package-index verification procedure](../verification.md#release-dependencies-from-the-package-index)
checks the selected API and Client versions.

To install from the Demo checkout, use Stack 3.11.1. The first build
may fetch GHC 9.10.3 and dependencies from the [locked plan](../../stack.yaml).

```bash
stack install ollama-demo --local-bin-path "$PWD/.stack-work/guide-bin"
export PATH="$PWD/.stack-work/guide-bin:$PATH"
```

To try the [bounded Ctrl-C behavior](README.md#local-ollama) before
publication, use the Demo 0.1.1.1 source archive with the published API
and Client. Use GHC 9.10.3 and cabal-install 3.16.1.0. Place the Demo
archive in a fresh directory outside other Cabal projects and run these commands.

```bash
cat > cabal.project <<'EOF'
packages: ./ollama-demo-0.1.1.1.tar.gz
constraints: ollama-api == 0.1.3.0, ollama-client == 0.1.0.0
EOF
mkdir -p bin
cabal install exe:ollama-demo --install-method=copy --installdir="$PWD/bin"
export PATH="$PWD/bin:$PATH"
```

Cabal may need a package index and downloads for the other dependencies.
Record the Demo archive hash, index state and resolved library hashes
so the same candidate can be tested again.

The following commands need no Ollama server, models or credentials.

```bash
ollama-demo --help
ollama-demo run --help
ollama-demo list
ollama-demo run chat
```

Top-level help describes `list` and `run`. Run help shows the model,
target and opt-in flags. The list includes a line starting with
`chat [local; cloud,`. Running `chat` without `--model` prints `FAIL chat: missing or invalid --model`, followed by
`Summary: 0 passed, 1 failed, 0 skipped`, and exits with status 1 before
making an HTTP request. From a checkout, `stack run ollama-demo -- list`
also builds and invokes the executable.

For the live path, start local Ollama at the default
`http://127.0.0.1:11434` and install a locally backed Chat-capable model.
The [rehearsal receipt][rehearsal] used Ollama 0.40.17 and `qwen3:0.6b`.
`ollama pull qwen3:0.6b` downloads that model into the server's model store.
After it is installed, run the Chat workflow.

```bash
ollama-demo run chat --model qwen3:0.6b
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

## Build an application or maintain a workflow

Use the [API manual][api] for applications that handle their own transport,
or the [Client manual][client] for the compiled Chat application using
`Ollama.Native.Client`, `Ollama.Native.Contracts` and `Ollama.Native.Operations`.
To show Demo’s workflow catalogue from another program, launch the installed
`ollama-demo list` with `ollama-demo` on PATH. The Haskell caller
uses `base` and `process`.

```haskell
import System.Process (callProcess)

main :: IO ()
main = callProcess "ollama-demo" ["list"]
```

The [consumer check](../../ci/check-consumer.sh) compiles and runs this
[example](../../ci/consumer/Main.hs) against the installed CLI.
The `Demo.*` modules form a private sublibrary used by the CLI and its tests.
The [architecture guide](../developer/architecture/README.md#inside-the-executable)
indexes their implementation for contributors.

[api]: https://github.com/black-belt-badger/ollama-api/blob/fb718dbacd25f9a1ae3507c7bc15da5aafd61962/docs/user/public-api-guide.md
[client]: https://github.com/black-belt-badger/ollama-client/blob/5ae4cdf13c9db6b8bcf633b700b58c2f6c2d4728/docs/user/public-client-guide.md
[contracts]: https://github.com/black-belt-badger/ollama-api/blob/fb718dbacd25f9a1ae3507c7bc15da5aafd61962/src/Ollama/Native/Contracts.hs
[operations]: https://github.com/black-belt-badger/ollama-api/blob/fb718dbacd25f9a1ae3507c7bc15da5aafd61962/src/Ollama/Native/Operations.hs
[runtime]: https://github.com/black-belt-badger/ollama-client/blob/5ae4cdf13c9db6b8bcf633b700b58c2f6c2d4728/src/Ollama/Native/Client/Runtime.hs
[main]: ../../app/Main.hs
[workflows]: ../../src/Demo/Workflows.hs
[runner]: ../../src/Demo/Runner.hs
[inference]: ../../src/Demo/Inference.hs
[fixture]: ../../test/Demo/InferenceSpec.hs
[rehearsal]: https://github.com/black-belt-badger/ollama-demo/issues/49#issuecomment-7634435147
