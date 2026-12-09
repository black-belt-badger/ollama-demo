---
paths:
  - "package.yaml"
  - "ollama-demo.cabal"
  - "stack.yaml"
  - "stack.yaml.lock"
---

# Haskell build files

Edit [package.yaml](../../package.yaml) before regenerating
[ollama-demo.cabal](../../ollama-demo.cabal) with Stack's bundled Hpack.
Check the pinned Stack plan and both compiler jobs in
[CI](../../.github/workflows/ci.yml). Use the
[offline verifier](../../docs/verification.md#offline-checkout-checks).
