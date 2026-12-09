# Ollama Demo current state

## Current checkout

`ollama-demo` is a command-line runner for live Ollama integration checks.
[app/Main.hs](../app/Main.hs) parses commands and configures the public
Client. [src/Demo](../src/Demo/) contains the workflow runner and assertions,
including the bounded AAPL exchange, model residency and streaming checks.
[User instructions](../docs/user/README.md) · [Coverage](../docs/developer/coverage.md)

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

## Open work

- [Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3)
  owns integration coverage and local/cloud verification. See the
  [verification record](../docs/verification.md#live-verification)
  for tested workflows and remaining live checks.
- [Demo #9](https://github.com/black-belt-badger/ollama-demo/issues/9) owns
  local package readiness and release checks. Repeat archive verification
  against indexed release dependencies when available. The coordinated release
  is tracked in [API #25](https://github.com/black-belt-badger/ollama-api/issues/25)
  and [Client #41](https://github.com/black-belt-badger/ollama-client/issues/41).
