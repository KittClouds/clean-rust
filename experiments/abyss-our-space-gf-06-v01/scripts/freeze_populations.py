#!/usr/bin/env python3
"""Freeze deterministic GF-06 DEV/SELECT/STRESS populations and control plan."""
from __future__ import annotations
import hashlib
import json
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "fixtures"
HEADER = struct.Struct("<8s7I")
NODE = struct.Struct("<Q32hBB6x")
EDGE = struct.Struct("<IIHHI")
CONSUMER = struct.Struct("<II32h4B")
MAGIC = b"GF06POP1"
DIM = 32
CONSUMERS = 4


class SplitMix64:
    def __init__(self, seed: int):
        self.state = seed & ((1 << 64) - 1)

    def next(self) -> int:
        self.state = (self.state + 0x9E3779B97F4A7C15) & ((1 << 64) - 1)
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & ((1 << 64) - 1)
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & ((1 << 64) - 1)
        return z ^ (z >> 31)

    def range(self, low: int, high: int) -> int:
        return low + self.next() % (high - low + 1)


def sha(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_population(role: str, role_id: int, generation: int, nodes, edges, consumers) -> pathlib.Path:
    path = DATA / f"gf06-{role.lower()}-g{generation}.bin"
    with path.open("wb") as out:
        out.write(HEADER.pack(MAGIC, 1, role_id, generation, len(nodes), len(edges), len(consumers), DIM))
        for object_id, vector, visibility in nodes:
            out.write(NODE.pack(object_id, *vector, visibility, 0))
        for source, target, relation, source_id in edges:
            out.write(EDGE.pack(source, target, relation, 0, source_id))
        for consumer_id, root, query, visible_bit, relation_mask, k in consumers:
            out.write(CONSUMER.pack(consumer_id, root, *query, visible_bit, relation_mask, k, 1))
    return path


def build(role: str, role_id: int, n: int, seed: int):
    rng = SplitMix64(seed)
    nodes = []
    for i in range(n):
        vector = [rng.range(-8, 8) for _ in range(DIM)]
        if i % 5 == 0:
            visibility = 1 << (i % CONSUMERS)
        else:
            visibility = 0x0F
        nodes.append([100000 + i, vector, visibility])

    roots = [c * n // 5 for c in range(CONSUMERS)]
    for c, root in enumerate(roots):
        nodes[root][2] |= 1 << c

    edge_rows = []
    for i in range(n - 1):
        edge_rows.append([i, i + 1, 1 + i % 4, 500000 + len(edge_rows)])
    seen = {(e[0], e[1], e[2]) for e in edge_rows}
    for source in range(n):
        for _ in range(6):
            if source + 1 >= n:
                break
            span = min(64, n - source - 1)
            target = source + 1 + rng.next() % span
            relation = 1 + rng.next() % 4
            key = (source, target, relation)
            if key not in seen:
                seen.add(key)
                edge_rows.append([source, target, relation, 500000 + len(edge_rows)])
    edge_rows.sort(key=lambda e: (e[0], e[1], e[2]))

    base = [rng.range(-4, 4) for _ in range(24)] + [0] * 8
    consumers = []
    masks = [0b0011, 0b0110, 0b1100, 0b1111]
    for c, root in enumerate(roots):
        query = base[:]
        a = 24 + (2 * c) % 8
        b = 24 + (2 * c + 1) % 8
        query[a] = rng.range(-3, 3) or 1
        query[b] = rng.range(-3, 3) or -1
        consumers.append([c, root, query, 1 << c, masks[c], 8])

    base_file = write_population(role, role_id, 0, nodes, edge_rows, consumers)

    after_nodes = [[oid, vector[:], vis] for oid, vector, vis in nodes]
    after_edges = [e[:] for e in edge_rows]
    after_consumers = [[cid, root, q[:], bit, rels, k] for cid, root, q, bit, rels, k in consumers]
    actions = []

    updated = n // 2
    old_value = after_nodes[updated][1][7]
    new_value = old_value + (1 if old_value < 8 else -1)
    after_nodes[updated][1][7] = new_value
    actions.append({"kind": "update_vector", "object_id": after_nodes[updated][0], "dimension": 7,
                    "old": old_value, "new": new_value})

    removable = next(e for e in after_edges if e[1] != e[0] + 1 and
                     (nodes[e[0]][2] & 0x0F) == 0x0F and (nodes[e[1]][2] & 0x0F) == 0x0F)
    after_edges.remove(removable)
    actions.append({"kind": "delete_edge", "source_id": removable[3], "from": removable[0],
                    "to": removable[1], "relation": removable[2]})

    start = n // 3
    inserted = None
    existing = {(e[0], e[1], e[2]) for e in after_edges}
    for delta in range(2, 64):
        for rel in range(1, 5):
            candidate = (start, min(n - 1, start + delta), rel)
            if candidate[1] > candidate[0] and candidate not in existing:
                inserted = candidate
                break
        if inserted:
            break
    source_id = max(e[3] for e in after_edges) + 1
    after_edges.append([inserted[0], inserted[1], inserted[2], source_id])
    after_edges.sort(key=lambda e: (e[0], e[1], e[2]))
    actions.append({"kind": "insert_edge", "source_id": source_id, "from": inserted[0],
                    "to": inserted[1], "relation": inserted[2]})

    visibility_index = next(i for i, node in enumerate(after_nodes)
                            if node[2] == 0x0F and i not in roots)
    old_visibility = after_nodes[visibility_index][2]
    new_visibility = 1 << (visibility_index % CONSUMERS)
    after_nodes[visibility_index][2] = new_visibility
    actions.append({"kind": "change_visibility", "object_id": after_nodes[visibility_index][0],
                    "old_mask": old_visibility, "new_mask": new_visibility})

    q = after_consumers[1][2]
    old_query = q[24]
    q[24] = old_query + (1 if old_query < 8 else -1)
    actions.append({"kind": "change_query", "consumer_id": 1, "dimension": 24,
                    "old": old_query, "new": q[24]})

    generation_file = write_population(role, role_id, 1, after_nodes, after_edges, after_consumers)
    trace_path = DATA / f"gf06-{role.lower()}-mutations.json"
    trace_path.write_text(json.dumps({"role": role, "generation_from": 0, "generation_to": 1,
                                     "actions": actions}, sort_keys=True, indent=2) + "\n",
                          encoding="utf-8", newline="\n")
    return base_file, generation_file, trace_path, len(nodes), len(edge_rows)


def main():
    DATA.mkdir(parents=True, exist_ok=True)
    plan = {
        "schema": "gf06.frozen-control-plan.v1",
        "generator": "scripts/freeze_populations.py",
        "algorithm": "SplitMix64; explicit fixed seeds; no fitted policy or learned threshold",
        "seed": 20261212,
        "caps": {
            "linear_matrix_dimension": 8,
            "finite_worlds": 8,
            "conflict_edges": 28,
            "route_graph_edges": 20,
            "matrix_chain_matrices": 10,
            "tensor_network_vertices": 8,
            "tensor_index_dimension": 5,
            "mutation_worlds": 24
        },
        "families": [
            "common row-space and side-information",
            "higher-order collective dependence",
            "finite conflict coloring and authority quotient",
            "shared and independent residual identity controls",
            "finite-field section transport and composition",
            "elementary symmetric polarization",
            "bounded Hermite/Hasse decoder constraints",
            "shared acquisition and common factors",
            "steiner routing and placement",
            "information-cut rank",
            "matrix-chain and pairwise tensor contraction",
            "mutable conflict support and continuation"
        ],
        "policy": "Control identities and caps are frozen before native candidate comparison."
    }
    control_path = DATA / "GF06-CONTROL-PLAN-V01.json"
    control_path.write_text(json.dumps(plan, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")

    configs = [("DEV", 1, 128, 0xA35B91D2), ("SELECT", 2, 1024, 0xC17E4B63),
               ("STRESS", 3, 16384, 0xF06A22C1)]
    rows = []
    role_counts = []
    for role, role_id, n, seed in configs:
        base, changed, trace, nodes, edges = build(role, role_id, n, seed)
        role_counts.append({"role": role, "objects": nodes, "edges": edges})
        for generation, path in ((0, base), (1, changed)):
            rows.append({
                "role": role, "generation": generation,
                "source_snapshot_id": f"gf06-{role.lower()}-source-g{generation}",
                "file": str(path.relative_to(ROOT)).replace("\\", "/"),
                "sha256": sha(path), "bytes": path.stat().st_size,
                "objects": nodes, "typed_relations": edges,
                "consumers": CONSUMERS, "dimension": DIM
            })
        rows.append({
            "role": role, "generation": "mutation_trace",
            "source_snapshot_id": f"gf06-{role.lower()}-mutation-trace",
            "file": str(trace.relative_to(ROOT)).replace("\\", "/"),
            "sha256": sha(trace), "bytes": trace.stat().st_size,
            "objects": nodes, "typed_relations": edges, "consumers": CONSUMERS, "dimension": DIM
        })

    source_manifest = ROOT / "sources" / "orraenix-notebook" / "SOURCE-PINS-GF06-V01.json"
    contract = ROOT / "contracts" / "GF06-COOPERATIVE-AUTHORITY-CONTRACT-V01.md"
    manifest = {
        "schema": "gf06.population-manifest.v1",
        "campaign": "abyss-our-space-gf-06-v01",
        "source_manifest_sha256": sha(source_manifest),
        "task_contract_sha256": sha(contract),
        "control_plan": {"file": str(control_path.relative_to(ROOT)).replace("\\", "/"),
                         "sha256": sha(control_path), "bytes": control_path.stat().st_size},
        "generator_sha256": sha(pathlib.Path(__file__)),
        "roles": ["DEV", "SELECT", "STRESS"],
        "calibration": "none",
        "populations": rows
    }
    population_manifest = DATA / "POPULATION-MANIFEST-GF06-V01.json"
    population_manifest.write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n",
                                   encoding="utf-8", newline="\n")
    print(json.dumps({"populations": len(rows), "files": len(rows) + 2,
                      "manifest_sha256": sha(population_manifest),
                      "generator_sha256": sha(pathlib.Path(__file__)),
                      "roles": role_counts},
                     separators=(",", ":")))


if __name__ == "__main__":
    main()
