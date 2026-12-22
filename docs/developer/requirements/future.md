# Integration CLI and release requirements

[Demo #3](https://github.com/black-belt-badger/ollama-demo/issues/3) owns a
small integration CLI that verifies Ollama API and Ollama Client together
against real Ollama installations. See the [CLI instructions](../../user/README.md)
and [coverage](../coverage.md) for the implemented scenarios.

- Let callers select local or cloud Ollama and one named workflow or all
  applicable workflows. List workflows, supported targets and prerequisites.
  Accept endpoint, model, timeout and workflow inputs through CLI options.
  Read cloud credentials from the environment and keep them out of output.
- Report pass, fail and skip with reasons. A named incompatible workflow
  fails. An all-workflows run skips incompatible workflows, counts a missing
  prerequisite for an applicable workflow as a failure and continues through
  independent workflows. Exit nonzero on any failure or when no workflow runs.
- Document and explicitly opt in to persistent changes or substantial costs.
  Report excluded workflows in an all-workflows run.
- Pin both libraries, exercise their public interfaces and maintain a table
  of endpoint and behavior coverage by target and prerequisite, with reasons
  for gaps. Assert stable properties such as typed structured output, schema
  conformance and stream completion.
- Lead integration users to the CLI and application authors to the API and
  Client manuals. Record a maintainer decision on support for direct Demo
  imports before treating the current exposures as a compatibility promise.
- Keep shared selection, prerequisite checks and reporting in a small runner.
  Keep each workflow's Client calls and assertions together.

The scenarios are the [bounded tool loop (#4)](https://github.com/black-belt-badger/ollama-demo/issues/4),
[model lifecycle and VRAM (#5)](https://github.com/black-belt-badger/ollama-demo/issues/5)
and [streaming and interruption (#6)](https://github.com/black-belt-badger/ollama-demo/issues/6).
Deliver these scenarios together with #3. Document and record regular
local validation and periodic cloud validation when its prerequisites are
available. Publish API, Client and Demo together after live validation of
the intended release versions.
[Demo #9](https://github.com/black-belt-badger/ollama-demo/issues/9) owns
Hackage metadata, source archive checks and release CI.
