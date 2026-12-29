# Changelog

## 0.1.1.1 (unreleased candidate)

- On POSIX, the first Ctrl-C starts one ten-second shutdown budget for
  opted-in local scratch and residency runs, including `run all`. Repeated
  interrupts do not reset it. The CLI exits 130 even if a request or output
  is blocked. A remote mutation may still complete after exit.
- Include the private reporting policy in the source distribution.

## 0.1.1.0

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
