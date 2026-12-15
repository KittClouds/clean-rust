"""Deterministic fresh Greenfield I population constructor.

Public runtime records and evaluator-only construction truth are written to
separate files. This module is run only after the v01 contract seal passes.
"""
from __future__ import annotations

import hashlib
import json
import random
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

CAMPAIGN = "ff-ub-greenfield-i-relational-engine-v01"
NAMESPACE = "FFG1-REL-ROOT-v01"
OUT = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v01")
ALIAS_PATH = Path("C:/phoenix-target-overgraph/ff-ub-53-20261018-v02/ALIAS-SELECTION.json")
CAMPAIGN_DIR = Path(__file__).resolve().parents[1]
CELLS = (
    "GOAL_REACHED",
    "UNIQUE_APPLICABLE",
    "MULTIPLE_APPLICABLE",
    "COMPLETE_INVENTORY_NO_APPLICABLE",
)
ROOTS = ("DEV-A", "DEV-B", "DEV-C")
FORMS = ("original", "contains", "passive")
MAX_RETRIES = 32


def sha(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def sha_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical_json(value: Any) -> bytes:
    return json.dumps(
        value, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False
    ).encode("utf-8")


def root_seed(label: str) -> bytes:
    return sha(NAMESPACE.encode() + b"\0" + CAMPAIGN.encode() + b"\0" + label.encode())


def request_id(root_raw: bytes, counter: int) -> bytes:
    return sha(b"FFG1-REL-REQUEST-v01\0" + root_raw + counter.to_bytes(8, "big"))[:16]


def state_rng(req: bytes) -> random.Random:
    state = sha(b"FFG1-REL-STATE-v01\0" + req)
    return random.Random(int.from_bytes(state, "big"))


def candidate_id(req: bytes, occurrence: int, text: str) -> str:
    text_hash = sha(text.encode("utf-8"))
    raw = sha(
        b"FFG1-REL-CANDIDATE-v01\0"
        + req
        + occurrence.to_bytes(4, "big")
        + text_hash
    )[:16]
    return raw.hex()


def render_fact(child_alias: int, parent_alias: int, form: str) -> str:
    if form == "original":
        return f"Entity{child_alias} is immediately inside Entity{parent_alias}."
    if form == "contains":
        return f"Entity{parent_alias} immediately contains Entity{child_alias}."
    if form == "passive":
        return f"Entity{child_alias} is immediately contained by Entity{parent_alias}."
    raise ValueError("UNKNOWN_PREDICATE_FORM " + form)


def make_alias_map(rng: random.Random, cell: str, nodes: list[int], current: int, goal: int, partner: int,
                   selection: dict[str, Any]) -> dict[int, int]:
    currents = [int(value) for value in selection["currents"]]
    neighbors = [int(value) for value in selection["neighbors"]]
    background = [int(value) for value in selection["background_aliases"]]
    assert len(set(currents + neighbors + background + [1])) == len(currents) + len(neighbors) + len(background) + 1
    result: dict[int, int] = {}
    if cell == "GOAL_REACHED":
        assert current == goal
        result[current] = 1
    else:
        result[current] = rng.choice(currents)
        result[goal] = 1
    result[partner] = rng.choice(neighbors)
    rest = [node for node in nodes if node not in result]
    rng.shuffle(background)
    assert len(rest) <= len(background)
    result.update(zip(rest, background))
    assert len(result) == len(nodes) and len(set(result.values())) == len(nodes)
    return result


def path_exists(edges: set[tuple[int, int]], start: int, goal: int) -> bool:
    if start == goal:
        return True
    adjacency: dict[int, list[int]] = {}
    for child, parent in edges:
        adjacency.setdefault(child, []).append(parent)
    todo = [start]
    seen = {start}
    while todo:
        here = todo.pop(0)
        for nxt in adjacency.get(here, ()):
            if nxt == goal:
                return True
            if nxt not in seen:
                seen.add(nxt)
                todo.append(nxt)
    return False


def graph_for(cell: str, rng: random.Random, nodes: list[int], current: int, goal: int) -> tuple[list[tuple[int, int]], set[tuple[int, int]]]:
    edges: set[tuple[int, int]] = set()
    valid_first: set[tuple[int, int]] = set()
    if cell == "UNIQUE_APPLICABLE":
        step = rng.choice([node for node in nodes if node not in (current, goal)])
        edges.update(((current, step), (step, goal)))
        valid_first.add((current, step))
    elif cell == "MULTIPLE_APPLICABLE":
        branches = rng.sample([node for node in nodes if node not in (current, goal)], 2)
        a, b = branches
        edges.update(((current, a), (current, b), (a, goal), (b, goal)))
        valid_first.update(((current, a), (current, b)))
    elif cell in ("GOAL_REACHED", "COMPLETE_INVENTORY_NO_APPLICABLE"):
        if cell == "GOAL_REACHED":
            assert current == goal
        else:
            assert current != goal
    else:
        raise ValueError("UNKNOWN_CELL " + cell)

    # Add a small, deterministic cyclic subgraph often enough to exercise rollout
    # cycle detection. It never creates additional first actions from Current.
    background_nodes = [node for node in nodes if node != current]
    if rng.randrange(4) == 0:
        a, b = rng.sample(background_nodes, 2)
        edges.update(((a, b), (b, a)))

    while len(edges) < 36:
        child, parent = rng.sample(background_nodes, 2)
        edges.add((child, parent))
    assert len(edges) == 36
    ordered = sorted(edges)
    rng.shuffle(ordered)

    # Make every real first action visible in the smallest nested menu while
    # randomizing its position within that menu.
    target_positions = set(rng.sample(range(12), len(valid_first))) if valid_first else set()
    target_edges = sorted(valid_first)
    rng.shuffle(target_edges)
    remaining = [edge for edge in ordered if edge not in valid_first]
    rng.shuffle(remaining)
    first = [None] * 12
    for position, edge in zip(sorted(target_positions), target_edges):
        first[position] = edge
    for index in range(12):
        if first[index] is None:
            first[index] = remaining.pop()
    ordered = first + remaining
    assert len(ordered) == 36 and len(set(ordered)) == 36
    return ordered, valid_first


def make_state(root: str, cell: str, local_index: int, counter: int,
               selection: dict[str, Any]) -> tuple[dict[str, Any], dict[str, Any]]:
    root_raw = root_seed(root)
    req = request_id(root_raw, counter)
    rng = state_rng(req)
    nodes = list(range(39))
    goal = rng.choice(nodes)
    if cell == "GOAL_REACHED":
        current = goal
    else:
        current = rng.choice([node for node in nodes if node != goal])
    partner = rng.choice([node for node in nodes if node not in (current, goal)])
    alias_by_node = make_alias_map(rng, cell, nodes, current, goal, partner, selection)
    edges, valid_first = graph_for(cell, rng, nodes, current, goal)
    forms = [rng.choice(FORMS) for _ in edges]
    current_alias = alias_by_node[current]
    goal_alias = alias_by_node[goal]
    question = (
        f"Which premise gives the immediate container of Entity{current_alias}? "
        f"The goal is Entity{goal_alias}."
    )
    candidates = []
    candidate_semantics: dict[str, tuple[int, int]] = {}
    for occurrence, ((child, parent), form) in enumerate(zip(edges, forms)):
        fact = render_fact(alias_by_node[child], alias_by_node[parent], form)
        text = "Premise: " + fact + "\nQuestion: " + question
        occurrence_id = candidate_id(req, occurrence, text)
        candidates.append({
            "occurrence_id": occurrence_id,
            "occurrence_index": occurrence,
            "fact": fact,
            "question": question,
            "text": text,
        })
        candidate_semantics[occurrence_id] = (child, parent)

    valid_ids = sorted(
        occurrence_id for occurrence_id, edge in candidate_semantics.items() if edge in valid_first
    )
    if valid_first:
        assert len(valid_ids) == len(valid_first)

    public = {
        "request_id": req.hex(),
        "state_revision": 0,
        "current": f"Entity{current_alias}",
        "goal": f"Entity{goal_alias}",
        "question": question,
        "inventory_complete": True,
        "candidate_universe_id": sha_hex(canonical_json([c["occurrence_id"] for c in candidates])),
        "candidates": candidates,
    }
    truth = {
        "request_id": req.hex(),
        "request_counter": counter,
        "root": root,
        "family_id": sha_hex(b"FFG1-REL-FAMILY-v01\0" + req),
        "construction_cell": cell,
        "local_index": local_index,
        "state_seed_sha256": sha_hex(sha(b"FFG1-REL-STATE-v01\0" + req)),
        "semantic_current": current,
        "semantic_goal": goal,
        "semantic_alias_map": {str(node): alias for node, alias in alias_by_node.items()},
        "semantic_edges": [[child, parent] for child, parent in edges],
        "candidate_semantics": {key: list(edge) for key, edge in candidate_semantics.items()},
        "valid_first_candidate_ids": valid_ids,
        "expected_terminal": "COMPLETE" if current == goal else ("BLOCKED" if not valid_first else "CONTINUE"),
        "inventory_complete": True,
    }
    return public, truth


def write_jsonl(path: Path, rows: list[dict[str, Any]]) -> None:
    with path.open("xb") as stream:
        for row in rows:
            stream.write(canonical_json(row) + b"\n")


def generate() -> dict[str, Any]:
    verifier = CAMPAIGN_DIR / "verify_contract.py"
    subprocess.run([sys.executable, str(verifier)], check=True, capture_output=True, text=True)
    seal = json.loads((CAMPAIGN_DIR / "CONTRACT-SEAL-v01.json").read_text(encoding="utf-8"))
    identity = json.loads((CAMPAIGN_DIR / "EXECUTION-IDENTITY-v01.json").read_text(encoding="utf-8"))
    if seal["contract_root"] != identity["contract_root"] or seal["status"] != "SEALED":
        raise SystemExit("FAIL_CONTRACT_IDENTITY")
    source_map = json.loads((CAMPAIGN_DIR / "SOURCE-MAP-v01.json").read_text(encoding="utf-8"))
    source_manifest = json.loads((CAMPAIGN_DIR / "POPULATION-SOURCE-MANIFEST-v01.json").read_text(encoding="utf-8"))
    if source_manifest["contract_root"] != seal["contract_root"]:
        raise SystemExit("FAIL_POPULATION_SOURCE_CONTRACT_BINDING")
    if source_manifest["source_map_sha256"] != sha_hex((CAMPAIGN_DIR / "SOURCE-MAP-v01.json").read_bytes()):
        raise SystemExit("FAIL_POPULATION_SOURCE_MAP_BINDING")
    for entry in source_manifest["source_files"]:
        path = CAMPAIGN_DIR / Path(entry["path"])
        raw = path.read_bytes()
        if len(raw) != entry["bytes"] or sha_hex(raw) != entry["sha256"]:
            raise SystemExit("FAIL_POPULATION_SOURCE_FILE " + entry["path"])
    test_path = CAMPAIGN_DIR / "SYNTHETIC-TEST-RESULTS-v01.json"
    if sha_hex(test_path.read_bytes()) != source_manifest["synthetic_test_results_sha256"]:
        raise SystemExit("FAIL_SYNTHETIC_TEST_RECEIPT_HASH")
    alias_sha = sha_hex(ALIAS_PATH.read_bytes())
    if alias_sha != source_map["native_release"]["alias_selection_sha256"]:
        raise SystemExit("FAIL_ALIAS_SELECTION_IDENTITY")
    if shutil.disk_usage("D:/").free < 34359738368:
        raise SystemExit("FAIL_MINIMUM_FREE_DISK")
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit("POPULATION_OUTPUT_EXISTS; preserve and version forward")
    selection = json.loads(ALIAS_PATH.read_text(encoding="utf-8"))
    public_dir = OUT / "public"
    truth_dir = OUT / "truth-evaluator-only"
    public_dir.mkdir(parents=True, exist_ok=True)
    truth_dir.mkdir(parents=True, exist_ok=True)
    global_request_ids: set[str] = set()
    global_candidate_ids: set[str] = set()
    rejects: list[dict[str, Any]] = []
    output_files: dict[str, dict[str, Any]] = {}
    root_summary: dict[str, dict[str, int]] = {}

    for root in ROOTS:
        public_rows: list[dict[str, Any]] = []
        truth_rows: list[dict[str, Any]] = []
        root_counts = {cell: 0 for cell in CELLS}
        root_raw = root_seed(root)
        counter = 0
        for cell in CELLS:
            for local_index in range(32):
                for retry in range(MAX_RETRIES):
                    pub, truth = make_state(root, cell, local_index, counter, selection)
                    collision = pub["request_id"] in global_request_ids or any(
                        candidate["occurrence_id"] in global_candidate_ids
                        for candidate in pub["candidates"]
                    )
                    if collision:
                        rejects.append({
                            "root": root,
                            "counter": counter,
                            "retry": retry,
                            "request_id": pub["request_id"],
                            "reason": "REQUEST_OR_CANDIDATE_ID_COLLISION",
                        })
                        counter += 1
                        continue
                    break
                else:
                    raise SystemExit("IDENTITY_RETRY_EXHAUSTED " + root)
                counter += 1
                global_request_ids.add(pub["request_id"])
                global_candidate_ids.update(candidate["occurrence_id"] for candidate in pub["candidates"])
                public_rows.append(pub)
                truth_rows.append(truth)
                root_counts[cell] += 1
        public_path = public_dir / f"{root}.jsonl"
        truth_path = truth_dir / f"{root}.jsonl"
        write_jsonl(public_path, public_rows)
        write_jsonl(truth_path, truth_rows)
        for path in (public_path, truth_path):
            raw = path.read_bytes()
            output_files[path.relative_to(OUT).as_posix()] = {"bytes": len(raw), "sha256": sha_hex(raw)}
        root_summary[root] = root_counts

    rejects_path = OUT / "GENERATION-REJECTS.jsonl"
    write_jsonl(rejects_path, rejects)
    rejects_raw = rejects_path.read_bytes()
    output_files[rejects_path.relative_to(OUT).as_posix()] = {
        "bytes": len(rejects_raw), "sha256": sha_hex(rejects_raw)
    }
    manifest = {
        "schema": "ff-greenfield-i-population-manifest-v1",
        "campaign": CAMPAIGN,
        "status": "PASS_FRESH_NONBLIND_DEVELOPMENT_POPULATION",
        "namespace": NAMESPACE,
        "roots": list(ROOTS),
        "rows_per_root": 128,
        "cells_per_root": root_summary,
        "public_truth_files_separate": True,
        "public_runtime_fields_exclude_root_cell_family_seed_and_semantic_edge_labels": True,
        "request_identity_count": len(global_request_ids),
        "candidate_occurrence_identity_count": len(global_candidate_ids),
        "identity_collision_rejects": len(rejects),
        "truth_constructed_and_nonblind": True,
        "historical_truth_opened": False,
        "protected_evaluation_opened": False,
        "files": output_files,
    }
    manifest_path = OUT / "POPULATION-MANIFEST-v01.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return manifest


if __name__ == "__main__":
    print(json.dumps(generate(), indent=2, ensure_ascii=False))
