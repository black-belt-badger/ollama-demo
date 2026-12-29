# Changelog

## 0.1.1.0 (unreleased candidate)

- Filter the offline workflow catalogue with `ollama-demo list --target local`
  or `ollama-demo list --target cloud`. Plain `list` still shows every workflow.

## 0.1.0.0

- The local decision rehearsal timed out before headers and passed on a
  separate retry with a 480-second header deadline. See the [guide](https://github.com/black-belt-badger/ollama-demo/blob/3bc9c459cac0369983e4ae047e0bd2fba296c93c/docs/user/README.md).
- The deprecated disconnect alias signs out the configured server’s own session.

- Add the integration CLI with workflow listing, local and Cloud targets, and
  pass, fail and skip summaries.
- Cover inference, tools, streaming, model lifecycle, and service operations.
  The [workflow capability table](https://github.com/black-belt-badger/ollama-demo/blob/3bc9c459cac0369983e4ae047e0bd2fba296c93c/docs/user/workflows.md) links the offline
  checks and dated live receipts.
- Verify Cabal and Stack source distributions with the locked development plan
  and smoke-test the staged executable. Accept an exact Cabal candidate and
  an optional clean Git revision for release verification.
- Require explicit residency opt-in and an empty initial running inventory.
  Check runner backing before native inference and runner embeddings.
  Text embeddings were verified with local Ollama using `all-minilm`.
  Direct Ollama Cloud embeddings remain unverified.
- Refresh the release pins and the Stack certificate dependency set.
- Ship the CLI-first Chat walkthrough and workflow capability table. Use
  the integrated API and Client guide commits in the development lock.
- Support the installed CLI and move the six workflow modules into a private
  sublibrary shared by the executable and tests. Generate release Haddock
  for the CLI and check its documentation and source links.
