# Working on Ollama Demo

Start with the owning issue and the [Haskell working agreement](.agents/workflow-v1.md).
Follow the [human decisions and agent reviews](.agents/HARNESS.md#human-decisions-and-agent-reviews)
section of the shared harness. Use the [contributor checks](CONTRIBUTING.md#local-verification)
and [CLI reviewer brief](.agents/agents/haskell-reviewer.md).
[Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3)
owns the integration CLI. See [requirements](docs/developer/requirements/future.md),
[current state](.agents/present.md), [project history](.agents/past.md),
[user instructions](docs/user/README.md) and [verification](docs/verification.md).

Keep the CLI in [app](app/) and testable workflow behavior in [src](src/).
Use the public Client API for live execution and keep tests deterministic
and offline. Add Hspec examples for changed behavior. Edit
[package.yaml](package.yaml) for package configuration.

Run `bash ci/verify.sh` and exercise changed command and interruption behavior
in a terminal. Follow the [review and handoff](CONTRIBUTING.md#review-and-handoff)
for PR evidence and CI. See [provider setup](.agents/README.md) for native integrations.
