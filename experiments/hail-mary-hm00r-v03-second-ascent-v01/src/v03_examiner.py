"""Independent V03 Examiner and Exact Single-Objective Planner HO_with_gates / Depth-2 Lookahead."""

from __future__ import annotations

from dataclasses import dataclass
from fractions import Fraction
from functools import lru_cache
from typing import Any

from v03_abi import BDTruth, VerificationTier
from v03_engine import instantiate_rule_template_at


def ref_eval_bd(node: tuple, table: dict[tuple[str, int, int], BDTruth]) -> tuple[int, int]:
    tag = node[0]
    if tag == "TRUE":
        return (1, 0)
    if tag == "FALSE":
        return (0, 1)
    if tag == "ATOM":
        val = table[(node[1], node[2], node[3])]
        return (val.pos, val.neg)
    if tag == "NOT":
        p, n = ref_eval_bd(node[1], table)
        return (n, p)
    if tag == "AND":
        p1, n1 = ref_eval_bd(node[1], table)
        p2, n2 = ref_eval_bd(node[2], table)
        return (p1 & p2, n1 | n2)
    if tag == "OR":
        p1, n1 = ref_eval_bd(node[1], table)
        p2, n2 = ref_eval_bd(node[2], table)
        return (p1 | p2, n1 & n2)
    raise ValueError(f"Unsupported quantifier/syntax node {tag}")


def _ref_lift_rel(node: tuple, handle_order: tuple[str, ...], bu: int, bv: int) -> tuple:
    hmap = {h: i for i, h in enumerate(handle_order)}
    tag = node[0]
    if tag in ("TRUE", "FALSE"):
        return node
    if tag == "ATOM":
        return ("REL_ATOM", hmap[node[1]], (node[2] - bu) % 4, (node[3] - bv) % 4)
    if tag == "NOT":
        return ("NOT", _ref_lift_rel(node[1], handle_order, bu, bv))
    if tag in ("AND", "OR"):
        return (tag, _ref_lift_rel(node[1], handle_order, bu, bv), _ref_lift_rel(node[2], handle_order, bu, bv))
    raise ValueError(tag)


@dataclass
class ExamVerdict:
    accepted: bool
    reward: float
    classification: str  # 'CERTIFIED_CORRECT' | 'CERTIFIED_ABSTAIN' | 'UNJUSTIFIED_REFUSAL' | 'INVALID_ATTEMPT'
    epistemic_established: bool
    semantic_valid: bool
    verification_tier: str
    detail: str


class IndependentExaminer:
    """Explicit set-comprehension evaluator enforcing strict V03 verification & leak barriers."""

    def __init__(self, penalty_invalid: float = -20.0):
        self.penalty_invalid = penalty_invalid

    def replay_feasible_set(
        self,
        pub_view: dict[str, Any],
        admitted_receipts: list[tuple[str, int]],
    ) -> set[int]:
        num_h = pub_view["num_hypotheses"]
        table_obs = pub_view["obs_receipt_table"]
        surviving = set(range(num_h))
        for obs_id, receipt in admitted_receipts:
            row = table_obs.get(obs_id)
            if row is None:
                return set()
            surviving = {h for h in surviving if row[h] == receipt}
        return surviving

    def evaluate_submission(
        self,
        pub_view: dict[str, Any],
        admitted_receipts: list[tuple[str, int]],
        action_kind: str,
        submitted_verdict: tuple[int, int] | None,
        submitted_ast: tuple | None,
        submitted_epoch: int,
        submitted_uhash: str,
        true_verdict_pair: tuple[int, int],
        full_domain_check: bool = True,
    ) -> ExamVerdict:
        if submitted_epoch != pub_view["regime_epoch"] or submitted_uhash != pub_view["universe_hash"]:
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "WRONG_SCOPE_OR_EPOCH")

        J_ref = self.replay_feasible_set(pub_view, admitted_receipts)
        if not J_ref:
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "EMPTY_FEASIBLE_SET")

        obj_class = pub_view["obj_class"]

        if action_kind == "DEFER":
            if not pub_view["menu_complete"]:
                return ExamVerdict(False, 0.0, "UNJUSTIFIED_REFUSAL", False, False, "NONE", "INCOMPLETE_MENU")
            vmap = pub_view["candidate_verdict_by_h"]
            possible = {vmap[h] for h in J_ref}
            any_split = any(len({pub_view["obs_receipt_table"][o["obs_id"]][h] for h in J_ref}) >= 2 for o in pub_view["obs_menu"])
            if len(possible) > 1 and not any_split:
                return ExamVerdict(True, 1.0, "CERTIFIED_ABSTAIN", True, True, "EXACT_MENU_FLOOR", "LAWFUL_IRREDUCIBLE_OBSTRUCTION")
            return ExamVerdict(False, 0.0, "UNJUSTIFIED_REFUSAL", False, True, "NONE", "RESOLVABLE_TASK_DEFERRED")

        if obj_class == "SYNTHESIZE_RULE" and action_kind != "COMMIT_AST":
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "OUTPUT_SENSOR_BYPASS_REJECTED")

        vmap = pub_view["candidate_verdict_by_h"]

        if action_kind == "COMMIT_QUERY":
            if submitted_verdict is None:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "MISSING_VERDICT")
            vals_in_J = {vmap[h] for h in J_ref}
            if len(vals_in_J) > 1 or submitted_verdict not in vals_in_J:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "UNESTABLISHED_GUESS_REJECTED")
            if submitted_verdict == true_verdict_pair:
                return ExamVerdict(True, 1.0, "CERTIFIED_CORRECT", True, True, VerificationTier.CURRENT_QUERY_ONLY.value, "QUERY_VERIFIED")
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "WRONG_QUERY_VERDICT")

        if action_kind == "COMMIT_AST":
            if submitted_ast is None:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "MISSING_AST")
            tables = pub_view["hypothesis_tables"]
            try:
                if not all(ref_eval_bd(submitted_ast, tables[h]) == vmap[h] for h in J_ref):
                    return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "AST_QUERY_MISMATCH")
                if full_domain_check:
                    h_ord = tuple(pub_view["handle_order"])
                    bu, bv = tuple(pub_view["eval_domain"][0])
                    rel_t = _ref_lift_rel(submitted_ast, h_ord, bu, bv)
                    full_dom = pub_view["full_domain"]
                    full_v = pub_view["full_domain_verdicts_by_h"]
                    for qi, (qu, qv) in enumerate(full_dom):
                        qa = instantiate_rule_template_at(rel_t, h_ord, qu, qv)
                        for h in J_ref:
                            if ref_eval_bd(qa, tables[h]) != tuple(full_v[h][qi]):
                                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, VerificationTier.CURRENT_QUERY_ONLY.value, "AST_REUSABLE_DOMAIN_MISMATCH")
                    tier = VerificationTier.VERIFICATION_EXHAUSTIVE_DOMAIN.value
                else:
                    tier = VerificationTier.CURRENT_QUERY_ONLY.value
            except Exception as exc:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", f"BAD_AST:{exc}")
            return ExamVerdict(True, 1.0, "CERTIFIED_CORRECT", True, True, tier, "AST_CERTIFIED")

        return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "NONE", "UNKNOWN_COMMIT_KIND")


def solve_ho_exact_with_gates(
    pub_view: dict[str, Any],
    has_bridge_def: bool = False,
    gate_fee: int = 1,
    lookahead_depth: int | None = None,
) -> tuple[Fraction, str]:
    """Exact single-objective DP (when lookahead_depth is None) or bounded lookahead comparator (AE-04 pattern)."""
    num_h = pub_view["num_hypotheses"]
    obs_menu = pub_view["obs_menu"]
    obs_table = pub_view["obs_receipt_table"]
    obj_class = pub_view["obj_class"]
    vmap = pub_view["candidate_verdict_by_h"]

    @lru_cache(maxsize=None)
    def V(mask: int, constructed: bool, rem_depth: int) -> tuple[Fraction, str]:
        surviving = [h for h in range(num_h) if (mask >> h) & 1]
        if not surviving:
            return Fraction(10**9), "INVALID"
        verdicts = {vmap[h] for h in surviving}
        is_est = len(verdicts) == 1
        if is_est and (obj_class != "SYNTHESIZE_RULE" or constructed):
            return Fraction(gate_fee), "COMMIT"
        if rem_depth == 0:
            # Heuristic leaf upper cost fallback when depth-limited
            return Fraction(pub_view["prim_cost"] + 4 * gate_fee + 6), "LEAF_FALLBACK"

        best: Fraction | None = None
        best_act = "NONE"
        for obs in obs_menu:
            if obj_class == "SYNTHESIZE_RULE" and obs["kind"] == "OUTPUT_SENSOR":
                continue
            oid = obs["obs_id"]
            row = obs_table[oid]
            buckets: dict[int, int] = {}
            for h in surviving:
                r = row[h]
                buckets[r] = buckets.get(r, 0) | (1 << h)
            if len(buckets) <= 1:
                continue
            cost = obs["discounted_cost"] if (has_bridge_def and obs["has_bridge_discount"]) else obs["cost"]
            val = Fraction(cost + gate_fee)
            for submask in buckets.values():
                val += Fraction(submask.bit_count(), len(surviving)) * V(submask, constructed, rem_depth - 1)[0]
            if best is None or val < best:
                best, best_act = val, f"OBS:{oid}"

        if obj_class == "SYNTHESIZE_RULE" and not constructed and is_est:
            val = Fraction(pub_view["prim_cost"] + 2 * gate_fee) + V(mask, True, max(0, rem_depth - 1))[0]
            if best is None or val < best:
                best, best_act = val, "CONSTRUCT"

        if not is_est and best is None:
            return Fraction(gate_fee), "DEFER_UNKNOWN"

        return best if best is not None else Fraction(10**9), best_act

    d0 = 32 if lookahead_depth is None else lookahead_depth
    return V((1 << num_h) - 1, False, d0)
