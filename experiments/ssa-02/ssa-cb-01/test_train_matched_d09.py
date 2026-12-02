from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from train_matched_d09 import (
    FIT_RELEASED, TRAIN_FILES, load_train_bundle, make_update_batches,
    run_fit, token_length_summary, validate_approval,
)


def _sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class MatchedTrainerContractTests(unittest.TestCase):
    def test_preparation_build_refuses_fit_before_reading_any_bundle_or_receipt(self):
        self.assertFalse(FIT_RELEASED)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaisesRegex(PermissionError, "SSA_D09_FIT_RELEASE_LOCKED"):
                run_fit(root / "no-train-bundle", root / "output", root / "no-approval.json")
            self.assertFalse((root / "output").exists())

    def _bundle(self, root: Path) -> Path:
        files = {name: [] for name in TRAIN_FILES}
        cells = ("active_forward", "active_reversed", "passive_forward", "passive_reversed")
        for family_index in range(24):
            for world_index in range(8):
                for cell_index, cell in enumerate(cells):
                    row_id = f"f{family_index}-w{world_index}-{cell_index}"
                    files["TRAIN-INPUTS.jsonl"].append({
                        "id": row_id, "text": "Aster trusts Brin.",
                        "reference_time": {"value": "2026-10-19T00:00:00Z"},
                        "entities": [{"id": "e0", "type": "agent", "name": "Aster"},
                                     {"id": "e1", "type": "agent", "name": "Brin"}],
                        "completeness": {},
                    })
                    files["TRAIN-SPANS.jsonl"].append({
                        "id": row_id, "predicate_span": [6, 12],
                        "entity_spans": {"e0": [[0, 5]], "e1": [[13, 17]]},
                    })
                    files["TRAIN-TARGETS.jsonl"].append({
                        "id": row_id, "target_class": cell_index % 2,
                    })
                    files["TRAIN-GROUPS.jsonl"].append({
                        "id": row_id, "family_id": f"family-{family_index}",
                        "world_id": f"world-{world_index}", "cell": cell,
                    })
        hashes = {}
        for name, records in files.items():
            path = root / name
            path.write_text("".join(json.dumps(row, separators=(",", ":")) + "\n"
                                    for row in records), encoding="utf-8")
            hashes[name] = _sha(path)
        manifest = {
            "identity": "SSA-D09-TRAIN-v01", "status": "TRAIN_ONLY_FROZEN",
            "family_count": 24, "worlds_per_family": 8, "row_count": 768,
            "target_compiler_sha256": "a" * 64,
            "family_catalogue_sha256": "b" * 64,
            "file_sha256": hashes,
        }
        (root / "TRAIN-MANIFEST.json").write_text(json.dumps(manifest), encoding="utf-8")
        return root

    def test_train_bundle_enforces_family_world_cell_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            bundle = load_train_bundle(self._bundle(Path(directory)))
        self.assertEqual(len(bundle["rows"]), 768)
        self.assertEqual(bundle["family_count"], 24)

    def test_approval_is_bound_to_train_manifest_and_registration(self):
        with tempfile.TemporaryDirectory() as directory:
            bundle = load_train_bundle(self._bundle(Path(directory)))
            approval_path = Path(directory) / "APPROVAL.json"
            approval_path.write_text(json.dumps({
                "status": "OWNER_APPROVED_AND_CHIEF_REGISTERED",
                "policy_identity": "SSA-CB-01", "experiment_identity": "SSA-D09-v01",
                "training_authorized": True,
                "train_manifest_sha256": bundle["manifest_sha256"],
                "evaluation_freeze_sha256": "c" * 64,
                "owner_approval_receipt_sha256": "d" * 64,
                "chief_registration_receipt_sha256": "e" * 64,
            }), encoding="utf-8")
            approval = validate_approval(approval_path, bundle)
        self.assertTrue(approval["training_authorized"])

    def test_matched_update_order_is_seeded_and_cycle_balanced(self):
        first = make_update_batches(768, 9201)
        replay = make_update_batches(768, 9201)
        self.assertEqual(first, replay)
        self.assertEqual(len(first), 512)
        self.assertTrue(all(len(batch) == 16 for batch in first))
        self.assertEqual(set(index for batch in first[:48] for index in batch), set(range(768)))

    def test_token_length_receipt_is_exact_and_refuses_over_cap(self):
        summary = token_length_summary([
            {"input_ids": [1, 2, 3]}, {"input_ids": [1, 2, 3, 4]},
        ])
        self.assertEqual(summary["count"], 2)
        self.assertEqual(summary["maximum"], 4)
        self.assertFalse(summary["silent_truncation"])
        with self.assertRaisesRegex(ValueError, "TRAIN_SEQUENCE_LENGTH_AUDIT"):
            token_length_summary([{"input_ids": [0] * 65}])


if __name__ == "__main__":
    unittest.main()
