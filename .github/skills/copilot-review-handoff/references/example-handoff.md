# Example Ollama Demo PR handoff

Illustrative reviewer handoff for a change to the executable's dependencies.

- **Change** Update the executable's Vty dependency bound in `package.yaml` and regenerate `ollama-demo.cabal`.
- **Tested revision** `0123456789abcdef0123456789abcdef01234567`
- **Passed** `bash .agents/commands/check-patch.sh --verify` with Stack 3.11.1 and GHC 9.10.3. The staged and unstaged diffs passed, Hspec reported two passing examples and the Cabal file matched.
- **Pending** Run the [terminal check](../../../../docs/verification.md#offline-checkout-checks) and confirm both compiler jobs in [CI](../../../workflows/ci.yml).
