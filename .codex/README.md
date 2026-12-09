# Codex setup

[Agent setup index](../docs/agents.md) · [Shared agent setup](../.agents/README.md)

Codex starts with [AGENTS.md](../AGENTS.md) and discovers skills under [`.agents/skills/`](../.agents/skills/). Use [`$codex-haskell-demo-review`](../.agents/skills/codex-haskell-demo-review/SKILL.md) to review Demo behavior.

| File | Purpose |
| --- | --- |
| [config.toml](config.toml) | Starter settings for a trusted project. Configure MCP servers under `mcp_servers` when needed. |
| [hooks.json](hooks.json) | Empty project hook registry. |
| [hooks.json.example](hooks.json.example) | Optional session-start patch check. Copy the registration into a trusted local configuration to enable it. |
| [agents/haskell-reviewer.toml](agents/haskell-reviewer.toml) | Haskell reviewer instructed to leave files unchanged. |
| [rules/haskell-publish.rules.example](rules/haskell-publish.rules.example) | Example command policy that prompts before running `cabal upload` outside the sandbox. |

Files ending in `.example` are reference configurations. See the Codex docs for [settings](https://learn.chatgpt.com/docs/config-file/config-basic), [subagents](https://learn.chatgpt.com/docs/agent-configuration/subagents), [hooks](https://learn.chatgpt.com/docs/hooks), and [rules](https://learn.chatgpt.com/docs/agent-configuration/rules).
