"""Track B3: Acquired Concepts, Three-Gate Admission & Developmental Gain (Commission 08, attempt a032).

Maintains stable archival identities across representation revisions while strictly separating:
  Gate 1: Computational validity (executes faithfully per algebraic definition)
  Gate 2: Empirical applicability (distinguishes context-limited vs global identity)
  Gate 3: Developmental utility (break-even gains vs search/index/maintenance cost)

Separates ARCHIVE from ACTIVE recruitment:
  P_active(c) subset of P_archive
Never conceals protected deterministic regressions inside a global mean improvement!
"""

from __future__ import annotations

import hashlib
import itertools
import time
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple


@dataclass
class ConceptRecord:
    """Stable archival concept identity with versioned representation & witness contract."""

    concept_id: str
    ops_tuple: Tuple[str, ...]
    rep_version: int
    provenance_origin: str          # "creature_attempt", "speculative_unresolved", "supplied_verified"
    gate1_valid: bool = False
    gate2_applicable_contexts: Tuple[str, ...] = ()
    gate2_underdetermined: bool = False
    gate3_expected_gain: float = 0.0
    status: str = "PROVISIONAL_SPECULATIVE"  # PROVISIONAL_SPECULATIVE, ARCHIVED_INACTIVE, ACTIVE_RECRUITED, RETIRED
    revision_log: List[str] = field(default_factory=list)

    def identity_sha256(self) -> str:
        return hashlib.sha256(f"{self.concept_id}|v{self.rep_version}|{self.ops_tuple}".encode("utf-8")).hexdigest()[:16]


def enumerate_word_bfs_costs(ops: Sequence[str], max_depth: int = 3) -> Dict[str, int]:
    """Exact deduplicated BFS over literal operation words (Ch. XVIII Experiment XVIII-D)."""
    seen = {""}
    frontier = [""]
    out: Dict[str, int] = {}
    checks = 0
    for _ in range(max_depth):
        new: List[str] = []
        for u in frontier:
            for a in ops:
                w = u + a
                checks += 1
                if w in seen:
                    continue
                seen.add(w)
                new.append(w)
                out[w] = checks
        frontier = new
    return out


class ConceptLibraryManager:
    """Three-gate concept registry with contextual recruitment and full cost accounting."""

    def __init__(self, base_primitives: Sequence[str] = ("A", "B", "C", "E", "G")) -> None:
        self.base_primitives = list(base_primitives)
        self.archive: Dict[str, ConceptRecord] = {}
        self.cpu_s = 0.0
        self.total_gate_validation_checks = 0
        self.total_index_lookup_checks = 0

    def storage_bytes(self) -> int:
        return 256 + len(self.archive) * 192

    def propose_concept(
        self,
        concept_id: str,
        ops_tuple: Tuple[str, ...],
        provenance_origin: str = "creature_attempt",
    ) -> ConceptRecord:
        rec = ConceptRecord(
            concept_id=concept_id,
            ops_tuple=ops_tuple,
            rep_version=1,
            provenance_origin=provenance_origin,
            status="PROVISIONAL_SPECULATIVE",
            revision_log=[f"proposed_from:{provenance_origin}"],
        )
        self.archive[concept_id] = rec
        return rec

    def gate1_computational_validity(
        self,
        concept_id: str,
        semantic_fn: Callable[[int], int],
        primitive_fns: Dict[str, Callable[[int], int]],
        domain: Sequence[int] = tuple(range(8)),
    ) -> bool:
        """Gate 1: Verify concept definition faithfully matches composition of its declared primitives."""
        rec = self.archive[concept_id]
        self.total_gate_validation_checks += len(domain)
        ok = True
        for x in domain:
            cur = int(x)
            for p_name in rec.ops_tuple:
                if p_name not in primitive_fns:
                    ok = False
                    break
                cur = primitive_fns[p_name](cur)
            if not ok or semantic_fn(int(x)) != cur:
                ok = False
                break
        rec.gate1_valid = ok
        rec.revision_log.append(f"gate1_valid={ok}")
        return ok

    def gate2_empirical_applicability(
        self,
        concept_id: str,
        cand_a_fn: Callable[[int], int],
        cand_b_fn: Callable[[int], int],
        observed_contexts: Sequence[int],
        heldout_distinguishing_contexts: Sequence[int],
        context_label: str,
    ) -> Dict[str, Any]:
        """Gate 2: Check whether observed evidence distinguishes competing internal hypotheses!"""
        rec = self.archive[concept_id]
        self.total_gate_validation_checks += len(observed_contexts) + len(heldout_distinguishing_contexts)
        obs_agree = sum(cand_a_fn(x) == cand_b_fn(x) for x in observed_contexts)
        held_agree = sum(cand_a_fn(x) == cand_b_fn(x) for x in heldout_distinguishing_contexts)
        underdetermined = (obs_agree == len(observed_contexts)) and (held_agree < len(heldout_distinguishing_contexts))

        rec.gate2_underdetermined = underdetermined
        if not underdetermined and rec.gate1_valid:
            if context_label not in rec.gate2_applicable_contexts:
                rec.gate2_applicable_contexts = rec.gate2_applicable_contexts + (context_label,)
            if rec.status == "PROVISIONAL_SPECULATIVE":
                rec.status = "ARCHIVED_INACTIVE"
        rec.revision_log.append(
            f"gate2({context_label}):obs={obs_agree}/{len(observed_contexts)},held={held_agree}/{len(heldout_distinguishing_contexts)},underdet={underdetermined}"
        )
        return {
            "concept_id": concept_id,
            "obs_agreement": obs_agree,
            "heldout_agreement": held_agree,
            "underdetermined_warning": underdetermined,
            "status": rec.status,
        }

    def gate3_evaluate_utility_and_recruit(
        self,
        concept_id: str,
        p_reusable_in_ctx: float,
        mean_savings_if_used: float = 46.5,
        mean_overhead_if_unused: float = 32.24,
        index_maint_cost: float = 1.0,
    ) -> Dict[str, Any]:
        """Gate 3: Compute net developmental gain Delta_dev(z | c) = p*savings - (1-p)*overhead - maint."""
        rec = self.archive[concept_id]
        net_gain = (float(p_reusable_in_ctx) * mean_savings_if_used) - (
            (1.0 - float(p_reusable_in_ctx)) * mean_overhead_if_unused
        ) - index_maint_cost
        rec.gate3_expected_gain = round(net_gain, 4)

        if not rec.gate1_valid or rec.gate2_underdetermined:
            rec.status = "PROVISIONAL_SPECULATIVE"
        elif net_gain > 0.0:
            rec.status = "ACTIVE_RECRUITED"
        else:
            rec.status = "ARCHIVED_INACTIVE"  # Useful definition preserved with zero search branching overhead!

        rec.revision_log.append(f"gate3(p={p_reusable_in_ctx:.2f}):net={net_gain:.2f}->{rec.status}")
        return {"concept_id": concept_id, "net_gain": rec.gate3_expected_gain, "status": rec.status}

    def recruit_active_vocabulary(
        self,
        context_tag: str,
        mode: str,
        p_reusable: float,
        concept_id: str = "M_BC",
        macro_token: str = "BC",
    ) -> Tuple[List[str], int]:
        """Return (active_ops, recruitment_lookup_cost_checks) for each developmental policy."""
        self.total_index_lookup_checks += 1
        base = list(self.base_primitives)

        if mode == "1_FROZEN_VOCAB":
            return base, 0
        if mode == "2_UNRESTRICTED_MACRO_APPEND":
            return base + [macro_token], 0
        if mode == "2b_UNRESTRICTED_MACRO_PRIORITIZED":
            return [macro_token] + base, 0
        if mode == "3_GLOBALLY_UTILITY_GATED":
            # Evaluates global p=0.08 across entire 125-word population (< 0.4094 break-even) -> inactive!
            g3 = self.gate3_evaluate_utility_and_recruit(concept_id, p_reusable_in_ctx=0.08, index_maint_cost=0.5)
            return (base + [macro_token], 1) if g3["status"] == "ACTIVE_RECRUITED" else (base, 1)
        if mode == "4_CONTEXTUAL_RECRUITMENT":
            g3 = self.gate3_evaluate_utility_and_recruit(concept_id, p_reusable_in_ctx=p_reusable, index_maint_cost=0.5)
            if g3["status"] == "ACTIVE_RECRUITED":
                return [macro_token] + base, 1
            return base, 1
        if mode == "5_INDEXED_SPECTROMETER_CONCEPT":
            # Uses indexed lookup charging 2 bits/checks per query to conditionally prioritize macro ONLY when applicable
            g3 = self.gate3_evaluate_utility_and_recruit(concept_id, p_reusable_in_ctx=p_reusable, index_maint_cost=2.0)
            if g3["status"] == "ACTIVE_RECRUITED":
                return [macro_token] + base, 2
            return base, 2
        if mode == "6_ARCHIVED_INACTIVE":
            return base, 0
        raise ValueError(f"Unknown recruitment mode: {mode}")
