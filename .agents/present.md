# Ollama Demo current state

## Current checkout

`ollama-demo` is a command-line runner for live Ollama integration checks.
[app/Main.hs](../app/Main.hs) parses commands and configures the public
Client. [src/Demo](../src/Demo/) contains the workflow runner and assertions,
including the bounded AAPL exchange, model residency and streaming checks.
[User instructions](../docs/user/README.md) · [Coverage](../docs/developer/coverage.md)

The [Chat walkthrough](../docs/user/chat-walkthrough.md) explains the
package boundaries and installed CLI. Demo #62 makes all six workflow modules
private to the package. The executable and tests share the `demo-workflows`
sublibrary. The shipped
[workflow capability table](../docs/user/workflows.md) records the effects
and evidence for each registry entry. Offline Hspec compares the identifiers
in its rendered Workflow column with the registry and CLI listing.

The [Demo 0.1.1.0 release](https://github.com/black-belt-badger/ollama-demo/issues/85#issuecomment-8197755873)
includes the offline `list --target local|cloud` filter. Plain `list` retains
the full catalogue. [Demo #93](https://github.com/black-belt-badger/ollama-demo/issues/93)
prepares 0.1.1.1 for review with the published API and Client.

[Demo #80](https://github.com/black-belt-badger/ollama-demo/issues/80#issuecomment-8201621261)
limits POSIX shutdown to a single ten-second budget from the first Ctrl-C
for opted-in local scratch and residency commands, including bulk runs.
See [shutdown behavior](../docs/user/README.md#local-ollama) for the limits
on remote cleanup and output.

Residency requires an explicit opt-in and an empty initial running inventory.
The CLI checks runner backing for native inference and runner embedding,
and lists embeddings as a local workflow.

[package.yaml](../package.yaml) is the maintained manifest. The default
development plan uses GHC 9.10.3 and Stack 3.11.1.
[CI](../.github/workflows/ci.yml) configures GHC 9.10.2 and 9.10.3 and invokes
the [offline verifier](../ci/verify.sh) for checkout tests, both source
distributions and the staged executable. The verifier checks the resolved
API and Client pair, then exercises the installed CLI outside the checkout.
It can also consume the exact Cabal candidate and enforce a clean Git revision. Use the
[verification guide](../docs/verification.md) for commands and terminal evidence.

## Release and live verification

[`ollama-demo` 0.1.1.0](https://hackage.haskell.org/package/ollama-demo-0.1.1.0)
is available on Hackage. Its shutdown behavior predates #80.

The [earlier 0.1.0.0 release record (#12)](https://github.com/black-belt-badger/ollama-demo/issues/12#issuecomment-8000745686)
links tag `v0.1.0.0` at `abc5521` to the permanent archive. A clean install
with published API 0.1.3.0 and Client 0.1.0.0 passed CLI checks including
all 28 workflow entries and loopback Chat.

The [first rehearsal (#49)](https://github.com/black-belt-badger/ollama-demo/issues/49)
and [replacement rehearsal (#55)](https://github.com/black-belt-badger/ollama-demo/issues/55)
are complete. Their [live results](../docs/verification.md#live-verification)
apply to those earlier archives. Loopback exercises HTTP with controlled
replies. Each new claim about model execution needs a matching local or
authorized Cloud run. Local embeddings passed with `all-minilm`.
[Direct Cloud embeddings](../docs/verification.md#cloud-embeddings) remain unverified.
