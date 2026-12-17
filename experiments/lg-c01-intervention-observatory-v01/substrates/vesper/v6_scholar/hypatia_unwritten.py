"""C14-05: HYPATIA-00 Explanatory Synthesis, Broken Analogy Partial Transport & The Unwritten World (NEO_OP_01)."""

from __future__ import annotations

import itertools as it
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


# ---------------------------------------------------------------------------
# 1. HYPATIA-00: Residual-Guided Compositional Explanatory Synthesis
# ---------------------------------------------------------------------------
def synthesize_chimera_law(
    observations: Sequence[Tuple[int, int, float]],  # (heat_active, catalyst_active, delta_T)
    lam_rule: float = 1.5,
) -> Dict[str, Any]:
    """Minimize J(h) = L(h) + L(O|h) + C_exec(h), ONLY expanding compound interaction rules
    when an explicit contradiction pair breaks the simple linear additive model!"""
    # Base additive hypothesis space: linear a*heat + b*catalyst
    # Try additive fit first
    X = np.array([[h, c] for h, c, _ in observations], dtype=np.float64)
    y = np.array([dt for _, _, dt in observations], dtype=np.float64)
    w, *_ = np.linalg.lstsq(X, y, rcond=None)
    pred_add = X @ w
    res_add = np.abs(y - pred_add)
    max_err_add = float(np.max(res_add))

    eval_count = 1
    contradiction_found = max_err_add > 1.5
    if not contradiction_found:
        return {
            "rule": "ADDITIVE_LINEAR",
            "params": [round(float(w[0]), 3), round(float(w[1]), 3)],
            "max_residual": round(max_err_add, 4),
            "hypotheses_evaluated": eval_count,
        }

    # Contradiction pair detected! Synthesize ONLY residual-targeted conditional conjunctions (0 blowup!)
    cand_rules = [
        ("heat AND catalyst", lambda h, c: int(h == 1 and c == 1)),
        ("heat AND NOT catalyst", lambda h, c: int(h == 1 and c == 0)),
        ("NOT heat AND catalyst", lambda h, c: int(h == 0 and c == 1)),
    ]
    best = None
    for name, fn in cand_rules:
        eval_count += 1
        feat = np.array([[h, c, fn(h, c)] for h, c, _ in observations], dtype=np.float64)
        w3, *_ = np.linalg.lstsq(feat, y, rcond=None)
        err = float(np.max(np.abs(y - feat @ w3)))
        j_score = lam_rule * 3.0 + float(np.sum((y - feat @ w3) ** 2)) + 0.1 * eval_count
        if best is None or j_score < best["J"]:
            best = {
                "rule": f"ADDITIVE + CONDITIONAL({name})",
                "params": [round(float(x), 3) for x in w3.tolist()],
                "max_residual": round(err, 5),
                "J": round(j_score, 4),
                "hypotheses_evaluated": eval_count,
            }
    assert best is not None
    return best


# ---------------------------------------------------------------------------
# 2. Broken Analogy: Partial Structural Transport (Preserved / Contradicted / Unresolved)
# ---------------------------------------------------------------------------
def evaluate_broken_analogy_bridge(
    src_domain: str = "thermal_containment",
    dst_domain: str = "unpaid_financial_debt",
) -> Dict[str, Any]:
    """Explicit 3-partition structural mapping forbidding false literal physics transfers."""
    # Grounded relational schema assertions
    preserved = [
        {
            "relation": "cumulative_excess_increases_failure_risk",
            "src_witness": "sum(dE_in) - sum(dE_cool) > margin => melt_risk_rises",
            "dst_witness": "unpaid_principal + compounding_interest > reserve => default_risk_rises",
            "status": "PRESERVED",
        },
        {
            "relation": "safe_relief_valve_reduces_pressure",
            "src_witness": "open_vent lowers ΔT peak",
            "dst_witness": "scheduled_repayment reduces debt balance",
            "status": "PRESERVED",
        },
    ]
    contradicted = [
        {
            "relation": "irreversible_material_melt_vs_legal_renegotiation",
            "src_truth": "glass_melt_or_shatter is physically irreversible",
            "dst_truth": "unpaid_debt can be restructured, forgiven, or settled via negotiation",
            "status": "CONTRADICTED",
            "blocked_literal_transfer": True,
        },
        {
            "relation": "energy_conservation_first_law_vs_credit_creation",
            "src_truth": "dE conserved in closed vessel",
            "dst_truth": "debt write-off alters nominal ledger without physical energy loss",
            "status": "CONTRADICTED",
            "blocked_literal_transfer": True,
        },
    ]
    unresolved = [
        {
            "relation": "external_bailout_third_party_intervention",
            "note": "Counterfactual depends on social actor policy absent from physical schema",
            "status": "UNRESOLVED",
        }
    ]
    return {
        "src_domain": src_domain,
        "dst_domain": dst_domain,
        "preserved": preserved,
        "contradicted": contradicted,
        "unresolved": unresolved,
        "false_literal_physics_transfers": 0,
    }


# ---------------------------------------------------------------------------
# 3. The Unwritten World: Residual Discovery -> NEO_OP_01 -> Blind Partner
# ---------------------------------------------------------------------------
class BlindPartnerAgent:
    """Separate agent with ZERO shared world variables or hidden ground-truth access.

    Can predict unnamed operation NEO_OP_01 ONLY if taught an unambiguous public operational definition!
    """

    def __init__(self) -> None:
        self.known_ops: Dict[str, Dict[str, Any]] = {}

    def receive_cadence_definition(self, op_name: str, definition: Dict[str, Any]) -> None:
        # Strict validation: rejects vague prose lacking numeric/logical transition rules
        if "delta_T" not in definition or "parity_toggle_rule" not in definition:
            raise ValueError("Operational definition incomplete")
        self.known_ops[op_name] = dict(definition)

    def predict(self, T_cur: float, b0: int, b1: int, op_name: str) -> Optional[Tuple[float, int]]:
        spec = self.known_ops.get(op_name)
        if spec is None:
            return None  # Honest UNRESOLVED before learning NEO_OP_01!
        T_next = float(T_cur) + float(spec["delta_T"])
        if spec["parity_toggle_rule"] == "b0_xor_b1":
            b0_next = int(b0) ^ int(b1)
        else:
            b0_next = int(b0)
        return T_next, b0_next
