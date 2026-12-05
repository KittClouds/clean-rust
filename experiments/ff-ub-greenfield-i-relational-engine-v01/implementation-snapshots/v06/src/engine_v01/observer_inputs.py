"""Label-blind construction of frozen observer feature surfaces."""
from __future__ import annotations

import hashlib
import json
import re
from typing import Any

from policy_core import public_state_digest

_QUESTION = re.compile(
    r"Which premise gives the immediate container of (Entity[0-9]+)\? The goal is (Entity[0-9]+)\."
)
_ENTITY = re.compile(r"Entity([0-9]+)")
_FORMS = ("original", "contains", "passive")


def canonical(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False).encode("utf-8")


def digest(raw: bytes) -> bytes:
    return hashlib.sha256(raw).digest()


def digest_hex(raw: bytes) -> str:
    return hashlib.sha256(raw).hexdigest()


def feature_abi_hash(source_map: dict[str, Any]) -> str:
    bound = {
        "model_and_tokenizer": source_map["model_and_tokenizer"],
        "runtime_versions": source_map["runtime_versions"],
        "feature_abi": source_map["feature_abi"],
    }
    return digest_hex(canonical(bound))


def _feature_key(text: str, abi_hash: str) -> str:
    return digest_hex(b"FFG1-FEATURE-KEY-v01\0" + bytes.fromhex(abi_hash) + text.encode("utf-8"))


def _packet(fact: str, question: str) -> dict[str, str]:
    return {"fact": fact, "question": question, "text": "Premise: " + fact + "\nQuestion: " + question}


def _question_replace_subject(question: str, subject: str) -> str:
    match = _QUESTION.fullmatch(question)
    if match is None:
        raise ValueError("QUESTION_ABI")
    return f"Which premise gives the immediate container of {subject}? The goal is {match.group(2)}."


def _question_replace_goal(question: str, goal_alias: int) -> str:
    match = _QUESTION.fullmatch(question)
    if match is None:
        raise ValueError("QUESTION_ABI")
    return f"Which premise gives the immediate container of {match.group(1)}? The goal is Entity{goal_alias}."


def _choose_neutral(request_id: str, key: bytes, occupied: set[int], selection: dict[str, Any]) -> int:
    reserved = {0, 1}
    reserved.update(int(value) for value in selection["currents"])
    reserved.update(int(value) for value in selection["neighbors"])
    choices = tuple(range(2, 128))
    start = int.from_bytes(digest(b"FFG1-N-PUBLIC-v01\0" + bytes.fromhex(request_id) + key)[:8], "big") % len(choices)
    for offset in range(len(choices)):
        candidate = choices[(start + offset) % len(choices)]
        if candidate not in occupied and candidate not in reserved:
            return candidate
    raise ValueError("NEUTRAL_ALIAS_EXHAUSTED")


def _alias_occupancy(candidates: list[dict[str, Any]]) -> set[int]:
    return {int(value) for candidate in candidates for value in _ENTITY.findall(candidate["fact"])}


def _alternate_packet(candidate: dict[str, Any], current: str) -> dict[str, str] | None:
    entities = _ENTITY.findall(candidate["fact"])
    if len(entities) != 2 or entities[0] == entities[1]:
        raise ValueError("TWO_DISTINCT_ENTITY_ABI")
    if current not in entities:
        return None
    other = entities[1] if entities[0] == current else entities[0]
    return _packet(candidate["fact"], _question_replace_subject(candidate["question"], "Entity" + other))


def _menu_identity(request_id: str, candidate_ids: list[str]) -> tuple[str, str]:
    menu_digest = digest_hex(canonical(candidate_ids))
    menu_id = digest_hex(
        b"FFG1-MENU-v01\0" + bytes.fromhex(request_id) + len(candidate_ids).to_bytes(2, "big")
        + bytes.fromhex(menu_digest)
    )[:32]
    return menu_id, menu_digest


def build_menu_specs(public: dict[str, Any], selection: dict[str, Any], abi_hash: str,
                     *, sizes: tuple[int, ...] = (12, 24, 36)) -> tuple[list[dict[str, Any]], dict[str, dict[str, str]]]:
    """Create nested public menus and their six feature variants without truth access."""
    full = public["candidates"]
    request_id = public["request_id"]
    current = public["current"]
    all_occupied = _alias_occupancy(full) | {int(value) for value in _ENTITY.findall(public["question"])}
    universe_digest = digest_hex(canonical([candidate["occurrence_id"] for candidate in full]))
    u0 = _choose_neutral(request_id, b"U0\0" + bytes.fromhex(universe_digest), all_occupied, selection)
    specs: list[dict[str, Any]] = []
    feature_texts: dict[str, dict[str, str]] = {}

    for size in sizes:
        visible = full[:size]
        order = [candidate["occurrence_id"] for candidate in visible]
        menu_id, menu_digest = _menu_identity(request_id, order)
        occupied = _alias_occupancy(visible) | {int(value) for value in _ENTITY.findall(public["question"])}
        u1 = _choose_neutral(request_id, b"U1\0" + bytes.fromhex(menu_digest), occupied, selection)
        compiled = []
        for candidate in visible:
            base = {"fact": candidate["fact"], "question": candidate["question"], "text": candidate["text"]}
            alternate = _alternate_packet(candidate, current)
            n0 = _packet(candidate["fact"], _question_replace_goal(candidate["question"], u0))
            n1 = _packet(candidate["fact"], _question_replace_goal(candidate["question"], u1))
            q0 = None if alternate is None else _packet(
                candidate["fact"], _question_replace_goal(alternate["question"], u0)
            )
            q1 = None if alternate is None else _packet(
                candidate["fact"], _question_replace_goal(alternate["question"], u1)
            )
            packets = {"base": base, "q_alt": alternate, "n_current_u0": n0,
                       "n_alt_u0": q0, "n_current_u1": n1, "n_alt_u1": q1}
            keys: dict[str, str | None] = {}
            for variant, packet in packets.items():
                if packet is None:
                    keys[variant] = None
                    continue
                feature_key = _feature_key(packet["text"], abi_hash)
                keys[variant] = feature_key
                feature_texts.setdefault(feature_key, packet)
            compiled.append({
                "occurrence_id": candidate["occurrence_id"],
                "occurrence_index": candidate["occurrence_index"],
                "fact": candidate["fact"],
                "incidence_eligible": alternate is not None,
                "feature_keys": keys,
            })
        specs.append({
            "request_id": request_id,
            "state_revision": int(public["state_revision"]),
            "state_digest": public_state_digest(public),
            "candidate_universe_id": public["candidate_universe_id"],
            "current": current,
            "goal": public["goal"],
            "question": public["question"],
            "menu_id": menu_id,
            "menu_digest": menu_digest,
            "candidate_order": order,
            "candidate_count": size,
            "inventory_complete": bool(public["inventory_complete"] and size == len(full)),
            "neutral_goal_u0": u0,
            "neutral_goal_u1": u1,
            "surface": "MIXED_REGISTERED_FORMS",
            "condition": "PUBLIC",
            "candidates": compiled,
        })
    return specs, feature_texts


def transform_form(packet: dict[str, str], form: str) -> dict[str, str]:
    """Render the same ordered relation in one registered voice."""
    if form not in _FORMS:
        raise ValueError("UNKNOWN_PREDICATE_FORM")
    values = _ENTITY.findall(packet["fact"])
    if len(values) != 2:
        raise ValueError("TWO_ENTITY_FACT_ABI")
    # Recover child/container from the exact native surface, preserving direction.
    fact = packet["fact"]
    if " is immediately inside " in fact:
        child, parent = values
    elif " immediately contains " in fact:
        parent, child = values
    elif " is immediately contained by " in fact:
        child, parent = values
    else:
        raise ValueError("UNREGISTERED_PREDICATE")
    c, p = int(child), int(parent)
    if form == "original":
        new_fact = f"Entity{c} is immediately inside Entity{p}."
    elif form == "contains":
        new_fact = f"Entity{p} immediately contains Entity{c}."
    else:
        new_fact = f"Entity{c} is immediately contained by Entity{p}."
    return _packet(new_fact, packet["question"])
