#!/usr/bin/env python3
"""Independent ABYSS GF-02 verifier V04; validates candidate evidence paths."""
from __future__ import annotations
import argparse
import csv
import hashlib
import json
import re
import struct
from collections import deque, defaultdict
from pathlib import Path

HEADER = 64
EDGE = struct.Struct("<IIIHH")
CANDIDATES = ("topological_filter", "interval_union", "chain_suffix", "residual_edge", "residual_head", "residual_tail", "residual_asymmetric")


def read_fixture(path: Path):
    raw = path.read_bytes()
    if len(raw) < HEADER or raw[:8] != b"ABYSSF02":
        raise ValueError(f"bad fixture header: {path}")
    n = struct.unpack_from("<I", raw, 12)[0]
    m = struct.unpack_from("<Q", raw, 16)[0]
    offset = struct.unpack_from("<I", raw, 36)[0]
    if offset + m * EDGE.size != len(raw):
        raise ValueError(f"fixture length mismatch: {path}")
    edges = [EDGE.unpack_from(raw, offset + i * EDGE.size) for i in range(m)]
    return raw, n, edges


def adjacency(n, edges, allowed=(1,)):
    out = [[] for _ in range(n)]
    for u, v, _sid, rel, weight in edges:
        if rel in allowed:
            out[u].append((v, weight))
    return out


def reachable(out, source, reflexive=True):
    seen = {source} if reflexive else set()
    queue = deque([source])
    while queue:
        u = queue.popleft()
        for v, _w in out[u]:
            if v == source and not reflexive:
                return True
            if v not in seen:
                seen.add(v)
                queue.append(v)
    return source in seen if reflexive else False


def all_reachable(out):
    return [reach_set(out, source) for source in range(len(out))]


def reach_set(out, source):
    seen = {source}
    queue = deque([source])
    while queue:
        u = queue.popleft()
        for v, _w in out[u]:
            if v not in seen:
                seen.add(v)
                queue.append(v)
    return seen


def selected_forest(n, edges, allowed=(1,)):
    incoming = [[] for _ in range(n)]
    indegree = [0] * n
    outgoing = [[] for _ in range(n)]
    for u, v, _sid, rel, _w in edges:
        if rel in allowed:
            incoming[v].append(u)
            outgoing[u].append(v)
            indegree[v] += 1
    q = deque(i for i, d in enumerate(indegree) if d == 0)
    topo = []
    while q:
        u = q.popleft()
        topo.append(u)
        for v in outgoing[u]:
            indegree[v] -= 1
            if indegree[v] == 0:
                q.append(v)
    if len(topo) != n:
        return None
    parent = [min(srcs) if srcs else None for srcs in incoming]
    return parent


def ancestor(parent, a, b):
    node = b
    while node is not None:
        if node == a:
            return True
        node = parent[node]
    return False


def expected_mutations(n, edges, out):
    cases = {"reconstruction": (n, list(edges))}
    closure = all_reachable(out)
    sink = list(edges)
    sink.append((0, n, len(sink) + 1, 1, 1))
    cases["append_only_sink"] = (n + 1, sink)
    # Existing-vertex insert: first row-major incomparable, absent pair.
    for a in range(n):
        found = None
        for b in range(n):
            if a != b and b not in closure[a] and a not in closure[b] and not any(e[0] == a and e[1] == b for e in edges):
                found = (a, b)
                break
        if found:
            changed = list(edges)
            a, b = found
            changed.append((a, b, len(changed) + 1, 1, 1))
            cases["existing_vertex_edge_insert"] = (n, changed)
            break
    if edges:
        cases["edge_deletion"] = (n, list(edges[1:]))
    # First row-major reachable pair plus its absent reverse creates a cycle.
    found = None
    for a in range(n):
        reach_a = reach_set(out, a)
        for b in range(n):
            if a != b and b in closure[a] and not any(e[0] == b and e[1] == a for e in edges):
                found = (a, b)
                break
        if found:
            break
    if found:
        changed = list(edges)
        a, b = found
        changed.append((b, a, len(changed) + 1, 1, 1))
        cases["cycle_forming_insert"] = (n, changed)
    return cases


def parse_nodes(text):
    return set() if not text else {int(value) for value in text.split(",")}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", type=Path, required=True)
    ap.add_argument("--run-dir", type=Path, required=True, help="directory holding the Rust TSV output tables")
    ap.add_argument("--role", required=True, choices=("DEV", "SELECT", "STRESS"))
    ap.add_argument("--receipt", type=Path)
    ap.add_argument("--resource", type=Path)
    ap.add_argument("--population-manifest", type=Path)
    args = ap.parse_args()
    root = args.root.resolve()
    run_dir = args.run_dir.resolve()
    csv.field_size_limit(10_000_000)

    population_path = args.population_manifest.resolve() if args.population_manifest else root / "results/gf02/POPULATION-MANIFEST-GF02-V01.json"
    population = json.loads(population_path.read_text(encoding="utf-8"))
    selected = [item for item in population["fixtures"] if item["role"] == args.role]
    by_key = {(item["role"], Path(item["file"]).name): item for item in selected}
    fixture_cache = {}
    fixture_hashes = 0
    for item in selected:
        key = (item["role"], Path(item["file"]).name)
        path = root / item["file"]
        data, n, edges = read_fixture(path)
        if len(data) != item["bytes"] or hashlib.sha256(data).hexdigest() != item["sha256"]:
            raise ValueError(f"fixture hash/length mismatch: {key}")
        if n != item["vertices"] or len(edges) != item["edges"]:
            raise ValueError(f"fixture metadata mismatch: {key}")
        fixture_cache[key] = (n, edges)
        fixture_hashes += 1

    mismatch_by_candidate = defaultdict(int)
    comparisons_by_candidate = defaultdict(int)
    parity_rows = 0
    parity_cache_key = None
    parity_cache = None
    forest_cache = {}
    parity_out_cache = {}
    for row in csv.DictReader((run_dir / "parity.tsv").open(encoding="utf-8", newline=""), delimiter="\t"):
        role, filename = row["role"], row["file"]
        mixed = filename.endswith("-authorized-1+2")
        base = filename.removesuffix("-authorized-1+2") if mixed else filename
        n, edges = fixture_cache[(role, base)]
        allowed = (1, 2) if mixed else (1,)
        key = (role, base, allowed, int(row["source"]))
        if key != parity_cache_key:
            out_key = (role, base, allowed)
            if out_key not in parity_out_cache:
                parity_out_cache[out_key] = adjacency(n, edges, allowed)
            out = parity_out_cache[out_key]
            parity_cache = reach_set(out, key[3])
            parity_cache_key = key
        source, target = int(row["source"]), int(row["target"])
        expected = int(target in parity_cache)
        if int(row["a0_bfs"]) != expected:
            mismatch_by_candidate["a0_bfs"] += 1
        comparisons_by_candidate["a0_bfs"] += 1
        for candidate in CANDIDATES:
            value = int(row[candidate])
            if value == -1:
                continue
            if value != expected:
                mismatch_by_candidate[candidate] += 1
            comparisons_by_candidate[candidate] += 1
        tree_value = int(row["tree_interval"])
        polynomial_value = int(row["polynomial_ancestry"])
        if tree_value != -1 or polynomial_value != -1:
            forest_key = (role, base, allowed)
            if forest_key not in forest_cache:
                forest_cache[forest_key] = selected_forest(n, edges, allowed)
            parent = forest_cache[forest_key]
            if parent is None or tree_value != polynomial_value or tree_value != int(ancestor(parent, source, target)):
                mismatch_by_candidate["tree_interval_polynomial"] += 1
            comparisons_by_candidate["tree_interval_polynomial"] += 1
        parity_rows += 1

    enumeration_rows = 0
    enumeration_mismatches = defaultdict(int)
    for row in csv.DictReader((run_dir / "enumeration.tsv").open(encoding="utf-8", newline=""), delimiter="\t"):
        role, filename, source = row["role"], row["file"], int(row["source"])
        n, edges = fixture_cache[(role, filename)]
        out = adjacency(n, edges)
        expected = reach_set(out, source)
        batch_nodes = parse_nodes(row["batch_nodes"])
        if batch_nodes != expected or int(row["batch_count"]) != len(expected):
            enumeration_mismatches["batch"] += 1
        for name in ("interval", "chain"):
            count = int(row[f"{name}_count"])
            text = row[f"{name}_nodes"]
            if count < 0:
                continue
            if parse_nodes(text) != expected or count != len(expected):
                enumeration_mismatches[name] += 1
        if int(row["batch_mismatches"]) != 0:
            enumeration_mismatches["batch_reported"] += 1
        if int(row["interval_mismatches"]) != 0 or int(row["chain_mismatches"]) != 0:
            enumeration_mismatches["candidate_reported"] += 1
        enumeration_rows += 1

    witness_rows = 0
    witness_mismatches = 0
    for row in csv.DictReader((run_dir / "witness.tsv").open(encoding="utf-8", newline=""), delimiter="\t"):
        if int(row["invalid"]) != 0 or int(row["reachable"]) != int(row["witnesses"]):
            witness_mismatches += 1
        role, filename = row["role"], row["file"]
        n, edges = fixture_cache[(role, filename)]
        out = adjacency(n, edges)
        if int(row["nonempty_self_cycle_len"]) > 0 and not reachable(out, 0, reflexive=False):
            witness_mismatches += 1
        witness_rows += 1

    witness_index_mismatches = 0
    witness_index_details = defaultdict(list)
    witness_out_cache = {}
    edge_id_cache = {}
    witness_distance_cache = {}
    for row in csv.DictReader((run_dir / "witness-index-parity.tsv").open(encoding="utf-8", newline=""), delimiter="\t"):
        role, filename, candidate = row["role"], row["file"], row["candidate"]
        n, edges = fixture_cache[(role, filename)]
        key = (role, filename)
        if key not in witness_out_cache:
            witness_out_cache[key] = adjacency(n, edges)
            edge_id_cache[key] = {sid: (u, v, rel) for u, v, sid, rel, _weight in edges}
        source, target = int(row["source"]), int(row["target"])
        out = witness_out_cache[key]
        reach_key = (role, filename, source)
        if reach_key not in witness_out_cache:
            witness_out_cache[reach_key] = reach_set(out, source)
        expected = target in witness_out_cache[reach_key]
        if reach_key not in witness_distance_cache:
            distances = [None] * n
            distances[source] = 0
            queue = deque([source])
            while queue:
                u = queue.popleft()
                for v, _weight in out[u]:
                    if distances[v] is None:
                        distances[v] = distances[u] + 1
                        queue.append(v)
            witness_distance_cache[reach_key] = distances
        baseline_edges = witness_distance_cache[reach_key][target]
        baseline_edges = 0 if baseline_edges is None else baseline_edges
        ids = [int(value) for value in row["edge_ids"].split(",") if value]
        at = source
        path_valid = True
        for edge_id in ids:
            edge = edge_id_cache[key].get(edge_id)
            if edge is None or edge[2] != 1 or edge[0] != at:
                path_valid = False
                break
            at = edge[1]
        path_present = int(row["path_present"]) == 1
        path_valid = path_valid and at == target and (path_present or not ids)
        if (int(row["oracle_reachable"]) != int(expected)
                or int(row["candidate_reachable"]) != int(expected)
                or path_present != expected
                or (path_present and not path_valid)
                or (not path_present and ids)):
            witness_index_mismatches += 1
        witness_index_details[(role, filename, candidate)].append(
            (expected, path_present, len(ids), path_valid, baseline_edges)
        )

    witness_index_rows = 0
    for row in csv.DictReader((run_dir / "witness-index.tsv").open(encoding="utf-8", newline=""), delimiter="\t"):
        key = (row["role"], row["file"], row["candidate"])
        details = witness_index_details.pop(key, [])
        expected_reachable = sum(int(item[0]) for item in details)
        expected_witnesses = sum(int(item[1]) for item in details)
        expected_edges = sum(item[2] for item in details)
        expected_baseline_edges = sum(item[4] for item in details)
        expected_invalid = sum(int(item[1] and not item[3]) for item in details)
        if (len(details) != int(row["sample_queries"])
                or expected_reachable != int(row["reachable"])
                or expected_witnesses != int(row["witnesses"])
                or expected_invalid != int(row["invalid"])
                or expected_edges != int(row["candidate_path_edges"])
                or expected_edges * 4 != int(row["candidate_evidence_bytes"])
                or expected_baseline_edges != int(row["baseline_path_edges"])
                or expected_baseline_edges * 4 != int(row["baseline_evidence_bytes"])
                or int(row["mismatches"]) != 0
                or int(row["baseline_ns"]) < 0
                or int(row["indexed_ns"]) < 0):
            witness_index_mismatches += 1
        witness_index_rows += 1
    witness_index_mismatches += len(witness_index_details)

    distance_rows = 0
    distance_mismatches = defaultdict(int)
    distance_cache = {}
    weighted_adjacency_cache = {}
    for row in csv.DictReader((run_dir / "distance-parity.tsv").open(encoding="utf-8", newline=""), delimiter="\t"):
        role, filename = row["role"], row["file"]
        n, edges = fixture_cache[(role, filename)]
        graph_key = (role, filename)
        if graph_key not in weighted_adjacency_cache:
            undirected = [[] for _ in range(n)]
            for u, v, _sid, rel, weight in edges:
                if rel == 1:
                    undirected[u].append((v, weight))
                    undirected[v].append((u, weight))
            weighted_adjacency_cache[graph_key] = undirected
        undirected = weighted_adjacency_cache[graph_key]
        source, target = int(row["source"]), int(row["target"])
        cache_key = (role, filename, source)
        if cache_key not in distance_cache:
            dist = [None] * n
            dist[source] = 0
            queue = deque([source])
            while queue:
                u = queue.popleft()
                for v, weight in undirected[u]:
                    if dist[v] is None:
                        dist[v] = dist[u] + weight
                        queue.append(v)
            distance_cache[cache_key] = dist
        dist = distance_cache[cache_key]
        expected = dist[target]
        expected_text = "NA" if expected is None else str(expected)
        for field in ("lca_path_u64", "sparse_l1_u64"):
            if row[field] != expected_text:
                distance_mismatches[field] += 1
        l2 = row["sqrt_weight_l2_squared_f64"]
        if l2 != expected_text:
            distance_mismatches["sqrt_weight_l2_squared_f64"] += 1
        distance_rows += 1

    mutation_cache = {}
    mutation_rows = 0
    mutation_mismatches = defaultdict(int)
    summary_rows = {}
    for row in csv.DictReader((run_dir / "mutations.tsv").open(encoding="utf-8", newline=""), delimiter="\t"):
        key = (row["role"], row["file"], row["scenario"])
        summary_rows[key] = row
        if row["role"] != args.role:
            continue
        n, edges = fixture_cache[(row["role"], row["file"])]
        base_out = adjacency(n, edges)
        cases = expected_mutations(n, edges, base_out)
        if row["scenario"] not in cases:
            raise ValueError(f"unknown mutation case: {key}")
        mutation_cache[key] = cases[row["scenario"]]

    mutation_parity_path = run_dir / "mutation-parity.tsv"
    if mutation_parity_path.exists():
        mutation_reach_cache = {}
        mutation_adjacency_cache = {}
        for row in csv.DictReader(mutation_parity_path.open(encoding="utf-8", newline=""), delimiter="\t"):
            key=(row["role"],row["file"],row["scenario"])
            if row["role"] != args.role:
                continue
            n, edges = mutation_cache[key]
            if key not in mutation_adjacency_cache:
                mutation_adjacency_cache[key] = adjacency(n, edges)
            out = mutation_adjacency_cache[key]
            source,target=int(row["source"]),int(row["target"])
            reach_key = (*key, source)
            if reach_key not in mutation_reach_cache:
                mutation_reach_cache[reach_key] = reach_set(out, source)
            expected=int(target in mutation_reach_cache[reach_key])
            if int(row["floyd_oracle"])!=expected: mutation_mismatches["floyd_oracle"]+=1
            if int(row["a0_bfs"])!=expected: mutation_mismatches["a0_bfs"]+=1
            for field in ("interval","chain"):
                value=int(row[field])
                if value!=-1 and value!=expected: mutation_mismatches[field]+=1
            values=[int(x) for x in row["residual_variants"].split(",") if x]
            if any(value!=expected for value in values): mutation_mismatches["residual_variants"]+=1
            mutation_rows+=1
    for key,row in summary_rows.items():
        if key[0]==args.role:
            if int(row["mismatches"]) != 0: mutation_mismatches["summary"]+=1
            if row["status"] not in ("rebuild_parity_pass","cycle_detected_parity_pass"):
                mutation_mismatches["status"]+=1

    forest_rows=0
    forest_mismatches=0
    forest_refusals=defaultdict(int)
    policy_names={"LowestParentId":0,"HighestParentId":1,"LowestEdgeWeight":2,"HighestEdgeWeight":3}
    for row in csv.DictReader((run_dir / "forest-sensitivity.tsv").open(encoding="utf-8",newline=""),delimiter="\t"):
        role,filename,policy=row["role"],row["file"],row["policy"]
        if row["status"].startswith("refused:"):
            reason = row["status"]
            budget = re.search(r"requested: (\d+), limit: (\d+)", reason)
            if "CandidateLimitExceeded" in reason and budget and int(budget.group(1)) > int(budget.group(2)):
                forest_refusals[reason] += 1
            else:
                forest_mismatches += 1
            forest_rows += 1
            continue
        n,edges=fixture_cache[(role,filename)]
        relation_edges=[e for e in edges if e[3]==1]
        incoming=[[] for _ in range(n)]
        for u,v,_sid,_r,w in relation_edges: incoming[v].append((u,w))
        pick=policy_names[policy]
        parent=[]
        for values in incoming:
            if not values: parent.append(None)
            elif pick==0: parent.append(min(u for u,_ in values))
            elif pick==1: parent.append(max(u for u,_ in values))
            elif pick==2: parent.append(min(values,key=lambda x:(x[1],x[0]))[0])
            else: parent.append(min(values,key=lambda x:(-x[1],x[0]))[0])
        residual=0
        for u,v,_sid,_r,_w in relation_edges:
            if parent[v]==u: continue
            if ancestor(parent,u,v): continue
            residual+=1
        if residual!=int(row["residual_edges"]) or int(row["mismatches"])!=0 or row["status"]!="admitted": forest_mismatches+=1
        forest_rows+=1

    typed_rows=0
    typed_mismatches=0
    for row in csv.DictReader((run_dir / "typed-composition.tsv").open(encoding="utf-8",newline=""),delimiter="\t"):
        role,filename=row["role"],row["file"]
        n,edges=fixture_cache[(role,filename)]
        one=all_reachable(adjacency(n,edges,(1,)))
        both=all_reachable(adjacency(n,edges,(1,2)))
        one_count=sum(map(len,one));both_count=sum(map(len,both));mixed=sum(len(both[i]-one[i]) for i in range(n))
        if (one_count,both_count,mixed)!=(int(row["one_type_reachable"]),int(row["authorized_1_2_reachable"]),int(row["mixed_only_pairs"])): typed_mismatches+=1
        typed_rows+=1

    query_rows=0
    query_metric_mismatches=0
    for row in csv.DictReader((run_dir / "query-metrics.tsv").open(encoding="utf-8",newline=""),delimiter="\t"):
        q50,q95,q99=(int(row[x]) for x in ("p50_ns","p95_ns","p99_ns"))
        if not (0<=q50<=q95<=q99): query_metric_mismatches+=1
        query_rows+=1

    resource_path = args.resource.resolve() if args.resource else root/f"results/gf02/{args.role}-RESOURCE-MONITOR-V02.json"
    resource=json.loads(resource_path.read_text(encoding="utf-8")) if resource_path.exists() else None
    resource_ok=bool(resource and resource["exit_code"]==0 and not resource["killed_at_private_cap"] and resource["peak_private_bytes"]<=resource["private_memory_cap_bytes"])
    fixture_rows=list(csv.DictReader((run_dir/"fixtures.tsv").open(encoding="utf-8",newline=""),delimiter="\t"))
    refused=defaultdict(int)
    for row in fixture_rows:
        for field in ("interval_status","chain_status","residual_edge_status","residual_head_status","residual_tail_status","residual_asym_status","incidence_status"):
            if row[field].startswith("refused") or row[field].startswith("not_tree_or_refused"):
                refused[field+":"+row[field]]+=1

    receipt={
        "role":args.role,
        "fixture_count_expected":len(selected),"fixture_rows":len(fixture_rows),"fixture_hashes_verified":fixture_hashes,
        "decision_pairs":parity_rows,"candidate_comparisons":dict(comparisons_by_candidate),"decision_mismatches":dict(mismatch_by_candidate),
        "enumeration_sources":enumeration_rows,"enumeration_mismatches":dict(enumeration_mismatches),
        "witness_rows":witness_rows,"witness_mismatches":witness_mismatches,
        "indexed_witness_candidate_rows":witness_index_rows,"indexed_witness_mismatches":witness_index_mismatches,
        "distance_pairs":distance_rows,"distance_mismatches":dict(distance_mismatches),
        "mutation_pairs":mutation_rows,"mutation_cases":len(mutation_cache),"mutation_mismatches":dict(mutation_mismatches),
        "forest_sensitivity_rows":forest_rows,"forest_sensitivity_mismatches":forest_mismatches,
        "forest_sensitivity_refusals":dict(forest_refusals),
        "typed_composition_rows":typed_rows,"typed_composition_mismatches":typed_mismatches,
        "query_metric_rows":query_rows,"query_metric_order_mismatches":query_metric_mismatches,
        "resource_monitor":resource,"resource_gate_pass":resource_ok,
        "candidate_refusals":dict(refused),"python_algorithm":"independent BFS, parent-walk ancestry, weighted undirected tree path, and reconstructed Floyd-checked mutation families",
    }
    receipt["pass"]=(receipt["fixture_rows"]==receipt["fixture_count_expected"] and not mismatch_by_candidate and not enumeration_mismatches and witness_mismatches==0 and witness_index_mismatches==0 and not distance_mismatches and not mutation_mismatches and forest_mismatches==0 and typed_mismatches==0 and query_metric_mismatches==0 and resource_ok)
    output=args.receipt or root/f"results/gf02/INDEPENDENT-PARITY-RECEIPT-{args.role}-V04.json"
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(receipt,indent=2,sort_keys=True)+"\n",encoding="utf-8")
    print(json.dumps(receipt,indent=2,sort_keys=True))
    if not receipt["pass"]: raise SystemExit(1)

if __name__=="__main__": main()
