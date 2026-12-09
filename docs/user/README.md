# Run Ollama Demo

From a checkout with Stack 3.11.1, run the demo in an interactive terminal.

```bash
stack run ollama-demo
```

The first build may download the locked dependencies. The built-in AAPL
fixture runs offline without an Ollama service, a model, credentials or a GPU.

- Press Enter to advance from the question to the tool call, its result and
  the final reply.
- Press r to return to the question.
- Press q to exit.

[Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3) tracks the
planned local and cloud integration CLI.
