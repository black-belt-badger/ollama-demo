# Shared agent setup

[Agent setup index](../docs/agents.md) · [Codex](../.codex/README.md) · [Claude Code](../.claude/README.md) · [Gemini CLI](../.gemini/README.md) · [GitHub Copilot](../.github/copilot/README.md)

[AGENTS.md](../AGENTS.md) is the repository's instruction entry point.
[CLAUDE.md](../CLAUDE.md) and [GEMINI.md](../GEMINI.md) import it with
`@AGENTS.md`. [Copilot's repository instructions](../.github/copilot-instructions.md)
point to the same guidance.

| File | Purpose |
| --- | --- |
| [Working agreement](workflow-v1.md) and [HARNESS.md](HARNESS.md) | Shared workflow and package guidance |
| [ai-collaborators.md](ai-collaborators.md) | Collaborator roles and usage accounting |
| [past](past.md) and [present](present.md) | Project decisions and current state |
| [Disk layout](rules/disk-layout.md), [Python guidance](rules/python-usage.md) and [code style](rules/code-style/README.md) | Workspaces and repository conventions |
| [Patch check](commands/check-patch.sh) | Check staged and unstaged diffs. Add `--verify` to run `bash ci/verify.sh` after the patch passes. |
| [Patch hook](hooks/check-patch.sh) | Run only the quick patch check and send diagnostics to stderr. |
| [Haskell reviewer brief](agents/haskell-reviewer.md) | Portable review scope for the executable and offline tests |
| [Clean stale work](skills/clean-stale-work/SKILL.md) | Audit completed branches, worktrees and workspaces |
| [Decision council](skills/decision-council/SKILL.md) | Weigh a decision with independent advisors |
| [Haskell Demo review](skills/codex-haskell-demo-review/SKILL.md) | Review the installed CLI and offline coverage |
| [Optimize Stack CI](skills/optimize-stack-ci/SKILL.md) | Assess CI timing and cache proposals |
| [Sync project state](skills/sync-project-state/SKILL.md) | Reconcile documentation and tracker evidence. See the [Demo example](skills/sync-project-state/verification.md). |

Codex, Gemini CLI and GitHub Copilot CLI can discover shared skills here.
Keep personal permissions, credentials, integrations and workstation paths
in provider user settings or ignored local settings. The
[verification guide](../docs/verification.md) records how this setup was
adapted from the sibling repositories.
