# Example Ollama Demo PR handoff

Illustrative reviewer handoff for a change to the executable's dependencies.

- **Change** Update the executable's Client dependency bound in `package.yaml` and regenerate `ollama-demo.cabal`.
- **Tested revision** `0123456789abcdef0123456789abcdef01234567`
- **Passed** `bash .agents/commands/check-patch.sh --verify` with Stack 3.11.1 and GHC 9.10.3. The staged CLI listed all 28 workflows. Loopback Chat exited 0 on success and 1 on HTTP 404.
- **Pending** Run the [terminal check](../../../../docs/verification.md#terminal-walkthrough) and confirm head and merge jobs on both compilers in [CI](../../../workflows/ci.yml).
