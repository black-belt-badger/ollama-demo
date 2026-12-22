# Changelog

## 0.1.0.0

- Add the integration CLI with workflow listing, local and Cloud targets, and
  pass, fail and skip summaries.
- Cover inference, tools, streaming, model lifecycle, and service operations.
  The [workflow capability table](docs/user/workflows.md) links the offline
  checks and dated live receipts.
- Verify Cabal and Stack source distributions with the locked development plan
  and smoke-test the staged executable. Accept an exact Cabal candidate and
  an optional clean Git revision for release verification.
- Require explicit residency opt-in and an empty initial running inventory.
  Check runner backing before native inference and runner embeddings.
  Text embeddings were verified with local Ollama using `all-minilm`.
  Direct Ollama Cloud embeddings remain unverified.
- Pin the release API and Client revisions and document the six exposed Demo
  modules.
- Refresh the release pins and the Stack certificate dependency set.
- Ship the CLI-first Chat walkthrough and workflow capability table. Use
  the integrated API and Client guide commits in the development lock.
- Repair dangling instance-method anchors when preparing release Haddock
  and check links across the generated Demo documentation.
