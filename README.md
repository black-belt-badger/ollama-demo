# ollama-demo

Run integration checks against a real Ollama server through the public Haskell
Ollama API and Client libraries.

```bash
stack run ollama-demo -- list
stack run ollama-demo -- run readiness
stack run ollama-demo -- run structured --model qwen3:0.6b
```

See the [user instructions](docs/user/README.md) for local and Cloud runs,
[architecture](docs/developer/architecture/README.md) for the CLI and streaming workflow,
[coverage](docs/developer/coverage.md) for prerequisites and endpoint mappings,
and [verification](docs/verification.md) for offline checks and live evidence.
The [contributor workflow](CONTRIBUTING.md) covers build and review.

MIT licensed. Marek Dudek directed the project. OpenAI Codex wrote the initial
implementation.
