# Verify Ollama Demo

## Verification directories across Ollama

`.github/workflows/` selects the event, revision, compiler and runner setup.
The package checkout owns the commands those jobs run and the assertions
they check. Run the package command below from the corresponding checkout
with its documented toolchain and plans. These links pin the comparison to
the revisions reviewed for [Demo #101](https://github.com/black-belt-badger/ollama-demo/issues/101).

| Checkout | GitHub Actions and local entry point | Source archive boundary |
| --- | --- | --- |
| [Ollama API](https://github.com/black-belt-badger/ollama-api/tree/4ec372b216814fc8031da664f42c991627bbb2e2) | CI checks framing with Quint/TLC, runs the legacy Cabal test job and invokes `./tools/verify-release` for the compiler matrix. The launcher builds the separate verification executable. | The package manifest lists the shipped sources and guides. The checkout launcher stages the archives and checks clean consumers with the selected compiler plan. |
| [Ollama Client](https://github.com/black-belt-badger/ollama-client/tree/70c5df988f7b086580b3d67962ba77383c051d24) | CI checks stream-reader decisions with Quint/TLC and invokes `./tools/verify-release` through the test-isolation wrapper on GHC 9.10.3. CI enables the pinned grammar probe on that compiler for proposed merges and main pushes. | The manifest includes the guides, examples and consumer source. The separate checkout tool verifies extracted archives and exercises the installed examples. |
| Ollama Demo | The standard workflow runs `bash ci/verify.sh` on PR head and proposed merge, and again on main pushes. It selects the default plan for GHC 9.10.2 and 9.10.3 and the optional LTS 25.3 plan for 9.12.5. | The manifest and [checked archive inventory](../ci/sdist-files.txt) include the supported scripts, plans and example inputs. The verifier compares Cabal and Stack archives with the checkout and exercises the staged CLI. |
| [Ollama Brick Demo](https://github.com/black-belt-badger/ollama-brick-demo/tree/9c78d7d30ecd7c360daea50306cd0a1561823ef7) | Its single offline job runs `bash ci/verify.sh`, then checks Cabal and lockfile drift. The script runs `make build`, compares generated design files, checks the starter CLI, tests and runs `stack sdist`. | Its manifest ships `ci/verify.sh`, the Makefile, the Stack plan and lock, and the design inputs and generated examples. |

The original Demo keeps its shell entry point and supporting Haskell
checkers in `ci/` because callers use them to inspect the installed CLI and
its source distributions. The libraries keep their maintainers' executables
and frozen tool plans in `tools/`, separate from each library's ordinary
dependencies. Brick Demo keeps generation and terminal assertions with
its own sources.

The libraries and original Demo also keep Copilot instructions, reviewers,
prompts and session hooks under `.github/`. The Copilot setup workflow runs
a dependency-only Stack build on manual dispatch or changes to its own
workflow file. Use the standard CI workflow as package verification evidence.
Selected contributor instructions may ship with a package when the manifest
lists them. The Actions definitions and setup workflow run from the checkout.

### Cleanup candidates

- Keep the package entry points stable. Compare archive membership and
  link-checking helpers before replacing any local implementation. A candidate
  replacement should accept the same archive and reject an archive with a
  missing required member or a guide with a broken anchor. Keep the original
  Demo's CLI assertions alongside its package.
- Reuse the Brick-specific generation and workflow work already tracked
  upstream. The shared job can own runner setup and invocation while the
  Brick caller owns its triggers, toolchain pins and `ci/verify.sh`.
  Require both an intentional script failure and Cabal or lockfile drift to
  fail CI before replacing the current job.
  [Generation handoff](https://github.com/black-belt-badger/ollama-brick-demo/issues/15) ·
  [Workflow ownership](https://github.com/black-belt-badger/ollama-brick-demo/issues/16) ·
  [Shared workflow proposal](https://github.com/black-belt-badger/haskell-verification-tools/issues/51)

## Offline checkout checks

From a Git checkout, run the common patch command for staged and unstaged
whitespace checks, or request the full offline verifier.

```bash
bash .agents/commands/check-patch.sh
bash .agents/commands/check-patch.sh --verify
```

The full form runs [ci/verify.sh](../ci/verify.sh) after both Git checks
pass and forwards the verifier options after `--verify`.

### Source distribution verification

Use Bash, Git, the usual GNU command-line tools, `jq`, `cmark-gfm`, Pandoc,
Cabal 3.16.1.0, Stack 3.11.1 and standalone Hpack 0.39.6 on `PATH`.
The default locked Stack plan uses
GHC 9.10.3 and LTS 24.67. The CI jobs use GHC 9.10.2 and 9.10.3. To use
the default plan or reproduce a CI compiler job, run either command below.

```bash
bash ci/verify.sh
bash ci/verify.sh --system-ghc --no-install-ghc --compiler ghc-9.10.3
```

The verifier accepts `--system-ghc`, `--no-install-ghc` and
`--compiler VERSION` (or `--compiler=VERSION`). It compares Hpack output
with the tracked Cabal file before Stack runs. It checks the package with
Cabal, then creates Cabal and Stack source distributions and compares each
with the [source inventory](../ci/sdist-files.txt) and checkout files.
It builds and tests the checkout and the extracted Cabal tree using the
bundled Stack plan. It also runs Cabal checks and verifies relative links
and heading fragments in the extracted Cabal tree. Pandoc renders the
Markdown and TagSoup reads the generated HTML. The verifier builds one
link checker against the extracted package's locked Stack plan and runs
it on both the fixtures and the shipped documentation.
The verifier uses an empty Stack configuration file in place of the user
and system files and reuses the configured Stack root and dependency cache.
It runs Hspec in the checkout and extracted tree with `HSPEC_*` environment
variables and `.hspec` files ignored. The staged executable runs `--help`
with the threaded runtime enabled, plus `run --help` and `list` with an
empty environment. Both verification modes run the
[installed CLI checks](#downstream-cli-and-import-checks) against the extracted
Cabal build.

The [workflow drift example](../test/Demo/RunnerSpec.hs) compares every
identifier in the built CLI's `list`, the registry and the shipped
[capability table](user/workflows.md). It runs `cmark-gfm` with the table
extension and requires exactly one rendered table with a first column
titled Workflow. A single-cell line immediately after a row continues
the table, so leave a blank line before following prose.
See [GFM table example 202](https://github.github.com/gfm/#example-202).
The capability table must use unspanned cells so each
row's first cell is in the Workflow column. The check rejects
`rowspan` and `colspan` attributes and compares the identifiers,
including duplicate entries. Run it from the package root with
`stack test --rerun-tests --test-arguments='--match "keeps workflow identifiers"'`.

Hosted CI runs the full verifier on the exact PR head and proposed merge
with each compiler. The runner restores GHC installations by compiler,
architecture and runner image version. Successful main jobs populate that
cache. A miss installs the pinned compiler through the same setup action.

The verifier prints the evidence directory and both archive hashes. Archives,
inventory listings, smoke output and the executable under `cabal/bin`
stay in that directory. The default parent is `.stack-work`.
Set `OLLAMA_DEMO_VERIFY_OUTPUT` to keep evidence in another directory.
The first build may fetch dependencies. Hspec and the executable smoke
checks use loopback fixtures or local output and need no Ollama or credentials.

To check the exact Cabal candidate bytes, pass the archive directly. The
verifier stages those bytes, saves their SHA-256, checks archive membership
and source contents, and builds and tests the extracted candidate and stages
its executable.

```bash
EXPECTED_SHA=$(git rev-parse HEAD) bash ci/verify.sh --candidate /path/to/ollama-demo-0.1.1.1.tar.gz
```

`EXPECTED_SHA` requires a clean checkout at the supplied full Git revision.
The gate checks staged and untracked changes and compares the tracked paths
through a fresh Git index. The verifier then materializes the commit's
tracked files under the evidence directory's `checkout` subdirectory. It
packages and tests that snapshot and uses its bytes for archive comparisons.
From a checkout, run `bash ci/test-revision-gate.sh` to exercise hidden and
post-gate edits in both verification modes. Run `bash ci/test-pair.sh` to
check rejection of a stale commit at the same version, missing or duplicate
sources, a package-index substitution and a Client built with another API unit.
Omit `EXPECTED_SHA` to verify the working tree.
The evidence records the checked-out revision in `revision.txt` and each
archive digest in its `sha256.txt`.

### Executable documentation

From the joint Cabal project containing the extracted Demo source and matching
API and Client, invoke the bundled builder. Pass an output directory for the
checked archive.

```bash
bash ollama-demo-0.1.1.1/ci/build-hackage-docs.sh prepared-docs
```

The builder selects the executable in Hackage mode and uses neutral installation
directories under `/usr/local` for the rendered Cabal Paths module. It extracts
the generated archive, checks the entire bundle for machine-local paths and
concrete file URLs, verifies the links, then writes the archive and prints its
SHA-256. The documented CLI and its installation are unaffected by this
documentation-only configuration.

The bundle contains the packaged README and walkthrough and the
`ollama-demo/Main.html` executable page, index and linked source.
The checker verifies local HTML and Markdown destinations and fragments,
including the source files linked by the guides. It also checks the Main
page's Contents link to the corresponding Hackage package page and the
absence of private `Demo.*` Haddock pages. Verify the package page and dependency
documentation links on the staged site. For implementation details use
the [developer architecture guide](developer/architecture/README.md) and
the source in the checkout or source distribution.

### Downstream CLI and import checks

For candidate evidence, use `EXPECTED_SHA` and `--candidate` as
[above](#source-distribution-verification). In the extracted Demo project
the [verifier](../ci/verify.sh) runs `stack ls dependencies json ollama-demo`
with the build's locked plan and compiler. The [pair check](../ci/check-pair.sh)
compares both resolved versions, Git URLs and full commits with the
[reviewed pair](../ci/expected-pair.txt). When updating dependencies, review
the two intended sources together and update this file independently of
regenerating the lock. The check also uses `ghc-pkg` to confirm that the
private workflows depend on both registered units and that Client uses
the same API unit.

In the printed evidence directory, `cabal/bin/inputs.txt` identifies the Demo
revision or working tree, compiler, sources, unit IDs and SHA-256 digests
of the lock, Cabal archive and installed executable. Keep it with the
matching `cabal/bin/ollama-demo` and `cabal/consumer.txt`. Only accept a
completed run. A different archive, binary or dependency pair needs a new run.

The [consumer check](../ci/check-consumer.sh) builds the
[catalogue caller](../ci/consumer/Main.hs) with only `base` and `process`.
From a temporary directory outside the checkout, it puts only the staged
CLI directory on `PATH` and compares all 28 entries with direct output.
The archive's [Hspec examples](../test/Demo/RunnerSpec.hs) compare the
installed `list`, `list --target local` and `list --target cloud` output
with the registry in order, including full descriptions. Both targets
include `chat`. Cloud excludes `embeddings`. An unknown target must exit 1
with a diagnostic on stderr and empty stdout.

The same check replays [single Chat](../test/Demo/InferenceSpec.hs) over
loopback. Both cases require `GET /api/tags` then `POST /api/chat` with the qualified
`:local` model and `stream: false`.

| Fixture response | Required terminal result | Exit |
| --- | --- | --- |
| HTTP 200 with complete text | `PASS chat`, one pass and no failures | 0 |
| HTTP 404 after discovery | `FAIL chat: POST /api/chat`, `UnexpectedStatus 404`, one failure and no passes | 1 |

These checks exercise the installed program and real HTTP transport with
controlled replies. Model inference and authenticated Cloud behavior need
[separate live runs](#live-verification).

For the additional Cabal visibility check, supply three extracted source
distributions and an installed executable named `ollama-demo`. Use a
supported GHC and cached Cabal index.

```bash
bash ci/check-consumer.sh /path/to/unpacked/ollama-demo-0.1.1.1 \
  /path/to/unpacked/ollama-api-0.1.3.0 /path/to/unpacked/ollama-client-0.1.0.0 \
  /path/to/bin/ollama-demo
```

This form builds the same caller in a separate Cabal package, checks the
catalogue and verifies that all six `Demo.*` imports fail independently.
Cabal must also reject the old main-library dependency and an explicit
dependency on `ollama-demo:demo-workflows`. The three source directories
describe that visibility check. They cannot establish how a supplied binary
was built.

### Replacement archive rehearsal

The [development plan](../stack.yaml) and [lock](../stack.yaml.lock) pin
API [`fb718db`](https://github.com/black-belt-badger/ollama-api/commit/fb718dbacd25f9a1ae3507c7bc15da5aafd61962)
and Client [`5ae4cdf`](https://github.com/black-belt-badger/ollama-client/commit/5ae4cdf13c9db6b8bcf633b700b58c2f6c2d4728).
Demo resolves both libraries directly at these revisions. The Stack plan
uses `crypton-x509-1.11.1`, `crypton-x509-validation-1.11.0`,
`crypton-x509-store-1.10.2`, `crypton-x509-system-1.10.2` and `tls-2.6.5`.
These revisions include the integrated reader guides and archive verifier
changes. The older replacement
archive receipts below identify their own inputs. Recheck hosted CI for
the final Demo revision on both compiler jobs.

To rehearse the replacement set, generate the Cabal source distributions
from the three selected sources and record their SHA-256 digests. In a
fresh directory, extract the archives under `unpacked/`, then use this
joint Cabal project with the cached Hackage index.

```bash
printf 'packages: unpacked/*/*.cabal\ntests: True\n' > cabal.project
cabal test --offline --with-compiler=ghc-9.10.3 all
```

Confirm the executable's effective certificate dependencies in the Cabal
plan and the locked Stack dependency graph. Run the tests on a host with
loopback sockets and set `OLLAMA_SCHEMA_TO_GRAMMAR` and
`OLLAMA_GBNF_ACCEPTS` to the Client verifier's grammar programs. Install
the replacement API and Client and run the Client's shipped consumer from
outside the package trees. Attach the exact revisions, archive digests,
solver choices and outcomes to the release record. Record which local and
Cloud workflows were repeated with the replacement executable, and which
require an appropriate server, models, account, registry or permission.
[Demo #55](https://github.com/black-belt-badger/ollama-demo/issues/55) ·
[Coordinated release](https://github.com/black-belt-badger/ollama-api/issues/25)

### Release dependencies from the package index

The [0.1.1.0 CLI](https://hackage.haskell.org/package/ollama-demo-0.1.1.0)
was [installed from Hackage](https://github.com/black-belt-badger/ollama-demo/issues/85#issuecomment-8197755873)
with API 0.1.3.0 and Client 0.1.0.0. To check package-index resolution
again, unpack the Demo archive into a fresh directory and run the following
inside its root. Set the constraints to the intended releases.

```bash
cabal update
printf 'packages: .\n' > cabal.project
cabal test --project-file=cabal.project --with-compiler=ghc-9.10.3 \
  --constraint='ollama-api == 0.1.3.0' \
  --constraint='ollama-client == 0.1.0.0' all
demo=$(cabal list-bin --project-file=cabal.project --enable-tests --with-compiler=ghc-9.10.3 \
  --constraint='ollama-api == 0.1.3.0' \
  --constraint='ollama-client == 0.1.0.0' exe:ollama-demo)
env -i "$demo" --help +RTS -N2 -RTS
env -i "$demo" list
```

Check the selected API and Client versions in `dist-newstyle/cache/plan.json`
and record each archive's hash, test results and executable output. Keep
package-index results separate from the Git dependencies used by Stack.

### Installed CLI archive provenance

[Demo #75](https://github.com/black-belt-badger/ollama-demo/issues/75) replays
the installed CLI checks with Cabal's secure Hackage packages, then with one
local source archive at a time. The
[input pins](../ci/archive-inputs.json) record the index state, both Hackage
revision-zero archive and descriptor hashes, and the same-version candidate
commits and hashes. The release pins and plan/receipt approach come from
[Arkalos's joint check](https://github.com/black-belt-badger/arkalos/tree/main/checks/joint).

Use GHC 9.10.3, cabal-install 3.16.1.0, Stack 3.11.1, Git, Bash and GNU tar. Prepare
a secure Hackage cache with `cabal update` if needed. The build can fetch
public packages missing from that cache. The CLI checks use an empty
environment and loopback fixtures, so they need no credentials or Ollama
server. Use Git repositories containing the pinned commits. The script reads
the commits with `git archive` and runs `cabal sdist` on those exports.

```bash
# Choose a writable, executable temporary directory for the replay.
TMPDIR=$(mktemp -d) || exit 1
export TMPDIR
bash ci/check-archive-provenance.sh \
  --repos "$HOME/Projects/black-belt-badger/repos" \
  --cache "${CABAL_DIR:-$HOME/.cabal}/packages"
```

The [replay](../ci/check-archive-provenance.sh) uses a clean Cabal store shared
only within this run. Each case unpacks the same Demo sdist into a new project
and stages the CLI from that project's built executable component. The
verifier checks the actual CLI, workflows and Client dependency edges, plus
both libraries' installed Cabal receipts. The API replacement changes both
library units. The Client replacement changes only the Client unit. The stale
project passes the same CLI tests with the released libraries. Both candidate
claims against that project must fail on exactly the replaced package. The
restored projects must pass with the original candidate units.

Keep the printed evidence directory. Each case contains `cabal.project`,
`dist-newstyle/cache/plan.json`, `build.log`, `consumer.log` and
`evidence.json`. The latter pairs the expected input with the source observed
in the plan and links to the installed receipt. It also records the Demo
archive and staged executable digests. The stale run adds one
`rejected-ollama-*.json` per rejected claim. For example, the stale API
claim at index state `2026-12-23T16:31:37Z` records the following fields
(digests abbreviated here).

| Field | Expected API candidate | Observed by the stale CLI |
| --- | --- | --- |
| Version | `0.1.3.0` | `0.1.3.0` |
| Plan source | `local-tar` at the candidate archive path | `repo-tar`, secure Hackage |
| Archive SHA-256 | `de18e30528b2…` | `82e4d4c321d8…` |
| Descriptor SHA-256 | `70da8e27dc5c…` | `5a446f9d9493…` |

The CI matrix runs the deterministic controls with
`bash ci/check-archive-provenance.sh --self-test`. The shipped Stack plan
pins `cabal-origin` for plan parsing, origin, binary and receipt checks.
Run the full replay
for release evidence. Keep machine-local paths in the retained run directory
when sharing an abbreviated record.

### Terminal walkthrough

From a terminal, exercise `--help`, `run --help`, `list --help` and `list`.
Compare the two target listings above and try `list --target remote`. Start an
integration workflow that waits for a reply, then press Ctrl-C. It should
exit with status 130 and print the interruption without reporting a pass.
For `scratch-models`, check that the CLI waits for bounded cleanup before
exiting and that the temporary tag is removed from the catalogue. When
interrupting an in-flight mutation, hold Copy before commit, press Ctrl-C,
then release the reply and confirm deletion before exit 130.
When the cleanup Delete fails, check that the diagnostic names the tag
and appears before the interruption message and exit 130. Exercise Ctrl-C
both while Copy is in flight and while Delete is in flight.
For residency, start with an empty `/api/ps` inventory, supply
`--allow-residency`, and interrupt after load while a running-model inventory
read is pending. Check that the CLI requests unload and confirms absence
before exiting 130.

For the POSIX shutdown limit, time the child from the first Ctrl-C with
a monotonic clock. Let Copy finish after two seconds, then hold Delete
past ten seconds. Repeat Ctrl-C during Delete. Check for the scratch tag,
an unconfirmed cleanup warning, no pass and exit 130 within ten seconds
of the first press. Repeat with a stalled residency load and a full stderr
pipe. Keep the reader open without draining it until the process exits.
Use an independent process timeout to contain a regression.

The Hspec suite uses loopback HTTP fixtures and requires no Ollama service,
models or credentials.

## Live verification

Use the [local and Cloud commands](user/README.md) and record the Ollama
version, model tags, workflows, outcomes and unavailable prerequisites.
The [workflow capability table](user/workflows.md) maps each listed
workflow to its prerequisite, effects and evidence. The
[developer operation map](developer/coverage.md) identifies the prepared
operations and both library revisions.

### Replacement archive live receipts

On 2026-12-12, replacement archives from API `9b4e5e9`, Client `f9d6d06`
and Demo `4a3151b` passed 20 distinct local workflows on Ollama 0.40.17
across the primary server and a disposable store. The primary server
used `qwen3:0.6b`, `all-minilm:latest`, `tev1:latest` and `ggml` where
applicable. The disposable store exercised Pull, scratch cleanup and blob
upload. The receipt includes hashes and the joint Cabal results.
[Local rehearsal, Demo #55](https://github.com/black-belt-badger/ollama-demo/issues/55#issuecomment-7649056028)

The same archive-built executable passed 11 Cloud workflows with zero
failures and 17 skips. The rehearsal used `gpt-oss:20b` for inference and
tools, and `clef:27b` for decisions.
[Cloud rehearsal, Demo #55](https://github.com/black-belt-badger/ollama-demo/issues/55#issuecomment-7649071644)

These results superseded the [earlier rehearsal (#49)](https://github.com/black-belt-badger/ollama-demo/issues/49)
and apply to the recorded replacement archives. The later
[published archive (#12)](https://github.com/black-belt-badger/ollama-demo/issues/12#issuecomment-8000745686)
has a different digest. Its installed Chat checks used loopback.

### Cloud embeddings

Text embeddings were verified with local Ollama using `all-minilm`.
Direct Ollama Cloud embeddings remain unverified. Demo keeps
`embeddings` and `embed-runner` local. On 2026-12-12 the direct Cloud
catalogue returned 27 models with no recognizable embedding model.
An authenticated direct `/api/embed` probe with `all-minilm:latest`
returned HTTP 401 and the Chat control returned HTTP 200 with the same
credential. [Probe, Demo #50](https://github.com/black-belt-badger/ollama-demo/issues/50#issuecomment-7651491641)

A future verification run needs a provider-confirmed Cloud model tag with
text embedding capability, an Ollama account and API key authorized for
`POST /api/embed` with that model, and explicit approval to incur any Cloud
usage. Use the direct Cloud portable text request and check for one
nonempty vector per input. Local empty batches, runner selection and
`/api/embeddings` are outside the scope of that probe.
[Ollama Cloud](https://docs.ollama.com/cloud) ·
[Embed API](https://docs.ollama.com/api/embed)

### Demo #3–6 candidate results

These earlier results describe the library revisions recorded in the
[Demo #3–6 candidate lock](https://github.com/black-belt-badger/ollama-demo/blob/496a05f/stack.yaml.lock).

Local verification used Ollama 0.40.17 on a disposable model store with
cloud proxying disabled. The run selected `qwen3:0.6b` for generation,
thinking and tools, `all-minilm:latest` for embeddings, `tev1:latest` for
decision, and `ggml` for native inference and runner embeddings. It enabled
local mutations and selected `smollm2:135m` for pull.

| Check | Observed outcome |
| --- | --- |
| Offline build and Hspec | `ci/verify.sh` passed on GHC 9.10.2 and 9.10.3 with Stack 3.11.1. Each compiler ran 32 examples, checked the locked plan and found no generated Cabal drift. |
| Local `run all` with local mutations enabled | 20 passed, 0 failed, 8 skipped. Both pull modes completed. Scratch tags were deleted. A separate replay observed the blob already present after successful digest-verified upload. |
| [#4](https://github.com/black-belt-badger/ollama-demo/issues/4) `tool-loop` | Returned AAPL CIK `0000320193` after passing the fixture tool result back. Separate calls exercised handler failure and the turn limit. |
| [#5](https://github.com/black-belt-badger/ollama-demo/issues/5) `residency` | A cold run observed absence, residency, then absence after unload. Ollama reported 930,401,484 bytes of resident size and VRAM use and a 4,096-token context. Memory placement varied across runs. |
| [#6](https://github.com/black-belt-badger/ollama-demo/issues/6) `streaming`, `thinking`, `stream-tools` | Chat and Generate completed. A separate Chat callback stopped a stream after text arrived. A completed stream had thinking and answer text. The tool stream returned the ticker lookup with its ID and AAPL argument. |
| Local source and runner selection | A mixed manifest had a local catalogue entry and a remote-backed runner. Selecting the remote runner stopped at `/api/show` with zero Chat or Generate requests. Replacing a local tag with a remote-backed tag after inventory lookup yielded HTTP 404 from Ollama for the source-qualified Chat and Generate requests. |
| Explicit local source | With distinct `selector-check:local` and `selector-check:latest` tags, `show` and `chat` with `--model selector-check:local` successfully used the `latest` model. Both passed with only `latest` installed and failed before model dispatch with only the literal `local` tag installed. The push fixture still used the literal `local` tag in both modes. |
| Qualified local identity | With a BERT model installed at a qualified `ggml:<digest>` tag and the digest pointing to a Qwen model, both Show requests sent the qualified tag and returned BERT capabilities. Chat sent the qualified tag with `:local` and received HTTP 400 because BERT lacks Chat support. |
| Cloud suffix in a local name | With only `fixture-cloud:latest` installed, Ollama 0.40.17 and Demo Show accepted `fixture-cloud`, `fixture-cloud:local`, `fixture-cloud:latest` and `fixture-cloud:latest:local`. The offline fixture rejected a `:1b-cloud` tag before dispatch. |
| Pull and scratch failure fixtures | Both pull modes sent `fixture:1b:cloud` and matched `fixture:1b-cloud` in the resulting catalogue. An unavailable `TMPDIR` produced a scratch failure, a later recommendations pass and the summary with exit status 1. |
| Push registry identity | Ollama listed and described `library/team/fixture:latest` and `team/fixture:latest` as separate tags. The loopback push fixture used those rows in both orders. Both push modes sent the requested registry identity. With only the other tag installed, the CLI exited 1 and sent zero push requests. |
| Anonymous Cloud `catalogue` | Passed all three projections. An earlier all-workflows run without a key reported the missing key for usage and balance, skipped opted-out and incompatible workflows, and exited 1. |
| Terminal smoke | Help, listing, failure and opt-in statuses matched the CLI contract. Ctrl-C returned 130 before Chat headers, while a stream awaited its terminal record, and after deleting an interrupted scratch copy. |
| Ctrl-C during scratch cleanup | With the post-copy catalogue read complete and the cleanup read held, the CLI waited after Ctrl-C. Once the fixture released the read, it deleted the copy, confirmed its absence and exited 130. The uninterrupted control deleted all three scratch tags. A fixture that withheld the cleanup reply through the two-second timeout exited 130 with its tag still present. |
| Ctrl-C during an in-flight scratch copy | A loopback proxy held an accepted Copy request for 300 ms after Ctrl-C before forwarding it to Ollama. The CLI stayed running. Once Copy returned 200, the CLI observed the new tag, deleted it, confirmed its absence and exited 130. In a separate fixture with no Copy reply or commit, the CLI checked the catalogue after the two-second deadline and exited 130. |
| Scratch cleanup failure on Ctrl-C | Loopback terminal replays returned HTTP 500 for Delete. One interrupted Copy before it committed. The other interrupted Delete after the CLI confirmed Copy. Both printed the affected tag and cleanup failure before exiting 130. The fixture still listed the tag in each case. |

After the public registry alias repair, both GHC versions passed all 35
offline examples. On Ollama 0.40.17, Show and both Pull modes passed with
`ollama.com/library/smollm2:135m` and
`registry.ollama.ai/library/smollm2:135m`, each with and without `https://`.
The first pull installed `smollm2:135m` in a disposable store where the tag
was absent. The loopback checks verified the supplied selector in both
request bodies for Pull and Push. Local `run all` with HTTPS `ollama.com`
selectors for generation and Pull produced 20 passes, 0 failures and 8 skips.
The final catalogue had no scratch tags. Ctrl-C while Chat awaited headers
with an HTTPS `ollama.com` selector exited 130.

A separate local store had BERT catalogue tags whose model name matched a
Qwen manifest digest. Show and Chat with the fully qualified `:latest` tag
exited 1 after the catalogue read with zero model requests. With the
`:control` tag, Show returned BERT's embedding capability and Chat reached
Ollama and returned HTTP 400. The same catalogue-only rejection was observed
with an HTTPS `ollama.com` selector for the `:latest` tag. The Hspec fixture
also checks that Generate stops before dispatch for ambiguous names.

After adding a catalogue check for each transfer mode, `ci/verify.sh` passed
all 37 examples on both GHC versions. Loopback fixtures made each Pull mode
report success with the requested tag absent and confirmed that the workflow
failed even when the other mode installed it. The Push fixture removed the
requested identity after the single response and observed zero streaming
Push requests. On Ollama 0.40.17, both Pull modes succeeded with both public
registry spellings, with and without `https://`, and each success was
followed by a catalogue read. Local `run all` reported 20 passes, 0 failures
and 8 skips, and its final catalogue contained no scratch tags. An empty
store confirmed creation and reuse of the digest-verified blob.

The local run skipped push because a writable registry namespace and
publication opt-in were unavailable. Account reads, web proxies, sign-out
and disconnect were skipped because the disposable server had no signed-in
session or account opt-ins. At that time direct authenticated Cloud workflows
could not be verified because `OLLAMA_API_KEY` was unavailable. See the later
[replacement archive receipts](#replacement-archive-live-receipts).

## Harness comparison

[Ollama API at c1cb4a9](https://github.com/black-belt-badger/ollama-api/tree/c1cb4a9c6287ba3976c48261fe85cd6bf2853857/.agents)
and [Ollama Client at 64e9ffe](https://github.com/black-belt-badger/ollama-client/tree/64e9ffeea238fb07b5185d86fe7bde7aa5e31204/.agents)
share the instruction forwarders, `.agents` conventions, Git patch check
and native provider layout. Their state, package reviewers, verifier
instructions and examples are package-specific.

- Demo's reviewer scopes cover CLI behavior, workflow assertions, Hspec,
  and the executable's dependencies. They use the root Stack lock and Demo CI matrix.
- Demo's explicit full patch check calls the existing offline verifier.
  Session hooks stay lightweight. Codex, Claude and Gemini include opt-in
  patch hook examples. Copilot retains the revision context hook and has
  a dedicated development-environment setup workflow.
- Demo follows [Synergo's offline fixture and live check separation](https://github.com/9rove/synergo/blob/00b91eb840970c997a94ce4946a289ab9be7d41f/docs/HARNESS_ENGINEERING.md).

## Issue #8 verification

The harness candidate was checked on Linux with Stack 3.11.1,
GHC 9.10.3 and Hpack 0.39.6.

| Check | Observed result |
| --- | --- |
| `bash ci/verify.sh` on the starting revision | Two Hspec examples passed and the generated Cabal descriptor matched. |
| `bash .agents/commands/check-patch.sh` and `bash .agents/commands/check-patch.sh --verify` | Both passed. The full command ran verification with two passing Hspec examples. |
| `bash .agents/commands/check-patch.sh --verify --system-ghc --compiler ghc-9.10.3 --rerun-tests` | Both Hspec examples passed with the CI compiler flags. |
| `bash -n` on tracked shell entry points and `git diff --cached --check` in a temporary candidate index | Both passed. A disposable Git fixture also confirmed rejection of staged and unstaged whitespace and verified argument and exit status forwarding. |
| Local documentation and provider configuration check | All candidate-tracked Markdown destinations and anchors resolved, including both instruction imports. Python parsed JSON, TOML and YAML. The registered Copilot hook reported the current revision, and all three opt-in patch hook commands ran with their expected output. |
| `codex execpolicy check --rules .codex/rules/haskell-publish.rules.example -- cabal upload demo.tar.gz` | The example parsed and returned a prompt decision. |
| `copilot instruction list --json`, `copilot skill list --json` and `copilot config --repo respectGitignore` | Copilot CLI 1.0.122 discovered the instructions, scope and skills. The repository setting reported true. |
| `actionlint .github/workflows/copilot-setup-steps.yml` and `stack --system-ghc --no-install-ghc --lock-file error-on-write build --test --only-dependencies` | The new workflow passed static lint and its dependency setup command passed locally. |
| `stack run ollama-demo` in a tmux terminal | Enter walked the transcript to the final reply and stayed there on another Enter. r returned to the question. q exited with status zero. |

At the #8 handoff, hosted CI including GHC 9.10.2, hosted Copilot setup and
interactive provider loading were pending.
