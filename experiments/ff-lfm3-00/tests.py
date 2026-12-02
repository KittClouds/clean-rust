"""Self-check verification suite for FF-LFM3-00 data contracts, disjointness, and artifacts."""
import inspect
import math
import unittest

from common import ARTIFACTS_DIR, read_json
from exp_00c_00d import (
    ALL_ANCHORS,
    EVAL_NON_ANCHOR_POOL,
    TRAIN_NON_ANCHOR_POOL,
    build_menu_family,
)
from worlds_00ab import (
    NAMES_TRAIN,
    NOVEL_NAMES,
    apply_operator,
    compile_question,
    generate_00ab_dataset,
    normalize_roles,
    select_item_conditioned,
)


def _all_finite(obj) -> bool:
    if isinstance(obj, float):
        return math.isfinite(obj)
    if isinstance(obj, dict):
        return all(_all_finite(v) for v in obj.values())
    if isinstance(obj, list):
        return all(_all_finite(v) for v in obj)
    return True


class FFLFM300Tests(unittest.TestCase):
    def test_00ab_disjointness_and_balance(self):
        self.assertTrue(set(NAMES_TRAIN).isdisjoint(NOVEL_NAMES))
        rows = generate_00ab_dataset(180, 60)
        train = [r for r in rows if r["split"] == "TRAIN"]
        ev = [r for r in rows if r["split"] == "EVAL"]
        self.assertEqual(len(train), 540)
        self.assertEqual(len({r["family_id"] for r in train}), 180)
        self.assertEqual(len({r["family_id"] for r in ev}), 60)
        self.assertTrue({r["family_id"] for r in train}.isdisjoint({r["family_id"] for r in ev}))

        train_texts = {(r["observation_text"], r["question"]) for r in train}
        ev_base_texts = {(r["observation_text"], r["question"]) for r in ev if r["view"] == "base"}
        self.assertTrue(train_texts.isdisjoint(ev_base_texts))

        # Check balanced completeness in SUPPORTED (state=0) so completeness cannot shortcut.
        train_supp_comp = [r["completeness_bit"] for r in train if r["base_state"] == 0]
        self.assertEqual(sum(train_supp_comp), 90)
        eval_supp_comp = [r["completeness_bit"] for r in ev if r["view"] == "base" and r["base_state"] == 0]
        self.assertEqual(sum(eval_supp_comp), 30)

    def test_input_only_signatures_and_invariants(self):
        self.assertEqual(list(inspect.signature(compile_question).parameters), ["question_text"])
        self.assertEqual(
            list(inspect.signature(select_item_conditioned).parameters),
            ["observation_text", "question_text"],
        )
        self.assertEqual(
            list(inspect.signature(normalize_roles).parameters),
            ["observation_text", "question_text"],
        )

        # Verify UB-07 operator composition
        cq_pos = compile_question("Does Mira hold Nolan?")
        cq_neg = compile_question("Does Mira not hold Nolan?")
        cq_false = compile_question("Is the claim that Mira holds Nolan false?")
        self.assertEqual(cq_pos["operator_id"], "IDENTITY")
        self.assertEqual(cq_neg["operator_id"], "NOT")
        self.assertEqual(cq_false["operator_id"], "NOT")
        self.assertEqual(cq_neg["canonical_question"], cq_pos["canonical_question"])
        self.assertEqual(cq_false["canonical_question"], cq_pos["canonical_question"])

        import numpy as np
        probs = np.array([[0.8, 0.1, 0.1], [0.1, 0.2, 0.7]])
        swapped = apply_operator(probs, "NOT")
        self.assertTrue(np.allclose(swapped[0], [0.1, 0.8, 0.1]))
        self.assertTrue(np.allclose(swapped[1], [0.2, 0.1, 0.7]))

        # Verify UB-12 makes base and unseen_names canonicalized identically per family.
        rows = generate_00ab_dataset(10, 10)
        base_f0 = [r for r in rows if r["split"] == "EVAL" and r["view"] == "base" and r["family_idx"] == 0]
        unseen_f0 = [r for r in rows if r["split"] == "EVAL" and r["view"] == "unseen_names" and r["family_idx"] == 0]
        for rb, ru in zip(base_f0, unseen_f0):
            self.assertEqual(
                normalize_roles(rb["observation_text"], rb["question"]),
                normalize_roles(ru["observation_text"], ru["question"]),
            )

    def test_00cd_menu_contracts(self):
        self.assertTrue(set(TRAIN_NON_ANCHOR_POOL).isdisjoint(EVAL_NON_ANCHOR_POOL))
        for anchor in ALL_ANCHORS:
            ms = build_menu_family("EVAL", 7, anchor, 12, "mixed")
            cont, stop = ms["CONTINUE"], ms["STOP"]
            self.assertEqual(len(cont["candidates"]), 12)
            self.assertEqual(cont["target"], cont["edit_slot"])
            self.assertEqual(stop["target"], 12)
            diffs = [
                i for i in range(12) if cont["candidates"][i]["premise"] != stop["candidates"][i]["premise"]
            ]
            self.assertEqual(diffs, [cont["edit_slot"]])
            if anchor != 0:
                self.assertIsNotNone(cont["decoy_slot"])
                self.assertEqual(len({cont["trap_slot"], cont["edit_slot"], cont["decoy_slot"]}), 3)

    def test_artifacts_exist_and_finite(self):
        insp = read_json(ARTIFACTS_DIR / "model_inspection.json")
        self.assertEqual(insp["hidden_size"], 2048)
        self.assertEqual(insp["num_hidden_layers"], 24)
        self.assertEqual(insp["sliding_window"], 256)
        self.assertEqual(insp["conv_L_cache"], 7)
        for v in insp["hook_vs_output_hidden_states_max_diff"].values():
            self.assertEqual(v, 0.0)

        for fname in ("results_00ab.json", "results_distance.json", "results_00cd.json"):
            path = ARTIFACTS_DIR / fname
            self.assertTrue(path.exists(), f"Missing artifact: {path}")
            data = read_json(path)
            self.assertTrue(_all_finite(data), f"Non-finite values in {fname}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
