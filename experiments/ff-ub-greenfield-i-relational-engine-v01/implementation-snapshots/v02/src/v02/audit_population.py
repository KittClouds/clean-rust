"""Independent audit of only the newly generated Greenfield I population."""
from __future__ import annotations

import hashlib
import json
import re
import subprocess
import sys
from collections import deque
from pathlib import Path
from typing import Any

OUT = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
CAMPAIGN = "ff-ub-greenfield-i-relational-engine-v01"
NAMESPACE = "FFG1-REL-ROOT-v01"
ROOTS = ("DEV-A", "DEV-B", "DEV-C")
CELLS = ("GOAL_REACHED", "UNIQUE_APPLICABLE", "MULTIPLE_APPLICABLE", "COMPLETE_INVENTORY_NO_APPLICABLE")
FORBIDDEN_PUBLIC = {
    "root", "family_id", "construction_cell", "local_index", "state_seed_sha256", "semantic_current",
    "semantic_goal", "semantic_alias_map", "semantic_edges", "candidate_semantics",
    "valid_first_candidate_ids", "expected_terminal",
    "request_counter",
}
FORBIDDEN_CANDIDATE = {"child", "parent", "semantic_edge", "label", "truth"}
_PATTERNS = (
    (re.compile(r"Entity([0-9]+) is immediately inside Entity([0-9]+)\."), False),
    (re.compile(r"Entity([0-9]+) immediately contains Entity([0-9]+)\."), True),
    (re.compile(r"Entity([0-9]+) is immediately contained by Entity([0-9]+)\."), False),
)


def canonical(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False).encode("utf-8")


def digest(raw: bytes) -> str:
    return hashlib.sha256(raw).hexdigest()


def rows(path: Path) -> list[dict[str, Any]]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]


def parse_fact(fact: str) -> tuple[str, str] | None:
    found = []
    for pattern, reverse in _PATTERNS:
        match = pattern.fullmatch(fact)
        if match:
            left, right = match.groups()
            found.append((right, left) if reverse else (left, right))
    return found[0] if len(found) == 1 else None


def request_digest(root: str, counter: int) -> str:
    root_raw = hashlib.sha256(
        NAMESPACE.encode("utf-8") + b"\0" + CAMPAIGN.encode("utf-8") + b"\0" + root.encode("utf-8")
    ).digest()
    return hashlib.sha256(b"FFG1-REL-REQUEST-v01\0" + root_raw + counter.to_bytes(8, "big")).digest()[:16].hex()


def candidate_digest(request: str, occurrence: int, text: str) -> str:
    request_raw = bytes.fromhex(request)
    text_raw = hashlib.sha256(text.encode("utf-8")).digest()
    return hashlib.sha256(
        b"FFG1-REL-CANDIDATE-v01\0" + request_raw + occurrence.to_bytes(4, "big") + text_raw
    ).digest()[:16].hex()


def valid_first(edges: list[tuple[int, int]], current: int, goal: int) -> set[tuple[int, int]]:
    adjacency: dict[int, list[int]] = {}
    for child, parent in edges:
        adjacency.setdefault(child, []).append(parent)
    result = set()
    for child, parent in edges:
        if child != current:
            continue
        todo = deque([parent])
        seen = {parent}
        while todo:
            here = todo.popleft()
            if here == goal:
                result.add((child, parent))
                break
            for nxt in adjacency.get(here, ()):
                if nxt not in seen:
                    seen.add(nxt)
                    todo.append(nxt)
    return result


def audit() -> dict[str, Any]:
    subprocess.run([sys.executable, str(CAMPAIGN_DIR / "verify_contract.py")],
                   check=True, capture_output=True, text=True)
    seal = json.loads((CAMPAIGN_DIR / "CONTRACT-SEAL-v01.json").read_text(encoding="utf-8"))
    source_manifest = json.loads((CAMPAIGN_DIR / "POPULATION-SOURCE-MANIFEST-v02.json").read_text(encoding="utf-8"))
    if source_manifest["contract_root"] != seal["contract_root"]:
        raise SystemExit("FAIL_POPULATION_SOURCE_CONTRACT_BINDING")
    source_map_raw = (CAMPAIGN_DIR / "SOURCE-MAP-v01.json").read_bytes()
    if digest(source_map_raw) != source_manifest["source_map_sha256"]:
        raise SystemExit("FAIL_POPULATION_SOURCE_MAP_BINDING")
    for entry in source_manifest["source_files"]:
        source_path = CAMPAIGN_DIR / Path(entry["path"])
        source_raw = source_path.read_bytes()
        if len(source_raw) != entry["bytes"] or digest(source_raw) != entry["sha256"]:
            raise SystemExit("FAIL_POPULATION_SOURCE_FILE " + entry["path"])
    test_receipt = CAMPAIGN_DIR / "SYNTHETIC-TEST-RESULTS-v02.json"
    if digest(test_receipt.read_bytes()) != source_manifest["synthetic_test_results_sha256"]:
        raise SystemExit("FAIL_SYNTHETIC_TEST_RECEIPT_HASH")
    manifest_path = OUT / "POPULATION-MANIFEST-v02.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest["campaign"] != CAMPAIGN or manifest["namespace"] != NAMESPACE:
        raise SystemExit("FAIL_POPULATION_IDENTITY")
    seen_requests: set[str] = set()
    seen_candidates: set[str] = set()
    seen_families: set[str] = set()
    counts: dict[str, dict[str, int]] = {}
    files_verified = 0
    for root in ROOTS:
        pub_path = OUT / "public" / f"{root}.jsonl"
        truth_path = OUT / "truth-evaluator-only" / f"{root}.jsonl"
        public_rows, truth_rows = rows(pub_path), rows(truth_path)
        if len(public_rows) != 128 or len(truth_rows) != 128:
            raise SystemExit("FAIL_ROOT_ROW_COUNT " + root)
        if len({row["request_id"] for row in public_rows}) != 128:
            raise SystemExit("FAIL_PUBLIC_REQUEST_DUPLICATE " + root)
        if len({row["request_id"] for row in truth_rows}) != 128:
            raise SystemExit("FAIL_TRUTH_REQUEST_DUPLICATE " + root)
        cell_counts = {cell: 0 for cell in CELLS}
        for index, (public, truth) in enumerate(zip(public_rows, truth_rows)):
            if public["request_id"] != truth["request_id"]:
                raise SystemExit("FAIL_PUBLIC_TRUTH_JOIN " + root)
            if public["request_id"] != request_digest(root, truth["request_counter"]):
                raise SystemExit("FAIL_REQUEST_DERIVATION " + root)
            if public["request_id"] in seen_requests or truth["family_id"] in seen_families:
                raise SystemExit("FAIL_DUPLICATE_REQUEST_OR_FAMILY")
            seen_requests.add(public["request_id"])
            seen_families.add(truth["family_id"])
            cell = truth["construction_cell"]
            if cell not in CELLS or truth["root"] != root:
                raise SystemExit("FAIL_HIDDEN_PARTITION_LABEL")
            if truth["local_index"] != (index % 32) or cell != CELLS[index // 32]:
                raise SystemExit("FAIL_CELL_SCHEDULE " + root)
            cell_counts[cell] += 1
            if FORBIDDEN_PUBLIC.intersection(public):
                raise SystemExit("FAIL_TRUTH_FIELD_IN_PUBLIC_ROW")
            if not public["inventory_complete"] or len(public["candidates"]) != 36:
                raise SystemExit("FAIL_PUBLIC_MENU_SHAPE")
            if len({candidate["occurrence_id"] for candidate in public["candidates"]}) != 36:
                raise SystemExit("FAIL_CANDIDATE_ID_DUPLICATE")
            if public["candidate_universe_id"] != digest(canonical([c["occurrence_id"] for c in public["candidates"]])):
                raise SystemExit("FAIL_UNIVERSE_ID")
            alias_by_node = {int(node): int(alias) for node, alias in truth["semantic_alias_map"].items()}
            node_by_alias = {alias: node for node, alias in alias_by_node.items()}
            if len(alias_by_node) != 39 or len(node_by_alias) != 39:
                raise SystemExit("FAIL_ALIAS_BIJECTION")
            current = int(truth["semantic_current"])
            goal = int(truth["semantic_goal"])
            if public["current"] != f"Entity{alias_by_node[current]}" or public["goal"] != f"Entity{alias_by_node[goal]}":
                raise SystemExit("FAIL_CURRENT_GOAL_PUBLIC_BINDING")
            semantic_edges = [tuple(edge) for edge in truth["semantic_edges"]]
            by_id = truth["candidate_semantics"]
            if len(semantic_edges) != 36 or len(by_id) != 36:
                raise SystemExit("FAIL_TRUTH_EDGE_SHAPE")
            for candidate in public["candidates"]:
                if FORBIDDEN_CANDIDATE.intersection(candidate):
                    raise SystemExit("FAIL_SEMANTIC_EDGE_IN_CANDIDATE")
                candidate_id = candidate["occurrence_id"]
                if candidate_id in seen_candidates:
                    raise SystemExit("FAIL_GLOBAL_CANDIDATE_ID_COLLISION")
                seen_candidates.add(candidate_id)
                expected_id = candidate_digest(public["request_id"], candidate["occurrence_index"], candidate["text"])
                if candidate_id != expected_id:
                    raise SystemExit("FAIL_CANDIDATE_ID_DERIVATION")
                parsed = parse_fact(candidate["fact"])
                if parsed is None:
                    raise SystemExit("FAIL_RENDERED_FACT_PARSE")
                observed_pair = (node_by_alias[int(parsed[0])], node_by_alias[int(parsed[1])])
                if list(observed_pair) != by_id[candidate_id]:
                    raise SystemExit("FAIL_PUBLIC_TO_TRUTH_FACT_ALIGNMENT")
            valid_edges = valid_first(semantic_edges, current, goal)
            expected_ids = sorted(
                occurrence_id for occurrence_id, edge in by_id.items()
                if tuple(edge) in valid_edges
            )
            if expected_ids != truth["valid_first_candidate_ids"]:
                raise SystemExit("FAIL_VALID_ACTION_SET")
            outgoing = {child for child, _ in semantic_edges if child == current}
            if cell == "GOAL_REACHED" and current != goal:
                raise SystemExit("FAIL_GOAL_CELL")
            if cell == "UNIQUE_APPLICABLE" and len(expected_ids) != 1:
                raise SystemExit("FAIL_UNIQUE_CELL")
            if cell == "MULTIPLE_APPLICABLE" and len(expected_ids) != 2:
                raise SystemExit("FAIL_MULTIPLE_CELL")
            if cell == "COMPLETE_INVENTORY_NO_APPLICABLE" and (current == goal or outgoing):
                raise SystemExit("FAIL_NO_APPLICABLE_CELL")
            files_verified += 1
        if cell_counts != {cell: 32 for cell in CELLS}:
            raise SystemExit("FAIL_CELL_SUPPORT " + root)
        counts[root] = cell_counts
        for relative in (f"public/{root}.jsonl", f"truth-evaluator-only/{root}.jsonl"):
            raw = (OUT / relative).read_bytes()
            if digest(raw) != manifest["files"][relative]["sha256"] or len(raw) != manifest["files"][relative]["bytes"]:
                raise SystemExit("FAIL_POPULATION_FILE_HASH " + relative)
    if len(seen_requests) != 384 or len(seen_candidates) != 13824 or files_verified != 384:
        raise SystemExit("FAIL_TOTAL_POPULATION_COUNTS")
    receipt = {
        "schema": "ff-greenfield-i-population-audit-v2",
        "campaign": CAMPAIGN,
        "status": "PASS_FRESH_POPULATION_AND_PUBLIC_TRUTH_SEPARATION",
        "population_manifest_sha256": digest(manifest_path.read_bytes()),
        "states": len(seen_requests),
        "candidate_occurrences": len(seen_candidates),
        "families": len(seen_families),
        "root_cell_counts": counts,
        "public_truth_join_rows": files_verified,
        "public_input_forbidden_fields_absent": True,
        "all_rendered_facts_match_private_generated_edges": True,
        "all_valid_first_action_sets_recomputed": True,
        "truth_accessed_by_designated_population_auditor": True,
        "nonblind_development_exposure": True,
        "historical_truth_opened": False,
        "protected_evaluation_opened": False,
    }
    out_path = OUT / "POPULATION-AUDIT-v02.json"
    out_path.write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return receipt


if __name__ == "__main__":
    print(json.dumps(audit(), indent=2, ensure_ascii=False))
