# Contributing to Ollama Demo

Use a focused branch and link the owning issue in the pull request. Read
[AGENTS.md](AGENTS.md), the [shared harness](.agents/HARNESS.md) and
[current state](.agents/present.md) before editing. Start assistants from the
checkout root and follow the [provider setup guide](.agents/README.md).

Keep Brick event handling and drawing in [app/Main.hs](app/Main.hs). Keep
testable exchange logic in [src/Demo/Exchange.hs](src/Demo/Exchange.hs) and
deterministic examples in [test](test/). Add Hspec coverage for behavior
changes. Use the public Ollama Client API for future live workflows.

## Local verification

Use Bash, Git and Stack 3.11.1. The default [Stack plan](stack.yaml) uses
GHC 9.10.3, LTS 24.67 and a pinned Client Git revision. The first build may
fetch the locked dependencies and compiler. The demo and its tests run
without an Ollama service, model, GPU or credentials.

The [verification guide](docs/verification.md) covers the quick patch check,
the full offline check and the terminal walkthrough. Edit
[package.yaml](package.yaml) before regenerating
[ollama-demo.cabal](ollama-demo.cabal) with Stack's bundled Hpack.
Review generated Cabal and [Stack lock](stack.yaml.lock) changes alongside
their source changes.

## Review and handoff

Inspect the complete diff and record the issue, tested revision, commands,
toolchain, observed results and open checks in the PR. For keyboard
changes, include the keys exercised and observed terminal behavior. Review
the diff and confirm [CI](.github/workflows/ci.yml) is green before merging.

In project documentation, use maintainer decisions for scope, Git for
integration, recorded checks for tested behavior and the distribution
channel for publication. Update [present](.agents/present.md) and
[past](.agents/past.md) when a decision or its delivery status changes.
