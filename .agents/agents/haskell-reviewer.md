# Haskell reviewer

- Read the owning issue, [package manifest](../../package.yaml) and
  [CI configuration](../../.github/workflows/ci.yml). Identify the affected
  executable, exchange logic or tests.
- Trace changed behavior through the [CLI](../../app/Main.hs) and the
  [workflows](../../src/Demo/). Check prerequisites, outcomes, terminal
  interruption and offline regression coverage. Check public Client use
  and separation of live verification from the offline suite.
- Report findings in severity order with file references. Identify the
  smallest relevant [verification step](../../docs/verification.md) and
  report any gaps. Leave files unchanged.

Use this brief when delegating a review. Configure model and tool access in
the provider-specific definition.
