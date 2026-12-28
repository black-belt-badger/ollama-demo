# Ollama Demo contributor guidance

Follow the [Haskell working agreement](workflow-v1.md). Read the owning
issue and [present](present.md) before changing behavior.
Review [requirements](../docs/developer/requirements/future.md) when deciding
how current work fits the integration CLI. Keep implementation within the
owning issue's scope.

Follow the [contributor workflow](../CONTRIBUTING.md), the relevant
[code style](rules/code-style/README.md) and the
[verification guide](../docs/verification.md). Keep deterministic checkout
checks separate from live Ollama runs. Use fixture inputs for offline tests
and record any separately authorized local or cloud run with its prerequisites
and outcome.

Use [past](past.md) for durable decisions and their evidence. Record current
behavior, constraints and work awaiting delivery in [present](present.md).
Update the [user instructions](../docs/user/README.md) when supported usage
changes. Keep detailed acceptance checks and unresolved decisions in their
owning issues.

Use owner decisions for scope, Git for integration, verification output for
tested behavior and the publication channel for availability. Report the
tested revision, actual checks and remaining gaps when handing off a patch.
