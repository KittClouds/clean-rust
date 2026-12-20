"""Camp I C10-04: VINCULUM Cultural Witness Portfolios (Commission 10, a043).

Implements smooth-cut potential:
  F(A) = sum_{S in C} w_S * (1 - exp(-beta * r_S(A)))
over BOTH small-world full-cut oracle (2^(n-1)-1 bipartitions, evaluator reference ONLY)
AND scalable bounded vulnerable-cut ledger C_vuln (O(|C_vuln| * |cand|) without enumerating 2^(n-1)-1 cuts!).

Accounts strictly for provenance fault units (`prov_id`) rather than raw graph edges so shared
sensors / redundant derivation echoes never earn false independence credit.
"""

from __future__ import annotations

import itertools
import math
import time
from typing import Any, Dict, FrozenSet, List, Optional, Sequence, Set, Tuple

import numpy as np

Edge = Tuple[int, int]


def norm_edge(u: int, v: int) -> Edge:
    return (u, v) if u < v else (v, u)


def enumerate_all_bipartition_cuts(n: int, base_edges: Sequence[Edge], prov_groups: Optional[Dict[Edge, str]] = None) -> List[Dict[str, Any]]:
    """Small-world oracle ONLY (n <= 10): enumerates all 2^(n-1)-1 nontrivial cuts."""
    e_list = [norm_edge(u, v) for u, v in base_edges]
    cuts = []
    for mask in range(1, (1 << (n - 1))):
        side_a = {0} | {i + 1 for i in range(n - 1) if (mask >> i) & 1}
        if len(side_a) == n:
            continue
        crossing = [e for e in e_list if (e[0] in side_a) != (e[1] in side_a)]
        prov_units = {prov_groups.get(e, f"indep_{e}") for e in crossing} if prov_groups else {f"indep_{e}" for e in crossing}
        cuts.append({"side_a": frozenset(side_a), "crossing_prov_count": len(prov_units), "crossing_edge_count": len(crossing)})
    return cuts


def build_bounded_vulnerable_cut_ledger(
    n: int,
    base_edges: Sequence[Edge],
    prov_groups: Optional[Dict[Edge, str]] = None,
    max_ledger_cuts: int = 24,
    rng: Optional[np.random.Generator] = None,
) -> List[Dict[str, Any]]:
    """Scalable O(1)-size cut ledger (never enumerates 2^(n-1)-1 cuts!):
    Collects singleton vertex cuts, low-degree cluster cuts, and Karger-like random sparse contractions.
    """
    e_list = [norm_edge(u, v) for u, v in base_edges]
    seen_sides: Set[FrozenSet[int]] = set()
    ledger: List[Dict[str, Any]] = []

    def _add_cut(side: FrozenSet[int]) -> None:
        if len(side) == 0 or len(side) == n:
            return
        canon = side if 0 in side else frozenset(range(n)) - side
        if canon in seen_sides:
            return
        seen_sides.add(canon)
        crossing = [e for e in e_list if (e[0] in canon) != (e[1] in canon)]
        prov_units = {prov_groups.get(e, f"indep_{e}") for e in crossing} if prov_groups else {f"indep_{e}" for e in crossing}
        # Weight emphasizes weakest vulnerable cuts
        base_r = len(prov_units)
        w_s = 1.0 / max(1.0, float(base_r) ** 2)
        ledger.append({"side_a": canon, "base_prov_r": base_r, "weight": w_s})

    # 1. All n singletons
    for u in range(n):
        _add_cut(frozenset([u]))

    # 2. BFS community halves & neighboring pairs for bridging cuts
    adj: Dict[int, List[int]] = {i: [] for i in range(n)}
    for u, v in e_list:
        adj[u].append(v)
        adj[v].append(u)
    for u in range(n):
        for v in adj[u]:
            if u < v:
                _add_cut(frozenset([u, v]))
    # BFS half-split from vertex 0
    vis = [0]
    for node in vis:
        for nb in adj[node]:
            if nb not in vis and len(vis) < n // 2:
                vis.append(nb)
    _add_cut(frozenset(vis))

    # 3. Random edge-contraction sketches to catch multi-node weak cuts on larger graphs
    r_gen = rng or np.random.Generator(np.random.PCG64(42))
    if e_list:
        for _ in range(min(32, max(8, n))):
            comp = [{i} for i in range(n)]
            order = r_gen.permutation(len(e_list))
            for idx in order:
                if len(comp) <= 2:
                    break
                u, v = e_list[int(idx)]
                cu = next(c for c in comp if u in c)
                cv = next(c for c in comp if v in c)
                if cu is not cv:
                    comp.remove(cu)
                    comp.remove(cv)
                    comp.append(cu | cv)
            if len(comp) == 2:
                _add_cut(frozenset(comp[0]))

    ledger.sort(key=lambda c: (c["base_prov_r"], len(c["side_a"])))
    return ledger[:max_ledger_cuts]


def smooth_cut_potential(
    cuts: Sequence[Dict[str, Any]],
    added_edges_with_prov: Sequence[Tuple[Edge, str]],
    beta: float = 1.0,
) -> float:
    """Compute F(A) = sum_{S in C} w_S * (1 - exp(-beta * r_S(A))) respecting provenance deduplication."""
    total = 0.0
    for c in cuts:
        sa = c["side_a"]
        base_r = c.get("base_prov_r", c.get("crossing_prov_count", 1))
        extra_provs = {pid for (e, pid) in added_edges_with_prov if (e[0] in sa) != (e[1] in sa)}
        r_tot = base_r + len(extra_provs)
        w_s = c.get("weight", 1.0 / max(1.0, float(base_r) ** 2))
        total += w_s * (1.0 - math.exp(-beta * r_tot))
    return float(total)
