"""Unit and integration verification tests for FF-LFM3-08."""
import unittest

from common08 import ARTIFACTS_DIR, read_json
from provider08 import PremiseReceipt, decide_applicability
import worlds_08 as w08


class FFLFM308Tests(unittest.TestCase):
    def test_08_lexi_applicability_and_gating(self):
        def _rec(idx, state, margin=0.95, qent=0.05, cent=0.05):
            return PremiseReceipt(
                premise_idx=idx,
                question_text=f"Q{idx}",
                operator_id="IDENTITY",
                state=state,
                state_id={"SUPPORTED": 0, "CONTRADICTED": 1, "UNKNOWN": 2}[state],
                probs=[0.0, 0.0, 0.0],
                margin=margin,
                q_ptr_entropy=qent,
                c_ptr_entropy_max=cent,
                selected_q_subj="A",
                selected_q_obj="B",
                in_inventory={"subj": True, "obj": True},
                matched_evidence=[],
                envelope_warnings=[],
            )

        # All SUPPORTED -> APPLICABLE
        d_app = decide_applicability([_rec(0, "SUPPORTED"), _rec(1, "SUPPORTED")])
        self.assertEqual(d_app["decision"], "APPLICABLE")

        # CONTRADICTED overrides UNKNOWN -> BLOCKED
        d_blk = decide_applicability([_rec(0, "UNKNOWN"), _rec(1, "CONTRADICTED"), _rec(2, "SUPPORTED")])
        self.assertEqual(d_blk["decision"], "BLOCKED")
        self.assertEqual(d_blk["blocking_premises"], [1])

        # Any UNKNOWN without contradiction -> UNKNOWN
        d_unk = decide_applicability([_rec(0, "SUPPORTED"), _rec(1, "UNKNOWN")])
        self.assertEqual(d_unk["decision"], "UNKNOWN")

        # Margin/Entropy gating converts low-confidence SUPPORTED -> UNKNOWN -> action UNKNOWN (never APPLICABLE!)
        d_gate = decide_applicability([_rec(0, "SUPPORTED"), _rec(1, "SUPPORTED", margin=0.20, qent=0.45)], margin_gate=0.45, entropy_gate=0.35)
        self.assertEqual(d_gate["decision"], "UNKNOWN")
        self.assertEqual(d_gate["unknown_premises"], [1])

    def test_08_splits_and_oracle(self):
        self.assertTrue(w08._FF08_BAG.isdisjoint(w08._ALL_PRIOR_WORDS_08))
        eps = w08.generate_08_action_episodes(n_families=40)
        self.assertEqual(len(eps), 4600)
        for e in eps:
            st_list = [w08.symbolic_parser_predict_08(e["observation_text"], p["question"]) for p in e["premises"]]
            for s, p in zip(st_list, e["premises"]):
                self.assertEqual(s, p["label"])
                w08.select_item_conditioned_08(e["observation_text"], p["question"])
            self.assertEqual(w08.symbolic_decide_action(st_list), e["action_label"])

    def test_08_artifacts(self):
        r = read_json(ARTIFACTS_DIR / "results_08.json")
        self.assertTrue(r["feature_abi_parity"]["abi_passed"])
        self.assertEqual(r["feature_abi_parity"]["decision_flips"], 0)
        self.assertAlmostEqual(r["systems"]["ExactOracleRule"]["action_overall"]["accuracy"], 1.0, places=6)
        self.assertIn("FF07_D2_Frozen", r["systems"])
        self.assertIn("FF07_D2_EntropyGated", r["systems"])
        self.assertIn("LexicalGrounder", r["systems"])
        self.assertEqual(len(r["sample_receipts"]), 6)


if __name__ == "__main__":
    unittest.main(verbosity=2)
