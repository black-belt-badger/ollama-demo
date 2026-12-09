Review the supplied Ollama Demo dependency diff. If no diff is attached or described, ask which change to review.

Use the [package guidance](../instructions/package-manifest.instructions.md),
[package manifest](../../package.yaml), [generated Cabal file](../../ollama-demo.cabal),
[Stack lockfile](../../stack.yaml.lock) and [CI](../workflows/ci.yml).

- Check that each library, executable or test component declares its direct dependencies.
- Check the bounds against the locked plan and compare the generated Cabal file with Hpack's input.
- Check whether the change affects the offline fixture or adds runtime prerequisites.

Return findings with file locations, explain the impact and list the
verification still needed. Review the change without editing files.
