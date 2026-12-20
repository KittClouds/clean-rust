"""CPU-only GF1-P0 population, identity, and decision semantics."""
from __future__ import annotations

import hashlib
import json
import re
from collections import deque
from pathlib import Path
from typing import Any

CAMPAIGN = "ff-ub-greenfield-00-v01"
STAGE = "GF1-P0"
ROWS_PER_CELL = 8
MENU_SIZES = (12, 24, 36)
FORMS = ("original", "contains", "passive")
CELL_NAMES = ("GOAL_REACHED", "UNIQUE_APPLICABLE", "MULTIPLE_APPLICABLE", "COMPLETE_INVENTORY_NO_APPLICABLE")
ROOT_SEED = hashlib.sha256(b"FFGF1-P0-ROOT-v01\0" + CAMPAIGN.encode("ascii") + b"\0DEV-A").digest()
FACT_PATTERNS = (
    (re.compile(r"Entity([0-9]+) is immediately inside Entity([0-9]+)\."), False),
    (re.compile(r"Entity([0-9]+) immediately contains Entity([0-9]+)\."), True),
    (re.compile(r"Entity([0-9]+) is immediately contained by Entity([0-9]+)\."), False),
)
ENTITY_RE = re.compile(r"\bEntity[0-9]+\b")
QUESTION_RE = re.compile(r"Which premise gives the immediate container of (Entity[0-9]+)\? The goal is (Entity[0-9]+)\.")


def sha(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def hexdigest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False).encode("utf-8")


def write_new(path: Path, value: Any) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(value, sort_keys=True, indent=2, ensure_ascii=False, allow_nan=False).encode("utf-8") + b"\n"
    with path.open("xb") as stream:
        stream.write(payload)
    return hexdigest(payload)


def write_jsonl_new(path: Path, rows: list[dict[str, Any]]) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as stream:
        for row in rows:
            stream.write(canonical(row) + b"\n")
    return hexdigest(path.read_bytes())


def request_id(counter: int) -> str:
    return sha(b"FFGF1-P0-REQUEST-v01\0" + ROOT_SEED + counter.to_bytes(8, "big"))[:16].hex()


def rank_bytes(seed: bytes, domain: bytes, value: Any) -> bytes:
    return sha(domain + b"\0" + seed + b"\0" + canonical(value))


def ranked(items: list[Any], seed: bytes, domain: bytes) -> list[Any]:
    return sorted(items, key=lambda value: (rank_bytes(seed, domain, value), canonical(value)))


def candidate_id(req: bytes, index: int, rendered_hash: bytes) -> str:
    return sha(b"FFGF1-P0-CANDIDATE-v01\0" + req + index.to_bytes(4, "big") + rendered_hash)[:16].hex()


def parse_fact(fact: str) -> tuple[int, int]:
    found = []
    for pattern, reverse in FACT_PATTERNS:
        match = pattern.fullmatch(fact)
        if match:
            left, right = map(int, match.groups())
            found.append((right, left) if reverse else (left, right))
    if len(found) != 1:
        raise ValueError("FACT_OUTSIDE_FROZEN_NATIVE_GRAMMAR")
    return found[0]


def question(current: str, goal: str) -> str:
    return f"Which premise gives the immediate container of {current}? The goal is {goal}."


def text_packet(fact: str, current: str, goal: str) -> dict[str, str]:
    q = question(current, goal)
    return {"fact": fact, "question": q, "text": "Premise: " + fact + "\nQuestion: " + q}


def _reachable(edges: set[tuple[int, int]], start: int, goal: int) -> bool:
    seen = {start}
    pending = [start]
    while pending:
        node = pending.pop()
        if node == goal:
            return True
        for child, parent in edges:
            if child == node and parent not in seen:
                seen.add(parent)
                pending.append(parent)
    return False


def _state_spec(counter: int) -> tuple[str, int]:
    cell_index = counter // ROWS_PER_CELL
    within = counter % ROWS_PER_CELL
    return CELL_NAMES[cell_index], within


def _choose_edges(seed: bytes, current: int, goal: int, cell: str, within: int) -> tuple[list[tuple[int, int]], set[tuple[int, int]], bool]:
    nodes = list(range(40))
    preferred = ranked([n for n in nodes if n not in (current, goal)], seed, b"internal-node")
    via_a, via_b = preferred[:2]
    positive: list[tuple[int, int]] = []
    hidden: set[tuple[int, int]] = set()
    complete = False

    if cell == "GOAL_REACHED":
        complete = True
        if within < 4:
            positive = [(current, via_a)]
    elif cell == "UNIQUE_APPLICABLE":
        if within % 2 == 0:
            positive = [(current, goal)]
        else:
            positive = [(current, via_a)]
            hidden.add((via_a, goal))
    elif cell == "MULTIPLE_APPLICABLE":
        if within % 2 == 0:
            positive = [(current, goal), (current, via_a)]
            hidden.add((via_a, goal))
        else:
            positive = [(current, via_a), (current, via_b)]
            hidden.update(((via_a, goal), (via_b, goal)))
    elif cell == "COMPLETE_INVENTORY_NO_APPLICABLE":
        complete = True
    else:
        raise ValueError("UNKNOWN_CONSTRUCTION_CELL")

    if cell in ("UNIQUE_APPLICABLE", "MULTIPLE_APPLICABLE", "COMPLETE_INVENTORY_NO_APPLICABLE"):
        decoys = [(a, b) for a in nodes for b in nodes if a != b and a != current and b != goal]
        blocked_sources = {edge[1] for edge in positive if edge[1] != goal}
        if hidden:
            decoys = [(a, b) for a, b in decoys if a not in blocked_sources]
    else:
        decoys = [(a, b) for a in nodes for b in nodes if a != b and (a != current or positive)]
        if not positive:
            decoys = [(a, b) for a, b in decoys if a != current]

    decoys = ranked([edge for edge in decoys if edge not in positive], seed, b"decoy-edge")
    first_decoys = decoys[: 12 - len(positive)]
    rest_decoys = decoys[12 - len(positive) : 36 - len(positive)]
    if len(first_decoys) != 12 - len(positive) or len(rest_decoys) != 24:
        raise AssertionError("INSUFFICIENT_DECOYS")
    first = ranked(positive + first_decoys, seed, b"first-menu-view-order")
    remainder = ranked(rest_decoys, seed, b"extended-menu-order")
    return first + remainder, hidden, complete


def _forms(edges: list[tuple[int, int]], positives: list[tuple[int, int]], seed: bytes) -> dict[tuple[int, int], str]:
    result: dict[tuple[int, int], str] = {}
    pos = ranked(list(positives), seed, b"positive-form")
    for index, edge in enumerate(pos):
        result[edge] = FORMS[index % len(FORMS)]
    counts = {form: sum(1 for value in result.values() if value == form) for form in FORMS}
    remaining = ranked([edge for edge in edges if edge not in result], seed, b"decoy-form")
    cursor = 0
    for form in FORMS:
        needed = 12 - counts[form]
        for edge in remaining[cursor : cursor + needed]:
            result[edge] = form
        cursor += needed
    if len(result) != 36 or any(sum(v == form for v in result.values()) != 12 for form in FORMS):
        raise AssertionError("SURFACE_BALANCE_FAILURE")
    return result


def generate_state(counter: int, native_render) -> tuple[dict[str, Any], dict[str, Any]]:
    cell, within = _state_spec(counter)
    req_hex = request_id(counter)
    req = bytes.fromhex(req_hex)
    seed = sha(b"FFGF1-P0-STATE-v01\0" + ROOT_SEED + counter.to_bytes(8, "big"))
    goal = 1
    current = goal if cell == "GOAL_REACHED" else 0
    edges, hidden_edges, inventory_complete = _choose_edges(seed, current, goal, cell, within)
    positives = [] if current == goal else [edge for edge in edges if edge[0] == current and _reachable(set(edges) | hidden_edges, edge[1], goal)]
    if cell == "UNIQUE_APPLICABLE" and len(positives) != 1:
        raise AssertionError("UNIQUE_CELL_CONSTRUCTION_FAILURE")
    if cell == "MULTIPLE_APPLICABLE" and len(positives) != 2:
        raise AssertionError("MULTIPLE_CELL_CONSTRUCTION_FAILURE")
    if cell == "COMPLETE_INVENTORY_NO_APPLICABLE" and any(a == current for a, _ in edges):
        raise AssertionError("NO_APPLICABLE_CELL_CONSTRUCTION_FAILURE")

    other_nodes = ranked([n for n in range(40) if n not in (current, goal)], seed, b"public-alias-order")
    alias_map = {current: 0, goal: 1}
    next_alias = 2
    for node in other_nodes:
        if node not in alias_map:
            alias_map[node] = next_alias
            next_alias += 1
    form_map = _forms(edges, positives, seed)
    candidates = []
    for index, edge in enumerate(edges):
        child, parent = edge
        fact = native_render(alias_map[child], alias_map[parent], form_map[edge])["fact"]
        rendered_hash = sha(fact.encode("utf-8"))
        candidates.append({
            "candidate_id": candidate_id(req, index, rendered_hash),
            "occurrence_index": index,
            "fact": fact,
            "form": form_map[edge],
            "rendered_sha256": rendered_hash.hex(),
        })
    question_text = question(f"Entity{alias_map[current]}", f"Entity{alias_map[goal]}")
    public = {
        "request_id": req_hex,
        "state_revision": 0,
        "current": f"Entity{alias_map[current]}",
        "goal": f"Entity{alias_map[goal]}",
        "question": question_text,
        "inventory_complete": inventory_complete,
        "candidates": candidates,
    }
    candidate_digest = full_menu_digest(public)
    public["full_menu_digest"] = candidate_digest
    public["public_state_digest"] = public_state_digest(public)
    gold_ids = []
    if current != goal:
        for candidate, edge in zip(candidates, edges):
            if edge[0] == current and _reachable(set(edges) | hidden_edges, edge[1], goal):
                gold_ids.append(candidate["candidate_id"])
    hidden = {
        "request_id": req_hex,
        "counter": counter,
        "construction_cell": cell,
        "within_cell_index": within,
        "underlying_current": current,
        "underlying_goal": goal,
        "alias_to_underlying": {str(alias): node for node, alias in alias_map.items()},
        "full_world_edges": [list(edge) for edge in sorted(set(edges) | hidden_edges)],
        "hidden_edges": [list(edge) for edge in sorted(hidden_edges)],
        "valid_candidate_ids": gold_ids,
        "inventory_complete_truth": inventory_complete,
    }
    return public, hidden


def full_menu_digest(public: dict[str, Any]) -> str:
    req = bytes.fromhex(public["request_id"])
    payload = bytearray(b"FFGF1-MENU-v01\0")
    payload.extend(req)
    payload.extend(int(public["state_revision"]).to_bytes(8, "big"))
    payload.extend(len(public["candidates"]).to_bytes(4, "big"))
    for candidate in public["candidates"]:
        payload.extend(bytes.fromhex(candidate["candidate_id"]))
        payload.extend(bytes.fromhex(candidate["rendered_sha256"]))
    return hexdigest(bytes(payload))


def public_state_digest(public: dict[str, Any]) -> str:
    req = bytes.fromhex(public["request_id"])
    question_bytes = public["question"].encode("utf-8")
    current_bytes = public["current"].encode("utf-8")
    goal_bytes = public["goal"].encode("utf-8")
    payload = bytearray(b"FFGF1-STATE-v01\0")
    payload.extend(req)
    payload.extend(int(public["state_revision"]).to_bytes(8, "big"))
    for item, width in ((question_bytes, 4), (current_bytes, 2), (goal_bytes, 2)):
        payload.extend(len(item).to_bytes(width, "big"))
        payload.extend(item)
    payload.extend(bytes((1 if public["inventory_complete"] else 0,)))
    payload.extend(bytes.fromhex(public.get("full_menu_digest") or full_menu_digest(public)))
    return hexdigest(bytes(payload))


def view_menu_digest(public: dict[str, Any], candidates: list[dict[str, Any]]) -> str:
    payload = bytearray(b"FFGF1-MENU-VIEW-v01\0")
    payload.extend(bytes.fromhex(public["request_id"]))
    payload.extend(int(public["state_revision"]).to_bytes(8, "big"))
    payload.extend(len(candidates).to_bytes(4, "big"))
    for candidate in candidates:
        payload.extend(bytes.fromhex(candidate["candidate_id"]))
        payload.extend(bytes.fromhex(candidate["rendered_sha256"]))
    return hexdigest(bytes(payload))


def neutral_aliases(public: dict[str, Any]) -> tuple[str, str]:
    occupied = {int(name[6:]) for name in ENTITY_RE.findall(public["question"])}
    for candidate in public["candidates"]:
        occupied.update(int(name[6:]) for name in ENTITY_RE.findall(candidate["fact"]))
    eligible = [f"Entity{i}" for i in range(2, 128) if i not in occupied]
    full_digest = bytes.fromhex(public["full_menu_digest"])
    req = bytes.fromhex(public["request_id"])
    revision = int(public["state_revision"]).to_bytes(8, "big")

    def control_rank(alias: str, control: int) -> bytes:
        encoded = alias.encode("utf-8")
        payload = (b"FFGF1-NPUBLIC-v02\0" + req + revision + full_digest + bytes((control,))
                   + len(encoded).to_bytes(2, "big") + encoded)
        return sha(payload)

    ranked_u0 = sorted(eligible, key=lambda alias: (control_rank(alias, 0), int(alias[6:])))
    if not ranked_u0:
        raise ValueError("NEUTRALIZATION_UNAVAILABLE")
    u0 = ranked_u0[0]
    ranked_u1 = sorted((alias for alias in eligible if alias != u0),
                       key=lambda alias: (control_rank(alias, 1), int(alias[6:])))
    if not ranked_u1:
        raise ValueError("NEUTRALIZATION_UNAVAILABLE")
    return u0, ranked_u1[0]


def feature_descriptors(public: dict[str, Any], alias_pair: tuple[str, str]) -> list[dict[str, Any]]:
    current = public["current"]
    goal = public["goal"]
    u0, u1 = alias_pair
    result: list[dict[str, Any]] = []
    for candidate in public["candidates"]:
        names = ENTITY_RE.findall(candidate["fact"])
        if len(names) != 2 or names[0] == names[1]:
            raise ValueError("CANDIDATE_ENTITY_ABI_FAILURE")
        eligible = current in names
        other = names[1] if names[0] == current else names[0]
        variants = [("BASE", current, goal)]
        if eligible:
            variants.extend((
                ("Q_ALT", other, goal),
                ("N0_CURRENT", current, u0), ("N0_ALT", other, u0),
                ("N1_CURRENT", current, u1), ("N1_ALT", other, u1),
            ))
        for variant, query_current, query_goal in variants:
            packet = text_packet(candidate["fact"], query_current, query_goal)
            result.append({
                "request_id": public["request_id"],
                "candidate_id": candidate["candidate_id"],
                "occurrence_index": candidate["occurrence_index"],
                "variant": variant,
                "fact": packet["fact"],
                "question": packet["question"],
                "text": packet["text"],
                "input_sha256": hexdigest(packet["text"].encode("utf-8")),
            })
    return result


def terminal_evidence(public: dict[str, Any], source_sha256: str,
                      active_candidates: list[dict[str, Any]] | None = None) -> dict[str, Any]:
    goal_reached = public["current"] == public["goal"]
    active = public["candidates"] if active_candidates is None else active_candidates
    active_digest = view_menu_digest(public, active)
    full_inventory_view = (len(active) == len(public["candidates"])
                           and all(left["candidate_id"] == right["candidate_id"]
                                   and left["rendered_sha256"] == right["rendered_sha256"]
                                   for left, right in zip(active, public["candidates"])))
    outgoing = []
    for candidate in active:
        child, _ = parse_fact(candidate["fact"])
        if f"Entity{child}" == public["current"]:
            outgoing.append(candidate["candidate_id"])
    inventory_complete = bool(public["inventory_complete"] and full_inventory_view)
    no_applicable = bool(inventory_complete and not outgoing)
    kind = "PUBLIC_WITNESS" if goal_reached or no_applicable else "NO_WITNESS_SUPPLIED"
    return {
        "request_id": public["request_id"],
        "state_revision": public["state_revision"],
        "public_state_digest": public["public_state_digest"],
        "candidate_menu_digest": active_digest,
        "full_menu_digest": public["full_menu_digest"],
        "goal_reached": goal_reached,
        "no_applicable_continuation": no_applicable,
        "inventory_complete": inventory_complete,
        "outgoing_candidate_ids": outgoing,
        "evidence_kind": kind,
        "provenance": {
            "source": "GF1-P0 public-state witness derivation",
            "source_sha256": source_sha256,
            "input_sha256": hexdigest(canonical({
                "request_id": public["request_id"], "state_revision": public["state_revision"],
                "current": public["current"], "goal": public["goal"],
                "inventory_complete": inventory_complete, "full_menu_digest": public["full_menu_digest"],
                "candidate_menu_digest": active_digest,
                "candidate_ids": [row["candidate_id"] for row in active],
            })),
        },
    }


def validate_choice(choice: dict[str, Any], candidate_ids: list[str]) -> bool:
    if choice.get("kind") == "SELECT":
        return choice.get("candidate_id") in candidate_ids
    return choice.get("kind") in ("STOP", "UNAVAILABLE")


def legacy_c0(q: dict[str, Any], n: dict[str, Any], candidate_ids: list[str]) -> dict[str, Any]:
    if not validate_choice(q, candidate_ids) or not validate_choice(n, candidate_ids):
        return {"kind": "STOP", "reason": "INVALID_CANDIDATE_ID"}
    if q.get("kind") == "SELECT" and n.get("kind") == "SELECT" and q.get("candidate_id") == n.get("candidate_id"):
        return {"kind": "CONTINUE", "candidate_id": q["candidate_id"]}
    return {"kind": "STOP"}


def typed_c0(q: dict[str, Any], n: dict[str, Any], candidate_ids: list[str], terminal: dict[str, Any]) -> dict[str, Any]:
    if not validate_choice(q, candidate_ids) or not validate_choice(n, candidate_ids):
        return {"kind": "UNKNOWN", "reason": "INVALID_CANDIDATE_ID"}
    if terminal.get("evidence_kind") == "EVIDENCE_UNAVAILABLE":
        return {"kind": "UNKNOWN", "reason": "TERMINAL_WITNESS_UNAVAILABLE"}
    selections = [choice.get("candidate_id") for choice in (q, n) if choice.get("kind") == "SELECT"]
    if (terminal.get("goal_reached") or terminal.get("no_applicable_continuation")) and selections:
        return {"kind": "UNKNOWN", "reason": "TERMINAL_ACTION_CONFLICT"}
    if terminal.get("goal_reached"):
        return {"kind": "COMPLETE", "objective_precedence": True}
    if terminal.get("no_applicable_continuation"):
        return {"kind": "BLOCKED", "reason": "COMPLETE_INVENTORY_NO_APPLICABLE_ACTION"}
    if q.get("kind") == "UNAVAILABLE" or n.get("kind") == "UNAVAILABLE":
        return {"kind": "UNKNOWN", "reason": "OBSERVER_UNAVAILABLE"}
    if q.get("kind") == "SELECT" and n.get("kind") == "SELECT" and q.get("candidate_id") == n.get("candidate_id"):
        return {"kind": "CONTINUE_CANDIDATE", "candidate_id": q["candidate_id"]}
    if q.get("kind") == "STOP" and n.get("kind") == "STOP":
        return {"kind": "UNKNOWN", "reason": "AGREED_STOP_WITHOUT_TERMINAL_PROOF"}
    return {"kind": "UNKNOWN", "reason": "OBSERVER_DISAGREEMENT"}


def typed_binary_adapter(action: dict[str, Any]) -> dict[str, Any]:
    if action.get("kind") == "CONTINUE_CANDIDATE":
        return {"kind": "CONTINUE", "candidate_id": action["candidate_id"]}
    return {"kind": "STOP"}


def exact_endpoint(public: dict[str, Any], candidates: list[dict[str, Any]], terminal: dict[str, Any]) -> dict[str, Any]:
    if terminal.get("goal_reached"):
        return {"kind": "COMPLETE"}
    if terminal.get("no_applicable_continuation"):
        return {"kind": "BLOCKED"}
    hits = []
    for candidate in candidates:
        child, parent = parse_fact(candidate["fact"])
        if f"Entity{child}" == public["current"] and f"Entity{parent}" == public["goal"]:
            hits.append(candidate["candidate_id"])
    if len(hits) == 1:
        return {"kind": "CONTINUE_CANDIDATE", "candidate_id": hits[0]}
    return {"kind": "UNKNOWN", "reason": "NO_UNIQUE_EXACT_GOAL_ENDPOINT"}


def public_graph_comparator(public: dict[str, Any], candidates: list[dict[str, Any]], terminal: dict[str, Any]) -> dict[str, Any]:
    if terminal.get("goal_reached"):
        return {"kind": "COMPLETE"}
    if terminal.get("no_applicable_continuation"):
        return {"kind": "BLOCKED"}
    edges = [parse_fact(candidate["fact"]) for candidate in candidates]
    goal = int(public["goal"][6:])
    current = int(public["current"][6:])
    reverse: dict[int, list[int]] = {}
    for child, parent in edges:
        reverse.setdefault(parent, []).append(child)
    distance = {goal: 0}
    queue = deque([goal])
    while queue:
        node = queue.popleft()
        for child in reverse.get(node, []):
            if child not in distance:
                distance[child] = distance[node] + 1
                queue.append(child)
    best: tuple[int, int, str] | None = None
    for index, (candidate, (child, parent)) in enumerate(zip(candidates, edges)):
        if child == current and parent in distance:
            rank = (1 + distance[parent], index, candidate["candidate_id"])
            if best is None or rank < best:
                best = rank
    if best is None:
        return {"kind": "UNKNOWN", "reason": "NO_PUBLIC_TEXT_PATH_IN_VIEW"}
    return {"kind": "CONTINUE_CANDIDATE", "candidate_id": best[2], "path_length": best[0]}


def privileged_graph_reference(public: dict[str, Any], candidates: list[dict[str, Any]], truth: dict[str, Any]) -> dict[str, Any]:
    if public["current"] == public["goal"]:
        return {"kind": "COMPLETE"}
    current = int(public["current"][6:])
    goal = int(public["goal"][6:])
    alias_to_node = {int(alias): node for alias, node in truth["alias_to_underlying"].items()}
    node_to_alias = {node: alias for alias, node in alias_to_node.items()}
    edges = {tuple(edge) for edge in truth["full_world_edges"]}
    if truth["inventory_complete_truth"] and not any(a == truth["underlying_current"] for a, _ in edges):
        return {"kind": "BLOCKED"}
    goal_node = truth["underlying_goal"]
    reverse: dict[int, list[int]] = {}
    for child, parent in edges:
        reverse.setdefault(parent, []).append(child)
    distance = {goal_node: 0}
    queue = deque([goal_node])
    while queue:
        node = queue.popleft()
        for child in reverse.get(node, []):
            if child not in distance:
                distance[child] = distance[node] + 1
                queue.append(child)
    current_node = truth["underlying_current"]
    choice = None
    for index, candidate in enumerate(candidates):
        child_alias, parent_alias = parse_fact(candidate["fact"])
        child = alias_to_node[child_alias]
        parent = alias_to_node[parent_alias]
        if child == current_node and parent in distance:
            rank = (1 + distance[parent], index)
            if choice is None or rank < choice[0]:
                choice = (rank, candidate["candidate_id"])
    if choice is None:
        return {"kind": "UNKNOWN", "reason": "NO_VALID_ACTION_IN_VIEW"}
    return {"kind": "CONTINUE_CANDIDATE", "candidate_id": choice[1], "path_length": choice[0][0]}


def build_population(native_render, out_dir: Path) -> dict[str, Any]:
    public_rows: list[dict[str, Any]] = []
    escrow_rows: list[dict[str, Any]] = []
    for counter in range(32):
        cell, _ = _state_spec(counter)
        current = 1 if cell == "GOAL_REACHED" else 0
        public, truth = generate_state(counter, native_render)
        if public["current"] != f"Entity{current}":
            raise AssertionError("CURRENT_ALIAS_BINDING_FAILURE")
        public_rows.append(public)
        escrow_rows.append(truth)
    public_rows.sort(key=lambda row: bytes.fromhex(row["request_id"]))
    escrow_rows.sort(key=lambda row: bytes.fromhex(row["request_id"]))
    for index, (public, truth) in enumerate(zip(public_rows, escrow_rows)):
        if public["request_id"] != truth["request_id"]:
            raise AssertionError("POPULATION_ROW_JOIN_FAILURE")
    public_hash = write_jsonl_new(out_dir / "public" / "DEV-A-PUBLIC.jsonl", public_rows)
    truth_hash = write_jsonl_new(out_dir / "escrow" / "DEV-A-TRUTH.jsonl", escrow_rows)
    population = {
        "schema": "ff-gf1-p0-population-v1",
        "campaign": CAMPAIGN,
        "stage": STAGE,
        "status": "SEALED_PRE_MODEL_CONTACT",
        "population": "DEV-A",
        "states": 32,
        "candidate_occurrences_per_state": 36,
        "menu_views": list(MENU_SIZES),
        "public_rows_path": "population/public/DEV-A-PUBLIC.jsonl",
        "public_rows_sha256": public_hash,
        "escrow_rows_path": "population/escrow/DEV-A-TRUTH.jsonl",
        "escrow_rows_sha256": truth_hash,
        "escrow_policy": "not read by model, tokenizer, feature, observer, or comparator stages; opened only after prediction commit",
        "all_request_ids_unique": len({row["request_id"] for row in public_rows}) == 32,
        "all_candidate_ids_unique": all(len({candidate["candidate_id"] for candidate in row["candidates"]}) == 36 for row in public_rows),
        "public_labels_exposed": False,
        "root_seed_sha256": hexdigest(ROOT_SEED),
        "request_derivation": "SHA256(ASCII FFGF1-P0-REQUEST-v01 || 0x00 || root_seed_raw || counter_u64_be)[0:16]",
    }
    manifest_hash = write_new(out_dir / "PILOT-POPULATION-MANIFEST.json", population)
    return {**population, "manifest_sha256": manifest_hash}


def load_jsonl(path: Path) -> list[dict[str, Any]]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]

