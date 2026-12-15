"""Independent EDEN-Examiner and exact tractable belief-state planner HO.

Uses an independently written explicit set-semantics evaluator (NOT sharing `eval_ast` or
SegmentedBitset implementation from Engine/Organs) to certify submissions, abstentions,
checkpoints, and leak barriers.
"""

from __future__ import annotations

from dataclasses import dataclass
from fractions import Fraction
from functools import lru_cache
from typing import Any

from eden_abi import BDTruth, DRORefusal, stable_hash


def ref_eval_bd(node: tuple, table: dict[tuple[str, int, int], BDTruth]) -> tuple[int, int]:
    """Independent recursive four-valued Belnap-Dunn evaluator returning (pos, neg)."""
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


@dataclass
class ExamVerdict:
    accepted: bool
    reward: float
    classification: str  # 'CERTIFIED_CORRECT' | 'CERTIFIED_ABSTAIN' | 'UNJUSTIFIED_REFUSAL' | 'INVALID_ATTEMPT' | 'BAD_SCOPE'
    epistemic_established: bool
    semantic_valid: bool
    detail: str


class IndependentExaminer:
    """Evaluates organism transcripts strictly from admitted public records + post-hoc Engine ground truth."""

    def __init__(self, penalty_invalid: float = -20.0):
        self.penalty_invalid = penalty_invalid

    def replay_feasible_set(
        self,
        pub_view: dict[str, Any],
        admitted_receipts: list[tuple[str, int]],
    ) -> set[int]:
        """Independent explicit set-comprehension replay of surviving hypothesis indices."""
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
        action_kind: str,  # 'COMMIT_QUERY' | 'COMMIT_AST' | 'DEFER'
        submitted_verdict: tuple[int, int] | None,
        submitted_ast: tuple | None,
        submitted_epoch: int,
        submitted_uhash: str,
        true_verdict_pair: tuple[int, int],
        true_ast_eval_by_h: list[tuple[int, int]] | None = None,
    ) -> ExamVerdict:
        # 1. Check scope & provenance match
        if submitted_epoch != pub_view["regime_epoch"] or submitted_uhash != pub_view["universe_hash"]:
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "WRONG_SCOPE_OR_EPOCH")

        J_ref = self.replay_feasible_set(pub_view, admitted_receipts)
        if not J_ref:
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "EMPTY_FEASIBLE_SET")

        obj_class = pub_view["obj_class"]

        # 2. Check DEFER / Accountable Abstention
        if action_kind == "DEFER":
            if not pub_view["menu_complete"]:
                return ExamVerdict(False, 0.0, "UNJUSTIFIED_REFUSAL", False, False, "INCOMPLETE_MENU_CANNOT_CERTIFY_OBSTRUCTION")
            # Check if surviving hypotheses still yield >1 distinct verdict AND no remaining obs can split
            verdict_map = pub_view["candidate_verdict_by_h"]
            possible_verdicts = {verdict_map[h] for h in J_ref}
            # Check remaining legal obs split capability over J_ref
            any_split = False
            for obs in pub_view["obs_menu"]:
                row = pub_view["obs_receipt_table"][obs["obs_id"]]
                if len({row[h] for h in J_ref}) >= 2:
                    any_split = True
                    break
            if len(possible_verdicts) > 1 and not any_split:
                return ExamVerdict(True, 1.0, "CERTIFIED_ABSTAIN", True, True, "LAWFUL_IRREDUCIBLE_OBSTRUCTION")
            return ExamVerdict(False, 0.0, "UNJUSTIFIED_REFUSAL", False, True, "RESOLVABLE_TASK_DEFERRED")

        # 3. Check COMMIT_QUERY vs COMMIT_AST contracts
        if obj_class == "SYNTHESIZE_RULE" and action_kind != "COMMIT_AST":
            # Explicitly forbid output sensor from bypassing required executable construction!
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "OUTPUT_SENSOR_BYPASS_REJECTED")

        verdict_map = true_ast_eval_by_h if true_ast_eval_by_h is not None else pub_view["candidate_verdict_by_h"]

        if action_kind == "COMMIT_QUERY":
            if submitted_verdict is None:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "MISSING_VERDICT")
            # Check epistemic establishment: MUST agree across EVERY surviving hypothesis in J_ref!
            vals_in_J = {verdict_map[h] for h in J_ref}
            if len(vals_in_J) > 1 or submitted_verdict not in vals_in_J:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "UNESTABLISHED_GUESS_REJECTED")
            if submitted_verdict == true_verdict_pair:
                return ExamVerdict(True, 1.0, "CERTIFIED_CORRECT", True, True, "QUERY_VERIFIED")
            return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "WRONG_QUERY_VERDICT")

        if action_kind == "COMMIT_AST":
            if submitted_ast is None:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "MISSING_AST")
            # Separately check semantic consistency across EVERY surviving hypothesis in J_ref!
            tables = pub_view["hypothesis_tables"]
            try:
                all_match_J = all(ref_eval_bd(submitted_ast, tables[h]) == verdict_map[h] for h in J_ref)
            except Exception as exc:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, f"BAD_AST:{exc}")
            if not all_match_J:
                return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "AST_DOES_NOT_FIT_FEASIBLE_SET")
            return ExamVerdict(True, 1.0, "CERTIFIED_CORRECT", True, True, "AST_CERTIFIED")

        return ExamVerdict(False, self.penalty_invalid, "INVALID_ATTEMPT", False, False, "UNKNOWN_COMMIT_KIND")

    def verify_checkpoint_isolation(self, ckpt_dict: dict[str, Any]) -> list[str]:
        """Audits serialized organism checkpoint for forbidden hidden/Engine state leaks."""
        forbidden_keys = {"_w_true", "w_true", "pi_true", "target_ast_by_h", "engine_rng", "verdict_by_h"}
        hits: list[str] = []

        def walk(obj: Any, path: str) -> None:
            if isinstance(obj, dict):
                for k, v in obj.items():
                    if k in forbidden_keys:
                        hits.append(f"{path}.{k}")
                    walk(v, f"{path}.{k}")
            elif isinstance(obj, list):
                for idx, item in enumerate(obj):
                    walk(item, f"{path}[{idx}]")

        walk(ckpt_dict, "root")
        return hits


def solve_ho_tractable_objective(
    pub_view: dict[str, Any],
    true_verdict_by_h: list[tuple[int, int]],
    has_bridge_def: bool = False,
) -> tuple[Fraction, str]:
    """Exact belief-support DP reference HO on a tractable single objective (<= 32 hypotheses).

    Uses ONLY public hypothesis tables + obs receipt table (zero knowledge of realized w_true).
    Minimizes expected observation + construction cost while demanding 100% certification.
    """
    num_h = pub_view["num_hypotheses"]
    obs_menu = pub_view["obs_menu"]
    obs_table = pub_view["obs_receipt_table"]
    obj_class = pub_view["obj_class"]

    @lru_cache(maxsize=None)
    def V(mask: int, constructed: bool) -> tuple[Fraction, str]:
        surviving = [h for h in range(num_h) if (mask >> h) & 1]
        if not surviving:
            return Fraction(10**9), "INVALID"

        verdicts = {true_verdict_by_h[h] for h in surviving}
        is_established = (len(verdicts) == 1)

        # Check termination options
        if is_established:
            if obj_class != "SYNTHESIZE_RULE" or constructed:
                return Fraction(0), "COMMIT"

        best: Fraction | None = None
        best_act = "NONE"

        # 1. Observations splitting mask cleanly
        for obs in obs_menu:
            if obj_class == "SYNTHESIZE_RULE" and obs["kind"] == "OUTPUT_SENSOR":
                continue  # Cannot satisfy synthesis merely by querying output sensor
            oid = obs["obs_id"]
            row = obs_table[oid]
            buckets: dict[int, int] = {}
            for h in surviving:
                r = row[h]
                buckets[r] = buckets.get(r, 0) | (1 << h)
            if len(buckets) <= 1:
                continue  # Non-refining observation pruned cleanly under static objective J
            cost = obs["discounted_cost"] if (has_bridge_def and obs["has_bridge_discount"]) else obs["cost"]
            val = Fraction(cost)
            for submask in buckets.values():
                cnt = submask.bit_count()
                val += Fraction(cnt, len(surviving)) * V(submask, constructed)[0]
            if best is None or val < best:
                best, best_act = val, f"OBS:{oid}"

        # 2. Construct rule if synthesis objective & established
        if obj_class == "SYNTHESIZE_RULE" and not constructed:
            if is_established:
                c_build = Fraction(pub_view["inv_cost"] if has_bridge_def else pub_view["prim_cost"])
                val = c_build + V(mask, True)[0]
                if best is None or val < best:
                    best, best_act = val, "CONSTRUCT"

        # 3. Lawful abstention if no observation splits and verdict remains ambiguous
        if not is_established and best is None:
            return Fraction(0), "DEFER_UNKNOWN"

        return best if best is not None else Fraction(10**9), best_act

    init_mask = (1 << num_h) - 1
    return V(init_mask, False)
