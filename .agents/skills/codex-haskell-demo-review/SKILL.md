---
name: codex-haskell-demo-review
description: Review Ollama Demo changes for observable behavior regressions and offline test coverage.
---

# Haskell Demo review

1. Read the owning issue and identify the affected executable, exchange logic or test component in [package.yaml](../../../package.yaml).
2. Trace the diff through [Main](../../../app/Main.hs), [Exchange](../../../src/Demo/Exchange.hs) and its [Hspec tests](../../../test/Demo/ExchangeSpec.hs) where applicable. Check changed keys and transcript stages, and whether any live dependency leaked into offline checks.
3. Cite concrete findings with file locations and reproducible checks. Report which [verification steps](../../../docs/verification.md) you ran and leave files unchanged.
