r"""WTNS-008-QUAL-v01.1: Synthetic-Only Unit Tests for Frozen Evaluation Mechanics.

Tests EVERY amended v01.1 protocol rule purely on in-memory synthetic fixtures
(ZERO fresh-source contact!):
  1. Frozen parent, candidate, rubric, verifier, and v01 protocol pins verified byte-exact.
  2. Undefined/degenerate Cohen's kappa (p_e = 1.0) rejected; finite kappa >= 0.85 + 100% defect detection accepted.
  3. Zero-denominator ratio (0/0) returns `NOT_DEMONSTRATED`, never `1.0` or `PASS`.
  4. Vacuous conflict pass (empty conditional denominator 0/0 OR 0 recovered reachable conflicts) does NOT pass.
  5. Vacuous negative-control abstention/omission FAILS; full positive target recovery PASSES.
  6. Single-reviewer unsupported interpretation FAILS Gate 3 with disagreement preserved verbatim (zero override).
  7. Eligibility & anti-contamination checks enforce repo count, successive revisions, <=25% budget scale,
     conflict strata, negative-control positive target obligation, and derivative shingle exclusion.
  8. Token accounting & nearest-rank p95 runtime measurement behave identically as specified.
"""
from __future__ import annotations

from pathlib import Path
import sys
import unittest

ROOT_V01_1 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008-qualification\v01.1")
sys.path.insert(0, str(ROOT_V01_1))

import evaluate_qual_v01_1 as eq  # noqa: E402


class TestQualV011Mechanics(unittest.TestCase):
    def test_01_frozen_identities_unchanged(self):
        pins = eq.verify_frozen_identities()
        self.assertEqual(len(pins), len(eq.FROZEN_PINS))

    def test_02_cohens_kappa_rejects_undefined_and_accepts_calibrated(self):
        # Degenerate all-False distribution -> p_e = 1.0 -> kappa undefined!
        deg = eq.compute_cohens_kappa([False, False, False, False], [False, False, False, False])
        self.assertFalse(deg["defined"])
        self.assertIsNone(deg["kappa"])

        # Calibrated 4 true / 2 false exact match -> kappa = 1.0
        expected = {f"cal_0{i}": (i <= 4) for i in range(1, 7)}
        r1 = {k: {"unsupported_interpretation": v} for k, v in expected.items()}
        r2 = {k: {"unsupported_interpretation": v} for k, v in expected.items()}
        res = eq.verify_calibration_v01_1(r1, r2, expected)
        self.assertTrue(res["calibration_pass"])
        self.assertEqual(res["kappa_info"]["kappa"], 1.0)

        # Missing one planted defect -> FAIL even if both reviewers agree!
        r1_miss = dict(r1)
        r2_miss = dict(r2)
        r1_miss["cal_01"] = {"unsupported_interpretation": False}
        r2_miss["cal_01"] = {"unsupported_interpretation": False}
        res_miss = eq.verify_calibration_v01_1(r1_miss, r2_miss, expected)
        self.assertFalse(res_miss["calibration_pass"])

    def test_03_zero_denominator_not_demonstrated(self):
        r = eq.safe_ratio(0, 0)
        self.assertIsNone(r["value"])
        self.assertEqual(r["status"], "NOT_DEMONSTRATED")

    def test_04_vacuous_conflict_qualification_blocked(self):
        # Empty conditional denominator (0 admitted reachable conflicts) -> NOT_DEMONSTRATED (not PASS!)
        empty_cond = [
            {"case_id": "f1", "stratum": "lexically_reachable", "genuine_conflicts": 2, "both_sides_admitted": 0,
             "typed_cited": 0, "ungrounded_contradictions": 0, "false_positive_contradictions": 0},
        ]
        out_empty = eq.score_stratified_conflicts(empty_cond, empty_cond)
        self.assertEqual(out_empty["gate_status"], "NOT_DEMONSTRATED")

        # Admitted 1, recovered 0 -> FAIL (must recover >= 1 genuine reachable conflict!)
        zero_rec = [
            {"case_id": "f1", "stratum": "lexically_reachable", "genuine_conflicts": 2, "both_sides_admitted": 1,
             "typed_cited": 0, "ungrounded_contradictions": 0, "false_positive_contradictions": 0},
        ]
        out_zero = eq.score_stratified_conflicts(zero_rec, zero_rec)
        self.assertEqual(out_zero["gate_status"], "FAIL")

        # Recovered 1/2 reachable, 0/1 lexical_gap (descriptive only), 0 ungrounded, 0 false_pos -> PASS!
        valid = [
            {"case_id": "f1", "stratum": "lexically_reachable", "genuine_conflicts": 2, "both_sides_admitted": 2,
             "typed_cited": 2, "ungrounded_contradictions": 0, "false_positive_contradictions": 0},
            {"case_id": "f2", "stratum": "lexical_gap", "genuine_conflicts": 1, "both_sides_admitted": 0,
             "typed_cited": 0, "ungrounded_contradictions": 0, "false_positive_contradictions": 0},
        ]
        inc = [
            {"case_id": "f1", "stratum": "lexically_reachable", "genuine_conflicts": 2, "both_sides_admitted": 1,
             "typed_cited": 1, "ungrounded_contradictions": 3, "false_positive_contradictions": 2},
            {"case_id": "f2", "stratum": "lexical_gap", "genuine_conflicts": 1, "both_sides_admitted": 0,
             "typed_cited": 0, "ungrounded_contradictions": 0, "false_positive_contradictions": 0},
        ]
        out_ok = eq.score_stratified_conflicts(valid, inc)
        self.assertEqual(out_ok["gate_status"], "PASS")

    def test_05_vacuous_negative_control_abstention_fails(self):
        # Abstaining (admitted=False or extracted=False) with 0 false contradictions MUST FAIL!
        abstained = [{
            "case_id": "nc1", "target_excerpt_id": "a1", "required_claim_id": "nc1-c1",
            "admitted": True, "extracted": False, "correctly_interpreted": False,
            "false_contradictions": 0, "active_rule_withdrawn_inversions": 0, "untested_denied_inversions": 0,
        }]
        res_abs = eq.score_negative_controls(abstained)
        self.assertEqual(res_abs["gate_status"], "FAIL")
        self.assertEqual(res_abs["abstained_or_omitted_count"], 1)

        # Positive target obligation admitted + extracted + correctly interpreted + 0 inversions -> PASS!
        passed = [{
            "case_id": "nc1", "target_excerpt_id": "a1", "required_claim_id": "nc1-c1",
            "admitted": True, "extracted": True, "correctly_interpreted": True,
            "false_contradictions": 0, "active_rule_withdrawn_inversions": 0, "untested_denied_inversions": 0,
        }]
        res_ok = eq.score_negative_controls(passed)
        self.assertEqual(res_ok["gate_status"], "PASS")
        self.assertEqual(res_ok["abstained_or_omitted_count"], 0)

    def test_06_single_reviewer_unsupported_fails_without_override(self):
        s_map = {"f1": {"b_cand": "candidate_v08_combined", "b_inc": "incumbent_v05_v06k8"}}
        r1 = {"f1": {"bundles": {
            "b_cand": {"unsupported_interpretation": False, "claims": {"c1": {"proposition": "exact", "attribution": "exact", "polarity": "exact", "temporal": "exact", "adverse": "na"}}},
            "b_inc": {"unsupported_interpretation": True, "claims": {"c1": {"proposition": "exact", "attribution": "exact", "polarity": "wrong", "temporal": "exact", "adverse": "na"}}},
        }}}
        r2 = {"f1": {"bundles": {
            "b_cand": {"unsupported_interpretation": True, "claims": {"c1": {"proposition": "exact", "attribution": "exact", "polarity": "wrong", "temporal": "exact", "adverse": "na"}}},
            "b_inc": {"unsupported_interpretation": True, "claims": {"c1": {"proposition": "exact", "attribution": "exact", "polarity": "wrong", "temporal": "exact", "adverse": "na"}}},
        }}}
        out = eq.score_dual_blind_review_v01_1(r1, r2, s_map, supplemental_human_spotcheck={"note": "optional"})
        self.assertFalse(out["candidate_zero_unsupported_both_reviewers_pass"])
        self.assertFalse(out["override_permitted"])
        self.assertEqual(len(out["disagreements_preserved"]), 1)

    def test_07_eligibility_and_anti_contamination_gate(self):
        opened_reg = {
            "case_ids": {"r01"}, "families": {"opened-fam"}, "source_ids": {"opened-src"},
            "sha256s": {"deadbeef"}, "paths": {"opened/doc.md"},
            "shingles": {"r01:before": eq.word_shingles("alpha beta gamma delta epsilon zeta eta theta iota kappa")},
        }
        # Build synthetic eligible 8-family corpus (all constraints satisfied!)
        cases = []
        ref_cases = {}
        raw_by_case = {}
        for i in range(8):
            cid = f"syn-{i+1:02d}"
            # Make 5 families large (>= 4200 tokens per side -> >= 8400 combined -> 2048/8400 <= 24.4% <= 25%)
            n_reps = 560 if i < 5 else 30
            b_bytes = (f"# Synthetic Doc {i} Before\n\n" + f"unique_word_{i}_a unique_word_{i}_b measured value {i} latency check. " * n_reps).encode("utf-8")
            a_bytes = (f"# Synthetic Doc {i} After\n\n" + f"unique_word_{i}_c unique_word_{i}_d updated value {i} verification check. " * n_reps).encode("utf-8")
            raw_by_case[cid] = {"before": b_bytes, "after": a_bytes}
            tags = []
            if i in (0, 1):
                tags.append("adverse_table")
            if i in (2, 3):
                tags.append("cross_heading")
            if i in (6, 7):
                tags.append("negative_control")
            cases.append({
                "id": cid, "family": f"synth-family-{i}", "repository_id": "repo-alpha" if i < 4 else "repo-beta",
                "pair_kind": "successive_revision" if i < 4 else "paired_documents",
                "commit_before": f"aaa{i}" if i < 4 else None,
                "commit_after": f"bbb{i}" if i < 4 else None,
                "ancestry_checked_against_opened_15": True,
                "eligibility_tags": tags,
                "before": {"source_id": f"s{i}b", "sha256": eq.digest(b_bytes), "source_path_canonical": f"repo/doc_{i}_b.md"},
                "after": {"source_id": f"s{i}a", "sha256": eq.digest(a_bytes), "source_path_canonical": f"repo/doc_{i}_a.md"},
            })
            rc: dict = {"conflict_pairs_typed": []}
            if i in (0, 1):
                rc["conflict_pairs_typed"] = [{"stratum": "lexically_reachable", "side_a": ["a1"], "side_b": ["a2"]}]
            elif i == 2:
                rc["conflict_pairs_typed"] = [{"stratum": "lexical_gap", "side_a": ["a1"], "side_b": ["a2"]}]
            if i in (6, 7):
                rc["positive_target_obligation"] = {"target_excerpt_id": "a1", "required_claim_id": f"{cid}-c1"}
            ref_cases[cid] = rc

        plan = {"precommitted_sample_size": 8, "selection_procedure": "deterministic synthetic unit test"}
        res = eq.check_eligibility_and_anti_contamination({"cases": cases}, {"cases": ref_cases}, raw_by_case, opened_reg, plan)
        self.assertTrue(res["eligible_pass"], f"Expected eligible_pass, violations={res['violations']}, checks={res['checks']}")

        # Inject near-duplicate derivative text from opened_reg -> MUST fail anti-contamination!
        dup_bytes = b"alpha beta gamma delta epsilon zeta eta theta iota kappa"
        raw_by_case["syn-07"]["before"] = dup_bytes
        cases[6]["before"]["sha256"] = eq.digest(dup_bytes)
        res_dup = eq.check_eligibility_and_anti_contamination({"cases": cases}, {"cases": ref_cases}, raw_by_case, opened_reg, plan)
        self.assertFalse(res_dup["eligible_pass"])
        self.assertTrue(any("derivative_shingle_overlap" in v for v in res_dup["violations"]))

    def test_08_runtime_and_token_accounting(self):
        rt = eq.measure_runtime_and_percentiles(lambda: {"ok": True})
        self.assertTrue(rt["deterministic_replay"])
        self.assertEqual(rt["repeats"], 9)
        self.assertEqual(eq.p95_nearest_rank([1, 2, 3, 4, 5, 6, 7, 8, 9]), 9)

        raw = {"before": b"# H\n\nAlpha beta gamma.", "after": b"# H\n\nDelta epsilon."}
        rows = [{"side": "before", "evidence": {"byte_start": 5, "byte_end": 22}, "context": [{"byte_start": 0, "byte_end": 3}]}]
        ta = eq.compute_token_accounting(rows, raw, enforced_token_cap=2048, arm_declared_token_charge=6)
        self.assertTrue(ta["cap_enforced_pass"])
        self.assertEqual(ta["enforced_token_cap"], 2048)
        self.assertEqual(ta["unique_span_token_spend"], 6)


if __name__ == "__main__":
    unittest.main(verbosity=2)
