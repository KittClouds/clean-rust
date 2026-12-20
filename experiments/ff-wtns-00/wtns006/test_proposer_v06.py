"""Unit and contract tests for WTNS-006 typed evidence-bundle proposer."""
import json
from pathlib import Path
import sys
import unittest

ROOT_WTNS006 = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT_WTNS006))

from proposer_v06 import (  # noqa: E402
    TYPED_ROLES, build_typed_bundle_for_region, classify_span_role, content_terms,
    detect_cross_region_conflict_pairs, make_span, project_to_frozen_verifier_proposal,
)


class TestProposerV06(unittest.TestCase):
    def test_typed_roles_distinguish_adverse_temporal_scope_and_conflict(self):
        self.assertEqual(classify_span_role("The benchmark completed in 5.5 seconds."), "support")
        self.assertEqual(classify_span_role("Execution permission is PROHIBITED_UNTIL_DEGEN_RL_01."), "adverse_qualifier")
        self.assertEqual(classify_span_role("Valid until 2026-10-01 cutoff horizon."), "temporal_bound")
        self.assertEqual(classify_span_role("Measured within the Smallpedia validation workload only."), "adverse_qualifier")
        self.assertEqual(classify_span_role("Bounded to this validation workload."), "scope_limit")
        self.assertEqual(classify_span_role("Platform must enable failover; Reliability must disable failover."), "contradicting_claim")

    def test_intra_region_opposing_directives_upgrade_both_to_contradicting_claim(self):
        doc = (
            b"## Failover Policy\n\n"
            b"Platform requirement: must enable automatic failover immediately.\n\n"
            b"Reliability requirement: must disable automatic failover immediately.\n"
        )
        pin = {"source_id": "test", "version_id": "v1", "sha256": "a" * 64}
        head_end = doc.index(b"\n") + 1
        body_start = doc.index(b"Platform")
        row = {
            "side": "after",
            "heading": "Failover Policy",
            "facet": "failover",
            "text": doc[body_start:].decode("utf-8"),
            "evidence": make_span(pin, doc, body_start, len(doc)),
            "context": [make_span(pin, doc, 0, head_end)],
        }
        case = {
            "question": "Is failover enabled or disabled?",
            "subject": "failover",
            "scope": "dev",
            "before": pin,
            "after": pin,
        }
        built = build_typed_bundle_for_region(case, row, doc, content_terms(case["question"]), content_terms(case["subject"]))
        roles = [b["typed_role"] for b in built["evidence_bundle"]]
        self.assertIn("structural_header", roles)
        self.assertIn("contradicting_claim", roles)
        conflict_text = " ".join(b["text"] for b in built["evidence_bundle"] if b["typed_role"] == "contradicting_claim")
        self.assertIn("must enable", conflict_text)
        self.assertIn("must disable", conflict_text)
        self.assertEqual(built["role"], "contradiction")
        self.assertEqual(built["polarity"], "unresolved")
        self.assertTrue(all(r in TYPED_ROLES for r in roles))

    def test_cross_region_conflict_detector_catches_methods_vs_attribution(self):
        rows = [
            {
                "side": "after",
                "text": "Experiment 6 removes the gate, trains 2 passes (R=2), full backprop (no detach), shared adapter.",
                "evidence": {"byte_start": 100, "byte_end": 220},
            },
            {
                "side": "after",
                "text": "Reading: R=2 gains come from full backprop; this is the only thing that changed besides the loss target.",
                "evidence": {"byte_start": 300, "byte_end": 430},
            },
        ]
        pairs = detect_cross_region_conflict_pairs(rows)
        self.assertEqual(len(pairs), 1)
        self.assertEqual(pairs[0][2], "same_side_methods_vs_attribution_conflict")

    def test_verifier_projection_respects_frozen_span_and_byte_limits(self):
        sp = {"source_id": "s", "version_id": "v", "source_sha256": "0" * 64, "byte_start": 0, "byte_end": 5, "span_sha256": "1" * 64}
        prop = {
            "id": "obk8-0",
            "proposer": "wtns006-obligation-ranked-k8",
            "facet": "f",
            "scope": "dev",
            "role": "assertion",
            "polarity": "affirmed",
            "proposition": "x" * 2500,
            "evidence_bundle": [
                {"span": sp, "typed_role": "structural_header"},
                {"span": sp, "typed_role": "support"},
                {"span": sp, "typed_role": "adverse_qualifier"},
                {"span": sp, "typed_role": "temporal_bound"},
                {"span": sp, "typed_role": "scope_limit"},
            ],
            "obligations": ["o"] * 12,
        }
        projected = project_to_frozen_verifier_proposal(prop)
        self.assertLessEqual(len(projected["evidence"]), 4)
        self.assertLessEqual(len(projected["proposition"].encode("utf-8")), 2048)
        self.assertLessEqual(len(projected["obligations"]), 8)


if __name__ == "__main__":
    unittest.main()
