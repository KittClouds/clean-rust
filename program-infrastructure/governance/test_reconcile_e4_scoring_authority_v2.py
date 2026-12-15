"""Synthetic regression checks for the refreshed E4 preflight's scope boundary."""
import copy
import hashlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import reconcile_e4_scoring_authority_v2 as m


class ScopedPreflightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        secret_root = Path(self.temp.name)
        (secret_root / (m.old.ACTOR + ".secret")).write_text("synthetic-token")
        self.scope = patch.object(m.old, "OP", secret_root)
        self.scope.start()
        self.addCleanup(self.scope.stop)
        self.records = []
        self.add("RunCreated", {"run_id": m.old.RUN, "lab": "frozen-fabrique"})
        self.add("ActorRegistered", {"actor_id": m.old.ACTOR, "lab": "frozen-fabrique",
                                    "credential_sha256": hashlib.sha256(b"synthetic-token").hexdigest()})
        self.add("PolicyRegistered", {"stage_id": m.old.STAGE, "policy_hash": m.POLICY})
        for kind, identity in [("SCIENTIFIC", m.SCIENTIFIC), ("EXECUTION", m.EXECUTION)]:
            self.add("SpecBound", {"run_id": m.old.RUN, "stage_id": m.old.STAGE,
                                  "spec_kind": kind, "artifact_id": identity,
                                  "seal_root": m.SPEC_ROOT, "status": "SEALED"})
        self.add("SealVerified", {"run_id": m.old.RUN, "stage_id": m.old.STAGE, "root": m.SPEC_ROOT})
        self.add("AttemptCompleted", {"run_id": m.old.RUN, "stage_id": "E4_0_FRESH_FEATURE_EXTRACTION_V1"},
                 "sha256:233bc67d736b9b51ef8866ffd5e79e2f2179a640543488f7aafdbebc6e05426b")

    def add(self, kind, payload, event_id="synthetic-event"):
        self.records.append({"seq": len(self.records) + 1, "type": kind,
                             "event_id": event_id, "payload": payload})

    def check(self):
        return m.check_native_state({"records": copy.deepcopy(self.records)})

    def test_other_labs_exposure_does_not_spend_e4(self):
        self.add("ExposureOpened", {"run_id": "another-run", "panel_id": "another-panel"})
        self.assertEqual(self.check()["e4_panel_exposures"], 0)

    def test_e4_exposure_under_another_stage_refuses(self):
        self.add("ExposureOpened", {"run_id": m.old.RUN, "stage_id": "another-stage"})
        with self.assertRaisesRegex(ValueError, "truth contact or panel exposure"):
            self.check()

    def test_reserved_panel_under_another_run_refuses(self):
        self.add("ExposureOpened", {"run_id": "another-run", "panel_id": m.old.PANEL})
        with self.assertRaisesRegex(ValueError, "truth contact or panel exposure"):
            self.check()

    def test_e4_truth_contact_refuses(self):
        self.add("ContactRecorded", {"run_id": m.old.RUN, "contact_class": "TRUTH_LABEL"})
        with self.assertRaisesRegex(ValueError, "truth contact or panel exposure"):
            self.check()

    def test_prior_model_contact_is_retained(self):
        self.add("ContactRecorded", {"run_id": m.old.RUN, "stage_id": "extraction", "contact_class": "MODEL"})
        self.assertEqual(len(self.check()["prior_model_contacts"]), 1)

    def test_newer_policy_supersedes_old_and_refuses(self):
        self.add("PolicyRegistered", {"stage_id": m.old.STAGE, "policy_hash": "different"})
        with self.assertRaisesRegex(ValueError, "current scoring policy differs"):
            self.check()

    def test_newer_execution_binding_refuses(self):
        self.add("SpecBound", {"run_id": m.old.RUN, "stage_id": m.old.STAGE,
                              "spec_kind": "EXECUTION", "artifact_id": "different",
                              "seal_root": m.SPEC_ROOT, "status": "SEALED"})
        with self.assertRaisesRegex(ValueError, "prepared binding changed"):
            self.check()

    def test_unexpected_third_spec_refuses(self):
        self.add("SpecBound", {"run_id": m.old.RUN, "stage_id": m.old.STAGE, "spec_kind": "OTHER"})
        with self.assertRaisesRegex(ValueError, "exact spec binding set"):
            self.check()

    def test_scoring_attempt_refuses(self):
        self.add("AttemptStarted", {"run_id": m.old.RUN, "stage_id": m.old.STAGE})
        with self.assertRaisesRegex(ValueError, "scoring attempt already exists"):
            self.check()

    def test_existing_scoring_authority_refuses_reissue(self):
        self.add("AuthorizationIssued", {"run_id": m.old.RUN, "stage_id": m.old.STAGE})
        with self.assertRaisesRegex(ValueError, "authority already exists"):
            self.check()

    def test_missing_extraction_refuses(self):
        self.records.pop()
        with self.assertRaisesRegex(ValueError, "sealed extraction completion missing"):
            self.check()


if __name__ == "__main__":
    unittest.main()
