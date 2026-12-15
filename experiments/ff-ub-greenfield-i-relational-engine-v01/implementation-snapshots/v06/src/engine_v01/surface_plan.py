"""Frozen public-only surface variants for Greenfield I."""
from __future__ import annotations

import copy
import hashlib
from typing import Any

from observer_inputs import build_menu_specs, canonical, digest_hex, feature_abi_hash, transform_form


FORMS = ("original", "contains", "passive")
SIZES = (12, 24, 36)


def _entity_map(request_id: str) -> dict[int, int]:
    seed = bytes.fromhex(request_id)
    order = sorted(range(128), key=lambda value: hashlib.sha256(
        b"FFG1-IDENTITY-PERMUTATION-v01\0" + seed + value.to_bytes(2, "big")).digest())
    shift = 1 + int.from_bytes(hashlib.sha256(b"FFG1-IDENTITY-SHIFT-v01\0" + seed).digest()[:2], "big") % 127
    return {order[index]: order[(index + shift) % 128] for index in range(128)}


def _replace_aliases(text: str, mapping: dict[int, int]) -> str:
    import re
    return re.sub(r"Entity([0-9]+)", lambda match: f"Entity{mapping[int(match.group(1))]}", text)


def identity_substitution(public: dict[str, Any], selection: dict[str, Any]) -> tuple[dict[str, Any], dict[str, Any]]:
    """Apply a request-specific bijection to every visible entity surface."""
    result = copy.deepcopy(public)
    mapping = _entity_map(public["request_id"])
    result["current"] = _replace_aliases(public["current"], mapping)
    result["goal"] = _replace_aliases(public["goal"], mapping)
    result["question"] = _replace_aliases(public["question"], mapping)
    for candidate in result["candidates"]:
        candidate["fact"] = _replace_aliases(candidate["fact"], mapping)
        candidate["question"] = _replace_aliases(candidate["question"], mapping)
        candidate["text"] = "Premise: " + candidate["fact"] + "\nQuestion: " + candidate["question"]
    selected = copy.deepcopy(selection)
    for field in ("currents", "neighbors", "background_aliases"):
        if field in selected:
            selected[field] = [mapping[int(value)] for value in selected[field]]
    return result, selected


def predicate_form(public: dict[str, Any], form: str) -> dict[str, Any]:
    if form not in FORMS:
        raise ValueError("UNKNOWN_PREDICATE_FORM")
    result = copy.deepcopy(public)
    for candidate in result["candidates"]:
        packet = transform_form({"fact": candidate["fact"], "question": candidate["question"],
                                 "text": candidate["text"]}, form)
        candidate["fact"] = packet["fact"]
        candidate["text"] = packet["text"]
    return result


def permuted_order(public: dict[str, Any]) -> dict[str, Any]:
    result = copy.deepcopy(public)
    request = bytes.fromhex(public["request_id"])
    result["candidates"].sort(key=lambda item: hashlib.sha256(
        b"FFG1-CANDIDATE-PERMUTATION-v01\0" + request + bytes.fromhex(item["occurrence_id"])).digest())
    if [item["occurrence_id"] for item in result["candidates"]] == [
            item["occurrence_id"] for item in public["candidates"]]:
        result["candidates"].reverse()
    return result


def duplicate_occurrence(public: dict[str, Any]) -> dict[str, Any]:
    """Add one same-text occurrence with a distinct action identity."""
    result = copy.deepcopy(public)
    source = min(result["candidates"], key=lambda item: hashlib.sha256(
        b"FFG1-DUPLICATE-SOURCE-v01\0" + bytes.fromhex(public["request_id"])
        + bytes.fromhex(item["occurrence_id"])).digest())
    duplicate = copy.deepcopy(source)
    duplicate["occurrence_index"] = len(result["candidates"])
    duplicate["occurrence_id"] = hashlib.sha256(
        b"FFG1-DUPLICATE-OCCURRENCE-v01\0" + bytes.fromhex(public["request_id"])
        + bytes.fromhex(source["occurrence_id"])).digest()[:16].hex()
    if any(item["occurrence_id"] == duplicate["occurrence_id"] for item in result["candidates"]):
        raise ValueError("DUPLICATE_ID_COLLISION")
    result["candidates"].append(duplicate)
    result["candidate_universe_id"] = digest_hex(canonical(
        [item["occurrence_id"] for item in result["candidates"]]))
    return result


def build_state_views(public: dict[str, Any], selection: dict[str, Any], abi_hash: str
                      ) -> tuple[list[dict[str, Any]], dict[str, dict[str, str]]]:
    """Build one-factor stress views; no truth, root, cell, or family input."""
    views: list[dict[str, Any]] = []
    all_texts: dict[str, dict[str, str]] = {}

    def append_views(row: dict[str, Any], arm: str, row_selection: dict[str, Any], sizes: tuple[int, ...]) -> None:
        specs, texts = build_menu_specs(row, row_selection, abi_hash, sizes=sizes)
        for menu in specs:
            menu["surface_arm"] = arm
            views.append(menu)
        for key, packet in texts.items():
            prior = all_texts.get(key)
            if prior is not None and prior != packet:
                raise ValueError("FEATURE_KEY_COLLISION")
            all_texts[key] = packet

    append_views(public, "BASE_MIXED", selection, SIZES)
    append_views(permuted_order(public), "PERMUTED_MIXED", selection, (36,))
    substituted, selected = identity_substitution(public, selection)
    append_views(substituted, "IDENTITY_SUBSTITUTED_MIXED", selected, (36,))
    for form in FORMS:
        append_views(predicate_form(public, form), "FORM_" + form.upper(), selection, (36,))
    append_views(duplicate_occurrence(public), "DUPLICATE_OCCURRENCE", selection, (37,))
    return views, all_texts


def plan_summary(views: list[dict[str, Any]], feature_texts: dict[str, Any]) -> dict[str, Any]:
    menus_by_arm: dict[str, int] = {}
    score_rows = 0
    for menu in views:
        arm = menu["surface_arm"]
        menus_by_arm[arm] = menus_by_arm.get(arm, 0) + 1
        count = len(menu["candidates"])
        # R, Q, and incidence-mask share raw scores; each N alias scores current/alternate.
        score_rows += count * 6
    return {
        "views": len(views),
        "views_by_arm": dict(sorted(menus_by_arm.items())),
        "unique_feature_rows": len(feature_texts),
        "head_scoring_rows": score_rows,
        "max_menu_candidates": max(len(menu["candidates"]) for menu in views),
        "all_menus_bound": all(len(menu["candidate_order"]) == len(menu["candidates"]) for menu in views),
    }
