from __future__ import annotations

import bisect
import itertools
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "results" / "gf02" / "DIVE-II-PYTHON-CONTROL-RECONSTRUCTION-V02.json"
N = 5
FORWARD = tuple((u, v) for u in range(N) for v in range(u + 1, N))
SOURCE_REPORTED = {
    "all_forward_dags": 1024,
    "forest_instances": 2048,
    "edge_head_tail_interval_pairs_each": 51200,
    "chain_pairs": 25600,
    "single_insertion_pairs": 128000,
    "positive_witnesses": 22866,
}


def closure(n: int, edges: set[tuple[int, int]]) -> list[list[bool]]:
    reach = [[False] * n for _ in range(n)]
    for x in range(n):
        reach[x][x] = True
    for u, v in edges:
        reach[u][v] = True
    for k in range(n):
        row_k = reach[k]
        for i in range(n):
            if reach[i][k]:
                row_i = reach[i]
                for j in range(n):
                    row_i[j] = row_i[j] or row_k[j]
    return reach


def build_forest(n: int, edges: set[tuple[int, int]], policy: str):
    incoming = [[] for _ in range(n)]
    for u, v in edges:
        incoming[v].append(u)
    for row in incoming:
        row.sort()
    parent = [-1] * n
    depth = [0] * n
    for v in range(n):
        preds = incoming[v]
        if not preds:
            continue
        if policy == "first_incoming":
            p = preds[0]
        elif policy == "deepest_incoming":
            p = max(preds, key=lambda u: (depth[u], -u))
        else:
            raise ValueError(policy)
        parent[v] = p
        depth[v] = depth[p] + 1
    children = [[] for _ in range(n)]
    forest_edges = set()
    for v, p in enumerate(parent):
        if p >= 0:
            children[p].append(v)
            forest_edges.add((p, v))
    for row in children:
        row.sort()
    tin = [0] * n
    tout = [0] * n
    order = []
    roots = [x for x, p in enumerate(parent) if p < 0]
    for root in roots:
        stack = [(root, False)]
        while stack:
            node, leaving = stack.pop()
            if leaving:
                tout[node] = len(order)
                continue
            tin[node] = len(order)
            order.append(node)
            stack.append((node, True))
            for child in reversed(children[node]):
                stack.append((child, False))
    return parent, children, tin, tout, order, forest_edges


def tree_reaches(x: int, y: int, tin: list[int], tout: list[int]) -> bool:
    return tin[x] <= tin[y] < tout[x]


def merge_intervals(rows):
    points = sorted(rows)
    merged = []
    for lo, hi in points:
        if merged and lo <= merged[-1][1] + 1:
            merged[-1] = (merged[-1][0], max(merged[-1][1], hi))
        else:
            merged.append((lo, hi))
    return merged


def build_indexes(n, edges, topo, tin, tout, forest_edges):
    adj = [[] for _ in range(n)]
    for u, v in edges:
        adj[u].append(v)
    for row in adj:
        row.sort()
    redundant = {(u, v) for u, v in edges if tree_reaches(u, v, tin, tout)}
    cross = sorted(e for e in edges if e not in forest_edges and e not in redundant)

    edge_seeds = [[] for _ in range(n)]
    for coord, (u, _v) in enumerate(cross):
        edge_seeds[u].append(coord)
    edge_bits = [0] * n
    for x in reversed(topo):
        bits = edge_bits[x]
        for coord in edge_seeds[x]:
            bits |= 1 << coord
        for z in adj[x]:
            bits |= edge_bits[z]
        edge_bits[x] = bits

    heads = sorted({v for _u, v in cross}, key=lambda x: (tin[x], x))
    head_id = {v: i for i, v in enumerate(heads)}
    head_seeds = [[] for _ in range(n)]
    for u, v in cross:
        head_seeds[u].append(head_id[v])
    head_bits = [0] * n
    for x in reversed(topo):
        bits = head_bits[x]
        for coord in head_seeds[x]:
            bits |= 1 << coord
        for z in adj[x]:
            bits |= head_bits[z]
        head_bits[x] = bits

    tails = sorted({u for u, _v in cross}, key=lambda x: (tin[x], x))
    tail_id = {u: i for i, u in enumerate(tails)}
    tail_seeds = [[] for _ in range(n)]
    for u in tails:
        tail_seeds[u].append(tail_id[u])
    tail_bits = [0] * n
    for x in reversed(topo):
        bits = tail_bits[x]
        for coord in tail_seeds[x]:
            bits |= 1 << coord
        for z in adj[x]:
            bits |= tail_bits[z]
        tail_bits[x] = bits

    intervals = [[] for _ in range(n)]
    for x in reversed(topo):
        source = [(tin[x], tin[x])]
        for z in adj[x]:
            source.extend(intervals[z])
        intervals[x] = merge_intervals(source)
    interval_starts = [[lo for lo, _ in row] for row in intervals]

    def edge_query(x, y):
        if tree_reaches(x, y, tin, tout):
            return True
        q = 0
        for e, (_u, v) in enumerate(cross):
            if tree_reaches(v, y, tin, tout):
                q |= 1 << e
        return bool(edge_bits[x] & q)

    def head_query(x, y):
        if tree_reaches(x, y, tin, tout):
            return True
        q = 0
        for group, b in enumerate(heads):
            if tree_reaches(b, y, tin, tout):
                q |= 1 << group
        return bool(head_bits[x] & q)

    def tail_query(x, y):
        if tree_reaches(x, y, tin, tout):
            return True
        q = 0
        for group, a in enumerate(tails):
            if any(tree_reaches(b, y, tin, tout) for u, b in cross if u == a):
                q |= 1 << group
        return bool(tail_bits[x] & q)

    def interval_query(x, y):
        row = intervals[x]
        i = bisect.bisect_right(interval_starts[x], tin[y]) - 1
        return i >= 0 and tin[y] <= row[i][1]

    return adj, cross, intervals, {
        "edge_indexed": edge_query,
        "head_grouped": head_query,
        "tail_grouped": tail_query,
        "interval_union": interval_query,
    }


def build_chain_index(n, edges, topo):
    adj = [[] for _ in range(n)]
    for u, v in edges:
        adj[u].append(v)
    for row in adj:
        row.sort()
    successor = [-1] * n
    predecessor = [-1] * n
    for u in topo:
        for v in adj[u]:
            if successor[u] < 0 and predecessor[v] < 0:
                successor[u] = v
                predecessor[v] = u
                break
    starts = [x for x in range(n) if predecessor[x] < 0]
    chain_id = [-1] * n
    position = [-1] * n
    for c, start in enumerate(starts):
        node = start
        pos = 0
        while node >= 0:
            chain_id[node] = c
            position[node] = pos
            pos += 1
            node = successor[node]
    p = len(starts)
    inf = n + 1
    table = [[inf] * p for _ in range(n)]
    for x in range(n):
        table[x][chain_id[x]] = position[x]
    for x in reversed(topo):
        for z in adj[x]:
            row_x, row_z = table[x], table[z]
            for c in range(p):
                if row_z[c] < row_x[c]:
                    row_x[c] = row_z[c]

    def query(x, y):
        return table[x][chain_id[y]] <= position[y]
    return p, query


def verify_witnesses(n, adj, reach, query):
    count = 0
    edge_count = 0
    edges = {(u, v) for u, row in enumerate(adj) for v in row}
    for x in range(n):
        for y in range(n):
            if x == y or not reach[x][y]:
                continue
            current = x
            path = []
            while current != y:
                nxt = next((z for z in adj[current] if query(z, y)), None)
                if nxt is None:
                    raise AssertionError(f"no witness successor for {current}->{y}")
                path.append((current, nxt))
                current = nxt
                if len(path) > n:
                    raise AssertionError("witness did not make strict DAG progress")
            if any(edge not in edges for edge in path):
                raise AssertionError("witness contains a non-graph edge")
            count += 1
            edge_count += len(path)
    return count, edge_count


def main():
    dag_count = 0
    forest_count = 0
    pair_counts = {name: 0 for name in
                   ("edge_indexed", "head_grouped", "tail_grouped", "interval_union", "chain_suffix")}
    construction_counts = {name: 0 for name in
                           ("edge_indexed", "head_grouped", "tail_grouped", "interval_union", "chain_suffix")}
    insertion_cases = 0
    insertion_pairs = 0
    witness_count = 0
    witness_edge_count = 0
    forest_policies = ("first_incoming", "deepest_incoming")

    for mask in range(1 << len(FORWARD)):
        edges = {edge for bit, edge in enumerate(FORWARD) if (mask >> bit) & 1}
        oracle = closure(N, edges)
        dag_count += 1
        topo = list(range(N))
        for policy in forest_policies:
            parent, _children, tin, tout, _order, forest_edges = build_forest(N, edges, policy)
            forest_count += 1
            adj, _cross, _intervals, indexes = build_indexes(N, edges, topo, tin, tout, forest_edges)
            for name, query in indexes.items():
                for x in range(N):
                    for y in range(N):
                        construction_counts[name] += 1
                        got = query(x, y)
                        if got != oracle[x][y]:
                            raise AssertionError(f"{name} mismatch: mask={mask}, policy={policy}, pair={x,y}")
                        pair_counts[name] += 1
            nonempty, used_edges = verify_witnesses(N, adj, oracle, indexes["head_grouped"])
            witness_count += nonempty
            witness_edge_count += used_edges

        chain_width, chain_query = build_chain_index(N, edges, topo)
        for x in range(N):
            for y in range(N):
                construction_counts["chain_suffix"] += 1
                if chain_query(x, y) != oracle[x][y]:
                    raise AssertionError(f"chain suffix mismatch: mask={mask}, pair={x,y}")
                pair_counts["chain_suffix"] += 1

        for u, v in FORWARD:
            if (u, v) in edges:
                continue
            after = closure(N, edges | {(u, v)})
            for x in range(N):
                for y in range(N):
                    derived = oracle[x][y] or (oracle[x][u] and oracle[v][y])
                    if derived != after[x][y]:
                        raise AssertionError(f"single-insertion formula mismatch: mask={mask}, edge={(u,v)}, pair={x,y}")
                    insertion_pairs += 1
            insertion_cases += 1

    if dag_count != SOURCE_REPORTED["all_forward_dags"]:
        raise AssertionError("DAG enumeration count changed")
    if forest_count != SOURCE_REPORTED["forest_instances"]:
        raise AssertionError("forest policy count changed")
    expected = SOURCE_REPORTED["edge_head_tail_interval_pairs_each"]
    for name in ("edge_indexed", "head_grouped", "tail_grouped", "interval_union"):
        if pair_counts[name] != expected:
            raise AssertionError(f"unexpected pair denominator for {name}")
    if pair_counts["chain_suffix"] != SOURCE_REPORTED["chain_pairs"]:
        raise AssertionError("unexpected chain pair denominator")
    if insertion_pairs != SOURCE_REPORTED["single_insertion_pairs"]:
        raise AssertionError("unexpected insertion denominator")

    positive_reflexive_pairs = witness_count + forest_count * N
    reflexive_self_pairs = forest_count * N
    manifest = {
        "schema": "abyss.gf02.python-control-reconstruction.v1",
        "status": "pass",
        "identity": "new reconstruction from pinned Dive II derivations; original scratch file was not recovered",
        "oracle": "independent reflexive Boolean Floyd-Warshall closure over each five-vertex forward-edge DAG",
        "n": N,
        "all_possible_forward_edge_dags": dag_count,
        "forest_policies": list(forest_policies),
        "forest_instances": forest_count,
        "parity_pairs": pair_counts,
        "direct_construction_pair_checks": construction_counts,
        "single_edge_insertions": insertion_cases,
        "single_insertion_pairs": insertion_pairs,
        "positive_nonempty_witnesses_recovered": witness_count,
        "witness_graph_edges_verified": witness_edge_count,
        "reflexive_self_pairs": reflexive_self_pairs,
        "positive_reflexive_pairs": positive_reflexive_pairs,
        "source_reported_witnesses_for_unavailable_original_script": SOURCE_REPORTED["positive_witnesses"],
        "source_reported_witness_count_reproduced": positive_reflexive_pairs == SOURCE_REPORTED["positive_witnesses"],
        "witness_count_interpretation": "The published total equals reconstructed nonempty witnesses plus reflexive self pairs; both counts are reported.",
        "mismatches": 0,
        "limitations": [
            "finite five-vertex synthetic enumeration only",
            "the two deterministic parent policies are explicit reconstructions because the original script is unavailable",
            "this does not validate large-scale performance, all mathematical assumptions, or ORRÆNIX archive suitability",
        ],
    }
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT.open("x", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2, sort_keys=True)
        f.write("\n")
    print(json.dumps({k: manifest[k] for k in
                      ("status", "all_possible_forward_edge_dags", "forest_instances",
                       "parity_pairs", "single_edge_insertions", "single_insertion_pairs",
                       "positive_nonempty_witnesses_recovered", "witness_graph_edges_verified",
                       "positive_reflexive_pairs", "source_reported_witness_count_reproduced")}, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
