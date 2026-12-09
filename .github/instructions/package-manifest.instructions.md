---
applyTo: "package.yaml,ollama-demo.cabal,stack.yaml,stack.yaml.lock"
---

# Ollama Demo package files

Edit the root [package.yaml](../../package.yaml) before regenerating
[ollama-demo.cabal](../../ollama-demo.cabal) with Stack's bundled Hpack.
Check which component directly uses each dependency and compare the version
bounds with the [Stack plan](../../stack.yaml) and [lock](../../stack.yaml.lock).
Check the compiler jobs in [CI](../workflows/ci.yml) and follow
[offline verification](../../docs/verification.md#offline-checkout-checks).
