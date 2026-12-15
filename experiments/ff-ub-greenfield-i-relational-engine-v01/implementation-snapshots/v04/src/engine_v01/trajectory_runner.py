"""Independent, unspliced public-input trajectories for Greenfield I."""
from __future__ import annotations

import copy
import re
from typing import Any

from observer_inputs import build_menu_specs, feature_abi_hash
from policy_core import parse_fact, public_text_relational
from runtime_scoring import score_menu


_QUESTION = re.compile(r"Which premise gives the immediate container of Entity([0-9]+)\? The goal is Entity([0-9]+)\.")
_POLICIES = ("R_NATIVE", "Q_NATIVE", "N_PUBLIC_U0", "C0_LEGACY", "C0_TYPED")


def public_state_at(public: dict[str, Any], current: str, revision: int) -> dict[str, Any]:
    result = copy.deepcopy(public)
    if not re.fullmatch(r"Entity[0-9]+", current):
        raise ValueError("INVALID_ROLLOUT_CURRENT")
    result["current"] = current
    result["state_revision"] = revision
    result["question"] = f"Which premise gives the immediate container of {current}? The goal is {result['goal']}."
    if _QUESTION.fullmatch(result["question"]) is None:
        raise ValueError("ROLLOUT_QUESTION_ABI")
    for candidate in result["candidates"]:
        candidate["question"] = result["question"]
        candidate["text"] = "Premise: " + candidate["fact"] + "\nQuestion: " + result["question"]
    return result


def _menu_for(public: dict[str, Any], selection: dict[str, Any], abi: str) -> tuple[dict[str, Any], dict[str, dict[str, str]]]:
    menus, packets = build_menu_specs(public, selection, abi, sizes=(36,))
    menu = menus[0]
    menu["surface_arm"] = "ROLLOUT_BASE_MIXED"
    return menu, packets


def _applicable(public: dict[str, Any], current: str) -> bool:
    for candidate in public["candidates"]:
        edge = parse_fact(candidate["fact"])
        if edge is None:
            raise ValueError("ROLLOUT_PUBLIC_FACT_PARSE")
        if edge[0] == current[6:]:
            return True
    return False


def run_trajectories(roots: dict[str, list[dict[str, Any]]], selected_ids: dict[str, list[str]],
                     selection: dict[str, Any], source_map: dict[str, Any], runtime: dict[str, Any],
                     store: Any, initial_records: list[dict[str, Any]], *, max_decisions: int = 8
                     ) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    abi = feature_abi_hash(source_map)
    initial_index = {
        (record["request_id"], record["state_digest"], record["menu_id"]): record
        for record in initial_records if record["surface_arm"] == "BASE_MIXED" and record["candidate_count"] == 36
    }
    decision_cache: dict[tuple[str, str, str], dict[str, Any]] = dict(initial_index)
    used_decisions: dict[tuple[str, str, str], dict[str, Any]] = {}
    trajectories: list[dict[str, Any]] = []
    for root in ("DEV-A", "DEV-B"):
        by_id = {row["request_id"]: row for row in roots[root]}
        for request_id in selected_ids[root]:
            if request_id not in by_id:
                raise ValueError("ROLLOUT_START_NOT_IN_PUBLIC_ROOT")
            original = by_id[request_id]
            for policy in _POLICIES:
                current = original["current"]
                revision = int(original["state_revision"])
                visited = [current]
                steps: list[dict[str, Any]] = []
                terminal = "DECISION_CAP"
                for decision in range(max_decisions):
                    public = public_state_at(original, current, revision)
                    if current == public["goal"]:
                        terminal = "COMPLETE"
                        steps.append({"decision_index": decision, "state_revision": revision,
                                      "current": current, "outcome": "PUBLIC_GOAL_REACHED"})
                        break
                    menu, packets = _menu_for(public, selection, abi)
                    key = (menu["request_id"], menu["state_digest"], menu["menu_id"])
                    result = decision_cache.get(key)
                    if result is None:
                        store.ensure_menu(menu, packets)
                        result = score_menu(menu, packets, runtime, store)
                        decision_cache[key] = result
                    used_decisions[key] = result
                    action = result["actions"][policy]
                    step = {
                        "decision_index": decision, "state_revision": revision,
                        "state_digest": menu["state_digest"], "menu_id": menu["menu_id"],
                        "menu_digest": menu["menu_digest"], "current": current,
                        "decision_ref": {"request_id": menu["request_id"],
                                         "state_digest": menu["state_digest"], "menu_id": menu["menu_id"]},
                        "action": action, "surface_arm": "ROLLOUT_BASE_MIXED",
                    }
                    steps.append(step)
                    if action["kind"] == "STOP":
                        terminal = "BLOCKED_PUBLIC_NO_LOCAL_EDGE" if not _applicable(public, current) else "STOP_WITH_PUBLIC_CONTINUATION"
                        break
                    if action["kind"] != "CONTINUE_CANDIDATE":
                        terminal = action["kind"] if action["kind"] in ("COMPLETE", "BLOCKED") else "UNKNOWN"
                        step["unknown_reason"] = action.get("reason")
                        break
                    candidate = next((item for item in public["candidates"]
                                      if item["occurrence_id"] == action["occurrence_id"]), None)
                    if candidate is None:
                        terminal = "ACTION_IDENTITY_NOT_IN_PUBLIC_MENU"
                        break
                    edge = parse_fact(candidate["fact"])
                    if edge is None:
                        terminal = "PUBLIC_FACT_PARSE_FAILURE"
                        break
                    child, parent = "Entity" + edge[0], "Entity" + edge[1]
                    if child != current:
                        terminal = "REJECTED_NOT_APPLICABLE"
                        step["environment_result"] = terminal
                        break
                    if parent in visited:
                        terminal = "REJECTED_CYCLE"
                        step["environment_result"] = terminal
                        break
                    step["environment_result"] = "TRANSITIONED"
                    step["selected_occurrence_id"] = action["occurrence_id"]
                    step["next_current"] = parent
                    current = parent
                    revision += 1
                    visited.append(current)
                trajectories.append({
                    "request_id": request_id, "policy": policy, "initial_current": original["current"],
                    "goal": original["goal"], "visited_public": visited,
                    "decision_count": sum("action" in step for step in steps),
                    "terminal_runtime": terminal, "steps": steps,
                    "max_decisions": max_decisions, "unspliced": True,
                })
    return trajectories, list(used_decisions.values())

