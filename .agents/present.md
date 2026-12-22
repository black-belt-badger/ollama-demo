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

Residency requires an explicit opt-in and an empty initial running inventory.
The CLI checks runner backing for native inference and runner embedding,
and lists embeddings as a local workflow.

[package.yaml](../package.yaml) is the maintained manifest. The default
development plan uses GHC 9.10.3 and Stack 3.11.1.
[CI](../.github/workflows/ci.yml) configures GHC 9.10.2 and 9.10.3 and invokes
the [offline verifier](../ci/verify.sh) for checkout tests, both source
distributions and the staged executable. The verifier can also consume
the exact Cabal candidate and enforce a clean Git revision. Use the
[verification guide](../docs/verification.md) for commands and terminal evidence.

## Release and live verification

[PR #43](https://github.com/black-belt-badger/ollama-demo/pull/43) delivered the workflow and verifier fixes for issues #21–#41.
The [verification record](../docs/verification.md#live-verification) distinguishes
observed local and Cloud behavior from checks that still need a live run.
[Demo #12](https://github.com/black-belt-badger/ollama-demo/issues/12) tracks
the Hackage upload as part of the [coordinated release](https://github.com/black-belt-badger/ollama-api/issues/25).

[PR #52](https://github.com/black-belt-badger/ollama-demo/pull/52) integrated
the release pins, public module documentation and CI cache changes. The
[final rehearsal](https://github.com/black-belt-badger/ollama-demo/issues/49)
still needs to exercise the exact release archives before upload.
