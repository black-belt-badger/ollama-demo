# GitHub Copilot for Ollama Demo

Open the Demo checkout in Copilot. Start with the [repository instructions](../copilot-instructions.md),
which point to [AGENTS.md](../../AGENTS.md) and the [shared harness](../../.agents/HARNESS.md).

| Integration | Discovery check |
| --- | --- |
| [Package instructions](../instructions/package-manifest.instructions.md) | Open `package.yaml` or `ollama-demo.cabal`. In CLI, inspect the scope with `copilot instruction list --json`. |
| [Dependency review prompt](../prompts/review-dependency-change.prompt.md) | Select `/review-dependency-change` in a client with workspace prompt support. |
| [Read-only package reviewer](../agents/haskell-package-reviewer.agent.md) | Select `haskell-package-reviewer` in the agent picker or with `/agent` in CLI. |
| [PR handoff skill](../skills/copilot-review-handoff/SKILL.md) | Inspect discovery with `copilot skill list --json`. Ask for a draft based on its [Demo example](../skills/copilot-review-handoff/references/example-handoff.md). |
| [Session hook](../hooks/session-context.json) | Start a trusted CLI session and compare the reported Demo revision with `git rev-parse HEAD`. The [script](../hooks/session-context.sh) can also be run directly with Bash. |
| [CLI settings](settings.json) | Inspect the repository setting with `copilot config --repo respectGitignore`. To disable local hooks, copy the [local override template](settings.local.json.example) to ignored `settings.local.json`. |
| [Haskell LSP](../lsp.json) | Put Haskell Language Server for the pinned GHC on `PATH`, run `stack build`, then use `/lsp list` and `/lsp test haskell` in a trusted CLI session. |
| [MCP configuration](../mcp.json) | Use `/mcp show` or `copilot mcp list --json`. The repository declares an empty server map. |
| [Copilot setup workflow](../workflows/copilot-setup-steps.yml) | Check the dedicated `copilot-setup-steps` job. Copilot Actions sessions use it from the default branch. The [CI workflow](../workflows/ci.yml) runs the existing offline checks. |

Try the prompt or package reviewer with this example.

> Review a proposal to remove `ollama-client` from the `ollama-demo` executable
> dependencies in `package.yaml`. Identify the direct import and affected
> build and report the offline checks you would run.

The review should find `Ollama.Native.Client` in [app/Main.hs](../../app/Main.hs)
and explain that the executable directly uses it. Provide the tested revision
and actual check results when drafting a PR handoff.

Client discovery and trust settings vary. Keep credentials and workstation
settings local. [Copilot instructions](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-custom-instructions)
· [Hooks](https://docs.github.com/en/copilot/reference/hooks-reference)
· [Actions setup environment](https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/customize-cloud-agent/customize-the-agent-environment)
