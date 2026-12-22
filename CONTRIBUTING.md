# Contributing to Ollama Demo

Use a focused branch and link the owning issue in the pull request. Read
[AGENTS.md](https://github.com/black-belt-badger/ollama-demo/blob/main/AGENTS.md),
the [shared harness](https://github.com/black-belt-badger/ollama-demo/blob/main/.agents/HARNESS.md)
and [current state](https://github.com/black-belt-badger/ollama-demo/blob/main/.agents/present.md)
before editing. Start assistants from the checkout root and follow the
[provider setup guide](https://github.com/black-belt-badger/ollama-demo/tree/main/.agents).

Keep argument parsing and terminal output in [app](app/) and workflow
assertions in [src](src/). Keep each workflow's prepared operations and
assertions together. Use the public Ollama Client API for live calls and
deterministic Hspec fixtures for checkout tests.
The six workflow modules belong to the private `demo-workflows` sublibrary.
The executable and Hspec suite share it through their Cabal dependencies.
Keep application examples on the public API and Client libraries.

## Local verification

Use Bash, Git, `cmark-gfm`, Pandoc and Stack 3.11.1. The default [Stack plan](stack.yaml) uses
GHC 9.10.3, LTS 24.67 and pinned API and Client Git revisions. The first build may
fetch the locked dependencies and compiler. The offline tests run
without an Ollama service, model, GPU or credentials.

The [verification guide](docs/verification.md) covers the quick patch check,
source distribution checks and the terminal walkthrough. Edit
[package.yaml](package.yaml) before regenerating
[ollama-demo.cabal](ollama-demo.cabal) with Stack's bundled Hpack.
The verifier uses Hpack 0.39.6 on `PATH` to compare a fresh descriptor with the
tracked one. Review generated Cabal, [Stack lock](stack.yaml.lock) and
[source inventory](ci/sdist-files.txt) changes alongside their source changes.

## Review and handoff

Inspect the complete diff and record the issue, tested revision, commands,
toolchain, observed results and open checks in the PR. For terminal
changes, include observed command behavior and interruption handling. Review
the diff and confirm [CI](https://github.com/black-belt-badger/ollama-demo/actions/workflows/ci.yml)
is green before merging.

In project documentation, use maintainer decisions for scope, Git for
integration, recorded checks for tested behavior and the distribution
channel for publication. Update the current state and history when a decision
or its delivery status changes. [Project records](https://github.com/black-belt-badger/ollama-demo/tree/main/.agents)
