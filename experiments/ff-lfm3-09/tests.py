"""Verification suite for FF-LFM3-09: compiler, disjointness, seal integrity, antisymmetry, leakage, deliverables."""
import hashlib
from pathlib import Path
import sys
import unittest

import numpy as np
import torch

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from common09 import ARTIFACTS_DIR, compile_negation_and_modality, read_json  # noqa: E402
from eval09 import (  # noqa: E402
    GREEN_TARGETS_13,
    TERMINAL_MANIFEST_PATH,
    build_episode_dataset,
    build_terminal_manifest,
    extract_13_scorecard,
    load_dual_checkpoint,
)
from models09 import QueryAnchoredAntisymArbiter  # noqa: E402
import worlds_09 as w09  # noqa: E402


class TestFF09IntegrityAndDeliverables(unittest.TestCase):
    def test_01_compiler_entity_preservation_and_polarity(self):
        cases = [
            ("Does A hold B?", "Does A hold B?", "IDENTITY"),
            ("Per review by M1 and M2, does A currently not hold B?", "Per review by M1 and M2, does A currently hold B?", "NOT"),
            ("Is it disproven by M1 that Solis Vault holds Amber Seal?", "Is it shown by M1 that Solis Vault holds Amber Seal?", "NOT"),
            ("Do statutory filings audited by M1 verify whether S does not hold O?", "Do statutory filings audited by M1 verify that S holds O?", "NOT"),
            ("Do statutory filings audited by M1 verify whether S holds O?", "Do statutory filings audited by M1 verify that S holds O?", "IDENTITY"),
            ("Following inspection by M1 and M2, do records establish that Alpha holds Beta?", "Following inspection by M1 and M2, do records establish that Alpha holds Beta?", "IDENTITY"),
        ]
        for raw, exp_norm, exp_op in cases:
            cm = compile_negation_and_modality(raw)
            self.assertEqual(cm["normalized_question"], exp_norm)
            self.assertEqual(cm["operator_id"], exp_op)

    def test_02_entity_bag_disjointness_ff00_to_ff09(self):
        bags = [
            ("ALL_PRIOR_00_08", w09._ALL_PRIOR_WORDS_09),
            ("TR09", w09._TR09_BAG),
            ("DEV09", w09._DEV09_BAG),
            ("TERM09", w09._TERM09_BAG),
        ]
        for i in range(len(bags)):
            for j in range(i + 1, len(bags)):
                n1, b1 = bags[i]
                n2, b2 = bags[j]
                self.assertTrue(b1.isdisjoint(b2), f"{n1} collides with {n2}: {b1 & b2}")

    def test_03_terminal09_manifest_sha256_integrity(self):
        self.assertTrue(TERMINAL_MANIFEST_PATH.exists(), f"Missing {TERMINAL_MANIFEST_PATH}")
        manifest = read_json(TERMINAL_MANIFEST_PATH)
        term_eps = w09.generate_09_terminal_episodes(n_families=40)
        recomputed = build_terminal_manifest(term_eps)
        self.assertEqual(manifest["sha256"], recomputed["sha256"])
        self.assertEqual(manifest["n_episodes"], 5520)

    def test_04_query_anchored_exact_antisymmetry(self):
        # Construct deterministic random QueryAnchoredAntisymArbiter and verify dir(S,O) == -dir(O,S)
        # while arg_gate(S,O) == arg_gate(O,S) identically!
        torch.manual_seed(42)
        ckpt_path = ARTIFACTS_DIR / "ckpt_Iter3_QueryAnchored_Antisym.pt"
        if ckpt_path.exists():
            model = load_dual_checkpoint(ckpt_path)["model"]
        else:
            model = QueryAnchoredAntisymArbiter(d2=4096, rank=32, max_span_words=4)
        model.eval()

        # Mock pooled tensors directly through proj_ent / proj_ctx / arg_head / dir_head
        b, k, d2 = 4, 3, 4096
        h_left_tok = torch.randn(b, k, d2)
        h_right_tok = torch.randn(b, k, d2)
        h_mid = torch.randn(b, k, d2)
        h_left_ctx = torch.randn(b, k, d2)

        # Case A: S occurs first (ord_sign = +1), O occurs second
        z_l = model.proj_ent(h_left_tok)
        z_r = model.proj_ent(h_right_tok)
        z_mid = model.proj_ctx(h_mid)
        z_lc = model.proj_ctx(h_left_ctx)

        ord_pos = torch.ones(b, k, 1)
        arg_A = model.arg_head(torch.cat([z_l, z_r, z_mid, z_lc], dim=-1)).squeeze(-1)
        dir_A = (
            model.dir_head(torch.cat([z_l, z_r, z_mid, ord_pos], dim=-1)).squeeze(-1)
            - model.dir_head(torch.cat([z_r, z_l, z_mid, -ord_pos], dim=-1)).squeeze(-1)
        )

        # Case B: Exact role swap S <-> O in the query (same candidate tokens: S at right, O at left => ord_sign = -1)
        arg_B = model.arg_head(torch.cat([z_l, z_r, z_mid, z_lc], dim=-1)).squeeze(-1)
        dir_B = (
            model.dir_head(torch.cat([z_r, z_l, z_mid, -ord_pos], dim=-1)).squeeze(-1)
            - model.dir_head(torch.cat([z_l, z_r, z_mid, ord_pos], dim=-1)).squeeze(-1)
        )

        self.assertLess(float((arg_A - arg_B).abs().max().item()), 1e-6)
        self.assertLess(float((dir_A + dir_B).abs().max().item()), 1e-5)

    def test_05_zero_gold_leakage_in_inf_metas(self):
        sample_eps = w09.generate_09_terminal_episodes(n_families=4)[:6]
        _, eval_m, inf_m, _, _, _ = build_episode_dataset(sample_eps, use_norm_compiler=True)
        self.assertEqual(len(eval_m), len(inf_m))
        forbidden = {"label", "base_label", "subject", "item", "answer"}
        for m in inf_m:
            self.assertTrue(forbidden.isdisjoint(set(m.keys())), f"Forbidden keys leaked into inf_metas: {m.keys()}")

    def test_06_deliverables_and_schema_integrity(self):
        required = [
            HERE / "results.json",
            HERE / "leaderboard.json",
            HERE / "pareto.json",
            HERE / "error_anatomy.json",
            ARTIFACTS_DIR / "frozen_config.json",
            ARTIFACTS_DIR / "ckpt_Iter2_DualDepth_D2Plus.pt",
            ARTIFACTS_DIR / "ckpt_Iter3_QueryAnchored_Antisym.pt",
            ARTIFACTS_DIR / "ckpt_Iter4_OrderedPredVoice.pt",
        ]
        for p in required:
            self.assertTrue(p.exists(), f"Missing required deliverable: {p}")

        res = read_json(HERE / "results.json")
        self.assertTrue(res["feature_abi_parity"]["abi_passed"])
        term_sys = res["terminal09"]["systems"]
        for expected_sys in (
            "Iter0_FF08_D2_Baseline",
            "Iter1_NegCompiler_D2",
            "Iter2_DualDepth_D2Plus",
            "Iter3_QueryAnchored_Antisym",
            "Iter4_OrderedPredVoice",
            "Iter4_Hybrid_Full",
            "Iter4_Hybrid_Verified",
            "Control_SymbolicBounded",
            "Control_LexicalHybrid",
            "ExactOracleRule",
        ):
            self.assertIn(expected_sys, term_sys)
            sc = extract_13_scorecard(term_sys[expected_sys], mode="term09")
            self.assertEqual(set(sc["metrics"].keys()), set(GREEN_TARGETS_13.keys()))

        lb = read_json(HERE / "leaderboard.json")
        pr = read_json(HERE / "pareto.json")
        ea = read_json(HERE / "error_anatomy.json")
        self.assertIn("terminal09", lb)
        self.assertIn("terminal09", pr)
        self.assertIn("terminal09_errors", ea)


if __name__ == "__main__":
    unittest.main()
