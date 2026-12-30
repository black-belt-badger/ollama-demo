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

On 2026-12-22, Marek approved the installed CLI as Demo's supported interface
before the first Hackage compatibility baseline. The executable and tests
share the private `demo-workflows` sublibrary. Ollama API and Ollama Client
provide the reusable Haskell contracts. [Demo #62](https://github.com/black-belt-badger/ollama-demo/issues/62) ·
[Downstream verification](../docs/verification.md#downstream-cli-and-import-checks)

## First CLI release

The [December 11 rehearsal](https://github.com/black-belt-badger/ollama-demo/issues/49)
used Demo `274079b`. The [December 12 replacement](https://github.com/black-belt-badger/ollama-demo/issues/55)
used `4a3151b` and recorded joint offline, local and Cloud results.
On 2026-12-23 [Demo #12](https://github.com/black-belt-badger/ollama-demo/issues/12#issuecomment-8000745686)
recorded publication of [0.1.0.0](https://hackage.haskell.org/package/ollama-demo-0.1.0.0)
from [`abc5521`](https://github.com/black-belt-badger/ollama-demo/tree/v0.1.0.0).
The permanent source SHA-256 is
`452a7b1065d52a97fdc52d9766026f4f6ee05dcb71dc7b10cbc61e930cf91def`.
The shared version number alone cannot identify the tested inputs.

## Demo 0.1.1.0

[Demo #85](https://github.com/black-belt-badger/ollama-demo/issues/85#issuecomment-8197755873)
records publication from [`f2f630f`](https://github.com/black-belt-badger/ollama-demo/commit/f2f630f6a6798027ce1e990680da1db1cf451267).
The indexed archive and standalone descriptor matched the candidate.
The installed catalogue showed 28 workflows without a filter, 28 for local
and 11 for Cloud. These checks used published API 0.1.3.0 and Client 0.1.0.0.
