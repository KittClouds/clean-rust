"""Frozen R/Q/N scoring, request bindings, and public-only composition."""
from __future__ import annotations

import hashlib
import json
import time
from pathlib import Path
from typing import Any

import numpy as np

from policy_core import (Action, Binding, PublicWitness, compose_legacy, compose_typed,
                         goal_endpoint_lexical, public_text_relational)
from observer_inputs import feature_abi_hash


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
RUN_ID = "FF-GREENFIELD-I-RELATIONAL-ENGINE-20261204-01"
SOURCE_MAP = json.loads((CAMPAIGN_DIR / "SOURCE-MAP-v01.json").read_text(encoding="utf-8"))
FEATURE_ABI = feature_abi_hash(SOURCE_MAP)
OBSERVER_CONFIG = "FF53-V02-MOVING-HEAD-SCALER-FP32-TF32-OFF"
WITNESS_VERIFIER_SHA = hashlib.sha256(
    (CAMPAIGN_DIR / "src" / "engine_v01" / "runtime_scoring.py").read_bytes()).hexdigest()


def _ids(store: Any, menu: dict[str, Any], variant: str) -> list[int | None]:
    return [store.feature_id(candidate["feature_keys"][variant]) for candidate in menu["candidates"]]


def _contrast(current: list[float | None], alternate: list[float | None]) -> list[float | None]:
    return [None if left is None or right is None else float(left) - float(right)
            for left, right in zip(current, alternate)]


def _binding(menu: dict[str, Any]) -> Binding:
    return Binding(
        run_id=RUN_ID, request_id=menu["request_id"], state_revision=int(menu["state_revision"]),
        state_digest=menu["state_digest"], menu_id=menu["menu_id"], menu_digest=menu["menu_digest"],
        candidate_order=tuple(menu["candidate_order"]), observer_config=OBSERVER_CONFIG,
        feature_abi=FEATURE_ABI,
    )


def _action(index: int, menu: dict[str, Any]) -> Action:
    if index == len(menu["candidates"]):
        return Action.stop()
    return Action.candidate(menu["candidates"][index]["occurrence_id"])


def _local_witness(menu: dict[str, Any], binding: Binding) -> PublicWitness | None:
    """Prove only Current==Goal or no local edge in a complete public menu."""
    common = dict(
        request_id=binding.request_id, state_revision=binding.state_revision,
        state_digest=binding.state_digest, menu_id=binding.menu_id, menu_digest=binding.menu_digest,
        public_digest=binding.state_digest, verifier_sha256=WITNESS_VERIFIER_SHA, verified=True,
    )
    if menu["current"] == menu["goal"]:
        return PublicWitness("GOAL_REACHED", **common)
    if not menu["inventory_complete"]:
        return None
    from policy_core import parse_fact
    try:
        edges = [parse_fact(candidate["fact"]) for candidate in menu["candidates"]]
    except Exception:
        return PublicWitness("UNKNOWN", **{**common, "verified": False}, reason="PUBLIC_FACT_PARSE_FAILURE")
    if any(edge is None for edge in edges):
        return PublicWitness("UNKNOWN", **{**common, "verified": False}, reason="PUBLIC_FACT_PARSE_FAILURE")
    if not any(edge[0] == menu["current"][6:] for edge in edges if edge is not None):
        return PublicWitness("NO_APPLICABLE_CONTINUATION", **common)
    return None


def _independent_score_ids(feature_ids: list[int | None], runtime: dict[str, Any], store: Any) -> list[float | None]:
    torch = runtime["torch"]
    block = np.zeros((64, 1536), np.float32)
    for slot, feature_id in enumerate(feature_ids):
        if feature_id is not None:
            raw = store.data[feature_id]
            block[slot] = (raw - runtime["mean"]) / runtime["std"]
    with torch.inference_mode():
        values = runtime["head"](torch.as_tensor(block, device="cuda")).cpu().numpy()[:len(feature_ids)]
    return [None if feature_id is None else float(value)
            for feature_id, value in zip(feature_ids, values)]


def _as_native_menu(menu: dict[str, Any], store: Any) -> dict[str, Any]:
    candidates = []
    for candidate in menu["candidates"]:
        candidates.append({
            "base_feature_id": store.feature_id(candidate["feature_keys"]["base"]),
            "q_alternate_feature_id": store.feature_id(candidate["feature_keys"]["q_alt"]),
            "n_current_feature_id": store.feature_id(candidate["feature_keys"]["n_current_u0"]),
            "n_alternate_feature_id": store.feature_id(candidate["feature_keys"]["n_alt_u0"]),
            "incidence_eligible": candidate["incidence_eligible"],
        })
    return {
        "domain": "PUBLIC_DEVELOPMENT_INPUT", "case_id": menu["request_id"],
        "family_id": menu["request_id"], "surface": menu["surface_arm"], "condition": "PUBLIC",
        "current": menu["current"], "neutral_goal": menu["neutral_goal_u0"],
        "candidates": candidates,
    }


def score_menu(menu: dict[str, Any], packets: dict[str, dict[str, str]], runtime: dict[str, Any],
               store: Any, *, parity_check: bool = False) -> dict[str, Any]:
    total_started = time.perf_counter()
    extraction_before = store.extract_seconds
    store.ensure_menu(menu, packets)
    feature_materialization_seconds = store.extract_seconds - extraction_before
    scoring_started = time.perf_counter()
    engine = runtime["engine"]
    engine.raw = store.data
    native_menu = _as_native_menu(menu, store)
    started = time.perf_counter()
    native = engine.evaluate_menu(native_menu)
    store.head_calls += 4
    store.head_rows += 4 * 64
    n_current_u1 = engine.score_ids(_ids(store, menu, "n_current_u1"))
    n_alternate_u1 = engine.score_ids(_ids(store, menu, "n_alt_u1"))
    store.head_calls += 2
    store.head_rows += 2 * 64
    n_contrasts_u1 = _contrast(n_current_u1, n_alternate_u1)
    n_u1_index = runtime["contrast_choose"](n_contrasts_u1)

    raw_scores = native["scores"][:-1]
    stop_score = native["scores"][-1]
    incidence = [candidate["incidence_eligible"] for candidate in menu["candidates"]]
    masked_values = [score if eligible else float("-inf") for score, eligible in zip(raw_scores, incidence)]
    masked_values.append(stop_score)
    r_mask_index = int(np.argmax(np.asarray(masked_values, dtype=np.float32)))
    q_index = int(native["choices"]["Q"])
    n_u0_index = int(native["choices"]["N"])
    r_index = int(native["choices"]["R"])

    binding = _binding(menu)
    q_action = _action(q_index, menu)
    n_u0_action = _action(n_u0_index, menu)
    legacy = compose_legacy(q_action, n_u0_action, binding)
    typed = compose_typed(q_action, n_u0_action, binding, binding, None)
    witness = _local_witness(menu, binding)
    typed_witness = compose_typed(q_action, n_u0_action, binding, binding, witness)
    public_view = {"current": menu["current"], "goal": menu["goal"],
                   "inventory_complete": bool(menu["inventory_complete"]),
                   "candidates": [{"occurrence_id": candidate["occurrence_id"],
                                   "fact": candidate["fact"]} for candidate in menu["candidates"]]}
    public_bfs = public_text_relational(public_view)
    goal_lexical = goal_endpoint_lexical(public_view)

    score_vectors = {
        "base": native["scores"][:-1], "q_alt": native["q_alternate_scores"],
        "n_current_u0": native["n_current_scores"], "n_alt_u0": native["n_alternate_scores"],
        "n_current_u1": n_current_u1, "n_alt_u1": n_alternate_u1,
    }
    parity_result = None
    if parity_check:
        refs = {name: _independent_score_ids(_ids(store, menu, name), runtime, store)
                for name in score_vectors}
        store.head_calls += len(refs)
        store.head_rows += len(refs) * 64
        for name, actual in score_vectors.items():
            expected = refs[name]
            if len(actual) != len(expected) or any(
                    left is None and right is not None or left is not None and right is None
                    or left is not None and np.float32(left).tobytes() != np.float32(right).tobytes()
                    for left, right in zip(actual, expected)):
                raise RuntimeError("NATIVE_SELECTOR_SCORE_PARITY:" + name)
        q_ref = runtime["contrast_choose"](_contrast(refs["base"][:-1], refs["q_alt"]))
        n0_ref = runtime["contrast_choose"](_contrast(refs["n_current_u0"], refs["n_alt_u0"]))
        n1_ref = runtime["contrast_choose"](_contrast(refs["n_current_u1"], refs["n_alt_u1"]))
        r_ref = int(np.argmax(np.asarray(refs["base"] + [runtime["stop"]], dtype=np.float32)))
        r_mask_values = [score if eligible else float("-inf")
                         for score, eligible in zip(refs["base"], incidence)] + [runtime["stop"]]
        r_mask_ref = int(np.argmax(np.asarray(r_mask_values, dtype=np.float32)))
        if (r_ref, q_ref, n0_ref, n1_ref, r_mask_ref) != (r_index, q_index, n_u0_index, n_u1_index, r_mask_index):
            raise RuntimeError("NATIVE_ACTION_PARITY")
        parity_result = {"scores_exact": True, "actions_exact": True, "independent_head_rows": len(refs) * 64}

    if store.head_rows > 4_194_304:
        raise RuntimeError("HEAD_SCORING_ROW_CAP_EXCEEDED")

    store.head_seconds += time.perf_counter() - started
    def index_action(index: int) -> dict[str, Any]:
        action = _action(index, menu)
        return {"kind": action.kind, "occurrence_id": action.occurrence_id, "reason": action.reason}

    def structured_action(action: Action) -> dict[str, Any]:
        return {"kind": action.kind, "occurrence_id": action.occurrence_id, "reason": action.reason}

    return {
        "request_id": menu["request_id"], "state_revision": menu["state_revision"],
        "state_digest": menu["state_digest"], "menu_id": menu["menu_id"],
        "menu_digest": menu["menu_digest"], "candidate_order": menu["candidate_order"],
        "candidate_count": len(menu["candidates"]), "inventory_complete": menu["inventory_complete"],
        "current": menu["current"], "goal": menu["goal"], "surface_arm": menu["surface_arm"],
        "question": menu["question"],
        "candidate_universe_id": menu.get("candidate_universe_id"),
        "candidate_indices": [candidate["occurrence_index"] for candidate in menu["candidates"]],
        "candidate_facts": [candidate["fact"] for candidate in menu["candidates"]],
        "feature_materialization_seconds": feature_materialization_seconds,
        "observer_scoring_seconds": time.perf_counter() - scoring_started,
        "total_function_seconds_including_parity": time.perf_counter() - total_started,
        "neutral_goal_u0": menu["neutral_goal_u0"], "neutral_goal_u1": menu["neutral_goal_u1"],
        "feature_keys": {key: [candidate["feature_keys"][key] for candidate in menu["candidates"]]
                         for key in ("base", "q_alt", "n_current_u0", "n_alt_u0", "n_current_u1", "n_alt_u1")},
        "scores": native["scores"], "q_alternate_scores": native["q_alternate_scores"],
        "q_contrasts": native["q_contrasts"], "n_current_scores_u0": native["n_current_scores"],
        "n_alternate_scores_u0": native["n_alternate_scores"], "n_contrasts_u0": native["n_contrasts"],
        "n_current_scores_u1": n_current_u1, "n_alternate_scores_u1": n_alternate_u1,
        "n_contrasts_u1": n_contrasts_u1,
        "incidence_eligible": incidence,
        "choices": {"R_NATIVE": r_index, "R_INCIDENCE_MASKED": r_mask_index,
                    "Q_NATIVE": q_index, "N_PUBLIC_U0": n_u0_index, "N_PUBLIC_U1": n_u1_index},
        "actions": {"R_NATIVE": index_action(r_index), "R_INCIDENCE_MASKED": index_action(r_mask_index),
                    "Q_NATIVE": index_action(q_index), "N_PUBLIC_U0": index_action(n_u0_index),
                    "N_PUBLIC_U1": index_action(n_u1_index), "C0_LEGACY": structured_action(legacy),
                    "C0_TYPED": structured_action(typed),
                    "C0_TYPED_WITNESS": structured_action(typed_witness),
                    "PUBLIC_TEXT_BFS": structured_action(public_bfs),
                    "GOAL_ENDPOINT_LEXICAL": structured_action(goal_lexical)},
        "witness": None if witness is None else {
            "status": witness.status, "verified": witness.verified, "reason": witness.reason,
            "request_id": witness.request_id, "state_revision": witness.state_revision,
            "state_digest": witness.state_digest, "menu_id": witness.menu_id,
            "menu_digest": witness.menu_digest, "public_digest": witness.public_digest,
            "contradiction": witness.contradiction, "verifier_sha256": witness.verifier_sha256,
        },
        "parity": parity_result,
    }
