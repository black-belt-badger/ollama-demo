# Worked Stack CI assessment

> Use optimize-stack-ci to assess Ollama Demo's offline CI jobs. Use a
> disposable copy for local measurements and preserve the shared caches.

Inspect the [CI workflow](../../../../.github/workflows/ci.yml) and the
[Stack plan](../../../../stack.yaml). The CI jobs use Stack 3.11.1 with GHC
9.10.2 and 9.10.3. The default local plan uses GHC 9.10.3. Report hosted
timings and cache evidence only when those records are available.

For an isolated measurement of the 9.10.3 plan, put matching GHC and Stack
on `PATH` and choose a writable directory with space to build and run the
executables. Set `STACK_CI_SCRATCH_PARENT` to that directory. Run from a
checkout of the committed revision you want to measure.

```bash
set -euo pipefail
: "${STACK_CI_SCRATCH_PARENT:?Set a writable build scratch directory}"
scratch=$(mktemp -d "$STACK_CI_SCRATCH_PARENT/demo-stack-ci.XXXXXX")
scratch=$(cd "$scratch" && pwd)
revision=$(git rev-parse HEAD)
mkdir "$scratch/source"
git archive "$revision" -- stack.yaml stack.yaml.lock package.yaml \
  ollama-demo.cabal LICENSE app src test ci/verify.sh | tar -xf - -C "$scratch/source"
export STACK_ROOT="$scratch/stack-root"
export STACK_CONFIG="$scratch/user-stack-config.yaml"
export STACK_GLOBAL_CONFIG="$scratch/system-stack-config.yaml"
printf '{}\n' >"$STACK_CONFIG"
printf '{}\n' >"$STACK_GLOBAL_CONFIG"
(
  cd "$scratch/source"
  git init -q
  git add -- ollama-demo.cabal
  printf 'Source revision %s\n' "$revision"
  stack --version
  ghc --numeric-version
  for run in cold incremental; do
    { time -p bash ci/verify.sh --system-ghc --compiler ghc-9.10.3 --rerun-tests; } \
      >"$scratch/$run.log" 2>&1
  done
)
printf 'Build logs and outputs at %s\n' "$scratch"
```

Check both logs for Hspec execution and the command outcome. A faster
incremental build can reuse compiled dependencies and project outputs.
It does not measure a cache restore in a fresh hosted job. If a separate
cache experiment is authorized, compare a miss and a verified hit on
equivalent clean checkouts and retain both test results.
