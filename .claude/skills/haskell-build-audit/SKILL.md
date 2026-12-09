---
name: haskell-build-audit
description: Audit Ollama Demo's build and package configuration when explicitly requested.
disable-model-invocation: true
---

# Haskell build audit

1. Inspect [package.yaml](../../../package.yaml), [Stack](../../../stack.yaml), its [lock](../../../stack.yaml.lock) and [CI](../../../.github/workflows/ci.yml).
2. Compare the library, executable and test components built by CI with the [offline verifier](../../../ci/verify.sh). Check compiler versions and generated Cabal metadata.
3. Return a short table of findings with file references and confirmation commands. Leave files unchanged.
