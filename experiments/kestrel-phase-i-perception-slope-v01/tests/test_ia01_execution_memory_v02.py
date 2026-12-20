from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
PILOT = ROOT / "experiments" / "ff-kestrel-00n" / "phase-b-r2-semantic-contract-reconciliation-v01" / "revisions" / "release-13" / "pilot"
SRC = Path(__file__).resolve().parents[1] / "src"
sys.path.insert(0, str(SRC))
sys.path.insert(0, str(PILOT))

from run_ia01_fit_memory_safe_v02 import discard_unused_candidate_enumerations  # noqa: E402


class IA01ExecutionMemoryV02Tests(unittest.TestCase):
    def test_discards_only_reconstructed_candidate_lists(self) -> None:
        built = {
            "mentions": {"gold": {}},
            "nodes": {"node": {}},
            "positive_records": {("node",): []},
            "all_mention_candidates": [(0, 1)],
            "all_evidence_candidates": [(0, 1)],
        }
        self.assertEqual(
            discard_unused_candidate_enumerations(built),
            {"mentions": {"gold": {}}, "nodes": {"node": {}}, "positive_records": {("node",): []}},
        )


if __name__ == "__main__":
    unittest.main()
