# Ollama Demo current state

## Current checkout

`ollama-demo` is a Brick terminal executable that steps through a scripted
AAPL ticker lookup. [app/Main.hs](../app/Main.hs) handles drawing and keys.
[src/Demo/Exchange.hs](../src/Demo/Exchange.hs) holds the stages and transcript.
The pinned `ollama-client` revision in [stack.yaml](../stack.yaml) exposes
an empty module. [User instructions](../docs/user/README.md)

[package.yaml](../package.yaml) is the maintained manifest. The default
development plan uses GHC 9.10.3 and Stack 3.11.1.
[CI](../.github/workflows/ci.yml) configures GHC 9.10.2 and 9.10.3 and invokes
the [offline verifier](../ci/verify.sh). Use the [verification guide](../docs/verification.md)
for checkout checks and terminal evidence.

## Open work

- [Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3) owns the
  planned live integration runner, scenario coverage and local/cloud
  verification. See the [requirements](../docs/developer/requirements/future.md).
- [Demo #9](https://github.com/black-belt-badger/ollama-demo/issues/9) owns
  package readiness and release checks. The coordinated release is tracked
  in [API #25](https://github.com/black-belt-badger/ollama-api/issues/25) and
  [Client #41](https://github.com/black-belt-badger/ollama-client/issues/41).
