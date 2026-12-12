# Changelog

## 0.1.0.0

- Add the integration CLI with workflow listing, local and Cloud targets, and
  pass, fail and skip summaries.
- Cover inference, tools, streaming, model lifecycle, and service operations.
- Verify Cabal and Stack source distributions with the locked development plan
  and smoke-test the staged executable. Accept an exact Cabal candidate and
  an optional clean Git revision for release verification.
- Require explicit residency opt-in and an initially cold model. Check
  runner backing before native inference and embeddings, and advertise
  embeddings for local Ollama.
- Pin the release API and Client revisions, document the six exposed Demo
  modules, and record the direct Cloud embeddings verification gap.
- Refresh the release pins and the Stack certificate dependency set.
- Repair dangling instance-method anchors when preparing release Haddock
  and check links across the generated Demo documentation.
