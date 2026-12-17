"""Track C09-03: Minimum-Cut Cultural Ratchet & Provenance Graph (attempt a037).

Computes exact graph minimum cuts d_min(G) over connected undirected relation graphs
and effective provenance-unit minimum cuts d_prov(G) where correlated instruments merge
edges into shared fault domains.

Exposes:
  - Cycle-count vs minimum-cut discrepancy (two-K4 weak bridge cut=1 despite 6 cycles)
  - Four-node star (K_{1,3}) immediate-gain greedy plateau (3 min-cuts -> gain=0 for any single edge)
  - Bounded b=2 lookahead / weak-cut coverage breaking the greedy plateau to d_min=2
  - Provenance-disjoint cut separation (shared-instrument K4 coherent cut=1 despite edge distance=3)
  - Cultural barrier grounding: consistent archive != true physical barrier without local R2 validation
"""

from __future__ import annotations

import itertools
import time
from typing import Any, Dict, FrozenSet, List, Optional, Sequence, Set, Tuple

import numpy as np


Edge = Tuple[int, int]


def norm_edge(u: int, v: int) -> Edge:
    return (u, v) if u < v else (v, u)


def exact_min_cut_and_count(n: int, edges: Sequence[Edge], prov_groups: Optional[Dict[Edge, str]] = None) -> Dict[str, Any]:
    """Compute exact global minimum cut size and number of distinct minimum cuts (exhaustive over 2^(n-1)-1 bipartitions)."""
    if n <= 1:
        return {"edge_min_cut": 0, "n_edge_min_cuts": 0, "prov_min_cut": 0, "min_cut_edges": []}

    e_set = [norm_edge(u, v) for u, v in edges]
    best_edge_cut = 10**9
    n_edge_min_cuts = 0
    best_prov_cut = 10**9
    best_cut_witness: List[Edge] = []

    # Fix vertex 0 on side A to avoid duplicate complement bipartitions
    for mask in range(1, (1 << (n - 1))):
        # side_A contains vertex 0 + bits in mask << 1; must be non-empty on both sides
        side_a = {0}
        for i in range(n - 1):
            if (mask >> i) & 1:
                side_a.add(i + 1)
        if len(side_a) == n:
            continue

        crossing = [e for e in e_set if (e[0] in side_a) != (e[1] in side_a)]
        c_edge = len(crossing)
        if c_edge < best_edge_cut:
            best_edge_cut = c_edge
            n_edge_min_cuts = 1
            best_cut_witness = crossing
        elif c_edge == best_edge_cut:
            n_edge_min_cuts += 1

        if prov_groups is not None:
            crossing_prov = {prov_groups.get(e, f"indep_{e}") for e in crossing}
            c_prov = len(crossing_prov)
            if c_prov < best_prov_cut:
                best_prov_cut = c_prov
        else:
            best_prov_cut = best_edge_cut

    return {
        "edge_min_cut": int(best_edge_cut),
        "n_edge_min_cuts": int(n_edge_min_cuts),
        "prov_min_cut": int(best_prov_cut),
        "min_cut_edges": best_cut_witness,
    }


def make_graph_topology(kind: str) -> Tuple[int, List[Edge], Dict[Edge, str]]:
    """Construct the 6 mandatory Commission 09 graph families."""
    if kind == "1_tree_P8":
        return 8, [norm_edge(i, i + 1) for i in range(7)], {}
    if kind == "2_ring_C8":
        return 8, [norm_edge(i, (i + 1) % 8) for i in range(8)], {}
    if kind == "3_two_K4_bridge":
        e = [norm_edge(i, j) for i in range(4) for j in range(i + 1, 4)]
        e += [norm_edge(i, j) for i in range(4, 8) for j in range(i + 1, 8)]
        e.append(norm_edge(3, 4))  # Weak cut = 1!
        return 8, e, {}
    if kind == "4_complete_K8":
        return 8, [norm_edge(i, j) for i in range(8) for j in range(i + 1, 8)], {}
    if kind == "5_star_4":
        return 4, [norm_edge(0, 1), norm_edge(0, 2), norm_edge(0, 3)], {}
    if kind == "6_shared_instrument_K4":
        edges = [norm_edge(i, j) for i in range(4) for j in range(i + 1, 4)]
        # All 3 edges incident to node 3 share one uncalibrated common sensor -> provenance min cut = 1!
        prov = {e: ("shared_sensor_node3" if 3 in e else f"indep_{e}") for e in edges}
        return 4, edges, prov
    raise ValueError(f"Unknown graph kind: {kind}")


def augment_edges_policy(
    n: int,
    base_edges: List[Edge],
    policy: str,
    budget_edges: int = 2,
    prov_groups: Optional[Dict[Edge, str]] = None,
    rng: Optional[np.random.Generator] = None,
    allow_reanchor: bool = False,
) -> Dict[str, Any]:
    """Select up to `budget_edges` additional grounding/anchor edges under 6 acquisition policies."""
    t0 = time.process_time()
    existing = {norm_edge(u, v) for u, v in base_edges}
    candidates = [norm_edge(i, j) for i in range(n) for j in range(i + 1, n) if norm_edge(i, j) not in existing]
    if not candidates and allow_reanchor:
        # Allow re-measuring existing edges with a fresh independent provenance sensor
        candidates = sorted(existing)

    cur_edges = list(existing)
    added: List[Edge] = []
    enum_calls = 0

    def _score_graph(elist: Sequence[Edge]) -> Tuple[int, int, int]:
        nonlocal enum_calls
        enum_calls += 1
        info = exact_min_cut_and_count(n, elist, prov_groups=prov_groups)
        # Tuple ordered by: (edge_min_cut, -n_edge_min_cuts, prov_min_cut)
        return info["edge_min_cut"], -info["n_edge_min_cuts"], info["prov_min_cut"]

    if policy == "1_RANDOM_WITNESS":
        pick_idx = rng.choice(len(candidates), size=min(budget_edges, len(candidates)), replace=False) if rng is not None else range(min(budget_edges, len(candidates)))
        added = [candidates[int(k)] for k in pick_idx]
        cur_edges.extend(added)

    elif policy == "2_CYCLE_COUNT_IMPROVEMENT":
        # Cycles = |E| - |V| + 1; adding ANY chord raises cycle count by 1 -> prefers denser community chords (blind to weak bridge!)
        # Simulated density-preferring heuristic: picks edge connecting highest-degree endpoints
        deg = {u: sum(1 for e in cur_edges if u in e) for u in range(n)}
        candidates_sorted = sorted(candidates, key=lambda e: -(deg[e[0]] + deg[e[1]]))
        added = candidates_sorted[:budget_edges]
        cur_edges.extend(added)

    elif policy == "3_IMMEDIATE_MIN_CUT_GAIN":
        # Strictly maximizes immediate single-edge delta d_min(G + e) - d_min(G); stalls with ties when delta == 0 (4-node star plateau!)
        for _ in range(budget_edges):
            rem = [c for c in candidates if c not in cur_edges]
            if not rem:
                break
            cur_cut = exact_min_cut_and_count(n, cur_edges, prov_groups)["edge_min_cut"]
            best_c = rem[0]
            best_gain = -1
            for c in rem:
                enum_calls += 1
                g = exact_min_cut_and_count(n, cur_edges + [c], prov_groups)["edge_min_cut"] - cur_cut
                if g > best_gain:
                    best_gain = g
                    best_c = c
            # Notice on K_1,3 star, best_gain == 0 for ALL single edges! Deterministic first candidate gets picked arbitrarily without fixing cut=1 unless complementary leaf picked next!
            added.append(best_c)
            cur_edges.append(best_c)

    elif policy == "4_WEAK_CUT_COVERAGE":
        # Explicitly reduces total number of min-cuts (secondary score -n_edge_min_cuts breaks star plateau!)
        for _ in range(budget_edges):
            rem = [c for c in candidates if c not in cur_edges]
            if not rem:
                break
            best_c = max(rem, key=lambda c: (_score_graph(cur_edges + [c])[0], _score_graph(cur_edges + [c])[1]))
            added.append(best_c)
            cur_edges.append(best_c)

    elif policy == "5_BOUNDED_MULTI_WITNESS_LOOKAHEAD":
        # Search over pairs of edges (k <= budget_edges) optimizing final min-cut directly!
        rem = candidates
        best_pair: Tuple[Edge, ...] = ()
        best_sc = (-1, -10**9, -1)
        k_sub = min(budget_edges, len(rem))
        for comb in itertools.combinations(rem, k_sub):
            sc = _score_graph(cur_edges + list(comb))
            if (sc[0], sc[1]) > (best_sc[0], best_sc[1]):
                best_sc = sc
                best_pair = comb
        added = list(best_pair)
        cur_edges.extend(added)

    elif policy == "6_PROVENANCE_AWARE_SELECTION":
        # Assigns fresh INDEPENDENT provenance IDs to newly acquired anchors and optimizes prov_min_cut first!
        p_cur = dict(prov_groups) if prov_groups is not None else {}
        rem = candidates
        k_sub = min(budget_edges, len(rem))
        best_pair = ()
        best_sc = (-1, -1, -10**9)
        for comb in itertools.combinations(rem, k_sub):
            p_try = dict(p_cur)
            for idx_e, ce in enumerate(comb):
                p_try[ce] = f"fresh_anchor_{idx_e}"
            enum_calls += 1
            info = exact_min_cut_and_count(n, cur_edges + list(comb), p_try)
            sc = (info["prov_min_cut"], info["edge_min_cut"], -info["n_edge_min_cuts"])
            if sc > best_sc:
                best_sc = sc
                best_pair = comb
        added = list(best_pair)
        for idx_e, ce in enumerate(added):
            p_cur[ce] = f"fresh_anchor_{idx_e}"
        prov_groups = p_cur
        cur_edges.extend(added)

    else:
        raise ValueError(f"Unknown ratchet policy: {policy}")

    final_info = exact_min_cut_and_count(n, cur_edges, prov_groups)
    return {
        "policy": policy,
        "added_edges": added,
        "final_edge_min_cut": final_info["edge_min_cut"],
        "final_prov_min_cut": final_info["prov_min_cut"],
        "final_n_min_cuts": final_info["n_edge_min_cuts"],
        "cut_enum_calls": enum_calls,
        "cpu_s": round(time.process_time() - t0, 6),
    }


def decode_xor_edge_archive_cost_and_ambiguity(
    n: int,
    edges: Sequence[Edge],
    edge_parities: Dict[Edge, int],
    node_anchors: Sequence[Tuple[int, int]],
) -> Dict[str, Any]:
    """Decode Z_2 node assignment x in {0,1}^n from XOR edges (x_u ^ x_v == e_uv) + independent node anchors."""
    valid_assignments: List[Tuple[int, ...]] = []
    # Exact enumeration for n <= 8; gauge symmetry flips all bits when zero anchors!
    for bits in itertools.product((0, 1), repeat=n):
        if any(bits[node] != val for node, val in node_anchors):
            continue
        mismatches = sum(1 for (u, v) in edges if (bits[u] ^ bits[v]) != edge_parities[(u, v)])
        if mismatches == 0:
            valid_assignments.append(bits)
    return {
        "n_consistent_assignments": len(valid_assignments),
        "gauge_ambiguous": len(valid_assignments) > 1,
        "unique_recovered": len(valid_assignments) == 1,
        "consistent_assignments": valid_assignments[:4],
    }
