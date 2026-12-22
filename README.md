# ollama-demo

Use the installed `ollama-demo` command to run integration checks against an
Ollama server. The executable uses the public Haskell Ollama API and Client
libraries.

- Choose [Ollama API][api] to prepare request bytes and interpret reply bytes
  with your own transport.
- Choose [Ollama Client][client] to execute prepared requests over HTTP from
  a scoped Haskell client.
- Choose Ollama Demo for a runnable integration workflow. The
  [Chat walkthrough](docs/user/chat-walkthrough.md) follows one request
  across all three packages and covers checkout and installed commands.

Use the executable on PATH.

```bash
ollama-demo list
ollama-demo run readiness
ollama-demo run structured --model qwen3:0.6b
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

[api]: https://github.com/black-belt-badger/ollama-api/blob/04071035e1507f3568d776a8a88eb8ca30dff714/docs/user/public-api-guide.md
[client]: https://github.com/black-belt-badger/ollama-client/blob/f04752b38fce45ad5f0b64bf877ca040028452ec/docs/user/public-client-guide.md
