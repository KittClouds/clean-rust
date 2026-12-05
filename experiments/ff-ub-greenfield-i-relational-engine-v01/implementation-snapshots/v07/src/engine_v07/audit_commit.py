"""Independent public-only audit of committed Greenfield predictions and traces."""
from __future__ import annotations

import hashlib
import json
import math
import os
import re
from collections import Counter, defaultdict, deque
from pathlib import Path
from typing import Any


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
RUN_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01")
POPULATION_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
ATTEMPT_RETRY = os.environ.get("GREENFIELD_ATTEMPT_RETRY", "01")
if len(ATTEMPT_RETRY) != 2 or not ATTEMPT_RETRY.isdecimal() or int(ATTEMPT_RETRY) < 1:
    raise ValueError("INVALID_GREENFIELD_ATTEMPT_RETRY")
ATTEMPT_ID = f"predict-dev-ab-v07-attempt-{ATTEMPT_RETRY}"
ATTEMPT_DIR = RUN_DIR / f"attempt-07-r{ATTEMPT_RETRY}"
COMMIT_PATH = ATTEMPT_DIR / "PREDICTION-COMMIT-DEV-AB-v01.json"
OUTPUT_PATH = ATTEMPT_DIR / f"PREDICTION-AUDIT-DEV-AB-v07-r{ATTEMPT_RETRY}.json"
ENTITY_RE = re.compile(r"Entity([0-9]+)\Z")
FORBIDDEN = {"root", "family_id", "construction_cell", "truth", "semantic_edges",
             "semantic_current", "semantic_goal", "valid_first_candidate_ids", "candidate_semantics"}
POLICIES = ("R_NATIVE", "Q_NATIVE", "N_PUBLIC_U0", "N_PUBLIC_U1", "C0_LEGACY", "C0_TYPED")


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]


def canonical(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
                      allow_nan=False).encode("utf-8")


def menu_identity(request_id: str, order: list[str]) -> tuple[str, str]:
    menu_digest = hashlib.sha256(canonical(order)).hexdigest()
    menu_id = hashlib.sha256(
        b"FFG1-MENU-v01\0" + bytes.fromhex(request_id) + len(order).to_bytes(2, "big")
        + bytes.fromhex(menu_digest)
    ).hexdigest()[:32]
    return menu_id, menu_digest


def state_identity(record: dict[str, Any]) -> str:
    candidates = [
        {"occurrence_id": occurrence_id, "occurrence_index": int(index), "fact": fact,
         "question": record["question"],
         "text": "Premise: " + fact + "\nQuestion: " + record["question"]}
        for occurrence_id, index, fact in zip(record["candidate_order"], record["candidate_indices"],
                                               record["candidate_facts"])
    ]
    public = {"request_id": record["request_id"], "state_revision": int(record["state_revision"]),
              "current": record["current"], "goal": record["goal"], "question": record["question"],
              "inventory_complete": bool(record["inventory_complete"]),
              "candidate_universe_id": record["candidate_universe_id"], "candidates": candidates}
    return hashlib.sha256(canonical(public)).hexdigest()


def _entity_permutation(request_id: str) -> dict[int, int]:
    request = bytes.fromhex(request_id)
    order = sorted(range(128), key=lambda value: hashlib.sha256(
        b"FFG1-IDENTITY-PERMUTATION-v01\0" + request + value.to_bytes(2, "big")).digest())
    shift = 1 + int.from_bytes(hashlib.sha256(
        b"FFG1-IDENTITY-SHIFT-v01\0" + request).digest()[:2], "big") % 127
    return {order[index]: order[(index + shift) % 128] for index in range(128)}


def _replace_aliases(text: str, mapping: dict[int, int]) -> str:
    return re.sub(r"Entity([0-9]+)", lambda match: f"Entity{mapping[int(match.group(1))]}", text)


def _expected_form(fact: str, arm: str) -> str:
    edge = parse_fact(fact)
    if edge is None:
        raise ValueError("PUBLIC_FACT_NOT_IN_FROZEN_GRAMMAR")
    child, parent = edge
    if arm == "FORM_ORIGINAL":
        return f"Entity{child} is immediately inside Entity{parent}."
    if arm == "FORM_CONTAINS":
        return f"Entity{parent} immediately contains Entity{child}."
    if arm == "FORM_PASSIVE":
        return f"Entity{child} is immediately contained by Entity{parent}."
    raise ValueError("UNKNOWN_SURFACE_ARM")


def verify_public_surface(record: dict[str, Any], public: dict[str, Any]) -> None:
    arm = record["surface_arm"]
    original = public["candidates"]
    by_id = {row["occurrence_id"]: row for row in original}
    full_order = [row["occurrence_id"] for row in original]
    request_id = public["request_id"]
    if arm == "BASE_MIXED":
        expected_order = full_order
        expected_facts = {row["occurrence_id"]: row["fact"] for row in original}
        expected_indices = {row["occurrence_id"]: row["occurrence_index"] for row in original}
        expected_current, expected_goal, expected_question = public["current"], public["goal"], public["question"]
        expected_universe = public["candidate_universe_id"]
    elif arm == "PERMUTED_MIXED":
        expected_order = sorted(full_order, key=lambda item: hashlib.sha256(
            b"FFG1-CANDIDATE-PERMUTATION-v01\0" + bytes.fromhex(request_id) + bytes.fromhex(item)).digest())
        if expected_order == full_order:
            expected_order.reverse()
        expected_facts = {row["occurrence_id"]: row["fact"] for row in original}
        expected_indices = {row["occurrence_id"]: row["occurrence_index"] for row in original}
        expected_current, expected_goal, expected_question = public["current"], public["goal"], public["question"]
        expected_universe = public["candidate_universe_id"]
    elif arm == "IDENTITY_SUBSTITUTED_MIXED":
        mapping = _entity_permutation(request_id)
        expected_order = full_order
        expected_facts = {row["occurrence_id"]: _replace_aliases(row["fact"], mapping) for row in original}
        expected_indices = {row["occurrence_id"]: row["occurrence_index"] for row in original}
        expected_current = _replace_aliases(public["current"], mapping)
        expected_goal = _replace_aliases(public["goal"], mapping)
        expected_question = _replace_aliases(public["question"], mapping)
        expected_universe = public["candidate_universe_id"]
    elif arm in ("FORM_ORIGINAL", "FORM_CONTAINS", "FORM_PASSIVE"):
        expected_order = full_order
        expected_facts = {row["occurrence_id"]: _expected_form(row["fact"], arm) for row in original}
        expected_indices = {row["occurrence_id"]: row["occurrence_index"] for row in original}
        expected_current, expected_goal, expected_question = public["current"], public["goal"], public["question"]
        expected_universe = public["candidate_universe_id"]
    elif arm == "DUPLICATE_OCCURRENCE":
        source = min(original, key=lambda row: hashlib.sha256(
            b"FFG1-DUPLICATE-SOURCE-v01\0" + bytes.fromhex(request_id)
            + bytes.fromhex(row["occurrence_id"])).digest())
        duplicate_id = hashlib.sha256(
            b"FFG1-DUPLICATE-OCCURRENCE-v01\0" + bytes.fromhex(request_id)
            + bytes.fromhex(source["occurrence_id"])).digest()[:16].hex()
        if duplicate_id in by_id:
            raise ValueError("DUPLICATE_ID_COLLISION")
        expected_order = full_order + [duplicate_id]
        expected_facts = {row["occurrence_id"]: row["fact"] for row in original}
        expected_facts[duplicate_id] = source["fact"]
        expected_indices = {row["occurrence_id"]: row["occurrence_index"] for row in original}
        expected_indices[duplicate_id] = len(original)
        expected_current, expected_goal, expected_question = public["current"], public["goal"], public["question"]
        expected_universe = hashlib.sha256(canonical(expected_order)).hexdigest()
    else:
        raise ValueError("UNREGISTERED_SURFACE_ARM")

    state_order = list(expected_order)
    if arm == "BASE_MIXED":
        expected_order = expected_order[:record["candidate_count"]]
    if record["candidate_order"] != expected_order:
        raise ValueError("SURFACE_CANDIDATE_ORDER_MISMATCH:" + arm)
    if record["candidate_facts"] != [expected_facts[item] for item in expected_order]:
        raise ValueError("SURFACE_FACT_IDENTITY_MISMATCH:" + arm)
    if record["candidate_indices"] != [expected_indices[item] for item in expected_order]:
        raise ValueError("SURFACE_OCCURRENCE_INDEX_MISMATCH:" + arm)
    if (record["current"], record["goal"], record["question"]) != (
            expected_current, expected_goal, expected_question):
        raise ValueError("SURFACE_STATE_IDENTITY_MISMATCH:" + arm)
    if record["candidate_universe_id"] != expected_universe:
        raise ValueError("CANDIDATE_UNIVERSE_IDENTITY_MISMATCH:" + arm)
    full_candidates = [
        {"occurrence_id": item, "occurrence_index": expected_indices[item], "fact": expected_facts[item],
         "question": expected_question,
         "text": "Premise: " + expected_facts[item] + "\nQuestion: " + expected_question}
        for item in state_order
    ]
    expected_state = {"request_id": request_id, "state_revision": int(public["state_revision"]),
                      "current": expected_current, "goal": expected_goal, "question": expected_question,
                      "inventory_complete": True, "candidate_universe_id": expected_universe,
                      "candidates": full_candidates}
    if hashlib.sha256(canonical(expected_state)).hexdigest() != record["state_digest"]:
        raise ValueError("SURFACE_STATE_DIGEST_MISMATCH:" + arm)


def parse_fact(fact: str) -> tuple[str, str] | None:
    forms = (
        re.fullmatch(r"Entity([0-9]+) is immediately inside Entity([0-9]+)\.", fact),
        re.fullmatch(r"Entity([0-9]+) immediately contains Entity([0-9]+)\.", fact),
        re.fullmatch(r"Entity([0-9]+) is immediately contained by Entity([0-9]+)\.", fact),
    )
    found = []
    for index, match in enumerate(forms):
        if match is None:
            continue
        left, right = match.groups()
        found.append((right, left) if index == 1 else (left, right))
    return found[0] if len(found) == 1 else None


def _expected_action(kind: str, occurrence_id: str | None = None, reason: str | None = None) -> dict[str, Any]:
    return {"kind": kind, "occurrence_id": occurrence_id, "reason": reason}


def _first_max(values: list[float]) -> int:
    best = 0
    for index in range(1, len(values)):
        if values[index] > values[best]:
            best = index
    return best


def _choose(values: list[float | None]) -> int:
    best, choice = 0.0, len(values)
    for index, value in enumerate(values):
        if value is not None and value > best:
            best, choice = float(value), index
    return choice


def _idx_action(index: int, order: list[str]) -> dict[str, Any]:
    return _expected_action("STOP", "__STOP__") if index == len(order) else _expected_action("CONTINUE_CANDIDATE", order[index])


def _parse_action(action: dict[str, Any]) -> tuple[str, str | None]:
    return action.get("kind"), action.get("occurrence_id")


def _expected_composition(actions: dict[str, Any], order: list[str], witness: dict[str, Any] | None):
    q = actions["Q_NATIVE"]
    n = actions["N_PUBLIC_U0"]
    qkind, qid = _parse_action(q)
    nkind, nid = _parse_action(n)
    if qkind == nkind == "CONTINUE_CANDIDATE" and qid == nid and qid in order:
        typed = _expected_action("CONTINUE_CANDIDATE", qid)
        legacy = typed
    else:
        legacy = _expected_action("STOP", "__STOP__")
        reason = "STOP_WITHOUT_TERMINAL_WITNESS" if qkind == nkind == "STOP" else "OBSERVER_DISAGREEMENT"
        typed = _expected_action("UNKNOWN", None, reason)
    typed_witness = typed
    if witness is not None and witness.get("verified"):
        if witness.get("status") == "GOAL_REACHED":
            typed_witness = _expected_action("COMPLETE")
        elif witness.get("status") == "NO_APPLICABLE_CONTINUATION":
            typed_witness = _expected_action("BLOCKED")
    return legacy, typed, typed_witness


def _expected_bfs(record: dict[str, Any]) -> dict[str, Any]:
    current, goal = record["current"], record["goal"]
    if current == goal:
        return _expected_action("COMPLETE")
    if not record["inventory_complete"]:
        return _expected_action("UNKNOWN", None, "INVENTORY_INCOMPLETE")
    adjacency: dict[str, list[tuple[str, str]]] = defaultdict(list)
    reverse: dict[str, list[str]] = defaultdict(list)
    for occurrence_id, fact in zip(record["candidate_order"], record["candidate_facts"]):
        edge = parse_fact(fact)
        if edge is None:
            return _expected_action("UNKNOWN", None, "UNPARSEABLE_OR_AMBIGUOUS_PUBLIC_FACT")
        child, parent = edge
        adjacency[child].append((parent, occurrence_id))
        reverse[parent].append(child)
    goal_id = ENTITY_RE.fullmatch(goal)
    current_id = ENTITY_RE.fullmatch(current)
    if goal_id is None or current_id is None:
        return _expected_action("UNKNOWN", None, "INVALID_PUBLIC_ENTITY_ALIAS")
    distance = {goal_id.group(1): 0}
    queue = deque([goal_id.group(1)])
    while queue:
        here = queue.popleft()
        for prior in reverse.get(here, ()):
            if prior not in distance:
                distance[prior] = distance[here] + 1
                queue.append(prior)
    here = current_id.group(1)
    if here not in distance:
        return _expected_action("BLOCKED")
    choices = [occurrence for parent, occurrence in adjacency.get(here, ())
               if parent in distance and distance[parent] + 1 == distance[here]]
    if not choices:
        return _expected_action("UNKNOWN", None, "PATH_WITHOUT_VISIBLE_FIRST_OCCURRENCE")
    return _expected_action("CONTINUE_CANDIDATE", min(choices))


def _audit_menu(record: dict[str, Any], catalog_keys: set[str], witness_source_sha256: str) -> None:
    if FORBIDDEN.intersection(record):
        raise ValueError("HIDDEN_FIELD_IN_PREDICTION_RECORD")
    order = record["candidate_order"]
    facts = record["candidate_facts"]
    n = len(order)
    if n != record["candidate_count"] or len(facts) != n or len(set(order)) != n:
        raise ValueError("MENU_IDENTITY_SHAPE")
    if len(record["candidate_indices"]) != n or record.get("candidate_universe_id") is None:
        raise ValueError("MENU_PUBLIC_IDENTITY_MISSING")
    expected_menu_id, expected_menu_digest = menu_identity(record["request_id"], order)
    if (record["menu_id"], record["menu_digest"]) != (expected_menu_id, expected_menu_digest):
        raise ValueError("MENU_IDENTITY_HASH_MISMATCH")
    if n in (36, 37) and state_identity(record) != record["state_digest"]:
        raise ValueError("PUBLIC_STATE_DIGEST_MISMATCH")
    if bool(record["inventory_complete"]) != (n in (36, 37)):
        raise ValueError("MENU_COMPLETENESS_SHAPE")
    for fact in facts:
        if parse_fact(fact) is None:
            raise ValueError("PUBLIC_FACT_NOT_IN_FROZEN_GRAMMAR")
    for name, values in (("scores", record["scores"]), ("q", record["q_contrasts"]),
                         ("n0", record["n_contrasts_u0"]), ("n1", record["n_contrasts_u1"])):
        if len(values) != (n + 1 if name == "scores" else n):
            raise ValueError("SCORE_VECTOR_LENGTH:" + name)
        if any(value is not None and not math.isfinite(float(value)) for value in values):
            raise ValueError("NONFINITE_SCORE:" + name)
    if len(record["incidence_eligible"]) != n:
        raise ValueError("INCIDENCE_VECTOR_LENGTH")
    if len(record["feature_keys"]) != 6 or any(len(values) != n for values in record["feature_keys"].values()):
        raise ValueError("FEATURE_KEY_VECTOR_LENGTH")
    if any(key is not None and key not in catalog_keys
           for values in record["feature_keys"].values() for key in values):
        raise ValueError("FEATURE_KEY_MISSING_FROM_CATALOG")

    scores = [float(value) for value in record["scores"]]
    q, n0, n1 = record["q_contrasts"], record["n_contrasts_u0"], record["n_contrasts_u1"]
    incidence = record["incidence_eligible"]
    r = _first_max(scores)
    mask = [score if incidence[index] else float("-inf") for index, score in enumerate(scores[:-1])] + [scores[-1]]
    r_mask = _first_max(mask)
    q_choice, n0_choice, n1_choice = _choose(q), _choose(n0), _choose(n1)
    expected_indices = {"R_NATIVE": r, "R_INCIDENCE_MASKED": r_mask, "Q_NATIVE": q_choice,
                        "N_PUBLIC_U0": n0_choice, "N_PUBLIC_U1": n1_choice}
    if record["choices"] != expected_indices:
        raise ValueError("CHOICE_REPLAY_MISMATCH")
    actions = record["actions"]
    for policy, index in expected_indices.items():
        if actions[policy] != _idx_action(index, order):
            raise ValueError("ACTION_IDENTITY_MISMATCH:" + policy)
    legacy, typed, typed_witness = _expected_composition(actions, order, record["witness"])
    witness = record["witness"]
    has_local_edge = any(edge is not None and edge[0] == record["current"][6:]
                         for edge in map(parse_fact, facts))
    expected_witness_status = "GOAL_REACHED" if record["current"] == record["goal"] else (
        "NO_APPLICABLE_CONTINUATION" if record["inventory_complete"] and not has_local_edge else None)
    if (witness is None) != (expected_witness_status is None) or (
            witness is not None and witness.get("status") != expected_witness_status):
        raise ValueError("TERMINAL_WITNESS_COVERAGE")
    if witness is not None:
        if witness["verified"] is not True or witness.get("contradiction") is True or \
                witness["request_id"] != record["request_id"] or \
                witness["state_revision"] != record["state_revision"] or \
                witness["state_digest"] != record["state_digest"] or \
                witness["menu_id"] != record["menu_id"] or \
                witness["menu_digest"] != record["menu_digest"] or \
                witness["public_digest"] != record["state_digest"] or \
                witness["verifier_sha256"] != witness_source_sha256:
            raise ValueError("TERMINAL_WITNESS_BINDING_OR_PROVENANCE")
        if witness["status"] == "GOAL_REACHED" and record["current"] != record["goal"]:
            raise ValueError("FALSE_GOAL_WITNESS")
        if witness["status"] == "NO_APPLICABLE_CONTINUATION" and (
                not record["inventory_complete"] or has_local_edge):
            raise ValueError("FALSE_BLOCKED_WITNESS")
    if actions["C0_LEGACY"] != legacy or actions["C0_TYPED"] != typed or actions["C0_TYPED_WITNESS"] != typed_witness:
        raise ValueError("COMPOSITION_REPLAY_MISMATCH")
    bfs = _expected_bfs(record)
    if actions["PUBLIC_TEXT_BFS"] != bfs:
        raise ValueError("PUBLIC_BFS_REPLAY_MISMATCH")
    lexical = _expected_action("COMPLETE") if record["current"] == record["goal"] else \
        _expected_action("UNKNOWN", None, "NO_RELATIONAL_SELECTION")
    if actions["GOAL_ENDPOINT_LEXICAL"] != lexical:
        raise ValueError("GOAL_ENDPOINT_REPLAY_MISMATCH")


def audit_commit(commit_path: Path = COMMIT_PATH) -> dict[str, Any]:
    commit = read_json(commit_path)
    if commit.get("attempt_id") != ATTEMPT_ID or \
            commit.get("status") != "COMMITTED_BEFORE_TRUTH_EVALUATION" or commit.get("truth_opened") is not False:
        raise ValueError("COMMIT_STATUS_OR_TRUTH_BOUNDARY")
    source_manifest_path = CAMPAIGN_DIR / "ENGINEERING-SOURCE-MANIFEST-v07.json"
    source_manifest = read_json(source_manifest_path)
    if commit["source_manifest_sha256"] != sha_file(source_manifest_path):
        raise ValueError("SOURCE_MANIFEST_BINDING")
    if commit["run_plan_sha256"] != sha_file(RUN_DIR / "RUN-PLAN-v02.json"):
        raise ValueError("RUN_PLAN_BINDING")
    source_manifest_hash = sha_file(source_manifest_path)
    if source_manifest.get("run_plan_sha256") != commit["run_plan_sha256"]:
        raise ValueError("SOURCE_MANIFEST_RUN_PLAN_BINDING")
    if source_manifest.get("contract_root") != commit["contract_root"]:
        raise ValueError("SOURCE_MANIFEST_CONTRACT_ROOT")
    for item in source_manifest["sources"]:
        path = CAMPAIGN_DIR / Path(item["path"])
        if path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise ValueError("SOURCE_IDENTITY_MISMATCH:" + item["path"])
    required_files = {"PREDICTION-COMMIT-FIRST-LIGHT-v01.json", "PREDICTIONS-FIRST-LIGHT-DEV-A-v01.jsonl",
                      "FIRST-LIGHT-PARITY-v01.json", "INITIAL-DEV-A-v01.jsonl", "INITIAL-DEV-B-v01.jsonl",
                      "TRAJECTORIES-DEV-AB-v01.jsonl", "ROLLOUT-DECISIONS-DEV-AB-v01.jsonl",
                      "FEATURE-CATALOG-v01.jsonl",
                      "FEATURE-CACHE-MANIFEST-v01.json", "FEATURES-v01.f32", "RESOURCE-RECEIPT-v01.json",
                      "ADMISSION-RECEIPT-v01.json"}
    if set(commit["files"]) != required_files:
        raise ValueError("COMMIT_FILE_ROSTER_MISMATCH")
    for name, entry in commit["files"].items():
        if Path(name).name != name:
            raise ValueError("COMMIT_PATH_TRAVERSAL")
        path = commit_path.parent / name
        if path.stat().st_size != entry["bytes"] or sha_file(path) != entry["sha256"]:
            raise ValueError("COMMIT_FILE_HASH:" + name)
    admission = read_json(commit_path.parent / "ADMISSION-RECEIPT-v01.json")
    if admission.get("status") != "PASS_PREMODEL_ADMISSION" or admission.get("model_contact") is not False or \
            admission.get("tokenizer_loaded") is not False or admission.get("cuda_initialized") is not False or \
            admission.get("truth_opened") is not False:
        raise ValueError("ADMISSION_RECEIPT_BOUNDARY")
    snapshots = admission.get("host_memory_snapshots", [])
    if len(snapshots) != 2 or any(item["total_bytes"] < 33_822_867_456 or
                                  item["available_bytes"] < 8_589_934_592 for item in snapshots) or \
            admission.get("gpu_aggregate_diagnostic", {}).get("free_mib", 0) < 7168 or \
            admission.get("gpu_device_wide_memory_claimed") is not False:
        raise ValueError("ADMISSION_RESOURCE_GATE")
    first_commit = read_json(commit_path.parent / "PREDICTION-COMMIT-FIRST-LIGHT-v01.json")
    if first_commit.get("status") != "COMMITTED_BEFORE_TRUTH_EVALUATION" or \
            first_commit.get("stage") != "FIRST_LIGHT_DEV_A" or first_commit.get("truth_opened") is not False or \
            first_commit.get("backbone_updates") != 0 or first_commit.get("selector_updates") != 0:
        raise ValueError("FIRST_LIGHT_COMMIT_BOUNDARY")
    parity_receipt = read_json(commit_path.parent / "FIRST-LIGHT-PARITY-v01.json")
    if parity_receipt.get("status") != "PASS_NATIVE_FEATURE_AND_SELECTOR_ACTION_PARITY" or \
            parity_receipt.get("feature_parity", {}).get("status") != "PASS_BYTE_IDENTICAL" or \
            parity_receipt.get("truth_opened") is not False:
        raise ValueError("FIRST_LIGHT_PARITY_RECEIPT")
    if not source_manifest or source_manifest["contract_root"] != commit["contract_root"]:
        raise ValueError("SOURCE_MANIFEST_CONTRACT_ROOT")
    source_hashes = {item["path"]: item["sha256"] for item in source_manifest["sources"]}
    witness_source_sha256 = source_hashes.get("src/engine_v01/runtime_scoring.py")
    if witness_source_sha256 is None:
        raise ValueError("WITNESS_SOURCE_NOT_BOUND")
    population_manifest_path = POPULATION_DIR / "POPULATION-MANIFEST-v02.json"
    if commit["population_manifest_sha256"] != sha_file(population_manifest_path):
        raise ValueError("POPULATION_MANIFEST_BINDING")
    population_manifest = read_json(population_manifest_path)
    for root in ("DEV-A", "DEV-B"):
        name = "public/" + root + ".jsonl"
        item = population_manifest["files"][name]
        path = POPULATION_DIR / Path(name)
        if path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise ValueError("PUBLIC_POPULATION_HASH_MISMATCH:" + root)
    catalog_rows = read_jsonl(commit_path.parent / "FEATURE-CATALOG-v01.jsonl")
    catalog_keys = {row["feature_key"] for row in catalog_rows}

    plan = read_json(RUN_DIR / "RUN-PLAN-v02.json")
    populations = {root: read_jsonl(POPULATION_DIR / "public" / (root + ".jsonl"))
                   for root in ("DEV-A", "DEV-B")}
    for root in populations:
        if len(populations[root]) != 128:
            raise ValueError("PUBLIC_ROOT_SIZE")
    expected_ids = {root: {row["request_id"] for row in populations[root]} for root in populations}
    outputs: dict[str, list[dict[str, Any]]] = {}
    expected_initial_count = 128 * 9
    for root in ("DEV-A", "DEV-B"):
        records = read_jsonl(commit_path.parent / ("INITIAL-" + root + "-v01.jsonl"))
        if len(records) != expected_initial_count:
            raise ValueError("INITIAL_RECORD_COUNT:" + root)
        if {record["request_id"] for record in records} != expected_ids[root]:
            raise ValueError("INITIAL_REQUEST_ID_SET:" + root)
        by_request: dict[str, list[dict[str, Any]]] = defaultdict(list)
        public_by_id = {row["request_id"]: row for row in populations[root]}
        for record in records:
            if record["request_id"] not in public_by_id:
                raise ValueError("UNKNOWN_PUBLIC_REQUEST")
            verify_public_surface(record, public_by_id[record["request_id"]])
            _audit_menu(record, catalog_keys, witness_source_sha256)
            public_ids = {candidate["occurrence_id"] for candidate in public_by_id[record["request_id"]]["candidates"]}
            if not set(record["candidate_order"]).issuperset(public_ids):
                raise ValueError("CANDIDATE_UNIVERSE_LOSS")
            by_request[record["request_id"]].append(record)
        for request_id, group in by_request.items():
            arms = Counter(record["surface_arm"] for record in group)
            if len(group) != 9 or arms != Counter({
                    "BASE_MIXED": 3, "PERMUTED_MIXED": 1, "IDENTITY_SUBSTITUTED_MIXED": 1,
                    "FORM_ORIGINAL": 1, "FORM_CONTAINS": 1, "FORM_PASSIVE": 1,
                    "DUPLICATE_OCCURRENCE": 1}):
                raise ValueError("INITIAL_SURFACE_COVERAGE:" + request_id)
            base_counts = sorted(record["candidate_count"] for record in group if record["surface_arm"] == "BASE_MIXED")
            if base_counts != [12, 24, 36]:
                raise ValueError("NESTED_MENU_COUNTS")
        outputs[root] = records

    light = read_jsonl(commit_path.parent / "PREDICTIONS-FIRST-LIGHT-DEV-A-v01.jsonl")
    if len(light) != 32 * 9 or {record["request_id"] for record in light} != set(plan["first_light_request_ids"]):
        raise ValueError("FIRST_LIGHT_COVERAGE")
    for record in light:
        _audit_menu(record, catalog_keys, witness_source_sha256)
        if record["parity"] is None or record["parity"].get("scores_exact") is not True or \
                record["parity"].get("actions_exact") is not True:
            raise ValueError("FIRST_LIGHT_SELECTOR_PARITY_MISSING")

    trajectories = read_jsonl(commit_path.parent / "TRAJECTORIES-DEV-AB-v01.jsonl")
    if len(trajectories) != 64 * 5:
        raise ValueError("TRAJECTORY_RECORD_COUNT")
    expected_starts = set(plan["rollout_start_request_ids"]["DEV-A"] + plan["rollout_start_request_ids"]["DEV-B"])
    if {record["request_id"] for record in trajectories} != expected_starts:
        raise ValueError("TRAJECTORY_START_SET")
    counts = Counter((record["request_id"], record["policy"]) for record in trajectories)
    if len(counts) != 64 * 5 or any(count != 1 for count in counts.values()):
        raise ValueError("TRAJECTORY_POLICY_ROSTER")
    public_map = {row["request_id"]: row for root in populations.values() for row in root}
    for trajectory in trajectories:
        if FORBIDDEN.intersection(trajectory):
            raise ValueError("HIDDEN_TRAJECTORY_FIELD")
        if trajectory["max_decisions"] != 8 or trajectory["decision_count"] > 8:
            raise ValueError("TRAJECTORY_DECISION_CAP")
        public = public_map[trajectory["request_id"]]
        if trajectory["initial_current"] != public["current"] or trajectory["goal"] != public["goal"]:
            raise ValueError("TRAJECTORY_INITIAL_STATE_IDENTITY")
        candidate_map = {candidate["occurrence_id"]: candidate["fact"] for candidate in public["candidates"]}
        current = trajectory["initial_current"]
        revision = int(public["state_revision"])
        seen = [current]
        for step in trajectory["steps"]:
            if FORBIDDEN.intersection(step) or step["current"] != current:
                raise ValueError("TRAJECTORY_STATE_CHAIN")
            action = step.get("action")
            if action is None:
                if step.get("outcome") != "PUBLIC_GOAL_REACHED" or current != trajectory["goal"]:
                    raise ValueError("TRAJECTORY_GOAL_WITNESS")
                continue
            question = f"Which premise gives the immediate container of {current}? The goal is {trajectory['goal']}."
            state_public = {"request_id": trajectory["request_id"], "state_revision": revision,
                            "current": current, "goal": trajectory["goal"], "question": question,
                            "inventory_complete": True, "candidate_universe_id": public["candidate_universe_id"],
                            "candidates": [{"occurrence_id": item["occurrence_id"],
                                            "occurrence_index": item["occurrence_index"],
                                            "fact": item["fact"], "question": question,
                                            "text": "Premise: " + item["fact"] + "\nQuestion: " + question}
                                           for item in public["candidates"]]}
            if step["state_revision"] != revision or step["state_digest"] != hashlib.sha256(
                    canonical(state_public)).hexdigest():
                raise ValueError("TRAJECTORY_STATE_DIGEST")
            expected_menu_id, expected_menu_digest = menu_identity(
                trajectory["request_id"], [item["occurrence_id"] for item in public["candidates"]])
            if step["menu_id"] != expected_menu_id or step["menu_digest"] != expected_menu_digest:
                raise ValueError("TRAJECTORY_MENU_BINDING")
            if action["kind"] == "CONTINUE_CANDIDATE":
                fact = candidate_map.get(action["occurrence_id"])
                edge = parse_fact(fact) if fact is not None else None
                if edge is None:
                    raise ValueError("TRAJECTORY_SELECTED_ACTION_ID")
                child, parent = "Entity" + edge[0], "Entity" + edge[1]
                if step.get("environment_result") == "TRANSITIONED":
                    if child != current or parent in seen or step.get("next_current") != parent:
                        raise ValueError("TRAJECTORY_PUBLIC_TRANSITION")
                    current = parent
                    revision += 1
                    seen.append(current)
            if "action" not in step and step.get("outcome") != "PUBLIC_GOAL_REACHED":
                raise ValueError("TRAJECTORY_EMPTY_STEP")
        if trajectory["visited_public"] != seen:
            raise ValueError("TRAJECTORY_VISITED_TRACE")

    rollout_decisions = read_jsonl(commit_path.parent / "ROLLOUT-DECISIONS-DEV-AB-v01.jsonl")
    decision_map = {}
    for record in rollout_decisions:
        key = (record["request_id"], record["state_digest"], record["menu_id"])
        if key in decision_map:
            raise ValueError("DUPLICATE_ROLLOUT_DECISION_RECEIPT")
        public = public_map.get(record["request_id"])
        if public is None:
            raise ValueError("ROLLOUT_DECISION_UNKNOWN_REQUEST")
        if record["surface_arm"] == "BASE_MIXED":
            if record["candidate_count"] != 36:
                raise ValueError("ROLLOUT_INITIAL_DECISION_NOT_FULL_MENU")
            verify_public_surface(record, public)
        elif record["surface_arm"] == "ROLLOUT_BASE_MIXED":
            expected_question = f"Which premise gives the immediate container of {record['current']}? The goal is {public['goal']}."
            expected_ids = [item["occurrence_id"] for item in public["candidates"]]
            if record["candidate_order"] != expected_ids or record["candidate_facts"] != [
                    item["fact"] for item in public["candidates"]] or record["candidate_indices"] != [
                    item["occurrence_index"] for item in public["candidates"]] or \
                    record["current"] not in {"Entity" + str(value) for value in range(128)} or \
                    record["goal"] != public["goal"] or record["question"] != expected_question or \
                    record["candidate_universe_id"] != public["candidate_universe_id"]:
                raise ValueError("ROLLOUT_DECISION_PUBLIC_STATE")
        else:
            raise ValueError("ROLLOUT_DECISION_SURFACE")
        _audit_menu(record, catalog_keys, witness_source_sha256)
        decision_map[key] = record
    referenced = set()
    for trajectory in trajectories:
        for step in trajectory["steps"]:
            if "action" not in step:
                continue
            ref = step["decision_ref"]
            key = (ref["request_id"], ref["state_digest"], ref["menu_id"])
            record = decision_map.get(key)
            if record is None or step["menu_digest"] != record["menu_digest"] or \
                    step["action"] != record["actions"][trajectory["policy"]]:
                raise ValueError("TRAJECTORY_DECISION_RECEIPT_MISMATCH")
            referenced.add(key)
    if referenced != set(decision_map):
        raise ValueError("UNREFERENCED_OR_MISSING_ROLLOUT_DECISION")

    feature_manifest = read_json(commit_path.parent / "FEATURE-CACHE-MANIFEST-v01.json")
    resource_receipt = read_json(commit_path.parent / "RESOURCE-RECEIPT-v01.json")
    monitor_receipt = resource_receipt["process_monitor"]
    charged_cpu = monitor_receipt.get("cpu_seconds_process_total", 0) + \
        resource_receipt.get("precontact_cpu_reserve_seconds", 0)
    if resource_receipt.get("status") != "PASS_RESOURCE_CAPS" or resource_receipt.get("truth_opened") is not False or \
            resource_receipt.get("model_contact") is not True or resource_receipt.get("optimizer_updates") != 0 or \
            monitor_receipt.get("status") != "PASS" or monitor_receipt.get("monitored_process_count") != 1 or \
            monitor_receipt.get("live_child_processes") != 0 or \
            monitor_receipt.get("working_set_peak_os_bytes", 0) > 8_589_934_592 or \
            monitor_receipt.get("working_set_peak_sampled_bytes", 0) > 8_589_934_592 or \
            charged_cpu > 3600 or \
            resource_receipt.get("cumulative_cpu_upper_bound_seconds", 0) > 3600 or \
            resource_receipt.get("gpu_wall_seconds", 0) > 28_800 or \
            resource_receipt.get("total_stage_wall_seconds", 0) > 32_400 or \
            resource_receipt.get("cumulative_gpu_wall_seconds", 0) > 28_800:
        raise ValueError("RESOURCE_RECEIPT_CAPS")
    allocator = resource_receipt.get("allocator", {})
    if allocator.get("max_memory_reserved_bytes", 4_294_967_297) > 4_294_967_296 or \
            allocator.get("device_wide_memory_claimed") is not False:
        raise ValueError("PROCESS_ALLOCATOR_GATE")
    cache = feature_manifest["cache"]
    if cache["dimensions"] != 1536 or cache["dtype"] != "<f4" or cache["bytes"] != cache["rows"] * 1536 * 4:
        raise ValueError("FEATURE_CACHE_ABI")
    catalog = catalog_rows
    if len(catalog) != cache["rows"] or len({row["feature_key"] for row in catalog}) != len(catalog) or \
            len({row["feature_id"] for row in catalog}) != len(catalog):
        raise ValueError("FEATURE_CATALOG_IDENTITY")
    cache_path = commit_path.parent / "FEATURES-v01.f32"
    if cache_path.stat().st_size != cache["bytes"] or sha_file(cache_path) != cache["sha256"]:
        raise ValueError("FEATURE_CACHE_HASH_MISMATCH")
    source_map = read_json(CAMPAIGN_DIR / "SOURCE-MAP-v01.json")
    abi_bound = {"model_and_tokenizer": source_map["model_and_tokenizer"],
                 "runtime_versions": source_map["runtime_versions"], "feature_abi": source_map["feature_abi"]}
    abi_hash = hashlib.sha256(canonical(abi_bound)).digest()
    for row in catalog:
        expected_key = hashlib.sha256(b"FFG1-FEATURE-KEY-v01\0" + abi_hash + row["text"].encode("utf-8")).hexdigest()
        if expected_key != row["feature_key"] or not isinstance(row["feature_id"], int):
            raise ValueError("FEATURE_CATALOG_KEY_REPLAY")
    if feature_manifest["encoder_input_rows"] > 1_310_720 or \
            feature_manifest["encoder_batches_of_four"] > 327_680 or \
            feature_manifest["head_scoring_rows_including_64_row_padding"] > 4_194_304:
        raise ValueError("SEALED_COMPUTE_CAP")
    if feature_manifest["trainable_parameters"] != 0 or feature_manifest.get("optimizer_updates", 0) != 0:
        raise ValueError("TRAINABLE_STATE_NOT_ZERO")
    return {
        "schema": "ff-greenfield-i-public-prediction-audit-v1", "status": "PASS_PUBLIC_COMMIT_REPLAY",
        "commit_sha256": sha_file(commit_path), "initial_menus": {root: len(outputs[root]) for root in outputs},
        "first_light_menus": len(light), "trajectory_count": len(trajectories),
        "feature_rows": cache["rows"], "encoder_rows": feature_manifest["encoder_input_rows"],
        "head_rows": feature_manifest["head_scoring_rows_including_64_row_padding"],
        "truth_opened": False, "dev_c_opened": False,
        "source_manifest_sha256": source_manifest_hash,
        "auditor_sha256": sha_file(Path(__file__).resolve()),
    }


def main() -> dict[str, Any]:
    result = audit_commit()
    if OUTPUT_PATH.exists():
        raise FileExistsError("AUDIT_RECEIPT_EXISTS; preserve and version forward")
    OUTPUT_PATH.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return {**result, "receipt_path": str(OUTPUT_PATH), "receipt_sha256": sha_file(OUTPUT_PATH)}


if __name__ == "__main__":
    print(json.dumps(main(), indent=2, sort_keys=True))
