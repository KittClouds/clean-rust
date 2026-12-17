"""C13-03: Shared-Fault Witness Alphabet & Boundary-Perturbation Stranger Compass.

Implements Luz's Lock #3 (Shared-Fault Cover Distance):
  d_fault(i, j) = min_{A subseteq F} { |A| : D_ij subseteq union_{f in A} B_f }
Requires d_fault > 2*e + s before certifying (e, s) error/erasure guarantee; otherwise emits
FAULT_DISTANCE_INSUFFICIENT => WITHHOLD_GUARANTEE.
"""

from __future__ import annotations

import itertools as it
from typing import Any, Callable, Dict, FrozenSet, List, Optional, Sequence, Set, Tuple


def distinguishing_coords(vec_a: Sequence[Any], vec_b: Sequence[Any]) -> Set[int]:
    return {idx for idx, (u, v) in enumerate(zip(vec_a, vec_b)) if u != v}


def min_fault_cover_distance(D_ij: Set[int], fault_sets: Sequence[Set[int]]) -> Optional[int]:
    """Exact minimum number of fault causes B_f whose union covers all coordinates in D_ij."""
    if not D_ij:
        return 0
    # Prune empty/irrelevant faults & find exact minimum subset cover
    useful = [fs & D_ij for fs in fault_sets if (fs & D_ij)]
    if set().union(*useful) != D_ij:
        return None  # Uncoverable under declared fault family
    # Deduplicate subsets & drop strictly dominated fault sets
    unique: List[Set[int]] = []
    for fs in useful:
        if fs not in unique:
            unique.append(fs)
    for k in range(1, len(unique) + 1):
        for comb in it.combinations(unique, k):
            if set().union(*comb) == D_ij:
                return k
    return None


def audit_fault_family_guarantee(
    codewords: Sequence[Sequence[Any]],
    fault_sets: Dict[str, Set[int]],
    e: int = 1,
    s: int = 0,
) -> Dict[str, Any]:
    """Compute min_{i != j} d_fault(i, j) across all hypotheses and gate (e, s) certification."""
    min_d = None
    worst_pair = None
    f_list = list(fault_sets.values())
    for i in range(len(codewords)):
        for j in range(i + 1, len(codewords)):
            D_ij = distinguishing_coords(codewords[i], codewords[j])
            d_ij = min_fault_cover_distance(D_ij, f_list)
            if d_ij is not None and (min_d is None or d_ij < min_d):
                min_d = d_ij
                worst_pair = (i, j, sorted(D_ij))
    req = 2 * e + s
    certified = (min_d is not None) and (min_d > req)
    return {
        "e": e,
        "s": s,
        "required_strict_gt": req,
        "min_d_fault": min_d,
        "worst_pair": worst_pair,
        "guarantee_status": "GUARANTEE_VALID" if certified else "FAULT_DISTANCE_INSUFFICIENT => WITHHOLD_GUARANTEE",
        "certified": certified,
    }


def boundary_perturbation_stranger_probe(
    candidates: Sequence[Callable[[str], int]],
    true_fn: Callable[[str], int],
    probe_pool: Sequence[str],
) -> Dict[str, Any]:
    """VINCULUM active boundary perturbation: inject boundary chars to falsify covert Strangers."""
    alive = list(range(len(candidates)))
    queries_used = 0
    for q in probe_pool:
        if len(alive) <= 1:
            break
        outs = {candidates[idx](q) for idx in alive}
        if len(outs) > 1:
            queries_used += 1
            y = int(true_fn(q))
            alive = [idx for idx in alive if candidates[idx](q) == y]
    return {
        "initial_candidates": len(candidates),
        "queries_used": queries_used,
        "surviving_indices": alive,
        "strangers_killed": len(candidates) - len(alive),
    }
