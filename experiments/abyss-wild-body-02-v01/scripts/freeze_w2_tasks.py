"""Freeze relationship-conditioned rank tasks without consulting score outputs."""
from __future__ import annotations

import hashlib
import json
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "admission-bundle-v01"
OUT = ROOT / "data" / "task-manifests" / "WBII-03-W2-TASK-PARTITION-V01.json"
SEED = b"abyss-wild-body-02-v01|W2-relation-top1|freeze-2026-12-13"

def read_jsonl(path: Path) -> list[dict]:
    with path.open(encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]

def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()

objects = read_jsonl(DATA / "objects.jsonl")
relations = read_jsonl(DATA / "relationships.jsonl")
queries = json.loads((DATA / "vectors" / "w1_query_vectors_manifest.json").read_text(encoding="utf-8"))
by_id = {o["resource_id"]: o for o in objects}
query_by_id = {q["task_id"]: q for q in queries}

adj: dict[str, list[dict]] = defaultdict(list)
for edge in relations:
    a = by_id.get(edge["from"]["resource_id"])
    b = by_id.get(edge["to"]["resource_id"])
    if not a or not b:
        continue
    if a["split"] != b["split"]:
        continue
    if a["revision_id"] != edge["from"]["revision_id"] or b["revision_id"] != edge["to"]["revision_id"]:
        continue
    if a.get("access_tier") != "domain_shared" or b.get("access_tier") != "domain_shared":
        continue
    adj[a["resource_id"]].append(edge)

groups: dict[tuple[str, str, str], dict[str, tuple[dict, dict]]] = defaultdict(dict)
for seed_id, outgoing in adj.items():
    split = by_id[seed_id]["split"]
    for first in outgoing:
        for second in adj.get(first["to"]["resource_id"], []):
            target = second["to"]["resource_id"]
            if target == seed_id:
                continue
            key = (split, first["relation_kind"], second["relation_kind"])
            groups[(seed_id, key[1], key[2])][target] = (first, second)

eligible = []
for (seed_id, kind1, kind2), targets in groups.items():
    if len(targets) > 1:
        eligible.append((by_id[seed_id]["split"], seed_id, kind1, kind2, targets))
eligible.sort(key=lambda g: (g[0], g[1], g[2], g[3]))

tasks = []
for i, (split, seed_id, kind1, kind2, target_edges) in enumerate(eligible, 1):
    task_id = f"W2-RELTOP-{i:03d}"
    digest = hashlib.sha256(SEED + b"|" + task_id.encode()).digest()
    query_task_id = f"W1-LEX-{int.from_bytes(digest[:4], 'big') % 12 + 1:02d}"
    q = query_by_id[query_task_id]
    candidates = []
    for target_id in sorted(target_edges):
        e1, e2 = target_edges[target_id]
        target = by_id[target_id]
        candidates.append({
            "resource_id": target_id,
            "domain_id": target["domain_id"],
            "local_id": target["local_id"],
            "revision_id": target["revision_id"],
            "payload_sha256": target["payload_sha256"],
            "path": [
                {"relation_id": e1["relation_id"], "relation_kind": kind1,
                 "from_resource_id": e1["from"]["resource_id"], "from_revision_id": e1["from"]["revision_id"],
                 "to_resource_id": e1["to"]["resource_id"], "to_revision_id": e1["to"]["revision_id"]},
                {"relation_id": e2["relation_id"], "relation_kind": kind2,
                 "from_resource_id": e2["from"]["resource_id"], "from_revision_id": e2["from"]["revision_id"],
                 "to_resource_id": e2["to"]["resource_id"], "to_revision_id": e2["to"]["revision_id"]},
            ],
        })
    tasks.append({
        "task_id": task_id,
        "split": split,
        "task_contract": "top1 among the exact endpoints admitted by this two-edge typed path composition",
        "candidate_scope": "same-split current object revisions; authorized typed relationship paths only",
        "root_resource_id": seed_id,
        "path_kinds": [kind1, kind2],
        "query_task_id": query_task_id,
        "query_index": q["query_index"],
        "top_k": 1,
        "tie_key": "score descending, then UTF-8 resource_id ascending",
        "candidate_count": len(candidates),
        "candidates": candidates,
    })

manifest = {
    "schema": "abyss.wild_body_ii.frozen_w2_tasks.v1",
    "campaign": "abyss-wild-body-02-v01",
    "freeze_seed": SEED.decode(),
    "selection_method": "deterministic enumeration of same-split, current-revision two-hop groups with at least two distinct endpoints; no vector bytes, observations, or score outputs read",
    "input_sha256": {
        "objects.jsonl": sha(DATA / "objects.jsonl"),
        "relationships.jsonl": sha(DATA / "relationships.jsonl"),
        "w1_query_vectors_manifest.json": sha(DATA / "vectors" / "w1_query_vectors_manifest.json"),
    },
    "exposure": "query vectors are inherited W1 inputs whose outcomes were already exposed; these are new task/path compositions, not unseen-query holdout evidence",
    "unavailable_scopes": [
        {"split": "SELECT", "reason": "no same-split current-revision two-hop typed-path group had multiple distinct endpoints"}
    ],
    "task_count": len(tasks),
    "tasks": tasks,
}
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text(json.dumps(manifest, sort_keys=True, separators=(",", ":")) + "\n", encoding="utf-8")
print(json.dumps({"manifest": str(OUT), "task_count": len(tasks), "splits": {s: sum(t["split"] == s for t in tasks) for s in ("DEV", "SELECT", "STRESS")}, "sha256": sha(OUT)}, sort_keys=True))
