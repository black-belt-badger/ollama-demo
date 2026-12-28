# Review the installed CLI

Follow the [working agreement](../workflow-v1.md) and
[contributor checks](../../CONTRIBUTING.md#local-verification). Read the
owning issue, [manifest](../../package.yaml) and [CI matrix](https://github.com/black-belt-badger/ollama-demo/blob/main/.github/workflows/ci.yml).

- Start with a caller of the installed [CLI](../../app/Main.hs). Check
  arguments, opt-ins, catalogue, summaries, exit statuses and Ctrl-C cleanup
  for compatibility. Keep `Demo.*` private and trace requests through the
  public Client and API.
- Reproduce the intended result and a counterexample using the
  [downstream checks](../../docs/verification.md#downstream-cli-and-import-checks).
  Check which executable ran, how its dependencies were resolved and whether
  a stale pair, a wrong status or a missing request can pass unnoticed.
  Look for missing Hspec regressions. Keep loopback, local model and Cloud
  claims separate and tied to the tested inputs.
- Leave files unchanged. Report findings in severity order with file
  locations, reproduction commands, expected and actual outcomes. Flag
  unverified claims and identify the remaining checks.
