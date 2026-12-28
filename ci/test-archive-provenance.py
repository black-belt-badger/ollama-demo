"""Deterministic tests of the source comparison used by the full replay."""

import copy
from pathlib import Path
import runpy
import tempfile
import unittest


verifier = runpy.run_path(str(Path(__file__).with_name("check-archive-provenance.py")))
expected_sources = verifier["expected_sources"]
verify_sources = verifier["verify_sources"]
check_receipt = verifier["check_receipt"]
SourceMismatch = verifier["SourceMismatch"]


class ProvenanceTests(unittest.TestCase):
    def setUp(self):
        self.work = Path("/evidence")
        self.name = "ollama-api"
        self.released = expected_sources(self.work)
        self.candidate = expected_sources(self.work, self.name)

    def test_exact_release_and_candidate_pass(self):
        for expected in (self.released, self.candidate):
            verify_sources(expected, copy.deepcopy(expected))

    def test_stale_release_at_same_version_fails_for_only_replaced_library(self):
        with self.assertRaises(SourceMismatch) as rejected:
            verify_sources(self.candidate, self.released)
        self.assertEqual(set(rejected.exception.mismatches), {self.name})
        self.assertEqual(set(rejected.exception.mismatches[self.name]),
                         {"source", "sha256", "cabal_sha256"})

    def test_same_version_and_path_with_different_archive_bytes_fails(self):
        observed = copy.deepcopy(self.candidate)
        observed[self.name]["sha256"] = self.released[self.name]["sha256"]
        with self.assertRaises(SourceMismatch) as rejected:
            verify_sources(self.candidate, observed)
        self.assertEqual(rejected.exception.mismatches, {
            self.name: {"sha256": {
                "expected": self.candidate[self.name]["sha256"],
                "observed": self.released[self.name]["sha256"],
            }},
        })

    def test_correct_bytes_from_a_different_path_fail(self):
        observed = copy.deepcopy(self.candidate)
        observed[self.name]["source"]["path"] = "/other/ollama-api-0.1.3.0.tar.gz"
        with self.assertRaises(SourceMismatch) as rejected:
            verify_sources(self.candidate, observed)
        self.assertEqual(set(rejected.exception.mismatches[self.name]), {"source"})

    def test_revised_hackage_descriptor_fails(self):
        observed = copy.deepcopy(self.released)
        observed[self.name]["cabal_sha256"] = self.candidate[self.name]["cabal_sha256"]
        with self.assertRaises(SourceMismatch) as rejected:
            verify_sources(self.released, observed)
        self.assertEqual(set(rejected.exception.mismatches[self.name]), {"cabal_sha256"})


class ReceiptTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.store = Path(scratch.name)
        self.unit = {
            "id": "ollama-client-unit", "pkg-src-sha256": "candidate-digest",
            "depends": ["base-unit", "candidate-api-unit"],
        }
        self.receipt = self.store / "ghc-9.10.3" / self.unit["id"] / "cabal-hash.txt"
        self.receipt.parent.mkdir(parents=True)

    def test_receipt_matches_source_and_dependency_ids(self):
        self.receipt.write_text("src: candidate-digest\ndeps: candidate-api-unit, base-unit\n")
        self.assertEqual(check_receipt(self.store, self.unit), str(self.receipt))

    def test_receipt_bound_to_stale_dependency_fails(self):
        self.receipt.write_text("src: candidate-digest\ndeps: released-api-unit, base-unit\n")
        with self.assertRaisesRegex(ValueError, "receipt dependency mismatch"):
            check_receipt(self.store, self.unit)


if __name__ == "__main__":
    unittest.main()
