from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
PILOT = ROOT / "experiments" / "ff-kestrel-00n" / "phase-b-r2-semantic-contract-reconciliation-v01" / "revisions" / "release-13" / "pilot"
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
sys.path.insert(0, str(PILOT))

from run_ia01_fit import overlap_sampler  # noqa: E402
from run_ia01_fit_memory_safe import discard_unused_candidate_enumerations  # noqa: E402
from pilot_tasks import sample_candidates, stable_rank  # noqa: E402


class Core:
    stable_rank = staticmethod(stable_rank)


class IA01SamplerTests(unittest.TestCase):
    def test_overlap_arm_keeps_positives_and_fixed_hard_quota_deterministically(self) -> None:
        positives = {(100, 110)}
        hard = [(start, 105) for start in range(20, 100)]
        easy = [(200 + i, 201 + i) for i in range(100)]
        candidates = [*hard, *easy, *positives]
        treatment = overlap_sampler(Core, sample_candidates)

        first = treatment(candidates, positives, 128, 101, "span", "abc")
        second = treatment(candidates, positives, 128, 101, "span", "abc")

        self.assertEqual(first, second)
        self.assertIn((100, 110), first)
        negatives = set(first) - positives
        self.assertEqual(len(negatives), 128)
        self.assertEqual(sum(a < 110 and 100 < b for a, b in negatives), 64)

    def test_uniform_arm_remains_original_sampler(self) -> None:
        positives = {(4, 5)}
        candidates = [(i, i + 1) for i in range(200)]
        expected = sample_candidates(candidates, positives, 128, 202, "span", "def")
        control = sample_candidates(candidates, positives, 128, 202, "span", "def")
        self.assertEqual(control, expected)
        self.assertIn((4, 5), control)
        self.assertEqual(len(set(control) - positives), 128)

    def test_memory_safe_materialization_discards_only_unused_lists(self) -> None:
        built = {
            "mentions": {"gold": {}},
            "nodes": {"node": {}},
            "positive_records": {("node",): []},
            "all_mention_candidates": [(0, 1)],
            "all_evidence_candidates": [(0, 1)],
        }
        result = discard_unused_candidate_enumerations(built)
        self.assertEqual(result, {"mentions": {"gold": {}}, "nodes": {"node": {}}, "positive_records": {("node",): []}})


if __name__ == "__main__":
    unittest.main()
