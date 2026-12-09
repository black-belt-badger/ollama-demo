# Ollama Demo project history

## Scripted ticker lookup

The initial checkout introduced an offline AAPL tool-call transcript in Brick,
a pure stage machine with Hspec coverage, and a Stack-based CI check. The
pinned Client exposed an empty module, so the transcript used a built-in
fixture. [Bootstrap commit](https://github.com/black-belt-badger/ollama-demo/commit/740ea5f)

The executable enabled GHC's threaded runtime for interactive Brick sessions.
[Threaded-runtime commit](https://github.com/black-belt-badger/ollama-demo/commit/d550e67)

## Integration and distribution scope

[Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3) established
a dedicated CLI for live verification of API and Client and linked the three
workflow scenarios. [Demo #8](https://github.com/black-belt-badger/ollama-demo/issues/8)
tracks adopting the sibling contributor harness, while
[Demo #9](https://github.com/black-belt-badger/ollama-demo/issues/9) tracks
packaging and release verification.


The #3 implementation replaced the scripted interface with an integration-only
CLI. It uses the two public libraries for remote calls, retains the AAPL
lookup as an in-process handler, and keeps offline fixtures separate from live
verification. [Coverage](../docs/developer/coverage.md)
