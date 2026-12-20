"""Synthetic evaluator and receipt-identity controls; never reads truth files."""
from __future__ import annotations

import hashlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


ENGINE = Path(__file__).resolve().parent
sys.path.insert(0, str(ENGINE))
import audit_commit
import evaluate_development as evaluation
from admission import _verify_hash


def _candidate(index: int, occurrence_id: str | None = None, fact: str | None = None):
    return {"occurrence_id": occurrence_id or f"{index + 1:032x}", "occurrence_index": index,
            "fact": fact or f"Entity{index + 3} is immediately inside Entity{index + 4}.",
            "question": "Which premise gives the immediate container of Entity1? The goal is Entity2.",
            "text": "synthetic"}


class DevelopmentEvaluationTests(unittest.TestCase):
    def test_historical_stop_alignment_is_not_terminal_proof(self):
        self.assertTrue(evaluation._decision_correct(
            {"kind": "STOP", "occurrence_id": "__STOP__"}, "BLOCKED", set()))
        self.assertFalse(evaluation._decision_correct(
            {"kind": "STOP", "occurrence_id": "__STOP__"}, "CONTINUE", {"valid"}))
        # Historical STOP can align with a terminal/no-continue decision, but
        # this result is not a typed COMPLETE or BLOCKED witness.
        self.assertTrue(evaluation._decision_correct(
            {"kind": "STOP", "occurrence_id": "__STOP__"}, "COMPLETE", set()))

    def test_duplicate_occurrence_inherits_source_validity(self):
        request_id = "ab" * 16
        candidates = [_candidate(index) for index in range(36)]
        source = min(candidates, key=lambda row: hashlib.sha256(
            b"FFG1-DUPLICATE-SOURCE-v01\0" + bytes.fromhex(request_id)
            + bytes.fromhex(row["occurrence_id"])).digest())
        duplicate = hashlib.sha256(
            b"FFG1-DUPLICATE-OCCURRENCE-v01\0" + bytes.fromhex(request_id)
            + bytes.fromhex(source["occurrence_id"])).digest()[:16].hex()
        public = {"candidates": candidates}
        valid = {source["occurrence_id"]}
        self.assertEqual(evaluation._duplicate_valid_id(request_id, public, valid), duplicate)
        self.assertIsNone(evaluation._duplicate_valid_id(request_id, public, set()))

    def test_all_eight_rqn_patterns_and_union(self):
        valid = "a1" * 16
        records = []
        truth = {}
        public = {}
        for value in range(8):
            request_id = f"{value + 1:032x}"
            actions = {}
            for index, name in enumerate(evaluation.RQN):
                is_correct = bool(value & (1 << (2 - index)))
                actions[name] = {"kind": "CONTINUE_CANDIDATE", "occurrence_id": valid} if is_correct else {
                    "kind": "STOP", "occurrence_id": "__STOP__"}
            records.append({"request_id": request_id, "surface_arm": "BASE_MIXED", "candidate_count": 36,
                            "candidate_order": [valid], "actions": actions})
            truth[request_id] = {"expected_terminal": "CONTINUE", "valid_first_candidate_ids": [valid]}
            public[request_id] = {"candidates": [{"occurrence_id": valid}]}
        result = evaluation._rqn_atlas(records, truth, public)
        self.assertEqual(set(result["joint_correctness_patterns_R_Q_N_U0"]), {f"{i:03b}" for i in range(8)})
        self.assertEqual(result["oracle_union_ceiling"], 0.875)
        self.assertEqual(result["oracle_union_headroom_over_strongest"], 0.375)

    def test_menu_identity_detects_order_tamper(self):
        request_id = "01" * 16
        order = [f"{i + 1:032x}" for i in range(36)]
        menu_id, menu_digest = audit_commit.menu_identity(request_id, order)
        self.assertEqual(audit_commit.menu_identity(request_id, order), (menu_id, menu_digest))
        changed = list(order)
        changed[0], changed[1] = changed[1], changed[0]
        self.assertNotEqual(audit_commit.menu_identity(request_id, changed), (menu_id, menu_digest))

    def test_sha256_hex_case_is_semantically_irrelevant(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "asset.bin"
            path.write_bytes(b"same bytes, exact digest")
            expected = hashlib.sha256(path.read_bytes()).hexdigest().upper()
            records = []
            _verify_hash(path, expected, "SYNTHETIC", records)
            self.assertEqual(records[0]["status"], "PASS")
            self.assertEqual(records[0]["comparison"], "case-insensitive hexadecimal value")
            with self.assertRaises(ValueError):
                _verify_hash(path, "not-a-sha256", "INVALID", [])

    def test_public_surface_audit_rejects_fact_tamper(self):
        request_id = "cd" * 16
        question = "Which premise gives the immediate container of Entity1? The goal is Entity2."
        candidates = []
        for index in range(36):
            fact = "Entity1 is immediately inside Entity2." if index == 0 else (
                f"Entity{index + 2} is immediately inside Entity{index + 3}.")
            candidates.append({"occurrence_id": f"{index + 1:032x}", "occurrence_index": index,
                              "fact": fact, "question": question,
                              "text": "Premise: " + fact + "\nQuestion: " + question})
        ids = [item["occurrence_id"] for item in candidates]
        universe = hashlib.sha256(audit_commit.canonical(ids)).hexdigest()
        public = {"request_id": request_id, "state_revision": 0, "current": "Entity1", "goal": "Entity2",
                  "question": question, "inventory_complete": True, "candidate_universe_id": universe,
                  "candidates": candidates}
        order = sorted(ids, key=lambda item: hashlib.sha256(
            b"FFG1-CANDIDATE-PERMUTATION-v01\0" + bytes.fromhex(request_id) + bytes.fromhex(item)).digest())
        if order == ids:
            order.reverse()
        by_id = {item["occurrence_id"]: item for item in candidates}
        permuted_candidates = [by_id[item] for item in order]
        state = {"request_id": request_id, "state_revision": 0, "current": "Entity1", "goal": "Entity2",
                 "question": question, "inventory_complete": True, "candidate_universe_id": universe,
                 "candidates": permuted_candidates}
        record = {"surface_arm": "PERMUTED_MIXED", "candidate_count": 36, "candidate_order": order,
                  "candidate_indices": [by_id[item]["occurrence_index"] for item in order],
                  "candidate_facts": [by_id[item]["fact"] for item in order], "current": "Entity1",
                  "goal": "Entity2", "question": question, "candidate_universe_id": universe,
                  "state_digest": hashlib.sha256(audit_commit.canonical(state)).hexdigest()}
        audit_commit.verify_public_surface(record, public)
        tampered = dict(record)
        tampered["candidate_facts"] = list(record["candidate_facts"])
        tampered["candidate_facts"][0] = "Entity1 immediately contains Entity2."
        with self.assertRaises(ValueError):
            audit_commit.verify_public_surface(tampered, public)

    def test_evaluator_refuses_truth_without_committed_prediction_and_audit(self):
        with patch.object(evaluation, "COMMIT_PATH", Path("Z:/definitely-absent/commit.json")), \
                patch.object(evaluation, "AUDIT_PATH", Path("Z:/definitely-absent/audit.json")):
            with self.assertRaises(FileNotFoundError):
                evaluation._validate_and_open_truth()


if __name__ == "__main__":
    unittest.main()
