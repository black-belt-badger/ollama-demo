# Contributing to Ollama Demo

For a suspected security issue, [contact the maintainer privately](SECURITY.md)
before posting logs or opening a public issue.

Use the [Haskell working agreement](.agents/workflow-v1.md). Link the
numbered branch through the owning issue's Development section. Read
[AGENTS.md](https://github.com/black-belt-badger/ollama-demo/blob/main/AGENTS.md),
the [approval and review guidance](https://github.com/black-belt-badger/ollama-demo/blob/main/.agents/HARNESS.md#human-decisions-and-agent-reviews)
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

From the package root run `bash ci/verify.sh`. See the [toolchain and CI commands](docs/verification.md#source-distribution-verification)
for prerequisites and compiler selection. The first build may fetch dependencies
and GHC. The offline checks need loopback sockets and no Ollama service, model,
GPU or credentials.

The [downstream checks](docs/verification.md#downstream-cli-and-import-checks)
exercise the installed `ollama-demo list` and Chat success and failure.
The [verification guide](docs/verification.md) also covers the quick patch
check, source distributions and terminal walkthrough. Edit
[package.yaml](package.yaml) before regenerating
`ollama-demo.cabal` with Stack's bundled Hpack.
The verifier uses Hpack 0.39.6 on `PATH` to compare a fresh descriptor with the
tracked one. Review generated Cabal, [Stack lock](stack.yaml.lock) and
[source inventory](ci/sdist-files.txt) changes alongside their source changes.

## Review and handoff

Use the [CLI reviewer brief](.agents/agents/haskell-reviewer.md). Inspect the
complete diff and record the issue, tested revision, resolved API and Client,
commands, toolchain, observed results and open checks in the PR. For terminal
changes, include observed command behavior and interruption handling. Check
[CI](https://github.com/black-belt-badger/ollama-demo/actions/workflows/ci.yml)
on both the PR head and proposed merge with GHC 9.10.2 and 9.10.3. After an
authorized merge, verify both push jobs on the landed main revision.

In project documentation, use maintainer decisions for scope, Git for
integration, recorded checks for tested behavior and the distribution
channel for publication. Update the current state and history when a decision
or its delivery status changes. [Project records](https://github.com/black-belt-badger/ollama-demo/tree/main/.agents)
