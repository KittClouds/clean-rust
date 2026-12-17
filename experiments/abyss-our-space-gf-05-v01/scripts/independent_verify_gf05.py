from __future__ import annotations
import hashlib, heapq, json, sys
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "results/gf05-native-fresh-v01-a005"
MASK = (1 << 64) - 1

def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def reach_matrix(n: int, edges: dict[tuple[int, int], int]) -> list[list[bool]]:
    adj = [[] for _ in range(n)]
    for u, v in edges: adj[u].append(v)
    out = []
    for source in range(n):
        seen = [False] * n; seen[source] = True; todo = [source]
        for u in todo:
            for v in adj[u]:
                if not seen[v]: seen[v] = True; todo.append(v)
        out.append(seen)
    return out

def distance_matrix(n: int, edges: dict[tuple[int, int], int]) -> list[list[int | None]]:
    adj = [[] for _ in range(n)]
    for (u, v), w in edges.items(): adj[u].append((v, w))
    all_rows = []
    for source in range(n):
        dist: list[int | None] = [None] * n; dist[source] = 0; heap = [(0, source)]
        while heap:
            d, u = heapq.heappop(heap)
            if dist[u] != d: continue
            for v, w in adj[u]:
                nd = d + w
                if dist[v] is None or nd < dist[v]: dist[v] = nd; heapq.heappush(heap, (nd, v))
        all_rows.append(dist)
    return all_rows

def reach_hash(rows: list[list[bool]]) -> str:
    return sha(bytes(int(v) for row in rows for v in row))

def distance_hash(rows: list[list[int | None]]) -> str:
    b = bytearray()
    for row in rows:
        for value in row: b.extend((MASK if value is None else value).to_bytes(8, "little"))
    return sha(b)

def verify_graphs(pop: dict, rust: dict) -> dict:
    by_key = {(c["fixture"], c["step"]): c for c in rust["checks"]}
    expected = 0; witness_count = 0
    for entry in pop["fixtures"]:
        if not entry["path"].startswith("graph-"): continue
        fixture = json.loads((ROOT / "data/gf05-frozen" / entry["path"]).read_text())
        n = fixture["vertex_count"]
        if len(set(fixture["mapping"])) != n: raise ValueError("duplicate fixed-universe mapping")
        edges = {(u, v): w for u, v, w in fixture["edges"]}
        for m in fixture["mutation_trace"]:
            key = (entry["path"], m["step"]); check = by_key.get(key)
            if check is None: raise ValueError(f"missing Rust graph receipt {key}")
            if not m["complete"]: raise ValueError(f"incomplete mutation admitted {key}")
            edge = (m["u"], m["v"])
            if edges.get(edge) != m["before"]: raise ValueError(f"before-value mismatch {key}")
            old_reach = reach_matrix(n, edges)
            old_dist = distance_matrix(n, edges)
            ancestors = sum(old_reach[s][m["u"]] for s in range(n))
            descendants = sum(old_reach[m["v"]])
            region_pairs = ancestors * descendants
            density = len(edges) * 1_000_000 // max(1, n * (n - 1))
            edges.pop(edge, None)
            if m["after"] is not None: edges[edge] = m["after"]
            reach = reach_matrix(n, edges); dist = distance_matrix(n, edges)
            changed_rows = sum(old_dist[s] != dist[s] for s in range(n))
            changed_pairs = sum(a != b for old, new in zip(old_dist, dist) for a, b in zip(old, new))
            if (check["ancestor_rows"], check["descendant_columns"], check["affected_region_pairs"],
                check["graph_density_ppm"], check["actual_changed_rows"], check["actual_changed_pairs"]) != (
                ancestors, descendants, region_pairs, density, changed_rows, changed_pairs):
                raise ValueError(f"topology feature or changed-region receipt mismatch {key}")
            rh, dh = reach_hash(reach), distance_hash(dist)
            if rh != check["reachability_sha256"] or rh != check["candidate_reachability_sha256"]:
                raise ValueError(f"reachability parity mismatch {key}")
            if dh != check["distance_sha256"] or dh != check["candidate_distance_sha256"]:
                raise ValueError(f"distance parity mismatch {key}")
            for w in check["witnesses"]:
                witness_count += 1
                path = w["path"]; d = w["exact_distance"]
                if d is None:
                    if path is not None: raise ValueError(f"unreachable witness emitted {key}")
                else:
                    if not path or path[0] != w["source"] or path[-1] != w["target"]:
                        raise ValueError(f"witness endpoints wrong {key}")
                    total = 0
                    for u, v in zip(path, path[1:]):
                        if (u, v) not in edges: raise ValueError(f"witness edge missing {key}")
                        total += edges[(u, v)]
                    if total != d or dist[w["source"]][w["target"]] != d:
                        raise ValueError(f"witness score wrong {key}")
            expected += 1
    if expected != len(rust["checks"]): raise ValueError("extra or missing graph mutation receipts")
    return {"mutations_independently_verified": expected, "reachability_pair_decisions": rust["reachability_pairs"],
            "distance_pair_decisions": rust["distance_pairs"], "witnesses_independently_verified": witness_count,
            "mismatches": 0, "oracle": "Python BFS plus heap Dijkstra; distinct implementation"}

def order(scores: np.ndarray, ids: list[str]) -> list[int]:
    return sorted(range(len(ids)), key=lambda i: (-int(scores[i]), ids[i]))

def verify_rankings(pop: dict, rust: dict) -> dict:
    if not rust["naive_rolling_shortlist_falsified"]:
        raise ValueError("rolling-shortlist negative control was not falsified")
    by_key = {(x["role"], x["query_id"], x["step"]): x for x in rust["checks"]}
    checks = 0; mismatch = 0
    for entry in pop["fixtures"]:
        if not entry["path"].startswith("ranking-"): continue
        f = json.loads((ROOT / "data/gf05-frozen" / entry["path"]).read_text())
        ids = f["candidate_ids"]
        if len(set(ids)) != len(ids) or ids != sorted(ids): raise ValueError("candidate IDs are not unique canonical order")
        for qid, q in enumerate(f["queries"]):
            vectors = [row[:] for row in f["vectors"]]
            qa = np.asarray(q, dtype=np.int64)
            initial = np.asarray(vectors, dtype=np.int64) @ qa
            anchor_scores = [int(x) for x in initial]
            anchor_order = order(initial, ids)
            width = min(f["topk"] + f["reserve"], len(ids))
            reserve_set = set(anchor_order[:width]); dirty_reserve: set[int] = set()
            boundary_id = anchor_order[width - 1]
            boundary_score = anchor_scores[boundary_id]
            frontier = {i for i, value in enumerate(anchor_scores)
                        if value > boundary_score or (value == boundary_score and ids[i] <= ids[boundary_id])}
            reserve_scores = anchor_scores[:]
            for m in f["mutation_trace"]:
                if m["query_id"] != qid: continue
                idx = m["candidate_id"]; vectors[idx] = m["new_vector"]
                scores_np = np.asarray(vectors, dtype=np.int64) @ qa
                scores = [int(x) for x in scores_np]; exact = order(scores_np, ids)[:f["topk"]]
                dirty_reserve.add(idx); reserve_candidates = reserve_set | dirty_reserve
                reserve_fallback = len(dirty_reserve) > f["reserve"]
                if reserve_fallback:
                    reserve_scores = scores[:]; reserve_order = order(scores_np, ids)
                    reserve_set = set(reserve_order[:width]); dirty_reserve.clear(); reserve_topk = exact
                else:
                    reserve_scores[idx] = scores[idx]
                    reserve_topk = sorted(reserve_candidates, key=lambda i: (-reserve_scores[i], ids[i]))[:f["topk"]]
                anchor_scores[idx] = scores[idx]
                if scores[idx] > boundary_score or (scores[idx] == boundary_score and ids[idx] <= ids[boundary_id]):
                    frontier.add(idx)
                else:
                    frontier.discard(idx)
                frontier_fallback = len(frontier) > min(4096, len(ids)) or len(frontier) < f["topk"]
                if frontier_fallback: frontier_topk = exact
                else:
                    frontier_topk = sorted(frontier, key=lambda i: (-anchor_scores[i], ids[i]))[:f["topk"]]
                got = by_key.get((f["role"], qid, m["step"]))
                if got is None: raise ValueError("missing ranking receipt")
                if got["changed_candidate"] != idx or got["exact_topk"] != exact or got["reserve_topk"] != reserve_topk or got["frontier_topk"] != frontier_topk:
                    mismatch += 1
                if got["reserve_candidate_count"] != len(reserve_candidates) or got["frontier_candidate_count"] != len(frontier): mismatch += 1
                if got["reserve_fallback"] != reserve_fallback or got["frontier_fallback"] != frontier_fallback: mismatch += 1
                checks += 1
    if checks != len(rust["checks"]) or mismatch: raise ValueError(f"ranking parity failed checks={checks} mismatches={mismatch}")
    return {"query_update_rankings_independently_verified": checks, "mismatches": mismatch,
            "score_contract": "exact signed integer dot; score descending; canonical ID ascending", "oracle": "NumPy int64 dot plus independent Python tie ordering"}

def shuffled_pages(n: int, seed: int) -> list[int]:
    p = list(range(n)); state = max(seed, 1)
    for i in range(n - 1, 0, -1):
        state ^= (state << 13) & MASK; state &= MASK
        state ^= state >> 7
        state ^= (state << 17) & MASK; state &= MASK
        j = state % (i + 1); p[i], p[j] = p[j], p[i]
    return p

def verify_storage(pop: dict, rust: dict) -> dict:
    if rust.get("population_revision") != pop["population_revision"]:
        raise ValueError("storage population revision is not bound to frozen population")
    cells = {(x["role"], x["layout"], x["page_size"]): x for x in rust["cells"]}
    verified = 0
    for e in pop["fixtures"]:
        if not e["path"].startswith("storage-"): continue
        source = (ROOT / "data/gf05-frozen" / e["path"]).read_bytes()
        size = len(source)
        for page in (4096, 16384, 65536):
            for layout in ("natural", "shuffled"):
                mapping = list(range(size // page)) if layout == "natural" else shuffled_pages(size // page, size ^ page)
                laid = bytearray(size)
                for logical, physical in enumerate(mapping):
                    laid[physical*page:(physical+1)*page] = source[logical*page:(logical+1)*page]
                current = laid[:]; touched_total = 0; cow_bytes = 0; gens = 0
                batch = (len(e["edits"]) + 15) // 16
                for start in range(0, len(e["edits"]), batch):
                    touched: set[int] = set()
                    for edit in e["edits"][start:start+batch]:
                        for j in range(edit["length"]):
                            logical = (edit["offset"] + j) % size
                            physical = mapping[logical // page] * page + logical % page
                            value = (edit["step"] * 17 ^ j * 31) & 0xff
                            current[physical] = value; touched.add(physical // page)
                    touched_total += len(touched); cow_bytes += len(touched) * page; gens += 1
                cell = cells.get((e["role"], layout, page))
                if cell is None: raise ValueError("missing storage cell")
                final_hash = sha(current)
                expected_vec_index = (size // page) * 16 * (gens + 1)
                expected_tree_index = (size // page) * 24 * (gens + 1)
                if cell["full_final_sha256"] != final_hash or cell["vec_final_sha256"] != final_hash or cell["tree_final_sha256"] != final_hash:
                    raise ValueError("storage final content hash mismatch")
                if cell["generations"] != gens or cell["touched_pages_total"] != touched_total:
                    raise ValueError("storage generation/page accounting mismatch")
                if cell["full_retained_payload_bytes"] != size * (gens + 1) or cell["vec_retained_payload_bytes"] != size + cow_bytes or cell["tree_retained_payload_bytes"] != size + cow_bytes:
                    raise ValueError("storage retained payload accounting mismatch")
                if cell["vec_index_bytes_lower_bound"] != expected_vec_index or cell["tree_index_bytes_lower_bound"] != expected_tree_index:
                    raise ValueError("storage index accounting mismatch")
                if not cell["parity"]: raise ValueError("Rust storage parity failed")
                verified += 1
    if verified != len(rust["cells"]): raise ValueError("extra or missing storage cells")
    return {"storage_layout_page_size_cells_independently_verified": verified, "mismatches": 0,
            "physical_io": rust["physical_io"], "cold_cache": rust["cold_cache"], "peak_private_memory": rust["peak_private_memory"]}

def verify_publication(out: Path) -> dict:
    root = out / "continuity-store"; heads = sorted((root / "heads").glob("*.commit")); commits = []
    for p in heads:
        lines = p.read_text().splitlines()
        if len(lines) != 6: raise ValueError("bad commit record")
        body = "\n".join(lines[:5]) + "\n"
        if sha(body.encode()) != lines[5]: raise ValueError("bad commit hash")
        seq, gid, parent, payload_hash, manifest_hash = lines[:5]
        manifest = (root / "manifests" / f"{gid}.manifest").read_bytes()
        payload = (root / "payloads" / f"{gid}.bin").read_bytes()
        if sha(manifest) != manifest_hash or sha(payload) != payload_hash: raise ValueError("generation hash mismatch")
        required = (b"schema=gf05.generation.v2\n", b"canonical_identity=", b"source_snapshot_digest=",
            b"operation_version=", b"representation_version=", b"configuration_signature=",
            b"dependency_signature=", b"relationship_policy=", b"arithmetic_contract=",
            b"evidence_obligations=", b"permission_policy=", b"output_contract=")
        if any(token not in manifest for token in required): raise ValueError("generation contract binding missing")
        if f"id={gid}\n".encode() not in manifest or f"payload_sha256={payload_hash}\n".encode() not in manifest: raise ValueError("manifest binding mismatch")
        commits.append((int(seq), gid, parent, payload))
    commits.sort()
    if len(commits) != 3 or [x[0] for x in commits] != [1, 2, 3]: raise ValueError("generation sequence mismatch")
    if commits[1][2] != commits[0][1] or commits[2][2] != commits[1][1]: raise ValueError("generation parent mismatch")
    if commits[2][3] != commits[0][3]: raise ValueError("restore content mismatch")
    if (root / "payloads" / "stale-writer.bin").exists(): raise ValueError("stale head was published")
    continuity, disclosure = json.loads((out / "GF05-CONTINUITY-DISCLOSURE-RAW-V01.json").read_text())
    if continuity["current_head"] != commits[2][1] or not continuity["pinned_reader_preserved_old_bytes"] or not continuity["restore_republished_verified_content"] or continuity["verified_generation_binding_manifests"] != 3:
        raise ValueError("continuity receipt mismatch")
    if not disclosure["valid_current_permission_delivered"] or not disclosure["revoked_permission_refused"] or not disclosure["evidence_rebound"]:
        raise ValueError("disclosure control mismatch")
    return {"verified_committed_generations": len(commits), "expected_head_conflicts_refused": continuity["expected_head_conflicts_refused"],
            "pinned_reader_and_restore_verified": True, "current_permission_recheck": True,
            "process_exit_receipt": "see passing Rust process_faults integration test; process only, no OS/power-loss claim"}

def main() -> None:
    pop = json.loads((ROOT / "POPULATION-MANIFEST-GF05-V03.json").read_text())
    for e in pop["fixtures"]:
        p = ROOT / "data/gf05-frozen" / e["path"]
        if sha(p.read_bytes()) != e["sha256"]: raise ValueError(f"frozen fixture hash mismatch {e['path']}")
    receipt = json.loads((OUT / "GF05-EXECUTION-RECEIPT-V01.json").read_text())
    structural = json.loads((OUT / "GF05-STRUCTURAL-REPAIR-RAW-V01.json").read_text())
    ranking = json.loads((OUT / "GF05-RANKING-FRONTIER-RAW-V01.json").read_text())
    storage = json.loads((OUT / "GF05-PERSISTENT-BODY-RAW-V01.json").read_text())
    dependencies = json.loads((OUT / "GF05-BRANCH-DEPENDENCY-RAW-V01.json").read_text())
    if dependencies["cases_checked"] != 6 or not dependencies["configuration_changes_refused_reuse"] or dependencies["dependency_changes_refused_reuse"] != 2 or not dependencies["equivalent_outputs_kept_distinct_computation_keys"] or not dependencies["evidence_rebound_without_recomputation"] or not dependencies["revoked_permission_refused"]:
        raise ValueError("branch dependency or evidence controls failed")
    result = {"schema":"abyss.gf05.independent-parity.v1", "campaign":receipt["campaign"], "run_id":receipt["run_id"],
              "population_fixture_hashes_verified":len(pop["fixtures"]),
              "graph":verify_graphs(pop, structural), "ranking":verify_rankings(pop, ranking),
              "storage":verify_storage(pop, storage), "branch_dependencies":dependencies,
              "publication_and_authority":verify_publication(OUT),
              "overall":"PASS_ZERO_MISMATCHES", "qualification":"HOLD"}
    target = OUT / "GF05-INDEPENDENT-PARITY-RECEIPTS-V01.json"
    target.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"overall":result["overall"],"graph":result["graph"]["mutations_independently_verified"],
        "ranking":result["ranking"]["query_update_rankings_independently_verified"],
        "storage":result["storage"]["storage_layout_page_size_cells_independently_verified"],
        "output":str(target)}))

if __name__ == "__main__": main()
