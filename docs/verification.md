# Verify Ollama Demo

## Offline checkout checks

From the checkout root, run the common patch command for staged and
unstaged whitespace checks, or request the full offline verifier.

```bash
bash .agents/commands/check-patch.sh
bash .agents/commands/check-patch.sh --verify
```

The full form runs [ci/verify.sh](../ci/verify.sh) after both Git checks
pass. It forwards arguments after `--verify` to the existing verifier.
`bash ci/verify.sh` builds via Stack, runs Hspec and checks for generated
Cabal drift. To reproduce a [CI job](../.github/workflows/ci.yml) with the
matching compiler on `PATH`, run for example
`bash ci/verify.sh --system-ghc --compiler ghc-9.10.3`.

For changes affecting the UI, run `stack run ollama-demo` in a terminal.
Check the question, tool call, result and final reply through successive
Enter presses. Check that r returns to the question and q exits. Follow the
[user instructions](user/README.md).

## Live checks

[Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3) defines
the future live checks for local and cloud Ollama. Run those separately with
their documented prerequisites and opt-ins. Report the versions, target,
workflows and pass, fail or skip outcomes. The offline checks above use a
scripted fixture and require no live credentials or service.

## Harness comparison

[Ollama API at c1cb4a9](https://github.com/black-belt-badger/ollama-api/tree/c1cb4a9c6287ba3976c48261fe85cd6bf2853857/.agents)
and [Ollama Client at 64e9ffe](https://github.com/black-belt-badger/ollama-client/tree/64e9ffeea238fb07b5185d86fe7bde7aa5e31204/.agents)
share the instruction forwarders, `.agents` conventions, Git patch check
and native provider layout. Their state, package reviewers, verifier
instructions and examples are package-specific.

- Demo's reviewer scopes cover Brick, exchange stages, Hspec, and the
  executable's dependencies. They use the root Stack lock and Demo CI matrix.
- Demo's explicit full patch check calls the existing offline verifier.
  Session hooks stay lightweight. Codex, Claude and Gemini include opt-in
  patch hook examples. Copilot retains the revision context hook and has
  a dedicated development-environment setup workflow.
- Source archive, public library consumer and release checks belong to
  the siblings' package tooling or to Demo's [packaging issue #9](https://github.com/black-belt-badger/ollama-demo/issues/9).
  Demo follows [Synergo's offline fixture and live check separation](https://github.com/9rove/synergo/blob/00b91eb840970c997a94ce4946a289ab9be7d41f/docs/HARNESS_ENGINEERING.md).

## Issue #8 verification

The harness candidate was checked on Linux with Stack 3.11.1,
GHC 9.10.3 and Hpack 0.39.6.

| Check | Observed result |
| --- | --- |
| `bash ci/verify.sh` on the starting revision | Two Hspec examples passed and the generated Cabal descriptor matched. |
| `bash .agents/commands/check-patch.sh` and `bash .agents/commands/check-patch.sh --verify` | Both passed. The full command ran verification with two passing Hspec examples. |
| `bash .agents/commands/check-patch.sh --verify --system-ghc --compiler ghc-9.10.3 --rerun-tests` | Both Hspec examples passed with the CI compiler flags. |
| `bash -n` on tracked shell entry points and `git diff --cached --check` in a temporary candidate index | Both passed. A disposable Git fixture also confirmed rejection of staged and unstaged whitespace and verified argument and exit status forwarding. |
| Local documentation and provider configuration check | All candidate-tracked Markdown destinations and anchors resolved, including both instruction imports. Python parsed JSON, TOML and YAML. The registered Copilot hook reported the current revision, and all three opt-in patch hook commands ran with their expected output. |
| `codex execpolicy check --rules .codex/rules/haskell-publish.rules.example -- cabal upload demo.tar.gz` | The example parsed and returned a prompt decision. |
| `copilot instruction list --json`, `copilot skill list --json` and `copilot config --repo respectGitignore` | Copilot CLI 1.0.122 discovered the instructions, scope and skills. The repository setting reported true. |
| `actionlint .github/workflows/copilot-setup-steps.yml` and `stack --system-ghc --no-install-ghc --lock-file error-on-write build --test --only-dependencies` | The new workflow passed static lint and its dependency setup command passed locally. |
| `stack run ollama-demo` in a tmux terminal | Enter walked the transcript to the final reply and stayed there on another Enter. r returned to the question. q exited with status zero. |

Hosted CI including GHC 9.10.2, hosted Copilot setup and interactive
provider loading are pending. Live Ollama verification belongs to #3.
