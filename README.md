# ollama-demo

Use the installed `ollama-demo` command to run integration checks against an
Ollama server. The executable uses the public Haskell Ollama API and Client
libraries.

- Choose [Ollama API][api] to prepare request bytes and interpret reply bytes
  with your own transport.
- Choose [Ollama Client][client] to execute prepared requests over HTTP from
  a scoped Haskell client.
- Choose Ollama Demo for a runnable integration workflow. The
  [Chat walkthrough](https://github.com/black-belt-badger/ollama-demo/blob/256f3bba959ff18db40f060b17fbf8e5688027ef/docs/user/chat-walkthrough.md) follows one request
  across all three packages and covers checkout and installed commands.

The [offline chat example on Side Gig](https://side-gig.tech/ollama-for-haskell/#did-the-whole-answer-arrive) shows why the same partial reply can mean the callback stopped early or the connection dropped.

Use the executable on PATH.

```bash
ollama-demo list
ollama-demo run readiness
ollama-demo run structured --model qwen3:0.6b
```

To read the instructions offline, open `docs/user/README.md` in the unpacked source archive.

See the [user instructions](https://github.com/black-belt-badger/ollama-demo/blob/256f3bba959ff18db40f060b17fbf8e5688027ef/docs/user/README.md) for local and Cloud runs,
[workflow capabilities](https://github.com/black-belt-badger/ollama-demo/blob/256f3bba959ff18db40f060b17fbf8e5688027ef/docs/user/workflows.md) for inputs, effects and evidence,
[architecture](https://github.com/black-belt-badger/ollama-demo/blob/256f3bba959ff18db40f060b17fbf8e5688027ef/docs/developer/architecture/README.md) for the CLI and streaming workflow,
[coverage](https://github.com/black-belt-badger/ollama-demo/blob/256f3bba959ff18db40f060b17fbf8e5688027ef/docs/developer/coverage.md) for prerequisites and endpoint mappings,
and [verification](https://github.com/black-belt-badger/ollama-demo/blob/256f3bba959ff18db40f060b17fbf8e5688027ef/docs/verification.md) for offline checks and live evidence.
The [contributor workflow](https://github.com/black-belt-badger/ollama-demo/blob/256f3bba959ff18db40f060b17fbf8e5688027ef/CONTRIBUTING.md) covers build and review.

Text embeddings were verified with local Ollama using `all-minilm`.
Direct Ollama Cloud embeddings remain unverified.

MIT licensed. Marek Dudek directed the project. OpenAI Codex wrote the initial
implementation.

[api]: https://github.com/black-belt-badger/ollama-api/blob/fb718dbacd25f9a1ae3507c7bc15da5aafd61962/docs/user/public-api-guide.md
[client]: https://github.com/black-belt-badger/ollama-client/blob/5ae4cdf13c9db6b8bcf633b700b58c2f6c2d4728/docs/user/public-client-guide.md
