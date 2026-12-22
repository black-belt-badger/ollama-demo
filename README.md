# ollama-demo

Run integration checks against a real Ollama server through the public Haskell
Ollama API and Client libraries.

- Choose [Ollama API][api] to prepare request bytes and interpret reply bytes
  with your own transport.
- Choose [Ollama Client][client] to execute prepared requests over HTTP from
  a scoped Haskell client.
- Choose Ollama Demo for a runnable integration workflow. The
  [Chat walkthrough](docs/user/chat-walkthrough.md) follows one request
  across all three packages and covers checkout and installed commands.

```bash
stack run ollama-demo -- list
stack run ollama-demo -- run readiness
stack run ollama-demo -- run structured --model qwen3:0.6b
```

See the [user instructions](docs/user/README.md) for local and Cloud runs,
[workflow capabilities](docs/user/workflows.md) for inputs, effects and evidence,
[architecture](docs/developer/architecture/README.md) for the CLI and streaming workflow,
[coverage](docs/developer/coverage.md) for prerequisites and endpoint mappings,
and [verification](docs/verification.md) for offline checks and live evidence.
The [contributor workflow](CONTRIBUTING.md) covers build and review.

Text embeddings were verified with local Ollama using `all-minilm`.
Direct Ollama Cloud embeddings remain unverified.

MIT licensed. Marek Dudek directed the project. OpenAI Codex wrote the initial
implementation.

[api]: https://github.com/black-belt-badger/ollama-api/blob/0e9f2cc1b613c1b806aa20c5392ccca761a56210/docs/user/public-api-guide.md
[client]: https://github.com/black-belt-badger/ollama-client/blob/9aec7c9626ae745797270f5bf19ae5e08d2cb678/docs/user/public-client-guide.md
