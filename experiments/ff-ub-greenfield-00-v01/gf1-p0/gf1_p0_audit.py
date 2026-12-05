"""Independent pre-model, population, and postrun audit for GF1-P0."""
from __future__ import annotations

import hashlib
import json
import math
import re
import sys
import time
import os
from collections import deque
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import numpy as np

HERE = Path(__file__).resolve().parent
RUN = HERE / "attempt-01"
CONTRACT_PATH = HERE / "GF1-P0-EXECUTION-CONTRACT-v01.json"
CONTRACT_MD = HERE / "GF1-P0-EXECUTION-CONTRACT-v01.md"
SEAL_PATH = HERE / "GF1-P0-SEAL-v01.json"
SOURCE_MAP_PATH = HERE / "GF1-P0-SOURCE-MAP-v01.json"
CAMPAIGN = "ff-ub-greenfield-00-v01"
RUN_ID = "GF1-P0-FIRST-LIGHT-20261203-01"
CELLS = ("GOAL_REACHED", "UNIQUE_APPLICABLE", "MULTIPLE_APPLICABLE", "COMPLETE_INVENTORY_NO_APPLICABLE")
SIZES = (12, 24, 36)
POLICIES = ("R", "R_INCIDENCE_MASKED", "Q", "N_PUBLIC_U0", "N_PUBLIC_U1", "GF_C0_LEGACY_U0",
            "GF1_TYPED_U0", "GF1_TYPED_BINARY_ADAPTER_U0", "EXACT_GOAL_ENDPOINT",
            "PUBLIC_TEXT_RELATIONAL", "PRIVILEGED_GRAPH_REFERENCE")
FACTS = (
    (re.compile(r"Entity([0-9]+) is immediately inside Entity([0-9]+)\."), False),
    (re.compile(r"Entity([0-9]+) immediately contains Entity([0-9]+)\."), True),
    (re.compile(r"Entity([0-9]+) is immediately contained by Entity([0-9]+)\."), False),
)
ENTITY_RE = re.compile(r"\bEntity[0-9]+\b")


def sha_bytes(raw: bytes) -> str:
    return hashlib.sha256(raw).hexdigest()


def file_sha(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def canonical(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
                      allow_nan=False).encode("utf-8")


def read_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def write_new(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data = json.dumps(value, sort_keys=True, indent=2, ensure_ascii=False, allow_nan=False).encode("utf-8") + b"\n"
    with path.open("xb") as stream:
        stream.write(data)


def append_jsonl(path: Path, value: dict[str, Any]) -> None:
    with path.open("ab") as stream:
        stream.write(canonical(value) + b"\n")
        stream.flush()
        os.fsync(stream.fileno())


def view_digest(public: dict[str, Any], candidates: list[dict[str, Any]]) -> str:
    data = bytearray(b"FFGF1-MENU-VIEW-v01\0")
    data.extend(bytes.fromhex(public["request_id"]))
    data.extend(int(public["state_revision"]).to_bytes(8, "big"))
    data.extend(len(candidates).to_bytes(4, "big"))
    for candidate in candidates:
        data.extend(bytes.fromhex(candidate["candidate_id"]))
        data.extend(bytes.fromhex(candidate["rendered_sha256"]))
    return sha_bytes(bytes(data))


def parse_fact(text: str) -> tuple[int, int]:
    matches = []
    for pattern, reverse in FACTS:
        match = pattern.fullmatch(text)
        if match:
            a, b = map(int, match.groups())
            matches.append((b, a) if reverse else (a, b))
    if len(matches) != 1:
        raise ValueError("FACT_GRAMMAR_INVALID")
    return matches[0]


def public_aliases(public: dict[str, Any]) -> tuple[str, str]:
    occupied = {int(name[6:]) for name in ENTITY_RE.findall(public["question"])}
    for candidate in public["candidates"]:
        occupied.update(int(name[6:]) for name in ENTITY_RE.findall(candidate["fact"]))
    available = [f"Entity{i}" for i in range(2, 128) if i not in occupied]
    req, rev, menu = bytes.fromhex(public["request_id"]), int(public["state_revision"]).to_bytes(8, "big"), bytes.fromhex(public["full_menu_digest"])
    def rank(alias: str, control: int) -> tuple[bytes, int]:
        raw = alias.encode("utf-8")
        payload = b"FFGF1-NPUBLIC-v02\0" + req + rev + menu + bytes((control,)) + len(raw).to_bytes(2, "big") + raw
        return hashlib.sha256(payload).digest(), int(alias[6:])
    u0 = min(available, key=lambda alias: rank(alias, 0))
    u1 = min((alias for alias in available if alias != u0), key=lambda alias: rank(alias, 1))
    return u0, u1


def typed_reference(q: dict[str, Any], n: dict[str, Any], ids: list[str], terminal: dict[str, Any]) -> dict[str, Any]:
    def valid(choice):
        return (choice.get("kind") == "SELECT" and choice.get("candidate_id") in ids) or choice.get("kind") in ("STOP", "UNAVAILABLE")
    if not valid(q) or not valid(n):
        return {"kind": "UNKNOWN", "reason": "INVALID_CANDIDATE_ID"}
    if terminal.get("evidence_kind") == "EVIDENCE_UNAVAILABLE":
        return {"kind": "UNKNOWN", "reason": "TERMINAL_WITNESS_UNAVAILABLE"}
    selected = any(choice.get("kind") == "SELECT" for choice in (q, n))
    if (terminal.get("goal_reached") or terminal.get("no_applicable_continuation")) and selected:
        return {"kind": "UNKNOWN", "reason": "TERMINAL_ACTION_CONFLICT"}
    if terminal.get("goal_reached"):
        return {"kind": "COMPLETE", "objective_precedence": True}
    if terminal.get("no_applicable_continuation"):
        return {"kind": "BLOCKED", "reason": "COMPLETE_INVENTORY_NO_APPLICABLE_ACTION"}
    if q.get("kind") == "UNAVAILABLE" or n.get("kind") == "UNAVAILABLE":
        return {"kind": "UNKNOWN", "reason": "OBSERVER_UNAVAILABLE"}
    if q.get("kind") == n.get("kind") == "SELECT" and q.get("candidate_id") == n.get("candidate_id"):
        return {"kind": "CONTINUE_CANDIDATE", "candidate_id": q["candidate_id"]}
    if q.get("kind") == n.get("kind") == "STOP":
        return {"kind": "UNKNOWN", "reason": "AGREED_STOP_WITHOUT_TERMINAL_PROOF"}
    return {"kind": "UNKNOWN", "reason": "OBSERVER_DISAGREEMENT"}


def legacy_reference(q: dict[str, Any], n: dict[str, Any], ids: list[str]) -> dict[str, Any]:
    valid = lambda choice: ((choice.get("kind") == "SELECT" and choice.get("candidate_id") in ids)
                            or choice.get("kind") in ("STOP", "UNAVAILABLE"))
    if not valid(q) or not valid(n):
        return {"kind": "STOP", "reason": "INVALID_CANDIDATE_ID"}
    if q.get("kind") == n.get("kind") == "SELECT" and q.get("candidate_id") == n.get("candidate_id"):
        return {"kind": "CONTINUE", "candidate_id": q["candidate_id"]}
    return {"kind": "STOP"}


def _shortest_public(public: dict[str, Any], candidates: list[dict[str, Any]]) -> dict[str, Any]:
    edges = [parse_fact(row["fact"]) for row in candidates]
    goal, current = int(public["goal"][6:]), int(public["current"][6:])
    reverse: dict[int, list[int]] = {}
    for child, parent in edges:
        reverse.setdefault(parent, []).append(child)
    distance = {goal: 0}
    queue = deque([goal])
    while queue:
        node = queue.popleft()
        for child in reverse.get(node, ()):
            if child not in distance:
                distance[child] = distance[node] + 1
                queue.append(child)
    choices = [(1 + distance[parent], i, row["candidate_id"])
               for i, (row, (child, parent)) in enumerate(zip(candidates, edges))
               if child == current and parent in distance]
    if not choices:
        return {"kind": "UNKNOWN", "reason": "NO_PUBLIC_TEXT_PATH_IN_VIEW"}
    length, _, candidate_id = min(choices)
    return {"kind": "CONTINUE_CANDIDATE", "candidate_id": candidate_id, "path_length": length}


def _privileged(public: dict[str, Any], candidates: list[dict[str, Any]], truth: dict[str, Any]) -> dict[str, Any]:
    if public["current"] == public["goal"]:
        return {"kind": "COMPLETE"}
    alias_to_node = {int(alias): node for alias, node in truth["alias_to_underlying"].items()}
    edges = {tuple(edge) for edge in truth["full_world_edges"]}
    if truth["inventory_complete_truth"] and not any(a == truth["underlying_current"] for a, _ in edges):
        return {"kind": "BLOCKED"}
    goal = truth["underlying_goal"]
    reverse: dict[int, list[int]] = {}
    for child, parent in edges:
        reverse.setdefault(parent, []).append(child)
    distance = {goal: 0}
    queue = deque([goal])
    while queue:
        node = queue.popleft()
        for child in reverse.get(node, ()):
            if child not in distance:
                distance[child] = distance[node] + 1
                queue.append(child)
    candidates_ranked = []
    for index, row in enumerate(candidates):
        child_alias, parent_alias = parse_fact(row["fact"])
        child, parent = alias_to_node[child_alias], alias_to_node[parent_alias]
        if child == truth["underlying_current"] and parent in distance:
            candidates_ranked.append((1 + distance[parent], index, row["candidate_id"]))
    if not candidates_ranked:
        return {"kind": "UNKNOWN", "reason": "NO_VALID_ACTION_IN_VIEW"}
    length, _, candidate_id = min(candidates_ranked)
    return {"kind": "CONTINUE_CANDIDATE", "candidate_id": candidate_id, "path_length": length}


def _endpoint(public: dict[str, Any], candidates: list[dict[str, Any]], noapp: bool) -> dict[str, Any]:
    if public["current"] == public["goal"]:
        return {"kind": "COMPLETE"}
    if noapp:
        return {"kind": "BLOCKED"}
    ids = [row["candidate_id"] for row in candidates
           if parse_fact(row["fact"]) == (int(public["current"][6:]), int(public["goal"][6:]))]
    if len(ids) == 1:
        return {"kind": "CONTINUE_CANDIDATE", "candidate_id": ids[0]}
    return {"kind": "UNKNOWN", "reason": "NO_UNIQUE_EXACT_GOAL_ENDPOINT"}


def _selected(output: dict[str, Any]) -> str | None:
    return output.get("candidate_id") if output.get("kind") in ("SELECT", "CONTINUE", "CONTINUE_CANDIDATE") else None


def _correct(policy: str, output: dict[str, Any], valid: set[str], terminal: str | None) -> bool:
    chosen = _selected(output)
    if policy in ("GF1_TYPED_U0", "EXACT_GOAL_ENDPOINT", "PUBLIC_TEXT_RELATIONAL"):
        if terminal == "COMPLETE":
            return output.get("kind") == "COMPLETE"
        if terminal == "BLOCKED":
            return output.get("kind") == "BLOCKED"
        return output.get("kind") == "CONTINUE_CANDIDATE" and chosen in valid if valid else output.get("kind") == "UNKNOWN"
    if policy in ("GF_C0_LEGACY_U0", "GF1_TYPED_BINARY_ADAPTER_U0"):
        return ((output.get("kind") == "CONTINUE" and chosen in valid)
                or (output.get("kind") == "STOP" and not valid))
    return (chosen in valid if valid and terminal is None else chosen is None if not valid else False)


def _new_metric() -> dict[str, int]:
    return {key: 0 for key in ("denominator", "correct", "false_stop", "false_continue", "wrong_candidate",
                                "valid_continue", "coverage_opportunities", "opportunities", "goal_reached_denominator",
                                "goal_reached_complete", "noapp_denominator", "noapp_blocked", "unknown_count", "legacy_stop_count")}


def verify_seal() -> tuple[dict[str, Any], dict[str, Any], dict[str, Any]]:
    contract, seal, source_map = read_json(CONTRACT_PATH), read_json(SEAL_PATH), read_json(SOURCE_MAP_PATH)
    if file_sha(CONTRACT_PATH) != seal["contract_json_sha256"] or file_sha(CONTRACT_MD) != seal["contract_md_sha256"]:
        raise RuntimeError("CONTRACT_HASH_MISMATCH")
    if file_sha(SOURCE_MAP_PATH) != seal["source_map_sha256"]:
        raise RuntimeError("SOURCE_MAP_HASH_MISMATCH")
    payload = {key: value for key, value in seal.items() if key != "seal_root"}
    if sha_bytes(canonical(payload)) != seal["seal_root"]:
        raise RuntimeError("SEAL_ROOT_INVALID")
    if sha_bytes(canonical(contract["representation_abi"])) != contract.get("representation_abi_sha256"):
        raise RuntimeError("REPRESENTATION_ABI_FINGERPRINT_INVALID")
    if sha_bytes(canonical(contract["observer_config"])) != contract.get("observer_config_sha256"):
        raise RuntimeError("OBSERVER_CONFIG_FINGERPRINT_INVALID")
    if seal.get("representation_abi_sha256") != contract["representation_abi_sha256"] or seal.get("observer_config_sha256") != contract["observer_config_sha256"]:
        raise RuntimeError("SEALED_ABI_FINGERPRINT_INVALID")
    for record in source_map["bound_local_files"]:
        path = HERE / record["path"]
        if not path.is_file() or path.stat().st_size != record["bytes"] or file_sha(path) != record["sha256"]:
            raise RuntimeError("LOCAL_SOURCE_IDENTITY_MISMATCH:" + record["path"])
    for record in source_map["bound_external_files"]:
        path = Path(record["path"])
        if not path.is_file() or path.stat().st_size != record["bytes"] or file_sha(path) != record["sha256"]:
            raise RuntimeError("EXTERNAL_SOURCE_IDENTITY_MISMATCH:" + record.get("key", record["path"]))
    if contract["run_identity"] != RUN_ID or contract["qualification"] != "HOLD":
        raise RuntimeError("CONTRACT_SCOPE_MISMATCH")
    external = {record["key"]: record for record in source_map["bound_external_files"]}
    expected_release_roots = {
        "ffub53-run-manifest": contract["parents"]["ffub53_run_manifest_sha256"],
        "ffub26-run-manifest": contract["parents"]["ffub26_run_manifest_sha256"],
        "ffub01-run-manifest": contract["parents"]["ffub01_run_manifest_sha256"],
        "ultrabert-release-inspection": contract["parents"]["ultrabert_release_inspection_sha256"],
        "native-policy-contract": contract["parents"]["native_policy_contract_sha256"],
    }
    if any(external[key]["sha256"] != value for key, value in expected_release_roots.items()):
        raise RuntimeError("BOUND_PARENT_IDENTITY_MISMATCH")
    abi_pins = {
        "model_config_sha256": "model-config", "modeling_source_sha256": "model-implementation",
        "model_weights_sha256": "model-weights", "model_loader_source_sha256": "ffub01-extract",
        "base_runtime_common_sha256": "ffub01-common", "tokenizer_sha256": "tokenizer",
        "tokenizer_config_sha256": "tokenizer-config", "native_feature_source_sha256": "ffub53-engine",
        "selector_source_sha256": "ffub26-predict", "selector_head_sha256": "selector-head",
        "scaler_sha256": "selector-scaler",
    }
    for field, key in abi_pins.items():
        if contract["representation_abi"][field] != external[key]["sha256"]:
            raise RuntimeError("ABI_SOURCE_BINDING_MISMATCH:" + field)
    local = {record["path"]: record for record in source_map["bound_local_files"]}
    if contract["representation_abi"]["adapter_feature_source_sha256"] != local["gf1_p0_runtime.py"]["sha256"]:
        raise RuntimeError("ADAPTER_ABI_SOURCE_BINDING_MISMATCH")
    for key, parent in (("ffub53-release-identity", "ffub53_run_manifest_sha256"),
                        ("ffub26-release-identity", "ffub26_run_manifest_sha256")):
        identity = read_json(Path(external[key]["path"]))
        if identity.get("run_manifest_sha256") != contract["parents"][parent]:
            raise RuntimeError("RELEASE_IDENTITY_ROOT_MISMATCH:" + key)
    return contract, seal, source_map


def audit_premodel() -> dict[str, Any]:
    contract, seal, source_map = verify_seal()
    attempt_exists = RUN.exists() and any(RUN.iterdir())
    if attempt_exists:
        raise RuntimeError("PREMODEL_ATTEMPT_ALREADY_EXISTS")
    for path in (Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02\RUN-MANIFEST.json"),
                 Path(r"C:\phoenix-target-overgraph\ff-ub-26-20261016-v01\RUN-MANIFEST.json")):
        if not path.is_file():
            raise RuntimeError("PINNED_PARENT_MANIFEST_MISSING")
    receipt = {
        "schema": "ff-gf1-p0-premodel-audit-v1", "status": "PASS",
        "run_identity": RUN_ID, "contract_seal_root": seal["seal_root"],
        "contract_sha256": file_sha(CONTRACT_PATH), "source_map_sha256": file_sha(SOURCE_MAP_PATH),
        "bound_local_count": len(source_map["bound_local_files"]),
        "bound_external_count": len(source_map["bound_external_files"]),
        "attempt_already_present": False, "model_weights_opened": False,
        "tokenizer_loaded": False, "cuda_initialized": False,
        "historical_r1_truth_access": False, "qualification": "HOLD",
    }
    write_new(HERE / "GF1-P0-PREMODEL-AUDIT-v01.json", receipt)
    return receipt


def audit_population() -> dict[str, Any]:
    audit_perf, audit_cpu = time.perf_counter(), time.process_time()
    contract, seal, _ = verify_seal()
    public_path = RUN / "population" / "public" / "DEV-A-PUBLIC.jsonl"
    truth_path = RUN / "population" / "escrow" / "DEV-A-TRUTH.jsonl"
    manifest_path = RUN / "population" / "PILOT-POPULATION-MANIFEST.json"
    manifest = read_json(manifest_path)
    public, truth = read_jsonl(public_path), read_jsonl(truth_path)
    if len(public) != 32 or len(truth) != 32:
        raise RuntimeError("POPULATION_CARDINALITY_INVALID")
    if file_sha(public_path) != manifest["public_rows_sha256"] or file_sha(truth_path) != manifest["escrow_rows_sha256"]:
        raise RuntimeError("POPULATION_HASH_INVALID")
    reqs = {row["request_id"] for row in public}
    if len(reqs) != 32 or reqs != {row["request_id"] for row in truth}:
        raise RuntimeError("POPULATION_JOIN_INVALID")
    forbidden = {"construction_cell", "within_cell_index", "counter", "root_seed", "valid_candidate_ids", "full_world_edges", "hidden_edges"}
    if any(forbidden.intersection(row) for row in public):
        raise RuntimeError("PUBLIC_ESCROW_FIELD_LEAK")
    root = hashlib.sha256(b"FFGF1-P0-ROOT-v01\0" + CAMPAIGN.encode("ascii") + b"\0DEV-A").digest()
    if manifest.get("root_seed_sha256") != sha_bytes(root):
        raise RuntimeError("ROOT_SEED_COMMITMENT_MISMATCH")
    expected = {hashlib.sha256(b"FFGF1-P0-REQUEST-v01\0" + root + i.to_bytes(8, "big")).digest()[:16].hex() for i in range(32)}
    if reqs != expected:
        raise RuntimeError("REQUEST_ID_DERIVATION_MISMATCH")
    truth_by_req = {row["request_id"]: row for row in truth}
    counts = {cell: 0 for cell in CELLS}
    coexist = 0
    support = {cell: 0 for cell in CELLS}
    for row in public:
        if set(row) != {"request_id", "state_revision", "current", "goal", "question", "inventory_complete", "candidates", "full_menu_digest", "public_state_digest"}:
            raise RuntimeError("PUBLIC_ROW_SCHEMA_MISMATCH")
        if len(row["candidates"]) != 36 or len({c["candidate_id"] for c in row["candidates"]}) != 36:
            raise RuntimeError("CANDIDATE_SET_INVALID")
        if row["current"] not in row["question"] or row["goal"] not in row["question"]:
            raise RuntimeError("PUBLIC_REQUEST_BINDING_INVALID")
        menu = bytearray(b"FFGF1-MENU-v01\0")
        menu.extend(bytes.fromhex(row["request_id"]))
        menu.extend(int(row["state_revision"]).to_bytes(8, "big"))
        menu.extend((36).to_bytes(4, "big"))
        for i, candidate in enumerate(row["candidates"]):
            if candidate["occurrence_index"] != i or sha_bytes(candidate["fact"].encode("utf-8")) != candidate["rendered_sha256"]:
                raise RuntimeError("CANDIDATE_ROW_IDENTITY_INVALID")
            expected_id = hashlib.sha256(b"FFGF1-P0-CANDIDATE-v01\0" + bytes.fromhex(row["request_id"])
                                         + i.to_bytes(4, "big") + bytes.fromhex(candidate["rendered_sha256"])).digest()[:16].hex()
            if candidate["candidate_id"] != expected_id:
                raise RuntimeError("CANDIDATE_ID_DERIVATION_MISMATCH")
            parse_fact(candidate["fact"])
            menu.extend(bytes.fromhex(candidate["candidate_id"]))
            menu.extend(bytes.fromhex(candidate["rendered_sha256"]))
        full_digest = sha_bytes(bytes(menu))
        if full_digest != row["full_menu_digest"]:
            raise RuntimeError("FULL_MENU_DIGEST_INVALID")
        state_data = bytearray(b"FFGF1-STATE-v01\0")
        state_data.extend(bytes.fromhex(row["request_id"]))
        state_data.extend(int(row["state_revision"]).to_bytes(8, "big"))
        for item, width in ((row["question"].encode(), 4), (row["current"].encode(), 2), (row["goal"].encode(), 2)):
            state_data.extend(len(item).to_bytes(width, "big")); state_data.extend(item)
        state_data.extend(bytes((int(bool(row["inventory_complete"])),)))
        state_data.extend(bytes.fromhex(full_digest))
        if sha_bytes(bytes(state_data)) != row["public_state_digest"]:
            raise RuntimeError("PUBLIC_STATE_DIGEST_INVALID")
        hidden = truth_by_req[row["request_id"]]
        cell = hidden["construction_cell"]
        if cell not in counts:
            raise RuntimeError("UNKNOWN_CONSTRUCTION_CELL")
        counts[cell] += 1
        id_set = {c["candidate_id"] for c in row["candidates"]}
        if not set(hidden["valid_candidate_ids"]).issubset(id_set):
            raise RuntimeError("VALID_ACTION_ID_OUTSIDE_POPULATION")
        alias_map = {int(alias): node for alias, node in hidden["alias_to_underlying"].items()}
        world = {tuple(edge) for edge in hidden["full_world_edges"]}
        if len(world) != len(hidden["full_world_edges"]):
            raise RuntimeError("DUPLICATE_WORLD_EDGE")
        reverse: dict[int, list[int]] = {}
        for child, parent in world:
            reverse.setdefault(parent, []).append(child)
        distance = {hidden["underlying_goal"]: 0}
        queue = deque([hidden["underlying_goal"]])
        while queue:
            node = queue.popleft()
            for child in reverse.get(node, ()):
                if child not in distance:
                    distance[child] = distance[node] + 1
                    queue.append(child)
        computed_valid = []
        for candidate in row["candidates"]:
            a, b = parse_fact(candidate["fact"])
            child, parent = alias_map[a], alias_map[b]
            if child == hidden["underlying_current"] and parent in distance:
                computed_valid.append(candidate["candidate_id"])
        if sorted(computed_valid) != sorted(hidden["valid_candidate_ids"]):
            raise RuntimeError("CONSTRUCTION_TRUTH_DOES_NOT_MATCH_PUBLIC_CANDIDATES")
        if cell == "GOAL_REACHED" and row["current"] != row["goal"]:
            raise RuntimeError("GOAL_CELL_IDENTITY_INVALID")
        if cell == "UNIQUE_APPLICABLE" and len(computed_valid) != 1:
            raise RuntimeError("UNIQUE_CELL_SUPPORT_INVALID")
        if cell == "MULTIPLE_APPLICABLE" and len(computed_valid) != 2:
            raise RuntimeError("MULTIPLE_CELL_SUPPORT_INVALID")
        if cell == "COMPLETE_INVENTORY_NO_APPLICABLE" and (not row["inventory_complete"] or computed_valid):
            raise RuntimeError("NO_ACTION_CELL_SUPPORT_INVALID")
        if cell in ("UNIQUE_APPLICABLE", "MULTIPLE_APPLICABLE") and len(computed_valid) not in (1, 2):
            raise RuntimeError("APPLICABILITY_SUPPORT_INVALID")
        if cell == "GOAL_REACHED" and row["inventory_complete"] and not any(a == hidden["underlying_current"] for a, _ in world):
            coexist += 1
    if counts != {cell: 8 for cell in CELLS}:
        raise RuntimeError("CONSTRUCTION_CELL_SUPPORT_INVALID")
    # Every action-positive state has a valid candidate in the first 12 rows.
    for row in public:
        hidden = truth_by_req[row["request_id"]]
        if hidden["valid_candidate_ids"] and not set(hidden["valid_candidate_ids"]).issubset({c["candidate_id"] for c in row["candidates"][:12]}):
            raise RuntimeError("NESTED_MENU_POSITIVE_ACTION_MISSING")
    receipt = {"schema": "ff-gf1-p0-population-independent-audit-v1", "status": "PASS",
               "run_identity": RUN_ID, "contract_seal_root": seal["seal_root"],
               "population_manifest_sha256": file_sha(manifest_path),
               "public_population_sha256": file_sha(public_path), "escrow_truth_sha256": file_sha(truth_path),
               "initial_states": len(public), "construction_cell_counts": counts,
               "goal_reached_and_no_action_coexistence_count": coexist,
               "candidate_rows": sum(len(row["candidates"]) for row in public),
               "public_label_leak": False, "model_contact": False, "tokenizer_contact": False, "cuda_initialized": False,
               "audit_cpu_seconds": time.process_time() - audit_cpu,
               "audit_wall_seconds": time.perf_counter() - audit_perf}
    write_new(RUN / "POPULATION-INDEPENDENT-AUDIT.json", receipt)
    append_jsonl(RUN / "RESOURCE-LEDGER.jsonl", {
        "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "event": "POPULATION_INDEPENDENT_AUDIT_PASS", "audit_cpu_seconds": receipt["audit_cpu_seconds"],
        "audit_wall_seconds": receipt["audit_wall_seconds"], "model_contact": False,
        "tokenizer_loaded": False, "cuda_initialized": False,
    })
    return receipt


def _score_decisions(row: dict[str, Any], public: dict[str, Any], candidates: list[dict[str, Any]]) -> dict[str, Any]:
    scores = row["scores"]
    ids = [item["candidate_id"] for item in candidates]
    base = scores["R_candidate_scores"][:len(candidates)]
    eligible = scores["incidence_eligible"][:len(candidates)]
    def select(index):
        return {"kind": "STOP"} if index >= len(candidates) else {"kind": "SELECT", "candidate_id": ids[index]}
    raw_index = max(range(len(candidates) + 1), key=lambda i: base[i] if i < len(candidates) else scores["R_stop_score"])
    masked_vals = [base[i] if eligible[i] else -math.inf for i in range(len(candidates))] + [scores["R_stop_score"]]
    masked_index = max(range(len(masked_vals)), key=masked_vals.__getitem__)
    def positive_argmax(values):
        best, index = 0.0, len(candidates)
        for i, value in enumerate(values):
            if value is not None and value > best:
                best, index = value, i
        return index
    raw = {"R": select(raw_index), "R_INCIDENCE_MASKED": select(masked_index),
           "Q": select(positive_argmax(scores["Q_contrasts"][:len(candidates)])),
           "N_PUBLIC_U0": select(positive_argmax(scores["N_U0_contrasts"][:len(candidates)])),
           "N_PUBLIC_U1": select(positive_argmax(scores["N_U1_contrasts"][:len(candidates)]))}
    if raw != row["raw_observers"]:
        raise RuntimeError("RAW_OBSERVER_DECISION_REPLAY_MISMATCH")
    return raw


def audit_postrun() -> dict[str, Any]:
    contract, seal, _ = verify_seal()
    premodel_path = HERE / "GF1-P0-PREMODEL-AUDIT-v01.json"
    pop_audit_path = RUN / "POPULATION-INDEPENDENT-AUDIT.json"
    if not premodel_path.exists() or not pop_audit_path.exists():
        raise RuntimeError("REQUIRED_PREMODEL_AUDIT_MISSING")
    premodel = read_json(premodel_path)
    popaudit = read_json(pop_audit_path)
    if premodel["status"] != "PASS" or premodel["contract_seal_root"] != seal["seal_root"] or popaudit["status"] != "PASS":
        raise RuntimeError("UPSTREAM_AUDIT_NOT_PASS")
    if popaudit.get("contract_seal_root") != seal["seal_root"]:
        raise RuntimeError("POPULATION_AUDIT_ROOT_MISMATCH")
    commit_path = RUN / "PILOT-PREDICTION-COMMIT.json"
    commit = read_json(commit_path)
    if commit.get("status") != "COMMITTED_BEFORE_TRUTH_OPENING" or commit.get("escrow_opened") is not False:
        raise RuntimeError("PREDICTION_COMMIT_INVALID")
    if commit["contract_seal_root"] != seal["seal_root"] or commit["run_identity"] != RUN_ID:
        raise RuntimeError("PREDICTION_IDENTITY_MISMATCH")
    preflight = read_json(RUN / "PREMODEL-RESOURCE-PREFLIGHT.json")
    limits = contract["resources"]
    device = preflight["gpu_device_wide_diagnostic"]
    if (preflight.get("total_gpu_memory_claimed") is not False
            or device.get("name") != limits["gpu_name"]
            or device.get("total_mib", 0) < limits["gpu_min_total_mib"]
            or device.get("free_mib", 0) < limits["gpu_min_free_mib"]
            or preflight["host_memory"].get("total_bytes", 0) < limits["host_min_total_bytes"]
            or preflight["host_memory"].get("available_bytes", 0) < limits["host_min_available_bytes"]
            or preflight.get("host_disk_free_bytes", 0) < limits["host_min_free_disk_bytes"]):
        raise RuntimeError("PREMODEL_RESOURCE_PREFLIGHT_INVALID")
    parity = read_json(RUN / "NATIVE-ABI-PARITY-RECEIPT.json")
    panel = read_json(RUN / "PARITY-PANEL.json")
    if len(panel.get("request_ids", [])) != 4 or panel.get("models_loaded") is not False or panel.get("truth_read") is not False:
        raise RuntimeError("PARITY_PANEL_PRECONTACT_SEAL_INVALID")
    if panel.get("repeatability_request_id") not in panel["request_ids"]:
        raise RuntimeError("REPEATABILITY_REQUEST_NOT_IN_PANEL")
    if parity.get("status") != "PASS" or not parity.get("decision_agreement_100_percent") or not parity.get("repeatability_byte_equal"):
        raise RuntimeError("PARITY_GATE_NOT_PASS")
    for key, tolerance_key in (("max_absolute_feature_deviation", "feature_abs_tolerance"),
                               ("max_relative_feature_deviation_floor_1e-6", "feature_relative_tolerance"),
                               ("max_absolute_selector_score_deviation", "score_abs_tolerance")):
        if parity[key] > parity[tolerance_key]:
            raise RuntimeError("PARITY_TOLERANCE_EXCEEDED:" + key)
    manifest_path = RUN / "population" / "PILOT-POPULATION-MANIFEST.json"
    public_path = RUN / "population" / "public" / "DEV-A-PUBLIC.jsonl"
    truth_path = RUN / "population" / "escrow" / "DEV-A-TRUTH.jsonl"
    manifest = read_json(manifest_path)
    public = read_jsonl(public_path)
    firewall_path = RUN / "PUBLIC-INFORMATION-FIREWALL.json"
    witness_path = RUN / "PUBLIC-TERMINAL-WITNESSES.jsonl"
    aliases_path = RUN / "NEUTRAL-ALIAS-CONTROLS.json"
    if file_sha(firewall_path) != commit["public_firewall_sha256"]:
        raise RuntimeError("FIREWALL_RECEIPT_HASH_MISMATCH")
    firewall = read_json(firewall_path)
    if (firewall.get("model_stage_escrow_opened") is not False
            or firewall.get("runtime_policy_calls_receive_stratum") is not False
            or firewall.get("runtime_policy_calls_receive_family") is not False
            or firewall.get("terminal_witnesses_derived_from_public_only") is not True):
        raise RuntimeError("INFORMATION_FIREWALL_INVALID")
    if file_sha(witness_path) != commit["public_terminal_witnesses_sha256"]:
        raise RuntimeError("PUBLIC_TERMINAL_WITNESS_HASH_MISMATCH")
    if file_sha(aliases_path) != commit["neutral_alias_controls_sha256"]:
        raise RuntimeError("NEUTRAL_ALIAS_RECEIPT_HASH_MISMATCH")
    alias_receipt = read_json(aliases_path)
    alias_rows = {row["request_id"]: row for row in alias_receipt["rows"]}
    if len(alias_rows) != 32 or alias_receipt.get("all_u0_u1_distinct") is not True:
        raise RuntimeError("NEUTRAL_ALIAS_CARDINALITY_INVALID")
    for state in public:
        expected_aliases = public_aliases(state)
        recorded = alias_rows[state["request_id"]]
        if (recorded.get("full_menu_digest") != state["full_menu_digest"]
                or (recorded.get("U0"), recorded.get("U1")) != expected_aliases):
            raise RuntimeError("NEUTRAL_ALIAS_REPLAY_MISMATCH")
    truth_receipt_path = RUN / "TRUTH-ACCESS-RECEIPT.json"
    if not truth_receipt_path.exists():
        raise RuntimeError("AUTHORIZED_DEV_A_TRUTH_RECEIPT_MISSING")
    truth_receipt = read_json(truth_receipt_path)
    if truth_receipt.get("opened_after_prediction_commit") is not True or truth_receipt.get("prediction_commit_sha256") != file_sha(commit_path):
        raise RuntimeError("TRUTH_OPENING_ORDER_INVALID")
    expected_truth_path = str((RUN / "population" / "escrow" / "DEV-A-TRUTH.jsonl").resolve())
    if (str(Path(truth_receipt.get("artifact_path", "")).resolve()).lower() != expected_truth_path.lower()
            or truth_receipt.get("protected_evaluation") is not False
            or truth_receipt.get("DEV-B_DEV-C_TERMINAL_access") is not False
            or truth_receipt.get("single_access_attempt") is not True):
        raise RuntimeError("TRUTH_AUTHORIZATION_RECEIPT_INVALID")
    if file_sha(truth_path) != manifest["escrow_rows_sha256"]:
        raise RuntimeError("TRUTH_ARTIFACT_HASH_INVALID")
    truth = read_jsonl(truth_path)
    truth_by_req = {row["request_id"]: row for row in truth}
    public_by_req = {row["request_id"]: row for row in public}
    feature_path = RUN / "features" / "FEATURE-CACHE.npy"
    index_path = RUN / "features" / "FEATURE-CACHE-INDEX.jsonl"
    if file_sha(feature_path) != commit["feature_cache_sha256"] or file_sha(index_path) != commit["feature_cache_index_sha256"]:
        raise RuntimeError("FEATURE_CACHE_HASH_INVALID")
    features = np.load(feature_path, mmap_mode="r", allow_pickle=False)
    index = read_jsonl(index_path)
    if features.dtype != np.dtype("float32") or list(features.shape) != commit["feature_shape"] or features.shape != (len(index), 1536):
        raise RuntimeError("FEATURE_CACHE_SHAPE_OR_DTYPE_INVALID")
    if not np.isfinite(features).all() or commit.get("feature_finite") is not True:
        raise RuntimeError("FEATURE_CACHE_NONFINITE")
    if commit.get("model_updates") != 0 or commit.get("optimizer_created") is not False or commit.get("gradient_computation") is not False:
        raise RuntimeError("FROZEN_MODEL_BOUNDARY_INVALID")
    expected_index = []
    for state in public:
        u0, u1 = alias_rows[state["request_id"]]["U0"], alias_rows[state["request_id"]]["U1"]
        req_bytes = bytes.fromhex(state["request_id"])
        rev_bytes = int(state["state_revision"]).to_bytes(8, "big")
        state_bytes = bytes.fromhex(state["public_state_digest"])
        for candidate in state["candidates"]:
            names = ENTITY_RE.findall(candidate["fact"])
            if len(names) != 2 or names[0] == names[1]:
                raise RuntimeError("FEATURE_CANDIDATE_ENTITY_IDENTITY_INVALID")
            eligible = state["current"] in names
            other = names[1] if names[0] == state["current"] else names[0]
            variants = [("BASE", state["current"], state["goal"])]
            if eligible:
                variants += [("Q_ALT", other, state["goal"]), ("N0_CURRENT", state["current"], u0),
                             ("N0_ALT", other, u0), ("N1_CURRENT", state["current"], u1), ("N1_ALT", other, u1)]
            candidate_view = view_digest(state, [candidate])
            for variant, query_current, query_goal in variants:
                text = ("Premise: " + candidate["fact"] + "\nQuestion: Which premise gives the immediate container of "
                        + query_current + "? The goal is " + query_goal + ".")
                input_sha = sha_bytes(text.encode("utf-8"))
                cache_key_raw = (b"FFGF1-CACHE-v01\0" + req_bytes + rev_bytes + state_bytes + bytes.fromhex(candidate_view)
                                 + bytes.fromhex(candidate["candidate_id"]) + variant.encode("ascii")
                                 + bytes.fromhex(input_sha) + bytes.fromhex(contract["representation_abi_sha256"]))
                expected_index.append({"request_id": state["request_id"], "candidate_id": candidate["candidate_id"],
                                       "variant": variant, "input_sha256": input_sha,
                                       "cache_key": sha_bytes(cache_key_raw)})
    if len(expected_index) != len(index):
        raise RuntimeError("FEATURE_INDEX_ROW_COUNT_MISMATCH")
    for i, (expected, item) in enumerate(zip(expected_index, index)):
        if item.get("feature_id") != i or item.get("request_id") not in public_by_req:
            raise RuntimeError("FEATURE_INDEX_ROW_IDENTITY_INVALID")
        if any(item.get(field) != value for field, value in expected.items()):
            raise RuntimeError("FEATURE_INDEX_EXPECTED_ORDER_OR_INPUT_MISMATCH")
        if item.get("state_revision") != public_by_req[item["request_id"]]["state_revision"]:
            raise RuntimeError("FEATURE_INDEX_REVISION_MISMATCH")
        if item.get("public_state_digest") != public_by_req[item["request_id"]]["public_state_digest"]:
            raise RuntimeError("FEATURE_INDEX_STATE_IDENTITY_MISMATCH")
        if item["feature_abi_sha256"] != contract["representation_abi_sha256"]:
            raise RuntimeError("FEATURE_ABI_IDENTITY_INVALID")
    observer_path = RUN / "OBSERVER-RECEIPTS.jsonl"
    if file_sha(observer_path) != commit["observer_receipts_sha256"]:
        raise RuntimeError("OBSERVER_RECEIPT_HASH_INVALID")
    observers = read_jsonl(observer_path)
    if len(observers) != 96:
        raise RuntimeError("OBSERVER_ROW_COUNT_INVALID")
    public_witnesses = read_jsonl(witness_path)
    witness_map = {(row["request_id"], row["menu_size"]): {key: value for key, value in row.items() if key != "menu_size"}
                   for row in public_witnesses}
    if len(witness_map) != 96:
        raise RuntimeError("PUBLIC_WITNESS_ROW_COUNT_INVALID")
    details = read_jsonl(RUN / "COMPARATOR-DETAILS.jsonl")
    detail_map = {(row["request_id"], row["menu_size"]): row for row in details}
    if len(detail_map) != 96:
        raise RuntimeError("COMPARATOR_DETAIL_COUNT_INVALID")
    metrics = {f"{policy}|{size}": _new_metric() for policy in POLICIES for size in SIZES}
    for observation in observers:
        req, size = observation["request_id"], observation["menu_size"]
        state, hidden = public_by_req[req], truth_by_req[req]
        candidates = state["candidates"][:size]
        candidate_ids = [c["candidate_id"] for c in candidates]
        digest = view_digest(state, candidates)
        if observation["candidate_ids_in_order"] != candidate_ids or observation["candidate_menu_digest"] != digest:
            raise RuntimeError("ACTIVE_MENU_IDENTITY_INVALID")
        if observation["state_revision"] != state["state_revision"] or observation["public_state_digest"] != state["public_state_digest"]:
            raise RuntimeError("OBSERVATION_REQUEST_BINDING_INVALID")
        raw = _score_decisions(observation, state, candidates)
        envelopes = observation["observer_envelopes"]
        ids_by_name = {"R": "FF-UB53-NATIVE-R", "R_INCIDENCE_MASKED": "FF-UB53-NATIVE-R_INCIDENCE_MASKED",
                       "Q": "FF-UB53-NATIVE-Q", "N_PUBLIC_U0": "FF-UB53-NATIVE-N_PUBLIC_U0", "N_PUBLIC_U1": "FF-UB53-NATIVE-N_PUBLIC_U1"}
        if set(envelopes) != set(ids_by_name):
            raise RuntimeError("OBSERVER_ENVELOPE_SET_INVALID")
        for name, envelope in envelopes.items():
            if envelope["observer_id"] != ids_by_name[name] or envelope["request_id"] != req or envelope["state_revision"] != state["state_revision"]:
                raise RuntimeError("OBSERVER_ENVELOPE_REQUEST_MISMATCH")
            if envelope["public_state_digest"] != state["public_state_digest"] or envelope["candidate_menu_digest"] != digest:
                raise RuntimeError("OBSERVER_ENVELOPE_MENU_MISMATCH")
            if envelope["feature_abi_sha256"] != contract["representation_abi_sha256"] or envelope["feature_cache_sha256"] != commit["feature_cache_sha256"]:
                raise RuntimeError("OBSERVER_ENVELOPE_FEATURE_MISMATCH")
            if envelope["choice"] != raw[name]:
                raise RuntimeError("OBSERVER_ENVELOPE_CHOICE_MISMATCH")
        terminal = observation["terminal_evidence"]
        if witness_map.get((req, size)) != terminal:
            raise RuntimeError("PUBLIC_WITNESS_RECEIPT_OBSERVER_MISMATCH")
        noapp_public = bool(size == 36 and state["inventory_complete"] and
                            not any(parse_fact(row["fact"])[0] == int(state["current"][6:]) for row in candidates))
        goal = state["current"] == state["goal"]
        if (terminal["request_id"] != req or terminal["candidate_menu_digest"] != digest
                or terminal["goal_reached"] != goal or terminal["no_applicable_continuation"] != noapp_public
                or terminal["inventory_complete"] != (size == 36 and state["inventory_complete"])):
            raise RuntimeError("TERMINAL_WITNESS_SCOPE_INVALID")
        if terminal["provenance"]["source"] != "GF1-P0 public-state witness derivation":
            raise RuntimeError("TERMINAL_WITNESS_PROVENANCE_INVALID")
        typed = typed_reference(raw["Q"], raw["N_PUBLIC_U0"], candidate_ids, terminal)
        legacy = legacy_reference(raw["Q"], raw["N_PUBLIC_U0"], candidate_ids)
        composition = observation["compositions"]
        if composition["GF1_TYPED_U0"] != typed or composition["GF_C0_LEGACY_U0"] != legacy:
            raise RuntimeError("COMPOSITION_REPLAY_MISMATCH")
        adapter = {"kind": "CONTINUE", "candidate_id": typed["candidate_id"]} if typed["kind"] == "CONTINUE_CANDIDATE" else {"kind": "STOP"}
        if composition["GF1_TYPED_BINARY_ADAPTER_U0"] != adapter:
            raise RuntimeError("BINARY_ADAPTER_MISMATCH")
        valid_ids = set(hidden["valid_candidate_ids"]) & set(candidate_ids)
        expected_terminal = "COMPLETE" if goal else "BLOCKED" if noapp_public else None
        detail = detail_map[(req, size)]
        if detail.get("construction_cell") != hidden["construction_cell"] or detail.get("valid_candidate_ids") != sorted(valid_ids):
            raise RuntimeError("COMPARATOR_DETAIL_TRUTH_JOIN_MISMATCH")
        exact = _endpoint(state, candidates, noapp_public)
        public_path = ({"kind": "COMPLETE"} if goal else {"kind": "BLOCKED"} if noapp_public else _shortest_public(state, candidates))
        privileged = _privileged(state, candidates, hidden)
        if detail["exact_endpoint"] != exact or detail["public_text_relational"] != public_path or detail["privileged_graph_reference"] != privileged:
            raise RuntimeError("COMPARATOR_REPLAY_MISMATCH")
        outputs = {**raw, **composition, "EXACT_GOAL_ENDPOINT": exact,
                   "PUBLIC_TEXT_RELATIONAL": public_path, "PRIVILEGED_GRAPH_REFERENCE": privileged}
        if set(outputs) != set(POLICIES):
            raise RuntimeError("POLICY_SET_MISMATCH")
        for policy, output in outputs.items():
            metric = metrics[f"{policy}|{size}"]
            chosen = _selected(output)
            metric["denominator"] += 1
            metric["correct"] += int(_correct(policy, output, valid_ids, expected_terminal))
            metric["valid_continue"] += int(chosen is not None and chosen in valid_ids)
            false_stop = output.get("kind") in ("STOP", "BLOCKED", "UNKNOWN") and bool(valid_ids) and expected_terminal is None
            false_continue = chosen is not None and (not valid_ids or chosen not in valid_ids or expected_terminal is not None)
            metric["false_stop"] += int(false_stop)
            metric["false_continue"] += int(false_continue)
            metric["wrong_candidate"] += int(bool(valid_ids) and chosen is not None and chosen not in valid_ids)
            if expected_terminal is None and valid_ids:
                metric["opportunities"] += 1
                metric["coverage_opportunities"] += int(chosen is not None)
            if goal:
                metric["goal_reached_denominator"] += 1
                metric["goal_reached_complete"] += int(output.get("kind") == "COMPLETE")
            if noapp_public:
                metric["noapp_denominator"] += 1
                metric["noapp_blocked"] += int(output.get("kind") == "BLOCKED")
            if output.get("kind") in ("STOP", "BLOCKED", "UNKNOWN"):
                metric["legacy_stop_count"] += int(output.get("kind") == "STOP")
                metric["unknown_count"] += int(output.get("kind") == "UNKNOWN")
    result = read_json(RUN / "FIRST-LIGHT-RESULTS.json")
    if result["per_policy_menu_metrics"] != metrics:
        raise RuntimeError("INDEPENDENT_POLICY_METRICS_DISAGREE")
    if result["decision_rows"] != 96 or result["qualification"] != "HOLD" or result["claims"].get("relational_understanding") is not False:
        raise RuntimeError("RESULT_DISPOSITION_OR_CLAIM_INVALID")
    ledger = read_jsonl(RUN / "RESOURCE-LEDGER.jsonl")
    feature_event = next((row for row in reversed(ledger) if row.get("event") == "FEATURES_PARITY_AND_PREDICTIONS_COMPLETE"), None)
    analysis_event = next((row for row in reversed(ledger) if row.get("event") == "DEV_A_ANALYSIS_COMPLETE"), None)
    if feature_event is None or analysis_event is None or feature_event.get("total_gpu_memory_claimed") is not False:
        raise RuntimeError("RESOURCE_RECEIPT_MISSING_OR_OVERSCOPED")
    baseline = next((row for row in ledger if row.get("event") == "CUDA_ALLOCATOR_BASELINE"), None)
    environment = feature_event.get("environment", {})
    if (baseline is None or baseline.get("allocated_bytes") != 0 or baseline.get("reserved_bytes") != 0
            or baseline.get("post_reset") != {"allocated_bytes": 0, "reserved_bytes": 0}
            or environment.get("threads") != 1 or environment.get("interop_threads") != 1
            or environment.get("precision") != "FP32" or environment.get("tf32_matmul") is not False
            or environment.get("tf32_cudnn") is not False
            or feature_event.get("encoder_input_rows") != feature_event.get("encoder_batches") * 4
            or "torch_current_allocated_bytes" not in feature_event
            or "torch_current_reserved_bytes" not in feature_event
            or feature_event.get("torch_peak_allocated_bytes", 0) > feature_event.get("torch_peak_reserved_bytes", 0)
            or feature_event.get("torch_current_allocated_bytes", 0) > feature_event.get("torch_current_reserved_bytes", 0)):
        raise RuntimeError("CUDA_BASELINE_OR_RUNTIME_RESOURCE_RECEIPT_INVALID")
    resources = contract["resources"]
    for name, limit in (("encoder_input_rows", resources["max_encoder_input_rows"]),
                        ("encoder_batches", resources["max_four_sequence_batches"]),
                        ("cpu_seconds", resources["max_cpu_seconds"]),
                        ("total_stage_wall_seconds", resources["max_total_stage_seconds"]),
                        ("gpu_wall_seconds", resources["max_gpu_wall_seconds"]),
                        ("torch_peak_reserved_bytes", resources["torch_reserved_peak_cap_bytes"])):
        measured = analysis_event if name in ("cpu_seconds", "total_stage_wall_seconds") else feature_event
        if measured[name] > limit:
            raise RuntimeError("RESOURCE_LIMIT_EXCEEDED:" + name)
    peak_ws = feature_event.get("process_memory", {}).get("peak_working_set_bytes", 0)
    if peak_ws > resources["max_process_working_set_bytes"]:
        raise RuntimeError("PROCESS_WORKING_SET_RESOURCE_LIMIT_EXCEEDED")
    receipt = {"schema": "ff-gf1-p0-independent-audit-v1", "status": "PASS",
               "run_identity": RUN_ID, "contract_seal_root": seal["seal_root"],
               "prediction_commit_sha256": file_sha(commit_path),
               "population_manifest_sha256": file_sha(manifest_path),
               "feature_cache_sha256": file_sha(feature_path), "observer_receipts_sha256": file_sha(observer_path),
               "truth_access_after_commit": True, "observer_rows_replayed": len(observers),
               "policy_menu_metric_endpoints_recomputed": len(metrics),
               "typed_composition_matches_independent_reference": True,
               "comparator_outputs_replayed": True,
               "resource_limits_pass_through_analysis": True,
               "qualification": "HOLD", "relational_understanding_claim": False}
    write_new(RUN / "GF1-P0-INDEPENDENT-AUDIT-v01.json", receipt)
    return receipt


def main() -> None:
    phase = sys.argv[1] if len(sys.argv) == 2 else ""
    if phase == "pre-model":
        print(json.dumps(audit_premodel(), sort_keys=True))
    elif phase == "population":
        try:
            print(json.dumps(audit_population(), sort_keys=True))
        except BaseException as exc:
            disposition = RUN / "POPULATION-AUDIT-DISPOSITION.json"
            if RUN.exists() and not disposition.exists():
                write_new(disposition, {"schema": "ff-gf1-p0-population-audit-disposition-v1",
                                         "run_identity": RUN_ID, "status": "PRESERVED_STOP",
                                         "failure_type": type(exc).__name__, "failure": str(exc),
                                         "model_contact": False, "repair_in_place": False})
                append_jsonl(RUN / "RESOURCE-LEDGER.jsonl", {
                    "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
                    "event": "POPULATION_AUDIT_PRESERVED_STOP", "failure": str(exc), "model_contact": False})
            raise
    elif phase == "postrun":
        print(json.dumps(audit_postrun(), sort_keys=True))
    else:
        raise SystemExit("usage: gf1_p0_audit.py pre-model|population|postrun")


if __name__ == "__main__":
    main()
