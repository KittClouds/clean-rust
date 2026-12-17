#!/usr/bin/env python3
"""Independent scalar Python parity check for the GF-06 integrated receipts."""
from __future__ import annotations

import hashlib
import json
import pathlib
import struct
import sys
from collections import deque

ROOT = pathlib.Path(__file__).resolve().parents[1]
HEADER = struct.Struct("<8s7I")
NODE = struct.Struct("<Q32hBB6x")
EDGE = struct.Struct("<IIHHI")
CONSUMER = struct.Struct("<II32h4B")


def load_population(path: pathlib.Path):
    raw = path.read_bytes()
    magic, version, role_id, generation, n, m, nc, dim = HEADER.unpack_from(raw)
    assert magic == b"GF06POP1" and version == 1 and dim == 32
    role = {1: "DEV", 2: "SELECT", 3: "STRESS"}[role_id]
    offset = HEADER.size
    nodes = []
    for _ in range(n):
        row = NODE.unpack_from(raw, offset)
        offset += NODE.size
        nodes.append({"object_id": row[0], "vector": row[1:33], "visibility": row[33]})
    edges = []
    for _ in range(m):
        source, target, relation, flags, source_id = EDGE.unpack_from(raw, offset)
        offset += EDGE.size
        assert flags == 0
        edges.append((source, target, relation, source_id))
    consumers = []
    for _ in range(nc):
        row = CONSUMER.unpack_from(raw, offset)
        offset += CONSUMER.size
        consumers.append({"consumer_id": row[0], "root": row[1], "query": row[2:34],
                          "visibility_bit": row[34], "relation_mask": row[35], "k": row[36]})
    assert offset == len(raw)
    return role, generation, nodes, edges, consumers


def solve(nodes, edges, consumer):
    n = len(nodes)
    adj = [[] for _ in range(n)]
    bit = consumer["visibility_bit"]
    mask = consumer["relation_mask"]
    for source, target, relation, source_id in edges:
        if mask & (1 << (relation - 1)) and nodes[source]["visibility"] & bit and nodes[target]["visibility"] & bit:
            adj[source].append((target, relation, source_id))
    for row in adj:
        row.sort(key=lambda e: (e[0], e[1], e[2]))

    root = consumer["root"]
    parent = [None] * n
    seen = [False] * n
    seen[root] = True
    queue = deque([root])
    while queue:
        source = queue.popleft()
        for target, relation, source_id in adj[source]:
            if not seen[target]:
                seen[target] = True
                parent[target] = (source, relation, source_id)
                queue.append(target)

    result = []
    query = consumer["query"]
    for target, visited in enumerate(seen):
        if visited and target != root:
            vector = nodes[target]["vector"]
            score = sum(a * b for a, b in zip(vector, query))
            result.append((target, score))
    result.sort(key=lambda item: (-item[1], nodes[item[0]]["object_id"]))

    candidates = []
    for target, score in result[: consumer["k"]]:
        reverse = []
        current = target
        while current != root:
            step = parent[current]
            if step is None or len(reverse) >= n:
                raise ValueError("invalid witness parent chain")
            source, relation, source_id = step
            reverse.append({"source_id": source_id, "relation": relation,
                            "from_object_id": nodes[source]["object_id"],
                            "to_object_id": nodes[current]["object_id"]})
            current = source
        candidates.append({"consumer_id": consumer["consumer_id"],
                           "object_id": nodes[target]["object_id"],
                           "score": score, "witness": list(reversed(reverse))})
    query_bytes = b"".join(struct.pack("<h", value) for value in query)
    return {"consumer_id": consumer["consumer_id"],
            "root_object_id": nodes[root]["object_id"],
            "relation_mask": consumer["relation_mask"],
            "visibility_bit": consumer["visibility_bit"],
            "k": consumer["k"],
            "query_sha256": hashlib.sha256(query_bytes).hexdigest(),
            "score_contract": "i128-integer-dot-desc-score-asc-object-id",
            "reachable_count": sum(seen) - 1,
            "candidates": candidates}


def canonical_digest(outputs):
    candidates = [candidate for output in outputs for candidate in output["candidates"]]
    digest = hashlib.sha256()
    digest.update(struct.pack("<Q", len(candidates)))
    for candidate in candidates:
        digest.update(struct.pack("<IQ", candidate["consumer_id"], candidate["object_id"]))
        digest.update(int(candidate["score"]).to_bytes(16, "little", signed=True))
        witness = candidate["witness"]
        digest.update(struct.pack("<I", len(witness)))
        for step in witness:
            digest.update(struct.pack("<IHQ", step["source_id"], step["relation"], step["to_object_id"]))
    return digest.hexdigest()


def verify_receipt(file_path: pathlib.Path):
    native = json.loads(file_path.read_text(encoding="utf-8"))
    fixture = ROOT / "data" / "fixtures" / f"gf06-{native['identity']['role'].lower()}-g{native['identity']['generation']}.bin"
    role, generation, nodes, edges, consumers = load_population(fixture)
    assert role == native["identity"]["role"] and generation == native["identity"]["generation"]
    source_hash = hashlib.sha256(fixture.read_bytes()).hexdigest()
    assert source_hash == native["identity"]["source_sha256"]
    expected = [solve(nodes, edges, consumer) for consumer in consumers]
    assert expected == native["consumers"], f"field mismatch: {file_path.name}"
    digest = canonical_digest(expected)
    assert digest == native["canonical_sha256"], f"canonical digest mismatch: {file_path.name}"
    return {"receipt": file_path.name, "role": role, "generation": generation,
            "strategy": native["strategy"], "candidate_count": sum(len(c["candidates"]) for c in expected),
            "reachable_count": sum(c["reachable_count"] for c in expected),
            "source_sha256": source_hash, "canonical_sha256": digest,
            "receipt_sha256": hashlib.sha256(file_path.read_bytes()).hexdigest(),
            "independent_match": True}


def main():
    receipts = sorted(ROOT.joinpath("results").glob("GF06-*-T??-V08.json"))
    verified = [verify_receipt(path) for path in receipts]
    if len(verified) != 90:
        raise ValueError(f"expected 90 repeated native strategy receipts, found {len(verified)}")
    by_key = {}
    strategy_counts = {}
    for row in verified:
        key = (row["role"], row["generation"])
        by_key.setdefault(key, []).append(row["canonical_sha256"])
        strategy_counts.setdefault(key, {}).setdefault(row["strategy"], 0)
        strategy_counts[key][row["strategy"]] += 1
    if len(by_key) != 6 or any(len(values) != 15 or len(set(values)) != 1 for values in by_key.values()):
        raise ValueError("native strategies or repeated trials differ, or a population is missing")
    if any(len(strategy_counts[key]) != 3 or any(count != 5 for count in strategy_counts[key].values())
           for key in strategy_counts):
        raise ValueError("each population must have five receipts for each of three strategies")
    script_hash = hashlib.sha256(pathlib.Path(__file__).read_bytes()).hexdigest()
    receipt = {"schema": "gf06.python-independent-parity.v1", "verifier": "standalone Python scalar BFS and integer dot; independent code path",
               "verifier_sha256": script_hash, "native_receipts_verified": len(verified),
               "population_generations_verified": len(by_key), "mismatches": 0,
               "receipts": verified}
    out = ROOT / "results" / "GF06-INDEPENDENT-PYTHON-PARITY-V08.json"
    out.write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"verified_receipts": len(verified), "population_generations": len(by_key),
                      "mismatches": 0, "verifier_sha256": script_hash,
                      "receipt_sha256": hashlib.sha256(out.read_bytes()).hexdigest()}))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"INDEPENDENT PARITY FAILURE: {exc}", file=sys.stderr)
        raise
