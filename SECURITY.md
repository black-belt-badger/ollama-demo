# Reporting a security issue

Email [Marek Dudek](mailto:marek.dudek@gmail.com) privately. Include the
`ollama-demo` version or commit, operating system, workflow, target, impact,
expected and observed behavior, and a minimal synthetic example. Keep
sensitive details out of public issues and pull requests. The maintainer
will review the impact and coordinate disclosure with you.

Remove tokens, authorization headers, private prompts and replies, model
names, local paths and Cloud configuration from reports and logs. Replace
them with invented examples. Omit account identifiers, uploaded data and
server addresses. Describe an interrupted operation and the last observed
outcome without repeating the operation.

## Choosing a safe example

`ollama-demo list` and its `--target local` and `--target cloud` filters
read the offline catalogue. They require no server or credentials.
A `run` command can contact the configured server or Ollama Cloud. Use a
synthetic transcript instead of a live request to illustrate a report.

Review the [workflow effects and opt-ins](docs/user/workflows.md) before
running a live check. Cloud inference and web requests require
`--allow-cloud-cost` and can incur charges. With `--allow-mutations`, a
blob upload can leave data on the server and scratch checks create, copy
and attempt to delete model tags. Cleanup may be incomplete after a
failure. A registry push requires `--allow-push` and can overwrite an
existing tag. Use a disposable environment for state-changing checks.
