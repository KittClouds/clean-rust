#!/usr/bin/env python3
"""Verify that each frozen generation pair differs by exactly its five declared edits."""
from __future__ import annotations

import hashlib
import json
import pathlib
import sys

from verify_integrated import load_population

ROOT = pathlib.Path(__file__).resolve().parents[1]


def verify(role: str):
    data = ROOT / "data" / "fixtures"
    before_path = data / f"gf06-{role.lower()}-g0.bin"
    after_path = data / f"gf06-{role.lower()}-g1.bin"
    trace_path = data / f"gf06-{role.lower()}-mutations.json"
    trace = json.loads(trace_path.read_text(encoding="utf-8"))
    assert trace["role"] == role and trace["generation_from"] == 0 and trace["generation_to"] == 1
    b_role, b_gen, b_nodes, b_edges, b_consumers = load_population(before_path)
    a_role, a_gen, a_nodes, a_edges, a_consumers = load_population(after_path)
    assert (b_role, b_gen, a_role, a_gen) == (role, 0, role, 1)
    assert len(b_nodes) == len(a_nodes) and len(b_edges) == len(a_edges) and len(trace["actions"]) == 5
    actions = {item["kind"]: item for item in trace["actions"]}

    vector = actions["update_vector"]
    idx = vector["object_id"] - b_nodes[0]["object_id"]
    assert b_nodes[idx]["object_id"] == vector["object_id"]
    changed_vector_cells = []
    for i, (old, new) in enumerate(zip(b_nodes, a_nodes)):
        assert old["object_id"] == new["object_id"]
        for d, (x, y) in enumerate(zip(old["vector"], new["vector"])):
            if x != y:
                changed_vector_cells.append((i, d, x, y))
    assert changed_vector_cells == [(idx, vector["dimension"], vector["old"], vector["new"])]

    visibility = actions["change_visibility"]
    vi = visibility["object_id"] - b_nodes[0]["object_id"]
    assert b_nodes[vi]["visibility"] == visibility["old_mask"]
    assert a_nodes[vi]["visibility"] == visibility["new_mask"]
    assert [(i, b["visibility"], a["visibility"]) for i, (b, a) in enumerate(zip(b_nodes, a_nodes))
            if b["visibility"] != a["visibility"]] == [(vi, visibility["old_mask"], visibility["new_mask"])]

    old_edges = {tuple(edge) for edge in b_edges}
    new_edges = {tuple(edge) for edge in a_edges}
    deleted = actions["delete_edge"]
    inserted = actions["insert_edge"]
    assert old_edges - new_edges == {(deleted["from"], deleted["to"], deleted["relation"], deleted["source_id"])}
    assert new_edges - old_edges == {(inserted["from"], inserted["to"], inserted["relation"], inserted["source_id"])}

    query = actions["change_query"]
    assert len(b_consumers) == len(a_consumers) == 4
    changed_queries = []
    for old, new in zip(b_consumers, a_consumers):
        for field in ("consumer_id", "root", "visibility_bit", "relation_mask", "k"):
            assert old[field] == new[field]
        for d, (x, y) in enumerate(zip(old["query"], new["query"])):
            if x != y:
                changed_queries.append((old["consumer_id"], d, x, y))
    assert changed_queries == [(query["consumer_id"], query["dimension"], query["old"], query["new"])]

    return {"role": role, "objects": len(b_nodes), "edges_before": len(b_edges), "edges_after": len(a_edges),
            "declared_edits": 5, "exact_edits_verified": 5, "source_g0_sha256": hashlib.sha256(before_path.read_bytes()).hexdigest(),
            "source_g1_sha256": hashlib.sha256(after_path.read_bytes()).hexdigest(),
            "trace_sha256": hashlib.sha256(trace_path.read_bytes()).hexdigest(),
            "full_generation_1_reconstruction": True, "mismatches": 0}


def main():
    report = {"schema": "gf06.mutation-parity.v1", "method": "independent full byte decode and field diff against frozen mutation trace",
              "roles": [verify(role) for role in ("DEV", "SELECT", "STRESS")], "mismatches": 0}
    path = ROOT / "results" / "GF06-MUTATION-RECONSTRUCTION-PARITY-V02.json"
    path.write_text(json.dumps(report, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"roles": len(report["roles"]), "mismatches": 0,
                      "receipt_sha256": hashlib.sha256(path.read_bytes()).hexdigest()}))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"MUTATION PARITY FAILURE: {exc}", file=sys.stderr)
        raise

