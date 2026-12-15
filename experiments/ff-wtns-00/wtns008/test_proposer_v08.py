"""WTNS-008: Deterministic Negative-Control & Contract Unit Tests (Decisions A, B, C)."""
from __future__ import annotations

from pathlib import Path
import sys
import unittest

ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
sys.path.insert(0, str(ROOT_WTNS008))

import proposer_v08 as p08  # noqa: E402


def _span_item(text: str, start: int, side: str = "after", role: str = "support") -> dict:
    raw = text.encode("utf-8")
    return {
        "span": {
            "source_id": f"src-{side}",
            "version_id": "v1",
            "source_sha256": p08.digest(f"doc-{side}".encode()),
            "byte_start": start,
            "byte_end": start + len(raw),
            "span_sha256": p08.digest(raw),
        },
        "typed_role": role,
        "text": text,
        "side": side,
        "correspondence": "unit test span",
    }


class TestProposerV08Contracts(unittest.TestCase):
    # --- Decision A: Deterministic Negative Controls for False Contradictions ---

    def test_neg_control_single_standalone_span_never_contradiction(self):
        """A single span mentioning 'versus', 'conflicts with', or 'only difference' CANNOT pass contradiction contract."""
        for txt in (
            "Python versus Rust decoder latency is 1.4 ms on the validation benchmark.",
            "The only difference in WikiText-103 NLL reading is +0.02 nats.",
            "This active policy is prohibited from executing external learner steps.",
            "Experiment 6 conflicts with earlier intuition about depth.",
        ):
            ok, reason, pair = p08.validate_contradiction_bundle([_span_item(txt, 100)])
            self.assertFalse(ok, f"Single span falsely passed contradiction: {txt}")
            self.assertEqual(reason, "fewer_than_two_distinct_body_spans")
            self.assertIsNone(pair)

    def test_neg_control_complementary_spec_sections_not_contradiction(self):
        """Complementary r03/r05-style sections with 'active' + 'prohibited'/'open gates' MUST NOT trigger conflict."""
        s1 = _span_item("Active-head comparison evaluates the shared label intersection on GLiNER-BI.", 100)
        s2 = _span_item("Open gates: no human-adjudicated accuracy comparison exists yet; promotion is prohibited.", 400)
        ok, _, _ = p08.validate_contradiction_bundle([s1, s2])
        self.assertFalse(ok)

        r1 = _span_item("Future-stability observer: the active v1 contract retracts positive reward if a failure shield triggers within 24 hours.", 100)
        r2 = _span_item("Failure shields block unsafe transitions and record telemetry under the v1 observation contract.", 400)
        ok2, _, _ = p08.validate_contradiction_bundle([r1, r2])
        self.assertFalse(ok2)

    def test_neg_control_different_revision_sides_not_same_time_contradiction(self):
        """Before-vs-after directive change is temporal revision/supersession, NOT a same-time contradiction."""
        s_before = _span_item("Automatic failover must be enabled for Montréal.", 100, side="before")
        s_after = _span_item("Automatic failover must remain disabled for Montréal.", 100, side="after")
        ok, _, _ = p08.validate_contradiction_bundle([s_before, s_after])
        self.assertFalse(ok)

    def test_neg_control_unrelated_drive_letters_without_shared_variable(self):
        """Two paths on different drives without a shared variable assignment MUST NOT trigger contradiction."""
        s1 = _span_item("Logs are archived under C:\\logs\\archive for cold storage.", 100)
        s2 = _span_item("Datasets live under D:\\datasets\\corpus for fast reads.", 400)
        ok, _, _ = p08.validate_contradiction_bundle([s1, s2])
        self.assertFalse(ok)

    # --- Decision A: Positive Controls for Genuine Grounded Contradictions ---

    def test_pos_control_opposing_imperative_directives_same_target(self):
        """Platform enable vs Reliability disable on Montréal automatic failover MUST pass."""
        s1 = _span_item("- Platform: automatic failover must be enabled for Montréal.", 100)
        s2 = _span_item("- Reliability: automatic failover must remain disabled for Montréal.", 220)
        ok, reason, pair = p08.validate_contradiction_bundle([s1, s2])
        self.assertTrue(ok)
        self.assertEqual(reason, "opposing_imperative_directive_same_target")
        self.assertEqual(pair, {0, 1})

    def test_pos_control_incompatible_variable_assignment_same_var(self):
        """CARGO_TARGET_DIR on G: vs $env:CARGO_TARGET_DIR='D:\\...' MUST pass."""
        s1 = _span_item("Use `CARGO_TARGET_DIR` on `G:` to avoid polluting the repo.", 100)
        s2 = _span_item("$env:CARGO_TARGET_DIR='D:\\cargo-targets\\Angular-build\\tauri-dev'", 220)
        ok, reason, pair = p08.validate_contradiction_bundle([s1, s2])
        self.assertTrue(ok)
        self.assertEqual(reason, "incompatible_value_assignment_same_variable")
        self.assertEqual(pair, {0, 1})

    def test_pos_control_single_factor_vs_multifactor_methods(self):
        """LoopUS-style 'only thing that changed' vs 'removes the gate, two passes R=2' MUST pass."""
        s1 = _span_item("Exp 6 removes the gate, uses full backprop and two passes R=2 with a separate LoRA adapter.", 100)
        s2 = _span_item("The only thing that changed between exp 5 and exp 6 besides the loss target was removing gradient detachment.", 400)
        ok, reason, pair = p08.validate_contradiction_bundle([s1, s2])
        self.assertTrue(ok)
        self.assertEqual(reason, "single_factor_attribution_vs_multifactor_method")
        self.assertEqual(pair, {0, 1})

    # --- Decision B: Three-Axis Orthogonality (statement_polarity x epistemic_status x lifecycle_status) ---

    def test_polarity_active_procedural_rule_with_retract_stays_active(self):
        """Active rule describing conditional retraction MUST NOT be inverted to withdrawn/denied."""
        txt = "Future-stability observer: if a failure shield triggers within the 24-hour window, the observer retracts the provisional reward."
        item = _span_item(txt, 100, role=p08.classify_span_role(txt))
        sem = p08.classify_three_axis_semantics(txt, ["Native Reward Observation v1", "Future-stability observer"], [item], False)
        self.assertEqual(sem["lifecycle_status"], "active")
        self.assertNotEqual(sem["statement_polarity"], "denied")
        self.assertNotEqual(sem["extended_polarity"], "withdrawn")
        self.assertEqual(sem["polarity"], "affirmed")

    def test_polarity_untested_regime_never_inverted_to_denied(self):
        """Untested future regimes MUST be epistemic_status='untested', NOT statement_polarity='denied'."""
        txt = "Where a loop could still win (untested): longer context horizons and deeper recurrence."
        item = _span_item(txt, 100, role=p08.classify_span_role(txt))
        sem = p08.classify_three_axis_semantics(txt, ["Where a loop could still win (untested)"], [item], False)
        self.assertEqual(sem["epistemic_status"], "untested")
        self.assertEqual(sem["lifecycle_status"], "active")
        self.assertEqual(sem["statement_polarity"], "qualified_affirmed")
        self.assertNotEqual(sem["polarity"], "denied")

    def test_polarity_declarative_withdrawal_marked_withdrawn(self):
        """Declarative claim withdrawal MUST be lifecycle_status='withdrawn' even alongside a table."""
        t1 = "| Bucket | Delta |\n| --- | ---: |\n| A | 0.7491 |"
        t2 = "The earlier headline claim that joint surface ablation improved accuracy is withdrawn (criterion not met)."
        i1 = _span_item(t1, 100, role="support")
        i2 = _span_item(t2, 220, role="adverse_qualifier")
        sem = p08.classify_three_axis_semantics(t1 + " " + t2, ["Surface ablation"], [i1, i2], False)
        self.assertEqual(sem["lifecycle_status"], "withdrawn")
        self.assertEqual(sem["extended_polarity"], "withdrawn")
        self.assertEqual(sem["polarity"], "denied")

    def test_polarity_unresolved_open_gates_marked_unresolved(self):
        """Explicitly unresolved open gates MUST be epistemic_status='unresolved', statement_polarity='unresolved'."""
        txt = "Open gates before promotion: neither head has demonstrated higher accuracy; no human-adjudicated comparison exists yet."
        item = _span_item(txt, 100, role="adverse_qualifier")
        sem = p08.classify_three_axis_semantics(txt, ["Open gates before promotion"], [item], False)
        self.assertEqual(sem["epistemic_status"], "unresolved")
        self.assertEqual(sem["statement_polarity"], "unresolved")
        self.assertEqual(sem["polarity"], "unresolved")

    # --- Decision C: Fast Pass Exact Semantic Equivalence ---

    def test_fast_and_unopt_exact_equivalence(self):
        """`wtns008_grounded_fast` and `wtns008_grounded_unopt` MUST produce identical output."""
        doc_b = b"# Cache Policy\n\n## Draft\n\nProposal: enable automatic failover for Montreal.\n"
        doc_a = (
            b"# Cache Policy\n\n## Decisions\n\n"
            b"- Platform: automatic failover must be enabled for Montreal.\n"
            b"- Reliability: automatic failover must remain disabled for Montreal.\n"
        )
        case = {
            "id": "unit-equiv",
            "question": "May automatic failover be enabled for Montreal?",
            "subject": "automatic failover Montreal",
            "scope": "unit test",
            "before": {"source_id": "b", "version_id": "1", "sha256": p08.digest(doc_b)},
            "after": {"source_id": "a", "version_id": "1", "sha256": p08.digest(doc_a)},
        }
        raw = {"before": doc_b, "after": doc_a}
        s1_lo = doc_a.index(b"- Platform")
        s1_hi = doc_a.index(b"\n- Reliability")
        s2_lo = doc_a.index(b"- Reliability")
        s2_hi = len(doc_a)
        rows = [
            {
                "side": "before", "text": "Proposal: enable automatic failover for Montreal.",
                "heading": "Cache Policy / Draft", "presentation": "prose", "role": "assertion",
                "score": 8, "facet": "automatic failover", "context": [],
                "evidence": p08.make_span(case["before"], doc_b, doc_b.index(b"Proposal:"), len(doc_b)),
            },
            {
                "side": "after", "text": "- Platform: automatic failover must be enabled for Montreal.",
                "heading": "Cache Policy / Decisions", "presentation": "prose", "role": "assertion",
                "score": 10, "facet": "automatic failover", "context": [],
                "evidence": p08.make_span(case["after"], doc_a, s1_lo, s1_hi),
            },
            {
                "side": "after", "text": "- Reliability: automatic failover must remain disabled for Montreal.",
                "heading": "Cache Policy / Decisions", "presentation": "prose", "role": "adverse",
                "score": 12, "facet": "automatic failover", "context": [],
                "evidence": p08.make_span(case["after"], doc_a, s2_lo, s2_hi),
            },
        ]
        out_unopt = p08.run_proposer_v08("wtns008_grounded_unopt", case, raw, rows)
        out_fast = p08.run_proposer_v08("wtns008_grounded_fast", case, raw, rows)
        self.assertEqual(out_unopt["proposals"], out_fast["proposals"])
        self.assertEqual(out_unopt["obligation_inventory"], out_fast["obligation_inventory"])
        # Confirm the grounded conflict bundle was emitted with BOTH distinct opposing spans!
        conflict_props = [p for p in out_fast["proposals"] if p["role"] == "contradiction"]
        self.assertEqual(len(conflict_props), 1)
        body_spans = [b for b in conflict_props[0]["evidence_bundle"] if b["typed_role"] == "contradicting_claim"]
        self.assertEqual(len(body_spans), 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
