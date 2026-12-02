"""WTNS-007: Unit Tests for Menu Admission Repairs (R1, R2, R3) and Budget/Determinism Invariants."""
from __future__ import annotations

import importlib
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS007 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns007")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))
sys.path.insert(0, str(ROOT_WTNS007))

from contract import CANDIDATE, digest  # noqa: E402
import menu_v07  # noqa: E402


def _make_case(before_bytes: bytes, after_bytes: bytes, question: str, subject: str) -> tuple[dict, dict[str, bytes]]:
    case = {
        "id": "synthetic-unit",
        "question": question,
        "subject": subject,
        "scope": "unit test",
        "before": {
            "source_id": "src-before",
            "version_id": "v1",
            "sha256": digest(before_bytes),
        },
        "after": {
            "source_id": "src-after",
            "version_id": "v1",
            "sha256": digest(after_bytes),
        },
    }
    return case, {"before": before_bytes, "after": after_bytes}


class TestMenuV07(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._tmp = TemporaryDirectory(prefix="wtns007-ut-")
        with ZipFile(CANDIDATE / "source.zip") as zf:
            for name in ("incumbent_propose.py", "evidence_menu.py"):
                (Path(cls._tmp.name) / name).write_bytes(zf.read(name))
        sys.path.insert(0, cls._tmp.name)
        cls.incumbent_mod = importlib.import_module("incumbent_propose")

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def test_r1_header_decoupling_and_deduplication(self):
        """R1 decouples repeated long breadcrumb headers from body cap and charges each heading span at most once."""
        long_h1 = "# Very Long Technical System Specification With Repeated Breadcrumb Context Tokens Alpha Beta Gamma Delta Epsilon Zeta Eta\n\n"
        long_h2 = "## Detailed Architecture Qualification Constraint Section With Repeated Header Context Words Theta Iota Kappa Lambda Mu Nu Xi\n\n"
        body1 = "Gate checks latency and memory rules. " * 42 + "\n\n"
        body2 = "Gate denies deployment unless latency passes every threshold. " * 8 + "\n"
        doc = (long_h1 + long_h2 + body1 + body2).encode("utf-8")
        case, raw = _make_case(doc, doc, "What does the qualification gate require for latency and memory?", "qualification gate")

        # Without R1, long breadcrumb headers push body1 (286 body tok + ~38 header tok > 320) into deferred!
        rows_no_r1, tr_no_r1 = menu_v07.select_v07(case, raw, self.incumbent_mod, 2048, False, False, False)
        rows_r1, tr_r1 = menu_v07.select_v07(case, raw, self.incumbent_mod, 2048, True, False, False)

        self.assertGreater(len(tr_no_r1["deferred_structural_units"]), 0)
        self.assertEqual(len(tr_r1["deferred_structural_units"]), 0)
        self.assertLessEqual(tr_r1["token_charge"], 2048)
        self.assertGreater(len(rows_r1), 0)
        # Check that second region under same heading pays 0 contextual_overhead for already-charged heading spans
        before_rows = [r for r in rows_r1 if r["side"] == "before"]
        self.assertGreaterEqual(len(before_rows), 2)
        self.assertEqual(before_rows[1]["contextual_overhead"], 0)

    def test_r2_subsumption_prevents_subwindow_occlusion(self):
        """R2 allows a complete multi-block parent region to subsume a smaller sub-window within exact budget."""
        doc = (
            "# Benchmark Report\n\n"
            "## Joint Surface Ablation\n\n"
            "The joint surface ablation measures latency and accuracy across all buckets.\n\n"
            "| Bucket | Latency | Accuracy |\n"
            "| --- | ---: | ---: |\n"
            "| A | 12.1 ms | 98.4% |\n"
            "| B | 14.3 ms | 97.9% |\n\n"
            "However, bucket C is excluded because the adverse qualification floor was not met.\n"
        ).encode("utf-8")
        case, raw = _make_case(
            doc, doc,
            "What did the joint surface ablation measure for latency, accuracy, and excluded buckets?",
            "joint surface ablation",
        )
        rows, trace = menu_v07.select_v07(case, raw, self.incumbent_mod, 2048, True, True, False)
        before_rows = [r for r in rows if r["side"] == "before"]
        # Entire 3-block section (prose + table + adverse caveat) should be admitted as ONE intact region!
        self.assertEqual(len(before_rows), 1)
        self.assertIn("bucket C is excluded", before_rows[0]["text"])
        self.assertIn("98.4%", before_rows[0]["text"])
        self.assertLessEqual(trace["token_charge"], 2048)

    def test_r3_bounded_cross_heading_consolidation_and_h1_guard(self):
        """R3 merges contiguous sibling sections sharing continuity & root H1, but never crosses different H1 roots or non-contiguous gaps."""
        doc_same_h1 = (
            "# Compositor Receipt\n\n"
            "## Bounded memory\n\n"
            "The compositor memory budget stays bounded at 16 MiB during parallel digest computation.\n\n"
            "## Certified performance\n\n"
            "Parallel digest computation achieved 3.4x speedup within the 16 MiB memory budget.\n"
        ).encode("utf-8")
        doc_diff_h1 = (
            "# Document One\n\n"
            "## Section A\n\n"
            "The compositor memory budget stays bounded at 16 MiB during parallel digest computation.\n\n"
            "# Document Two\n\n"
            "## Section B\n\n"
            "Parallel digest computation achieved 3.4x speedup within the 16 MiB memory budget.\n"
        ).encode("utf-8")
        case, raw = _make_case(
            doc_same_h1, doc_diff_h1,
            "What is the compositor memory budget and parallel digest speedup?",
            "compositor memory digest",
        )
        rows, trace = menu_v07.select_v07(case, raw, self.incumbent_mod, 2048, True, True, True)
        before_rows = [r for r in rows if r["side"] == "before"]
        after_rows = [r for r in rows if r["side"] == "after"]

        # Same H1 + contiguous + shared query/subject terms -> consolidated into 1 cross-heading region!
        self.assertEqual(len(before_rows), 1)
        self.assertTrue(before_rows[0]["cross_heading"])
        self.assertIn("16 MiB", before_rows[0]["text"])
        self.assertIn("3.4x speedup", before_rows[0]["text"])

        # Different H1 roots -> MUST NOT consolidate across unrelated top-level documents!
        self.assertEqual(len(after_rows), 2)
        self.assertTrue(all(not r["cross_heading"] for r in after_rows))
        self.assertLessEqual(trace["token_charge"], 2048)

    def test_strict_budget_and_determinism_invariants(self):
        """Token limit, region limit (<=24), valid UTF-8/SHA-256 spans, and byte-exact replay determinism."""
        sections = ["# Spec\n\n"]
        for i in range(20):
            sections.append(f"## Gate {i}\n\nGate {i} requires latency verification and rejects unverified claims with caveat {i}.\n\n")
        doc = "".join(sections).encode("utf-8")
        case, raw = _make_case(doc, doc, "Which gates require latency verification and reject unverified claims?", "gates latency")

        for limit in (300, 800, 2048):
            r1, t1 = menu_v07.select_v07(case, raw, self.incumbent_mod, limit, True, True, True)
            r2, t2 = menu_v07.select_v07(case, raw, self.incumbent_mod, limit, True, True, True)
            self.assertEqual(r1, r2)
            self.assertEqual(t1, t2)
            self.assertLessEqual(t1["token_charge"], limit)
            self.assertLessEqual(len(r1), menu_v07.REGION_LIMIT)
            for row in r1:
                ev = row["evidence"]
                chunk = raw[row["side"]][ev["byte_start"]:ev["byte_end"]]
                self.assertEqual(digest(chunk), ev["span_sha256"])
                chunk.decode("utf-8", errors="strict")


if __name__ == "__main__":
    unittest.main(verbosity=2)
