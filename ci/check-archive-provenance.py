"""Build and check the installed CLI against the released and candidate archives."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile


CI = Path(__file__).resolve().parent
PINS = json.loads((CI / "archive-inputs.json").read_text())
LIBRARIES = PINS["libraries"]
HACKAGE = {"type": "secure-repo", "uri": "https://hackage.haskell.org/"}
TARGETS = ("exe:ollama-demo", "test:spec")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


def archive_name(name):
    return f"{name}-{LIBRARIES[name]['version']}.tar.gz"


def descriptor_hash(archive, name):
    package_id = f"{name}-{LIBRARIES[name]['version']}"
    with tarfile.open(archive) as source:
        with source.extractfile(f"{package_id}/{name}.cabal") as descriptor:
            return hashlib.file_digest(descriptor, "sha256").hexdigest()


def expected_sources(work, replacement=None):
    expected = {}
    for name, pins in LIBRARIES.items():
        local = name == replacement
        source = ({"type": "local-tar", "path": str(work / "archives" / archive_name(name))}
                  if local else {"type": "repo-tar", "repo": HACKAGE})
        expected[name] = {
            "version": pins["version"], "source": source,
            **pins["candidate" if local else "release"],
        }
    return expected


class SourceMismatch(ValueError):
    """The build selected a different source from the requested archive."""

    def __init__(self, mismatches):
        self.mismatches = mismatches
        super().__init__(str(mismatches))


def verify_sources(expected, observed):
    mismatches = {}
    for name, pin in expected.items():
        fields = {
            field: {"expected": pin[field], "observed": observed[name][field]}
            for field in ("version", "source", "sha256", "cabal_sha256")
            if pin[field] != observed[name][field]
        }
        if fields:
            mismatches[name] = fields
    if mismatches:
        raise SourceMismatch(mismatches)


def check_receipt(store, unit):
    receipt, = store.glob(f"*/{unit['id']}/cabal-hash.txt")
    fields = dict(line.split(": ", 1) for line in receipt.read_text().splitlines() if ": " in line)
    require(fields["src"] == unit["pkg-src-sha256"], f"{unit['id']}: receipt source mismatch")
    require(set(fields["deps"].split(", ")) == set(unit["depends"]),
            f"{unit['id']}: receipt dependency mismatch")
    return str(receipt)


def inspect_plan(project, store, cache, demo_source):
    plan = json.loads((project / "dist-newstyle/cache/plan.json").read_text())
    require(plan["compiler-id"] == "ghc-9.10.3", "unexpected plan compiler")
    units = plan["install-plan"]

    def component(name, kind):
        unit, = [unit for unit in units
                 if unit["pkg-name"] == name and unit.get("component-name") == kind]
        return unit

    cli, spec = [component("ollama-demo", target) for target in TARGETS]
    workflows = component("ollama-demo", "lib:demo-workflows")
    api = component("ollama-api", "lib")
    client = component("ollama-client", "lib")

    for caller, dependencies in (
        (cli, [workflows, client]), (spec, [workflows, api, client]),
        (workflows, [api, client]), (client, [api]),
    ):
        for dependency in dependencies:
            require(dependency["id"] in caller["depends"],
                    f"{caller['id']}: missing selected dependency {dependency['id']}")
    require(cli["id"] in spec["exe-depends"], "spec plan lacks the selected CLI build tool")
    for unit in (cli, spec, workflows):
        require(unit["pkg-src"] == {"type": "local", "path": str(demo_source)},
                f"{unit['id']}: unexpected Demo source directory")

    observed = {}
    for unit in (api, client):
        name = unit["pkg-name"]
        source = unit["pkg-src"]
        version = unit["pkg-version"]
        if source["type"] == "repo-tar" and source["repo"] == HACKAGE:
            archive = cache / "hackage.haskell.org" / name / version / f"{name}-{version}.tar.gz"
            cabal_digest = unit["pkg-cabal-sha256"]
        elif source["type"] == "local-tar":
            archive = Path(source["path"])
            cabal_digest = None
        else:
            raise ValueError(f"{name}: unsupported plan source {source}")
        require(sha256(archive) == unit["pkg-src-sha256"], f"{name}: plan and archive bytes differ")
        # Revision-zero releases use the descriptor bundled in the archive.
        bundled_digest = descriptor_hash(archive, name)
        if source["type"] == "repo-tar":
            require(bundled_digest == cabal_digest,
                    f"{name}: selected Hackage descriptor differs from the bundled revision")
        observed[name] = {
            "unit": unit["id"], "version": version, "source": source,
            "sha256": unit["pkg-src-sha256"], "cabal_sha256": bundled_digest,
            "archive": str(archive), "receipt": check_receipt(store, unit),
        }

    bins = [Path(unit["bin-file"]).resolve(strict=True) for unit in (cli, spec)]
    for binary in bins:
        require(binary.is_relative_to(project / "dist-newstyle") and os.access(binary, os.X_OK),
                f"unexpected build output {binary}")
    return observed, bins


def run_logged(command, project, filename):
    log = project / filename
    with log.open("w") as stream:
        result = subprocess.run(command, cwd=project, stdout=stream, stderr=subprocess.STDOUT)
    if result.returncode:
        print(log.read_text()[-6000:], flush=True)
        result.check_returncode()


def sdist(cabal, source, output):
    subprocess.run([*cabal, "sdist", "--ignore-project",
                    f"--builddir={output.parent / 'sdist-dist'}",
                    f"--output-directory={output}"], cwd=source, check=True)


def build_and_check(work, cabal, cache, demo, label, jobs, replacement=None, stale=False):
    project = work / label
    project.mkdir()
    with tarfile.open(demo) as archive:
        archive.extractall(project, filter="data")
    demo_source = project / demo.name.removesuffix(".tar.gz")
    expected = expected_sources(work, replacement)
    packages = [demo_source.name + "/"]
    if replacement:
        packages.append(json.dumps(expected[replacement]["source"]["path"]))
    constraints = ", ".join(f"{name} == {pin['version']}" for name, pin in LIBRARIES.items())
    (project / "cabal.project").write_text(
        f"packages: {' '.join(packages)}\n"
        f"index-state: {PINS['index_state']}\n"
        "active-repositories: hackage.haskell.org:override\n"
        f"constraints: {constraints}\n"
        "optimization: False\n"
        "write-ghc-environment-files: never\n"
    )
    print(f"Building {label}", flush=True)
    run_logged([*cabal, "build", f"-j{jobs}", "--enable-tests", *TARGETS], project, "build.log")
    observed, (cli, spec) = inspect_plan(project, work / "store", cache, demo_source)
    staged = project / "bin" / "ollama-demo"
    staged.parent.mkdir()
    shutil.copy2(cli, staged)
    run_logged(["bash", str(CI / "check-consumer.sh"), "--installed", str(spec), str(staged)],
               project, "consumer.log")
    evidence = {
        "index_state": PINS["index_state"],
        "demo_archive_sha256": sha256(demo), "installed_cli_sha256": sha256(staged),
        "expected": expected, "observed": observed, "mismatches": {},
        "offline_cli_checks": "passed",
    }
    try:
        verify_sources(expected, observed)
    except SourceMismatch as mismatch:
        evidence["mismatches"] = mismatch.mismatches
        write_json(project / "evidence.json", evidence)
        raise
    write_json(project / "evidence.json", evidence)
    print(f"{label}: offline CLI and archive provenance passed", flush=True)

    if stale:
        for name in LIBRARIES:
            claim = expected_sources(work, name)
            try:
                verify_sources(claim, observed)
            except SourceMismatch as mismatch:
                rejected = mismatch.mismatches
            else:
                raise ValueError(f"{label}: accepted the stale {name} archive")
            require(set(rejected) == {name}
                    and set(rejected[name]) == {"source", "sha256", "cabal_sha256"}
                    and rejected[name]["source"]["observed"] == {"type": "repo-tar", "repo": HACKAGE},
                    f"{label}: expected exactly the stale {name} archive mismatch, got {rejected}")
            write_json(project / f"rejected-{name}.json",
                       {**evidence, "expected": claim, "mismatches": rejected})
            print(f"{label}: rejected the stale {name} archive after CLI checks passed", flush=True)
    return {name: unit["unit"] for name, unit in observed.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repos", type=Path, required=True, help="directory containing both Git repositories")
    parser.add_argument("--cache", type=Path, required=True, help="Cabal remote-repo-cache directory")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    require(args.jobs > 0, "jobs must be positive")
    repos = args.repos.resolve(strict=True)
    cache = args.cache.resolve(strict=True)
    work = Path(tempfile.mkdtemp(prefix="ollama-demo-archives."))
    print(f"Archive provenance evidence at {work}", flush=True)
    for variable in ("GHC_PACKAGE_PATH", "CABAL_CONFIG", "OLLAMA_API_KEY"):
        os.environ.pop(variable, None)
    os.environ.update(GHC_ENVIRONMENT="-", CABAL_DIR=str(work / "cabal"))
    require(subprocess.check_output(["ghc", "--numeric-version"], text=True).strip() == "9.10.3",
            "expected GHC 9.10.3")
    require(subprocess.check_output(["cabal", "--numeric-version"], text=True).strip() == "3.16.1.0",
            "expected cabal-install 3.16.1.0")
    config = work / "cabal.config"
    config.write_text(
        "repository hackage.haskell.org\n"
        "  url: https://hackage.haskell.org/\n"
        "  secure: True\n"
        f"remote-repo-cache: {cache}\n"
        f"store-dir: {work / 'store'}\n"
    )
    cabal = ["cabal", f"--config-file={config}"]
    archives = work / "archives"
    archives.mkdir()
    for name, pin in LIBRARIES.items():
        source = work / "exports" / name
        source.mkdir(parents=True)
        commit = pin["candidate"]["commit"]
        export = source.parent / f"{name}.tar"
        subprocess.run(["git", "--no-replace-objects", "-C", str(repos / name), "archive",
                        "--format=tar", f"--output={export}", commit], check=True)
        with tarfile.open(export) as tree:
            tree.extractall(source, filter="data")
        sdist(cabal, source, archives)
        archive = archives / archive_name(name)
        require(sha256(archive) == pin["candidate"]["sha256"]
                and descriptor_hash(archive, name) == pin["candidate"]["cabal_sha256"],
                f"{name}: export of {commit} produced unexpected archive bytes")

    sdist(cabal, CI.parent, archives)
    demo, = archives.glob("ollama-demo-*.tar.gz")

    def check(label, replacement=None, stale=False):
        return build_and_check(work, cabal, cache, demo, label, args.jobs, replacement, stale)

    baseline = check("released")
    candidates = {name: check(f"candidate-{name}", name) for name in LIBRARIES}
    api, client = LIBRARIES
    require(all(candidates[api][name] != baseline[name] for name in LIBRARIES),
            "API substitution must rebuild both API and Client")
    require(candidates[client][client] != baseline[client]
            and candidates[client][api] == baseline[api],
            "Client substitution must change the Client unit and retain the released API unit")
    require(check("stale", stale=True) == baseline, "stale control must select the baseline units")
    for name, units in candidates.items():
        require(check(f"restored-{name}", name) == units,
                f"{name}: restored build did not recover candidate units")
    print("Release, separate candidates, stale controls and restorations passed.", flush=True)


if __name__ == "__main__":
    main()
