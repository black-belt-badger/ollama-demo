---
name: codex-haskell-demo-review
description: Review Ollama Demo changes for observable behavior regressions and offline test coverage.
---

# Haskell Demo review

Follow the [CLI reviewer brief](../../agents/haskell-reviewer.md).
Trace the diff from [Main](../../../app/Main.hs) through the affected
[workflows](../../../src/Demo/) and [Hspec tests](../../../test/Demo/).
Report which [verification steps](../../../docs/verification.md) you ran
and leave files unchanged.
