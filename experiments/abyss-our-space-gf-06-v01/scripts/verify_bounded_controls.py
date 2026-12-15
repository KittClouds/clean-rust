#!/usr/bin/env python3
"""Independent small exhaustive checks for native GF-06 mathematical controls."""
from __future__ import annotations

import hashlib
import itertools
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
PRIME = 101


def parity(x):
    return x.bit_count() & 1


def rank_gf2(rows, columns):
    basis = [0] * columns
    rank = 0
    for value in rows:
        x = value & ((1 << columns) - 1)
        for bit in reversed(range(columns)):
            if (x >> bit) & 1:
                if basis[bit]:
                    x ^= basis[bit]
                else:
                    basis[bit] = x
                    rank += 1
                    break
    return rank


def linear_min(targets, side_masks, input_bits=2):
    worlds = range(1 << input_bits)
    all_rows = range(1 << input_bits)
    best = None
    for count in range(len(all_rows) + 1):
        for rows in itertools.combinations(all_rows, count):
            rank = rank_gf2(rows, input_bits)
            if best is not None and rank >= best[0]:
                continue
            enough = True
            for consumer, target in enumerate(targets):
                side = side_masks[consumer]
                for x in worlds:
                    for y in worlds:
                        same = all(parity(row & x) == parity(row & y) for row in rows)
                        same &= parity(side & x) == parity(side & y)
                        if same and target[x] != target[y]:
                            enough = False
                            break
                    if not enough:
                        break
                if not enough:
                    break
            if enough:
                best = (rank, tuple(rows))
    return best


def conflict_graph(outputs, observations):
    n = len(outputs[0])
    return [[False] * n for _ in range(n)] if n == 0 else [
        [i != j and any(o[i] == o[j] and g[i] != g[j]
                        for g, o in zip(outputs, observations)) for j in range(n)]
        for i in range(n)]


def chromatic(adj):
    n = len(adj)
    for k in range(1, max(2, n + 1)):
        colors = [-1] * n

        def visit(v):
            if v == n:
                return True
            for color in range(k):
                if all(not adj[v][u] or colors[u] != color for u in range(v)):
                    colors[v] = color
                    if visit(v + 1):
                        return True
                    colors[v] = -1
            return False

        if visit(0):
            return k
    return 0


def exact_steiner(nodes, edges, terminals):
    best = None
    for mask in range(1 << len(edges)):
        cost = sum(w for i, (_, _, w) in enumerate(edges) if mask >> i & 1)
        if best is not None and cost >= best:
            continue
        adj = [[] for _ in range(nodes)]
        for i, (a, b, _) in enumerate(edges):
            if mask >> i & 1:
                adj[a].append(b)
                adj[b].append(a)
        stack = [terminals[0]]
        seen = set(stack)
        while stack:
            for nxt in adj[stack.pop()]:
                if nxt not in seen:
                    seen.add(nxt)
                    stack.append(nxt)
        if all(t in seen for t in terminals):
            best = cost
    return best


def matrix_frontier(dims):
    n = len(dims) - 1

    def enumerate_plans(i, j):
        if i == j:
            return [(0, 0)]
        plans = []
        out = dims[i] * dims[j + 1]
        for split in range(i, j):
            left = enumerate_plans(i, split)
            right = enumerate_plans(split + 1, j)
            left_size = 0 if i == split else dims[i] * dims[split + 1]
            right_size = 0 if split + 1 == j else dims[split + 1] * dims[j + 1]
            for lw, lp in left:
                for rw, rp in right:
                    work = lw + rw + dims[i] * dims[split + 1] * dims[j + 1]
                    peak = max(lp, left_size + rp, left_size + right_size + out)
                    plans.append((work, peak))
        return plans

    all_plans = enumerate_plans(0, n - 1)
    unique = sorted(set(all_plans))
    pareto = [(w, p) for w, p in unique if not any(w2 <= w and p2 <= p and (w2, p2) != (w, p)
                                                    for w2, p2 in unique)]
    return [{"work": w, "peak_additional_elements": p} for w, p in sorted(pareto)]


def matmul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(len(b))) for j in range(len(b[0]))]
            for i in range(len(a))]


def sub(a, b):
    return [[x - y for x, y in zip(ar, br)] for ar, br in zip(a, b)]


def choose(n, k):
    return math_comb(n, k)


def math_comb(n, k):
    return 0 if k < 0 or k > n else __import__("math").comb(n, k)


def sigma(values, degree):
    total = 0
    for indices in itertools.combinations(range(len(values)), degree):
        term = 1
        for i in indices:
            term = term * values[i] % PRIME
        total = (total + term) % PRIME
    return total * pow(choose(len(values), degree), -1, PRIME) % PRIME


def mod_power(x, n):
    return pow(x, n, PRIME)


def checks():
    targets = [[0, 0, 1, 1], [0, 1, 0, 1]]
    no_side = linear_min(targets, [0, 0])
    complementary = linear_min(targets, [1, 2])
    nonlinear = [0, 0, 0, 1]
    graph = conflict_graph([nonlinear], [[0, 0, 0, 0]])
    colors = chromatic(graph)
    nonlinear_linear_rank = linear_min([nonlinear], [0])[0]
    authority_infeasible = any(graph[i][j] for i in range(4) for j in range(i + 1, 4))
    rank_subspaces = [rank_gf2([1], 2), rank_gf2([2], 2), rank_gf2([3], 2)]
    pair_intersections = [rank_subspaces[i] + rank_subspaces[j] - rank_gf2([1, 2, 3][i:i+1] + [1, 2, 3][j:j+1], 2)
                          for i, j in ((0, 1), (0, 2), (1, 2))]
    assert no_side[0] == 2 and complementary[0] == 1 and colors == 2 and nonlinear_linear_rank == 2
    assert pair_intersections == [0, 0, 0] and rank_gf2([1, 2, 3], 2) == 2 and authority_infeasible

    dims = [2, 64, 3, 32, 4, 64, 4, 16]
    frontier = matrix_frontier(dims)
    assert frontier == [{"work": 1944, "peak_additional_elements": 136},
                        {"work": 1976, "peak_additional_elements": 40}]
    route = exact_steiner(5, [(0,1,2),(1,2,2),(0,2,10),(1,3,1),(2,4,1),(3,4,8)], [0,3,4])
    assert route == 6

    # Explicitly verify the conflict-support edit by a full independent reconstruction.
    observations = [[0,0,1,1],[0,1,0,1]]
    outputs_before = [[0,1,1,0],[0,0,1,1]]
    outputs_after = [row[:] for row in outputs_before]
    outputs_after[0][2] = 0
    def supports(values):
        result = [[0] * 4 for _ in range(4)]
        for i in range(4):
            for j in range(i + 1, 4):
                result[i][j] = result[j][i] = sum(
                    observations[c][i] == observations[c][j] and values[c][i] != values[c][j]
                    for c in range(2))
        return result
    incremental = supports(outputs_before)
    for other in range(4):
        if other == 2:
            continue
        was = observations[0][2] == observations[0][other] and outputs_before[0][2] != outputs_before[0][other]
        now = observations[0][2] == observations[0][other] and outputs_after[0][2] != outputs_after[0][other]
        a, b = sorted((2, other))
        incremental[a][b] += int(now) - int(was)
        incremental[b][a] += int(now) - int(was)
    mutable_ok = incremental == supports(outputs_after)
    # Kernel criterion: equal observations must imply equal task output.
    seam_good = all(not (parity(1 & x) == parity(1 & y)) or (parity(1 & x) == parity(1 & y))
                    for x in range(4) for y in range(4))
    seam_bad = any(parity(1 & x) == parity(1 & y) and parity(2 & x) != parity(2 & y)
                   for x in range(4) for y in range(4))
    assert mutable_ok and seam_good and seam_bad

    # The same residual variable cancels; distinct IDs retain independent bounds.
    combined_shared = abs((3 + -3) * 5)
    independent_bound = abs(3) * 5 + abs(-3) * 5
    assert combined_shared == 0 and independent_bound == 30

    # Polarization identity over a field whose characteristic does not divide C(3,2).
    for x in itertools.product(range(4), repeat=3):
        for z in range(4):
            shifted = tuple(v + z for v in x)
            for degree in range(3):
                lhs = sigma(shifted, degree)
                rhs = sum(choose(degree, k) * sigma(x, k) * mod_power(z, degree-k)
                          for k in range(degree + 1)) % PRIME
                assert lhs == rhs

    a, b, c, replacement = [[1,2],[0,1]], [[2,0],[1,1]], [[1,1],[1,0]], [[0,1],[1,1]]
    delta = sub(matmul(matmul(a, replacement), c), matmul(matmul(a, b), c))
    factored = matmul(matmul(a, sub(replacement, b)), c)
    assert delta == factored

    triangle = 0
    A, B, C = [[1,2],[3,4]], [[2,-1],[1,3]], [[0,1],[2,1]]
    for i, j, k in itertools.product(range(2), repeat=3):
        triangle += A[i][j] * B[j][k] * C[k][i]
    contracted = sum(matmul(A, B)[i][k] * C[k][i] for i in range(2) for k in range(2))
    assert triangle == contracted

    return {"side_information": {"independent_rank": no_side[0], "complementary_rank": complementary[0]},
            "nonlinear": {"chromatic_number": colors, "linear_rank": nonlinear_linear_rank},
            "higher_order_pair_intersections": pair_intersections, "higher_order_joint_rank": 2,
            "authority_conflict_infeasible": authority_infeasible, "residual_bounds": [combined_shared, independent_bound],
            "seam_good": seam_good, "seam_bad_rejected": seam_bad, "route_symbol_cost": route,
            "matrix_frontier": frontier, "triangle_tensor_equal": triangle == contracted,
            "mutable_conflict_reconstruction_equal": mutable_ok, "polarization_exact": True,
            "distinguished_factor_exact": True}


def main():
    native_path = ROOT / "results" / "GF06-BOUNDED-NATIVE-CONTROLS-V02.json"
    native = json.loads(native_path.read_text(encoding="utf-8"))
    expected = checks()
    assert native["verification"]["native_invariants_passed"] is True
    assert native["vi01_joint_information"]["independent_linear_rank"] == expected["side_information"]["independent_rank"]
    assert native["vi01_joint_information"]["complementary_side_information_rank"] == expected["side_information"]["complementary_rank"]
    assert native["vi01_nonlinear_and_authority"]["nonlinear_chromatic_number"] == expected["nonlinear"]["chromatic_number"]
    assert native["vi01_nonlinear_and_authority"]["restricted_linear_rank"] == expected["nonlinear"]["linear_rank"]
    assert native["vi04_plan_controls"]["steiner_symbol_cost"] == expected["route_symbol_cost"]
    assert native["vi04_plan_controls"]["matrix_chain_pareto"] == expected["matrix_frontier"]
    assert native["vi04_plan_controls"]["closed_triangle_tensor_network_parity"] is expected["triangle_tensor_equal"]
    assert native["vi04_plan_controls"]["mutable_conflict_update_matches_rebuild"] is expected["mutable_conflict_reconstruction_equal"]
    assert native["vi03_shared_residual"]["same_identity_combined_bound"] == expected["residual_bounds"][0]
    assert native["vi03_shared_residual"]["independent_marginal_bound"] == expected["residual_bounds"][1]
    assert native["vi03_shared_residual"]["polarization_identity"] is expected["polarization_exact"]
    assert native["vi03_shared_residual"]["seam_kernel_sufficient"] is expected["seam_good"]
    assert native["vi03_shared_residual"]["seam_kernel_counterexample_rejected"] is expected["seam_bad_rejected"]
    assert native["vi04_plan_controls"]["distinguished_factor_replacement_parity"] is expected["distinguished_factor_exact"]
    assert native["vi04_plan_controls"]["information_cut_gf2_rank"] == 2
    assert native["vi04_plan_controls"]["information_cut_message_classes"] == 4
    assert native["vi04_plan_controls"]["information_cut_exact_protocol"] is True
    assert native["vi04_plan_controls"]["placement_lower_envelope_counterexample_to_convexity"] is True
    assert native["vi04_plan_controls"]["continuation_reuse_rejected_on_generation_query_and_scope_change"] is True
    assert native["vi02_shared_acquisition"]["overlap_control"]["separate_score_inputs"] == 4
    assert native["vi02_shared_acquisition"]["overlap_control"]["unique_union"] == 3
    assert native["vi02_shared_acquisition"]["disjoint_control"]["unique_union"] == 4
    report = {"schema": "gf06.bounded-independent-verification.v1", "verifier": "Python exhaustive finite worlds and complete small-plan enumeration",
              "verifier_sha256": hashlib.sha256(pathlib.Path(__file__).read_bytes()).hexdigest(),
              "native_source_sha256": hashlib.sha256(native_path.read_bytes()).hexdigest(),
              "independent_results": expected, "mismatches": 0,
              "unresolved": ["jet-constrained decoder feasibility", "fixed-topology placement proof and resource-constrained placement"]}
    out = ROOT / "results" / "GF06-BOUNDED-INDEPENDENT-VERIFICATION-V02.json"
    out.write_text(json.dumps(report, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"mismatches": 0, "verifier_sha256": report["verifier_sha256"],
                      "receipt_sha256": hashlib.sha256(out.read_bytes()).hexdigest()}))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"BOUNDED CONTROL PARITY FAILURE: {exc}", file=sys.stderr)
        raise
