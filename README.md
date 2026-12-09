# ollama-demo

Step through a scripted Ollama tool call in a Brick terminal UI. The built-in AAPL fixture runs offline, without credentials or a GPU.

Run `stack run ollama-demo` from an interactive terminal. Press Enter to advance from the question to the tool call, its result and the final reply. Press r to restart or q to quit.

The pinned ollama-client currently exports an empty module. Live execution will use its public tool runner when available ([client #24](https://github.com/black-belt-badger/ollama-client/issues/24)). The scripted conversation demonstrates the interaction locally.

## Development

Edit package.yaml and run `bash ci/verify.sh` to build the executable and run the Hspec suite. Commit the generated Cabal file and Stack lock alongside dependency changes. CI targets GHC 9.10.2 and 9.10.3 within the client's base bounds. See AGENTS.md for review guidance.

Marek Dudek directed the project. OpenAI Codex wrote the initial implementation. MIT licensed.

See the [user instructions](docs/user/README.md), [contributor workflow](CONTRIBUTING.md)
and [verification guide](docs/verification.md).
