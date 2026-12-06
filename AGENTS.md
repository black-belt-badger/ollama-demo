# Contributor and agent workflow

Keep the Brick interface in app and testable conversation behavior in src. Use the public client API for live execution and keep tests deterministic and offline. Add Hspec examples for changed behavior. Edit package.yaml for package configuration. Run bash ci/verify.sh, exercise changed keyboard interactions in a terminal, and record verification results in the pull request. Review the diff and green CI before merging.
