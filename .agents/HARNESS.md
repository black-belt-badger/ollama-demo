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

## Human decisions and agent reviews

Marek is the sole human maintainer and holds approval authority for Ollama
Demo. Record his decision, its scope and the stopping point on the owning
issue. Agents may investigate, implement and test within that scope. Return
to Marek when a requirement, risk, scope or decision owner changes. Starting
or resuming parked work, running hosted checks, merging and publishing each
require his authorization. If he asks for a green draft PR, hand it back at
the draft even when every check and review passes.

Independent reviewers provide technical evidence. Follow the
[CLI reviewer brief](agents/haskell-reviewer.md). When contract and failure
reviews are required, use distinct reviewers on the same Demo base, head and
resolved API and Client revisions. Link the owning decision from the PR and
record those revisions, each reviewer's identity and role, verdict, commands
or evidence, and outstanding findings. Recheck affected evidence if the
candidate or its dependency pins change.

Marek has delegated no approvals. To delegate, record the contributor's
name and role here, link Marek's dated decision on the owning issue, and
specify the projects, permitted decisions, limits and decisions he reserves.
Update both records when a delegation changes or ends.

The [Ollama Client ownership guidance](https://github.com/black-belt-badger/ollama-client/blob/61378c1938bc528719d997023410a54a79574c18/.agents/HARNESS.md#human-decisions-and-agent-reviews)
records the same approval boundaries for the Client.
