"""Deterministic contract tests for the bounded factorized reader."""
import unittest

import numpy as np
import torch

import factorized_readers as fr


class FactorizedReaderTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.set_num_threads(2)
        torch.set_num_interop_threads(1)
        torch.manual_seed(17)
        cls.x = torch.randn(2, 5, 5, 4096)
        cls.swapped = cls.x.clone()
        cls.swapped[:, :, 0] = cls.x[:, :, 1]
        cls.swapped[:, :, 1] = cls.x[:, :, 0]

    def test_candidate_pair_score_is_symmetric(self):
        for arm in fr.ARMS:
            model = fr.FactorizedReader(arm).eval()
            _, left = model(self.x)
            _, right = model(self.swapped)
            torch.testing.assert_close(left["pair_logits"], right["pair_logits"], rtol=1e-5, atol=1e-6)

    def test_e2_e3_orientation_margin_is_exactly_antisymmetric(self):
        for arm in ("E2", "E3"):
            model = fr.FactorizedReader(arm).eval()
            _, left = model(self.x)
            _, right = model(self.swapped)
            torch.testing.assert_close(left["orientation_margin"], -right["orientation_margin"],
                rtol=1e-5, atol=1e-6)

    def test_candidate_padding_is_masked_but_abstention_remains_available(self):
        model = fr.FactorizedReader("E2").eval()
        logits, _ = model(self.x, [2, 4])
        self.assertTrue(torch.isneginf(logits[0, 4:10]).all())
        self.assertTrue(torch.isneginf(logits[1, 8:10]).all())
        self.assertTrue(torch.isfinite(logits[:, fr.ABSTAIN]).all())

    def test_joint_intervention_zeroes_only_the_symmetric_pair_term(self):
        model = fr.FactorizedReader("E1").eval()
        _, intact = model(self.x)
        _, ablated = model(self.x, intervention="no_joint")
        torch.testing.assert_close(ablated["pair_logits"],
            torch.logsumexp(intact["independent_direction_logits"], dim=-1), rtol=1e-5, atol=1e-6)
        self.assertTrue(torch.count_nonzero(ablated["joint_score"]) == 0)

    def test_candidate_presentation_permutation_preserves_decoded_class(self):
        model = fr.FactorizedReader("E2").eval()
        features = np.random.default_rng(5).standard_normal((3, 5, 5, 4096), dtype=np.float32).astype(np.float16)
        menus = [{"candidates": [{"rank": j + 1} for j in range(n)]} for n in (3, 5, 2)]
        ordinary = fr.candidate_label_logits(model, features, menus)[0]
        permuted = fr.candidate_label_logits(model, features, menus, permute_candidates=True)[0]
        self.assertEqual(ordinary, permuted)

    def test_parameters_are_matched_within_five_percent(self):
        counts = {arm: fr.parameter_count(fr.FactorizedReader(arm)) for arm in fr.ARMS}
        self.assertLessEqual((max(counts.values()) - min(counts.values())) / max(counts.values()), .05)

    def test_train_batch_schedule_has_fixed_family_and_unresolved_exposure(self):
        _, _, labels, _, _ = fr.load_seed(20261202)
        schedule = fr.build_schedule(labels, 20261202, 6)
        self.assertEqual(len(schedule), 6)
        for batch in schedule:
            self.assertEqual(len(batch), 32)
            family_counts = {}
            unresolved = {"NO_OBSERVATION": 0, "REPEATED_ID": 0}
            for i in batch:
                row = labels[i]
                if row["role_scorable"]:
                    family_counts[row["family_id"]] = family_counts.get(row["family_id"], 0) + 1
                else:
                    unresolved[row["unresolved_kind"]] += 1
            self.assertEqual(sorted(family_counts.values()), [4] * 7)
            self.assertEqual(sum(unresolved.values()), 4)
        self.assertEqual(sum(1 for i in schedule[0] if labels[i]["unresolved_kind"] == "NO_OBSERVATION"), 3)
        self.assertEqual(sum(1 for i in schedule[1] if labels[i]["unresolved_kind"] == "NO_OBSERVATION"), 3)
        self.assertEqual(sum(1 for i in schedule[2] if labels[i]["unresolved_kind"] == "NO_OBSERVATION"), 2)

    def test_train_family_correspondence_is_present_and_one_to_one(self):
        _, _, labels, menus, raw = fr.load_seed(20261202)
        by_family = {}
        for i, row in enumerate(labels):
            if row["role_scorable"]:
                by_family.setdefault(row["family_id"], {})[row["role_variant"]] = i
        i = next(i for v in by_family.values() if set(v) == {"MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"}
            for i in [v["MATCH"]] if fr.mapped_class_pairs(menus[i], menus[v["SWAP"]], raw[i], raw[v["SWAP"]], "SWAP"))
        variants = by_family[labels[i]["family_id"]]
        for variant in ("SWAP", "MISMATCH_CTX", "MISMATCH_ENT"):
            pairs = fr.mapped_class_pairs(menus[i], menus[variants[variant]], raw[i], raw[variants[variant]], variant)
            self.assertGreaterEqual(len(pairs), 2)
            self.assertEqual(len({a for a, _ in pairs}), len(pairs))
            self.assertEqual(len({b for _, b in pairs}), len(pairs))

    def test_feature_labels_and_cache_order_are_pinned(self):
        for seed in fr.SEEDS:
            _, features, labels, menus, raw = fr.load_seed(seed)
            self.assertEqual(tuple(features.shape), (552, 5, 5, 4096))
            self.assertEqual([r["id"] for r in labels], [r["id"] for r in menus])
            self.assertEqual([r["id"] for r in labels], [r["prompt_id"] for r in raw])
            self.assertEqual(sum(not r["role_scorable"] and r["unresolved_kind"] == "ROLE_DELETION_CTRL" for r in labels), 0)

    def test_no_cuda_initialization(self):
        self.assertFalse(torch.cuda.is_initialized())

    def test_calibration_omits_unavailable_gold_classes_but_counts_them_as_wrong_ece(self):
        labels = [
            {"role_scorable": True, "gold_ordered_label": 0},
            {"role_scorable": True, "gold_ordered_label": None},
            {"role_scorable": False, "gold_ordered_label": None},
        ]
        probs = [[0.8] + [0.02] * 10, [0.9] + [0.01] * 10, [0.01] * 10 + [0.9]]
        result = fr.calibration_summary(probs, [0, 0, fr.ABSTAIN], labels)
        self.assertEqual(result["multiclass_score_denominator"], 2)
        self.assertEqual(result["unavailable_target_rows"], 1)
        self.assertGreater(result["top_label_ece"], 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
