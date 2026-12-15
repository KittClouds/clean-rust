from __future__ import annotations

import unittest
import hashlib
import json
import tempfile
from pathlib import Path

from score_d09 import CELLS, score_d09, score_frozen_files, validate_evaluation_records


def _fixture():
    primary_families = [f"heldout-{i:02d}" for i in range(24)]
    freeze = {
        "identity": "SSA-D09-EVAL-FREEZE-v01",
        "status": "CHIEF_LIBRARY_REGISTERED_PRECONTACT",
        "sequence_token_cap": 64,
        "silent_truncation": False,
        "tokenizer_sha256": "a" * 64,
        "model_assembly_sha256": "b" * 64,
        "individual_names_disjoint_across_families": True,
        "strata": {
            "construction_heldout": {
                "family_ids": primary_families,
                "worlds_per_family": 8,
                "name_pairs_per_family": 4,
            },
            "familiar_retention": {
                "family_ids": ["familiar-00"],
                "worlds_per_family": 1,
                "name_pairs_per_family": 1,
            },
        },
    }
    groups = []
    targets = []
    for stratum, families, world_count, pair_count in (
        ("construction_heldout", primary_families, 8, 4),
        ("familiar_retention", ["familiar-00"], 1, 1),
    ):
        for family_i, family in enumerate(families):
            for world_i in range(world_count):
                for pair_i in range(pair_count):
                    square_id = f"{stratum}-{family_i}-{world_i}-{pair_i}"
                    pair_id = f"pair-{stratum}-{family_i}-{pair_i}"
                    for cell, target in CELLS.items():
                        row_id = f"{square_id}-{cell}"
                        groups.append({
                            "id": row_id, "square_id": square_id,
                            "stratum": stratum, "family_id": family,
                            "world_id": f"world-{stratum}-{family_i}-{world_i}",
                            "name_pair_id": pair_id,
                            "name_a_id": f"name-a-{stratum}-{family_i}-{pair_i}",
                            "name_b_id": f"name-b-{stratum}-{family_i}-{pair_i}",
                            "cell": cell,
                        })
                        targets.append({"id": row_id, "target_class": target})
    correct = {row["id"]: row["target_class"] for row in targets}
    return freeze, groups, targets, correct, primary_families


def _prediction_set(correct, groups, control_wrong_squares=0):
    predictions = {}
    for arm in ("frozen", "adapted"):
        for seed in (101, 211):
            rows = []
            for group in groups:
                value = correct[group["id"]]
                if (group["stratum"] == "construction_heldout" and
                        arm == "frozen" and
                        group["cell"] == "active_forward"):
                    world_index = int(group["world_id"].rsplit("-", 1)[-1])
                    pair_index = int(group["name_pair_id"].rsplit("-", 1)[-1])
                    if world_index * 4 + pair_index < control_wrong_squares:
                        value = 1 - value
                rows.append({"id": group["id"], "predicted_class": value})
            predictions[(arm, seed)] = rows
    return predictions


class D09ScorerTests(unittest.TestCase):
    def test_owner_freeze_shape_and_disjoint_name_contract(self):
        freeze, groups, targets, _, _ = _fixture()
        group_index, target_index = validate_evaluation_records(freeze, groups, targets)
        self.assertEqual(len(group_index), 3076)
        self.assertEqual(len(target_index), 3076)

    def test_family_cluster_analysis_uses_square_exactness_and_breadth(self):
        freeze, groups, targets, correct, families = _fixture()
        predictions = _prediction_set(correct, groups)
        result = score_d09(freeze, "c" * 64, groups, targets, predictions)
        self.assertEqual(result["primary"]["effect_pp_by_seed"], {"101": 0.0, "211": 0.0})
        self.assertEqual(result["primary"]["families_with_positive_two_seed_mean_effect"], 0)
        self.assertFalse(result["passes_all_proposed_gates"])
        self.assertEqual(len(result["primary"]["family_effects_pp"]), len(families))

    def test_missing_prediction_is_malformed_not_dropped(self):
        freeze, groups, targets, correct, _ = _fixture()
        predictions = _prediction_set(correct, groups)
        predictions[("adapted", 101)] = predictions[("adapted", 101)][1:]
        result = score_d09(freeze, "c" * 64, groups, targets, predictions)
        metric = result["metrics"]["adapted/seed-101/construction_heldout"]
        self.assertEqual(metric["malformed_or_missing"], 1)
        self.assertEqual(metric["rows"], 3072)

    def test_broad_fifteen_point_six_effect_passes_primary_and_retention_gates(self):
        freeze, groups, targets, correct, _ = _fixture()
        predictions = _prediction_set(correct, groups, control_wrong_squares=5)
        result = score_d09(freeze, "c" * 64, groups, targets, predictions)
        self.assertAlmostEqual(result["primary"]["aggregate_effect_pp"], 15.625)
        self.assertTrue(result["primary"]["passes_proposed_primary_gate"])
        self.assertEqual(result["primary"]["families_with_positive_two_seed_mean_effect"], 24)
        self.assertTrue(result["passes_all_proposed_gates"])

    def test_reused_individual_name_across_families_fails_freeze_validation(self):
        freeze, groups, targets, _, _ = _fixture()
        second_family = next(row for row in groups
                             if row["stratum"] == "construction_heldout" and
                             row["family_id"] == "heldout-01")
        second_family["name_a_id"] = "name-a-construction_heldout-0-0"
        with self.assertRaisesRegex(ValueError, "NAME_REUSED_ACROSS_FAMILIES"):
            validate_evaluation_records(freeze, groups, targets)

    def test_prediction_hashes_are_checked_before_reference_files_are_opened(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            freeze_dir = root / "freeze"
            prediction_dir = root / "predictions"
            freeze_dir.mkdir()
            prediction_dir.mkdir()
            freeze_path = freeze_dir / "EVAL-FREEZE-MANIFEST.json"
            freeze_path.write_text(json.dumps({
                "identity": "SSA-D09-EVAL-FREEZE-v01",
                "status": "CHIEF_LIBRARY_REGISTERED_PRECONTACT",
                "reference_files": {
                    "targets": {"filename": "absent-targets.jsonl", "sha256": "a" * 64},
                    "groups": {"filename": "absent-groups.jsonl", "sha256": "b" * 64},
                },
            }), encoding="utf-8")
            freeze_hash = hashlib.sha256(freeze_path.read_bytes()).hexdigest()
            (prediction_dir / "pred.jsonl").write_text("{}\n", encoding="utf-8")
            model_keys = ("frozen_seed_101", "frozen_seed_211",
                          "adapted_seed_101", "adapted_seed_211")
            commitment = {
                "status": "ALL_FOUR_PREDICTIONS_COMMITTED",
                "freeze_manifest_sha256": freeze_hash,
                "prediction_files_sha256": {
                    key: {"filename": "pred.jsonl", "sha256": "0" * 64}
                    for key in model_keys
                },
            }
            commit_path = root / "PREDICTION-COMMIT.json"
            commit_path.write_text(json.dumps(commitment), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "PREDICTION_FILE_HASH:frozen_seed_101"):
                score_frozen_files(freeze_dir, prediction_dir, commit_path)


if __name__ == "__main__":
    unittest.main()
