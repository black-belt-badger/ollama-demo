---
name: haskell-test-scope
description: Map Ollama Demo changes to Hspec, terminal, and offline verification commands.
---

# Haskell test scope

1. Read [package.yaml](../../../package.yaml) and locate affected tests in [test](../../../test/).
2. For Brick changes, include the appropriate steps from the [terminal walkthrough](../../../docs/verification.md#offline-checkout-checks).
3. Give the smallest relevant test command and the full `bash ci/verify.sh` check. Call out any coverage gap and leave files unchanged.
