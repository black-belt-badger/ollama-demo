# Working on Ollama Demo

Start with the owning issue, the [shared harness](.agents/HARNESS.md) and the
[contributor workflow](CONTRIBUTING.md). [Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3)
owns the integration CLI. See [requirements](docs/developer/requirements/future.md),
[current state](.agents/present.md), [project history](.agents/past.md),
[user instructions](docs/user/README.md) and [verification](docs/verification.md).

Keep the Brick interface in [app](app/) and testable conversation behavior in
[src](src/). Use the public Client API for live execution and keep tests
deterministic and offline. Add Hspec examples for changed behavior. Edit
[package.yaml](package.yaml) for package configuration.

Run `bash ci/verify.sh`, exercise changed keyboard interactions in a terminal
and record the results in the pull request. Review the diff and green CI before
merging. See [provider setup](.agents/README.md) for native integrations.
