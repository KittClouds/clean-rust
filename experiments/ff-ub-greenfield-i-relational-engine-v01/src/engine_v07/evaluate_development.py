"""Postcommit evaluator for explicitly nonblind Greenfield I development data.

This module is intentionally separate from runtime prediction. It refuses to
read fresh truth until the prediction commit and independent public audit pass.
No historical oracle path is referenced here.
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import statistics
from collections import Counter, defaultdict, deque
from pathlib import Path
from typing import Any


CAMPAIGN_DIR = Path(__file__).resolve().parents[2]
RUN_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01")
POPULATION_DIR = Path("D:/phoenix-target-overgraph/ff-greenfield-i-target/population-v02")
ATTEMPT_RETRY = os.environ.get("GREENFIELD_ATTEMPT_RETRY", "01")
if len(ATTEMPT_RETRY) != 2 or not ATTEMPT_RETRY.isdecimal() or int(ATTEMPT_RETRY) < 1:
    raise ValueError("INVALID_GREENFIELD_ATTEMPT_RETRY")
ATTEMPT_DIR = RUN_DIR / f"attempt-07-r{ATTEMPT_RETRY}"
COMMIT_PATH = ATTEMPT_DIR / "PREDICTION-COMMIT-DEV-AB-v01.json"
AUDIT_PATH = ATTEMPT_DIR / f"PREDICTION-AUDIT-DEV-AB-v07-r{ATTEMPT_RETRY}.json"
OUTPUT_PATH = ATTEMPT_DIR / f"DEVELOPMENT-EVALUATION-DEV-AB-v07-r{ATTEMPT_RETRY}.json"
FAMILY_PATH = ATTEMPT_DIR / f"FAMILY-ERROR-ANATOMY-DEV-AB-v07-r{ATTEMPT_RETRY}.jsonl"
EXPOSURE_PATH = ATTEMPT_DIR / f"DEVELOPMENT-EXPOSURE-RECEIPT-v07-r{ATTEMPT_RETRY}.json"
TRUTH_EVENTS_PATH = ATTEMPT_DIR / f"TRUTH-ACCESS-EVENTS-DEV-AB-v07-r{ATTEMPT_RETRY}.jsonl"
STOP_PATH = ATTEMPT_DIR / f"DEVELOPMENT-EVALUATION-STOP-v07-r{ATTEMPT_RETRY}.json"
ROOTS = ("DEV-A", "DEV-B")
RQN = ("R_NATIVE", "Q_NATIVE", "N_PUBLIC_U0")
POLICIES = (
    "R_NATIVE", "R_INCIDENCE_MASKED", "Q_NATIVE", "N_PUBLIC_U0", "N_PUBLIC_U1",
    "C0_LEGACY", "C0_TYPED", "C0_TYPED_WITNESS", "PUBLIC_TEXT_BFS", "GOAL_ENDPOINT_LEXICAL",
)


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


def write_json(path: Path, value: Any) -> None:
    with path.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(value, stream, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False)
        stream.write("\n")


def write_jsonl(path: Path, values: list[dict[str, Any]]) -> None:
    with path.open("x", encoding="utf-8", newline="\n") as stream:
        for value in values:
            stream.write(json.dumps(value, ensure_ascii=False, sort_keys=True, allow_nan=False) + "\n")


def _safe_action(action: dict[str, Any]) -> tuple[str, str | None, str | None]:
    return action.get("kind", "INVALID"), action.get("occurrence_id"), action.get("reason")


def _duplicate_valid_id(request_id: str, public: dict[str, Any], valid_ids: set[str]) -> str | None:
    source = min(public["candidates"], key=lambda row: hashlib.sha256(
        b"FFG1-DUPLICATE-SOURCE-v01\0" + bytes.fromhex(request_id)
        + bytes.fromhex(row["occurrence_id"])).digest())
    duplicate_id = hashlib.sha256(
        b"FFG1-DUPLICATE-OCCURRENCE-v01\0" + bytes.fromhex(request_id)
        + bytes.fromhex(source["occurrence_id"])).digest()[:16].hex()
    return duplicate_id if source["occurrence_id"] in valid_ids else None


def _valid_visible_ids(record: dict[str, Any], truth: dict[str, Any], public: dict[str, Any]) -> set[str]:
    valid_ids = set(truth["valid_first_candidate_ids"])
    if record["surface_arm"] == "DUPLICATE_OCCURRENCE":
        duplicate_id = _duplicate_valid_id(record["request_id"], public, valid_ids)
        if duplicate_id is not None:
            valid_ids.add(duplicate_id)
    visible = set(record["candidate_order"])
    return valid_ids.intersection(visible)


def _decision_correct(action: dict[str, Any], terminal: str, valid_visible: set[str]) -> bool:
    kind, occurrence_id, _ = _safe_action(action)
    if kind == "CONTINUE_CANDIDATE":
        return occurrence_id in valid_visible
    if kind == "STOP":
        # STOP remains the historical no-continue sentinel. This is decision
        # alignment only; it is never reported as COMPLETE or BLOCKED evidence.
        return terminal in {"COMPLETE", "BLOCKED"}
    if kind == "COMPLETE":
        return terminal == "COMPLETE"
    if kind == "BLOCKED":
        return terminal == "BLOCKED"
    return False


def _policy_metrics(records: list[dict[str, Any]], truth_by_id: dict[str, dict[str, Any]],
                    public_by_id: dict[str, dict[str, Any]]) -> dict[str, Any]:
    counts = Counter()
    correct = Counter()
    terminal_counts: dict[str, Counter] = defaultdict(Counter)
    reason_counts: dict[str, Counter] = defaultdict(Counter)
    for record in records:
        truth = truth_by_id[record["request_id"]]
        valid = _valid_visible_ids(record, truth, public_by_id[record["request_id"]])
        terminal = truth["expected_terminal"]
        for policy in POLICIES:
            action = record["actions"][policy]
            kind, occurrence_id, _ = _safe_action(action)
            counts[policy] += 1
            terminal_counts[policy][kind] += 1
            if kind == "UNKNOWN":
                reason_counts[policy][str(action.get("reason") or "UNSPECIFIED")] += 1
            is_correct = _decision_correct(action, terminal, valid)
            correct[policy] += int(is_correct)
            if kind == "STOP" and terminal == "CONTINUE":
                counts[policy + ":false_stop"] += 1
            if kind == "CONTINUE_CANDIDATE":
                counts[policy + ":continue"] += 1
                if occurrence_id not in valid:
                    counts[policy + ":wrong_candidate"] += 1
                if terminal != "CONTINUE":
                    counts[policy + ":false_continue"] += 1
            if kind == "UNKNOWN":
                counts[policy + ":unknown"] += 1
    result = {}
    for policy in POLICIES:
        n = counts[policy]
        continues = counts[policy + ":continue"]
        result[policy] = {
            "rows": n, "decision_correct": correct[policy], "decision_accuracy": correct[policy] / n if n else None,
            "action_kinds": dict(sorted(terminal_counts[policy].items())),
            "unknown_reasons": dict(sorted(reason_counts[policy].items())),
            "false_stop": counts[policy + ":false_stop"],
            "false_stop_rate": counts[policy + ":false_stop"] / n if n else None,
            "false_continue": counts[policy + ":false_continue"],
            "wrong_candidate": counts[policy + ":wrong_candidate"],
            "wrong_candidate_rate_per_row": counts[policy + ":wrong_candidate"] / n if n else None,
            "candidate_coverage": continues, "candidate_coverage_rate": continues / n if n else None,
            "candidate_accuracy_when_selected":
                (continues - counts[policy + ":wrong_candidate"]) / continues if continues else None,
            "unknown": counts[policy + ":unknown"],
        }
    return result


def _rqn_atlas(records: list[dict[str, Any]], truth_by_id: dict[str, dict[str, Any]],
               public_by_id: dict[str, dict[str, Any]]) -> dict[str, Any]:
    patterns = Counter()
    pairwise = defaultdict(lambda: {"rows": 0, "action_disagreement": 0, "both_wrong": 0,
                                   "left_wrong_right_correct": 0, "left_correct_right_wrong": 0})
    best_correct = 0
    n = 0
    policy_correct = Counter()
    for record in records:
        if record["surface_arm"] != "BASE_MIXED" or record["candidate_count"] != 36:
            continue
        truth = truth_by_id[record["request_id"]]
        valid = _valid_visible_ids(record, truth, public_by_id[record["request_id"]])
        correct = {policy: _decision_correct(record["actions"][policy], truth["expected_terminal"], valid)
                   for policy in RQN}
        pattern = "".join("1" if correct[policy] else "0" for policy in RQN)
        patterns[pattern] += 1
        n += 1
        policy_correct.update({policy: int(value) for policy, value in correct.items()})
        best_correct += int(any(correct.values()))
        for index, left in enumerate(RQN):
            for right in RQN[index + 1:]:
                key = left + "__" + right
                item = pairwise[key]
                item["rows"] += 1
                left_action = _safe_action(record["actions"][left])
                right_action = _safe_action(record["actions"][right])
                item["action_disagreement"] += int(left_action != right_action)
                item["both_wrong"] += int(not correct[left] and not correct[right])
                item["left_wrong_right_correct"] += int(not correct[left] and correct[right])
                item["left_correct_right_wrong"] += int(correct[left] and not correct[right])
    expected_patterns = {f"{value:03b}" for value in range(8)}
    for pattern in expected_patterns:
        patterns.setdefault(pattern, 0)
    union = best_correct / n if n else None
    individual = {policy: policy_correct[policy] / n if n else None for policy in RQN}
    strongest = max((value for value in individual.values() if value is not None), default=None)
    return {
        "scope": "BASE_MIXED_36_ONE_PER_INITIAL_STATE",
        "rows": n, "joint_correctness_patterns_R_Q_N_U0": dict(sorted(patterns.items())),
        "individual_decision_accuracy": individual,
        "oracle_union_ceiling": union,
        "oracle_union_correct_rows": best_correct,
        "oracle_union_headroom_over_strongest": union - strongest if union is not None and strongest is not None else None,
        "oracle_union_limitation": "retrospective per-row choice among observed policies; not an implementable public router or rollout ceiling",
        "pairwise_action_disagreement_and_error_overlap": {
            key: {**value, "action_disagreement_rate": value["action_disagreement"] / value["rows"] if value["rows"] else None,
                  "both_wrong_rate": value["both_wrong"] / value["rows"] if value["rows"] else None}
            for key, value in sorted(pairwise.items())
        },
    }


def _privileged_graph_reference(records: list[dict[str, Any]], truth_by_id: dict[str, dict[str, Any]],
                                public_by_id: dict[str, dict[str, Any]]) -> dict[str, Any]:
    rows = 0
    correct = Counter()
    agreement_with_public_bfs = 0
    for record in records:
        if record["surface_arm"] != "BASE_MIXED" or record["candidate_count"] != 36:
            continue
        rows += 1
        truth = truth_by_id[record["request_id"]]
        valid = _valid_visible_ids(record, truth, public_by_id[record["request_id"]])
        terminal = truth["expected_terminal"]
        graph_action = ({"kind": "COMPLETE", "occurrence_id": None, "reason": None} if terminal == "COMPLETE" else
                        {"kind": "BLOCKED", "occurrence_id": None, "reason": None} if terminal == "BLOCKED" else
                        {"kind": "CONTINUE_CANDIDATE", "occurrence_id": min(valid), "reason": None})
        for policy in POLICIES:
            correct[policy] += int(_decision_correct(record["actions"][policy], terminal, valid))
        agreement_with_public_bfs += int(_safe_action(graph_action) == _safe_action(record["actions"]["PUBLIC_TEXT_BFS"]))
    return {
        "scope": "BASE_MIXED_36_ONE_PER_INITIAL_STATE",
        "rows": rows,
        "oracle_action_accuracy_by_policy": {policy: correct[policy] / rows if rows else None for policy in POLICIES},
        "public_bfs_exact_action_agreement_with_privileged_reference":
            agreement_with_public_bfs / rows if rows else None,
        "privilege": "reads fresh evaluator-only graph truth after prediction commit and independent public audit; analysis reference only, never runtime input",
    }


def _rank_metrics(records: list[dict[str, Any]], truth_by_id: dict[str, dict[str, Any]],
                  public_by_id: dict[str, dict[str, Any]]) -> dict[str, Any]:
    rows = Counter()
    rank_sums = Counter()
    rank_n = Counter()
    margin_sums = Counter()
    margin_n = Counter()
    for record in records:
        truth = truth_by_id[record["request_id"]]
        valid = _valid_visible_ids(record, truth, public_by_id[record["request_id"]])
        score_by_policy = {
            "R_NATIVE": record["scores"][:-1],
            "R_INCIDENCE_MASKED": [score if eligible else None for score, eligible in
                                   zip(record["scores"][:-1], record["incidence_eligible"])],
            "Q_NATIVE": record["q_contrasts"],
            "N_PUBLIC_U0": record["n_contrasts_u0"],
            "N_PUBLIC_U1": record["n_contrasts_u1"],
        }
        for policy, values in score_by_policy.items():
            finite = [(index, float(value)) for index, value in enumerate(values)
                      if value is not None and math.isfinite(float(value))]
            gold = [(index, value) for index, value in finite
                    if record["candidate_order"][index] in valid]
            if not gold:
                continue
            rows[policy] += 1
            best_gold = max(value for _, value in gold)
            rank = 1 + sum(value > best_gold for _, value in finite)
            rank_sums[policy] += rank
            rank_n[policy] += 1
            action = record["actions"][policy]
            index = record["choices"][policy]
            stop_value = float(record["scores"][-1]) if policy.startswith("R_") else 0.0
            selected_value = float(values[index]) if index < len(values) and values[index] is not None else stop_value
            margin_sums[policy] += selected_value - best_gold
            margin_n[policy] += 1
    return {policy: {"rows_with_visible_valid_action": rows[policy],
                     "mean_best_valid_candidate_rank": rank_sums[policy] / rank_n[policy] if rank_n[policy] else None,
                     "mean_selected_minus_best_valid_score": margin_sums[policy] / margin_n[policy] if margin_n[policy] else None}
            for policy in ("R_NATIVE", "R_INCIDENCE_MASKED", "Q_NATIVE", "N_PUBLIC_U0", "N_PUBLIC_U1")}


def _shortest_distances(edges: list[list[int]], goal: int) -> dict[int, int]:
    reverse: dict[int, list[int]] = defaultdict(list)
    for child, parent in edges:
        reverse[parent].append(child)
    distance = {goal: 0}
    queue = deque([goal])
    while queue:
        node = queue.popleft()
        for prior in reverse.get(node, ()):
            if prior not in distance:
                distance[prior] = distance[node] + 1
                queue.append(prior)
    return distance


def _trajectory_analysis(trajectories: list[dict[str, Any]], truth_by_id: dict[str, dict[str, Any]]) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    summary: dict[str, Counter] = defaultdict(Counter)
    first_errors: list[dict[str, Any]] = []
    for trajectory in trajectories:
        truth = truth_by_id[trajectory["request_id"]]
        aliases = {int(alias): int(node) for node, alias in truth["semantic_alias_map"].items()}
        candidate_semantics = {key: tuple(value) for key, value in truth["candidate_semantics"].items()}
        edge_list = [list(edge) for edge in truth["semantic_edges"]]
        current_node = int(truth["semantic_current"])
        goal_node = int(truth["semantic_goal"])
        distance = _shortest_distances(edge_list, goal_node)
        valid_by_node: dict[int, set[str]] = defaultdict(set)
        for occurrence_id, (child, parent) in candidate_semantics.items():
            if child in distance and parent in distance and distance[child] == distance[parent] + 1:
                valid_by_node[child].add(occurrence_id)
        original_to_alias = {int(node): int(alias) for node, alias in truth["semantic_alias_map"].items()}
        expected_start = f"Entity{original_to_alias[current_node]}"
        if trajectory["initial_current"] != expected_start:
            raise ValueError("TRAJECTORY_TRUTH_START_JOIN")
        reached = trajectory["initial_current"] == trajectory["goal"]
        visited_nodes = {current_node}
        first_divergence = None
        for step in trajectory["steps"]:
            if "action" not in step:
                continue
            action = step["action"]
            current_alias = int(step["current"][6:])
            if current_alias not in aliases:
                raise ValueError("TRAJECTORY_ALIAS_NOT_IN_TRUTH_MAP")
            current_node = aliases[current_alias]
            valid = valid_by_node[current_node]
            kind, occurrence_id, reason = _safe_action(action)
            item = summary[trajectory["policy"]]
            item["decision_rows"] += 1
            if kind == "STOP":
                item["stop_decisions"] += 1
                if valid:
                    item["false_stop_decisions"] += 1
                    if first_divergence is None:
                        first_divergence = {"decision_index": step["decision_index"], "kind": "FALSE_STOP",
                                            "action": action, "valid_candidate_count": len(valid)}
                continue
            if kind == "UNKNOWN":
                item["unknown_decisions"] += 1
                item["unknown_reason:" + str(reason)] += 1
                if first_divergence is None:
                    first_divergence = {"decision_index": step["decision_index"], "kind": "UNKNOWN",
                                        "reason": reason}
                continue
            if kind == "COMPLETE":
                if current_node == goal_node:
                    item["complete_at_goal"] += 1
                    reached = True
                else:
                    item["false_complete"] += 1
                    if first_divergence is None:
                        first_divergence = {"decision_index": step["decision_index"], "kind": "FALSE_COMPLETE"}
                continue
            if kind == "BLOCKED":
                outgoing = any(child == current_node for child, _ in candidate_semantics.values())
                item["blocked_claims"] += 1
                if not outgoing:
                    item["block_witness_matches_local_graph"] += 1
                else:
                    item["false_blocked"] += 1
                    if first_divergence is None:
                        first_divergence = {"decision_index": step["decision_index"], "kind": "FALSE_BLOCKED"}
                continue
            if kind != "CONTINUE_CANDIDATE" or occurrence_id not in candidate_semantics:
                item["invalid_action_identity"] += 1
                if first_divergence is None:
                    first_divergence = {"decision_index": step["decision_index"], "kind": "INVALID_ACTION_IDENTITY"}
                continue
            child, parent = candidate_semantics[occurrence_id]
            if occurrence_id in valid:
                item["valid_shortest_continuations"] += 1
            else:
                item["wrong_candidate_decisions"] += 1
                if first_divergence is None:
                    category = "NOT_APPLICABLE" if child != current_node else (
                        "CYCLE" if parent in visited_nodes else "NONSHORTEST_OR_DEADEND")
                    first_divergence = {"decision_index": step["decision_index"], "kind": category,
                                        "action_occurrence_id": occurrence_id}
            if child == current_node and step.get("environment_result") == "TRANSITIONED":
                visited_nodes.add(parent)
                if parent == goal_node:
                    reached = True
        terminal = trajectory["terminal_runtime"]
        item = summary[trajectory["policy"]]
        item["trajectories"] += 1
        item["reached_goal"] += int(reached)
        item["runtime_terminal:" + terminal] += 1
        item["decision_cap"] += int(terminal == "DECISION_CAP")
        item["cycle_rejected"] += int(terminal == "REJECTED_CYCLE")
        item["not_applicable_rejected"] += int(terminal == "REJECTED_NOT_APPLICABLE")
        if first_divergence is not None:
            item["trajectories_with_first_divergence"] += 1
        first_errors.append({"request_id": trajectory["request_id"], "family_id": truth["family_id"],
                             "policy": trajectory["policy"], "construction_cell": truth["construction_cell"],
                             "first_divergence": first_divergence, "reached_goal": reached,
                             "terminal_runtime": terminal, "decision_count": trajectory["decision_count"],
                             "unspliced": trajectory["unspliced"]})
    return {policy: dict(sorted(counts.items())) for policy, counts in sorted(summary.items())}, first_errors


def _aggregate_by(records: list[dict[str, Any]], truth_by_id: dict[str, dict[str, Any]],
                  public_by_id: dict[str, dict[str, Any]], key_fn) -> dict[str, Any]:
    groups: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for record in records:
        groups[str(key_fn(record, truth_by_id[record["request_id"]]))].append(record)
    return {key: {"rows": len(rows), "policies": _policy_metrics(rows, truth_by_id, public_by_id)}
            for key, rows in sorted(groups.items())}


def _family_rows(records: list[dict[str, Any]], truth_by_id: dict[str, dict[str, Any]],
                 public_by_id: dict[str, dict[str, Any]]) -> list[dict[str, Any]]:
    result = []
    for record in records:
        if record["surface_arm"] != "BASE_MIXED" or record["candidate_count"] != 36:
            continue
        truth = truth_by_id[record["request_id"]]
        valid = _valid_visible_ids(record, truth, public_by_id[record["request_id"]])
        policies = {}
        for policy in POLICIES:
            action = record["actions"][policy]
            kind, occurrence_id, reason = _safe_action(action)
            policies[policy] = {"action_kind": kind, "occurrence_id": occurrence_id, "reason": reason,
                                "decision_correct": _decision_correct(action, truth["expected_terminal"], valid),
                                "wrong_candidate": kind == "CONTINUE_CANDIDATE" and occurrence_id not in valid,
                                "false_stop": kind == "STOP" and truth["expected_terminal"] == "CONTINUE"}
        result.append({"request_id": record["request_id"], "family_id": truth["family_id"],
                       "root": truth["root"], "construction_cell": truth["construction_cell"],
                       "surface_arm": record["surface_arm"], "candidate_count": record["candidate_count"],
                       "valid_visible_candidate_count": len(valid), "policies": policies})
    return result


def _validate_and_open_truth() -> tuple[dict[str, Any], dict[str, Any], dict[str, Any], dict[str, Any]]:
    if not COMMIT_PATH.is_file() or not AUDIT_PATH.is_file():
        raise FileNotFoundError("PREDICTION_COMMIT_OR_PUBLIC_AUDIT_MISSING")
    commit = read_json(COMMIT_PATH)
    audit = read_json(AUDIT_PATH)
    if commit.get("status") != "COMMITTED_BEFORE_TRUTH_EVALUATION" or commit.get("truth_opened") is not False or \
            commit.get("dev_c_performance_opened") is not False:
        raise ValueError("PREDICTION_COMMIT_NOT_CLOSED_PRETRUTH")
    if audit.get("status") != "PASS_PUBLIC_COMMIT_REPLAY" or audit.get("truth_opened") is not False or \
            audit.get("dev_c_opened") is not False or audit.get("commit_sha256") != sha_file(COMMIT_PATH):
        raise ValueError("INDEPENDENT_PUBLIC_AUDIT_NOT_PASSING_FOR_COMMIT")
    audit_code = CAMPAIGN_DIR / "src" / "engine_v01" / "audit_commit.py"
    if audit.get("auditor_sha256") != sha_file(audit_code):
        raise ValueError("AUDITOR_IDENTITY_MISMATCH")
    source_manifest_path = CAMPAIGN_DIR / "ENGINEERING-SOURCE-MANIFEST-v07.json"
    source_manifest = read_json(source_manifest_path)
    if commit.get("source_manifest_sha256") != sha_file(source_manifest_path) or \
            commit.get("run_plan_sha256") != sha_file(RUN_DIR / "RUN-PLAN-v02.json"):
        raise ValueError("PRETRUTH_COMMIT_IDENTITY_MISMATCH")
    if audit.get("source_manifest_sha256") != sha_file(source_manifest_path):
        raise ValueError("AUDIT_SOURCE_MANIFEST_IDENTITY_MISMATCH")
    for item in source_manifest["sources"]:
        path = CAMPAIGN_DIR / Path(item["path"])
        if path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise ValueError("SEALED_SOURCE_IDENTITY_MISMATCH:" + item["path"])
    pop_manifest_path = POPULATION_DIR / "POPULATION-MANIFEST-v02.json"
    pop_manifest = read_json(pop_manifest_path)
    if commit.get("population_manifest_sha256") != sha_file(pop_manifest_path):
        raise ValueError("POPULATION_COMMIT_IDENTITY_MISMATCH")

    # This is the first evaluator access to fresh truth, after committed
    # predictions and independent public-only replay have both passed.
    with TRUTH_EVENTS_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        stream.write(json.dumps({"event": "PREDICTION_AND_AUDIT_GATE_PASS", "truth_opened": False,
                                 "commit_sha256": sha_file(COMMIT_PATH), "audit_sha256": sha_file(AUDIT_PATH)},
                                sort_keys=True) + "\n")
    truth_by_root: dict[str, dict[str, dict[str, Any]]] = {}
    truth_hashes: dict[str, dict[str, Any]] = {}
    for root in ROOTS:
        name = f"truth-evaluator-only/{root}.jsonl"
        item = pop_manifest["files"].get(name)
        path = POPULATION_DIR / Path(name)
        if item is None or path.stat().st_size != item["bytes"] or sha_file(path) != item["sha256"]:
            raise ValueError("FRESH_TRUTH_IDENTITY_MISMATCH:" + root)
        rows = read_jsonl(path)
        if len(rows) != 128 or len({row["request_id"] for row in rows}) != 128:
            raise ValueError("FRESH_TRUTH_ROOT_SHAPE:" + root)
        truth_by_root[root] = {row["request_id"]: row for row in rows}
        truth_hashes[root] = {"path": str(path), "bytes": item["bytes"], "sha256": item["sha256"],
                              "rows_read": len(rows)}
        with TRUTH_EVENTS_PATH.open("a", encoding="utf-8", newline="\n") as stream:
            stream.write(json.dumps({"event": "FRESH_TRUTH_ROWS_OPENED", "root": root,
                                     "rows": len(rows), "truth_sha256": item["sha256"]}, sort_keys=True) + "\n")
    return commit, audit, pop_manifest, {"truth_by_root": truth_by_root, "truth_hashes": truth_hashes,
                                         "source_manifest_sha256": sha_file(source_manifest_path)}


def _evaluate_once() -> dict[str, Any]:
    commit, audit, pop_manifest, opened = _validate_and_open_truth()
    truth_by_root = opened["truth_by_root"]
    truth_by_id = {request_id: truth for root in ROOTS for request_id, truth in truth_by_root[root].items()}
    public_by_root = {root: {row["request_id"]: row for row in read_jsonl(POPULATION_DIR / "public" / (root + ".jsonl"))}
                      for root in ROOTS}
    public_by_id = {request_id: row for root in ROOTS for request_id, row in public_by_root[root].items()}
    initial_records = []
    for root in ROOTS:
        path = ATTEMPT_DIR / ("INITIAL-" + root + "-v01.jsonl")
        rows = read_jsonl(path)
        if len(rows) != 128 * 9:
            raise ValueError("INITIAL_EVALUATION_ROW_COUNT:" + root)
        initial_records.extend(rows)
    if len(truth_by_id) != 256 or any(record["request_id"] not in truth_by_id for record in initial_records):
        raise ValueError("TRUTH_PREDICTION_JOIN_COVERAGE")
    for record in initial_records:
        truth = truth_by_id[record["request_id"]]
        if truth["expected_terminal"] not in {"COMPLETE", "BLOCKED", "CONTINUE"}:
            raise ValueError("UNKNOWN_GENERATOR_TERMINAL_LABEL")

    base36 = [record for record in initial_records
              if record["surface_arm"] == "BASE_MIXED" and record["candidate_count"] == 36]
    if len(base36) != 256 or len({record["request_id"] for record in base36}) != 256:
        raise ValueError("PRIMARY_BASE36_PANEL_SHAPE")
    family_rows = _family_rows(initial_records, truth_by_id, public_by_id)
    trajectories = read_jsonl(ATTEMPT_DIR / "TRAJECTORIES-DEV-AB-v01.jsonl")
    if len(trajectories) != 64 * 5:
        raise ValueError("TRAJECTORY_EVALUATION_ROW_COUNT")
    trajectory_summary, first_errors = _trajectory_analysis(trajectories, truth_by_id)
    root_cell = _aggregate_by(base36, truth_by_id, public_by_id,
                              lambda record, truth: truth["root"] + "/" + truth["construction_cell"])
    by_surface = _aggregate_by(initial_records, truth_by_id, public_by_id,
                               lambda record, truth: record["surface_arm"] + "/" + str(record["candidate_count"]))
    rqn = _rqn_atlas(base36, truth_by_id, public_by_id)
    privileged = _privileged_graph_reference(base36, truth_by_id, public_by_id)
    feature_manifest = read_json(ATTEMPT_DIR / "FEATURE-CACHE-MANIFEST-v01.json")
    resource = read_json(ATTEMPT_DIR / "RESOURCE-RECEIPT-v01.json")
    latencies = [float(row["observer_scoring_seconds"]) for row in initial_records]
    materialization = [float(row["feature_materialization_seconds"]) for row in initial_records]
    sorted_latency = sorted(latencies)
    p95_index = min(len(sorted_latency) - 1, math.ceil(0.95 * len(sorted_latency)) - 1)
    feature_cache = feature_manifest["cache"]
    nrequests = feature_manifest["feature_key_requests"]
    hits = feature_manifest["feature_cache_hits"]
    resource_economics = {
        "feature_cache_rows": feature_cache["rows"], "feature_cache_bytes": feature_cache["bytes"],
        "feature_cache_sha256": feature_cache["sha256"],
        "encoder_input_rows_including_parity_and_repeats": feature_manifest["encoder_input_rows"],
        "encoder_batches_of_four": feature_manifest["encoder_batches_of_four"],
        "head_scoring_rows_including_padding_and_parity": feature_manifest["head_scoring_rows_including_64_row_padding"],
        "feature_key_requests": nrequests, "feature_cache_hits": hits,
        "feature_cache_hit_rate": hits / nrequests if nrequests else None,
        "feature_extraction_seconds": feature_manifest["feature_extraction_seconds"],
        "head_scoring_seconds": feature_manifest["head_seconds"],
        "median_initial_menu_observer_scoring_seconds": statistics.median(latencies) if latencies else None,
        "p95_initial_menu_observer_scoring_seconds": sorted_latency[p95_index] if sorted_latency else None,
        "sum_initial_menu_feature_materialization_seconds": sum(materialization),
        "resource_receipt_sha256": sha_file(ATTEMPT_DIR / "RESOURCE-RECEIPT-v01.json"),
        "resource_status": resource["status"], "gpu_wall_seconds": resource["gpu_wall_seconds"],
        "cpu_upper_bound_seconds": resource["cumulative_cpu_upper_bound_seconds"],
        "peak_working_set_bytes": resource["process_monitor"]["working_set_peak_os_bytes"],
        "pytorch_allocator_peak_reserved_bytes": resource["allocator"]["max_memory_reserved_bytes"],
        "device_wide_memory_claimed": resource["allocator"]["device_wide_memory_claimed"],
        "fit_cost": {"optimizer_updates": 0, "backbone_updates": 0, "selector_updates": 0},
    }
    summary = {
        "schema": "ff-greenfield-i-development-evaluation-v1",
        "status": "PASS_NONBLIND_DEV_AB_EVALUATION",
        "qualification": "HOLD_NONBLIND_DEVELOPMENTAL_EVIDENCE_ONLY",
        "prediction_commit_sha256": sha_file(COMMIT_PATH), "public_audit_sha256": sha_file(AUDIT_PATH),
        "population_manifest_sha256": sha_file(POPULATION_DIR / "POPULATION-MANIFEST-v02.json"),
        "source_manifest_sha256": opened["source_manifest_sha256"],
        "roots": {root: {"rows": 128, "truth_sha256": opened["truth_hashes"][root]["sha256"]} for root in ROOTS},
        "initial_prediction_rows": len(initial_records), "base36_primary_rows": len(base36),
        "truth_access": {"fresh_dev_a_b_only": True, "historical_truth_opened": False,
                         "p0_escrow_opened": False, "dev_c_opened": False,
                         "truth_files": opened["truth_hashes"]},
        "metric_definition": {
            "decision_correct": "candidate occurrence is in the generator's valid-first set; STOP aligns only with COMPLETE/BLOCKED state and is never itself terminal proof; COMPLETE and BLOCKED require exact typed status.",
            "false_stop": "STOP emitted when generator terminal is CONTINUE.",
            "wrong_candidate": "selected occurrence is not in the visible valid-first set; duplicate occurrence inherits the source occurrence's validity.",
            "oracle_union": "matched base36 initial-state decision union only; not an implementable router or rollout ceiling.",
        },
        "policy_accuracy_all_views": _policy_metrics(initial_records, truth_by_id, public_by_id),
        "primary_by_root_and_cell_base36": root_cell,
        "surface_and_menu_size": by_surface,
        "rqn_complementarity_atlas": rqn,
        "privileged_graph_reference": privileged,
        "candidate_rank_and_margin": _rank_metrics(base36, truth_by_id, public_by_id),
        "family_error_anatomy_rows": len(family_rows),
        "trajectory_summary": trajectory_summary,
        "first_divergence_rows": len(first_errors),
        "first_divergence_by_policy_and_cell": {
            policy + "/" + cell: sum(1 for row in first_errors if row["policy"] == policy and
                                      row["construction_cell"] == cell and row["first_divergence"] is not None)
            for policy in sorted({row["policy"] for row in first_errors})
            for cell in sorted({row["construction_cell"] for row in first_errors})
        },
        "resource_economics": resource_economics,
        "development_exposure": "DEV-A and DEV-B outcomes are now exposed for iterative development; up to three justified deterministic revisions remain permitted by the charter. DEV-C performance remains closed until selected implementation freeze.",
        "limitations": [
            "This is nonblind developmental evaluation on the newly generated DEV-A and DEV-B populations.",
            "No blind, independent, prospective-terminal, or qualification claim is supported.",
            "The oracle union uses retrospective outcomes to calculate a ceiling and cannot be used as runtime policy selection.",
            "The privileged graph comparator is not mixed into public-policy scores.",
            "DEV-C truth and performance remain unopened.",
        ],
    }
    exposure = {
        "schema": "ff-greenfield-i-development-exposure-v1", "status": "DEV_AB_TRUTH_OPENED_AFTER_COMMIT_AND_AUDIT",
        "truth_opened": True, "dev_c_opened": False, "historical_truth_opened": False,
        "p0_escrow_opened": False, "prediction_commit_sha256": sha_file(COMMIT_PATH),
        "public_audit_sha256": sha_file(AUDIT_PATH), "truth_files": opened["truth_hashes"],
        "evaluator_sha256": sha_file(Path(__file__).resolve()),
        "truth_event_log_sha256": sha_file(TRUTH_EVENTS_PATH),
        "evaluation_output_path": str(OUTPUT_PATH), "family_output_path": str(FAMILY_PATH),
    }
    write_jsonl(FAMILY_PATH, family_rows)
    write_json(OUTPUT_PATH, summary)
    write_json(EXPOSURE_PATH, exposure)
    return {"status": summary["status"], "evaluation_path": str(OUTPUT_PATH),
            "evaluation_sha256": sha_file(OUTPUT_PATH), "family_path": str(FAMILY_PATH),
            "family_sha256": sha_file(FAMILY_PATH), "exposure_path": str(EXPOSURE_PATH),
            "exposure_sha256": sha_file(EXPOSURE_PATH), "base36_rows": len(base36),
            "truth_opened": True, "dev_c_opened": False,
            "truth_event_log_path": str(TRUTH_EVENTS_PATH),
            "truth_event_log_sha256": sha_file(TRUTH_EVENTS_PATH)}


def evaluate() -> dict[str, Any]:
    if any(path.exists() for path in (OUTPUT_PATH, FAMILY_PATH, EXPOSURE_PATH, TRUTH_EVENTS_PATH, STOP_PATH)):
        raise FileExistsError("DEVELOPMENT_EVALUATION_ATTEMPT_EXISTS; preserve and version forward")
    try:
        return _evaluate_once()
    except Exception as exc:
        if TRUTH_EVENTS_PATH.exists() and not STOP_PATH.exists():
            events = read_jsonl(TRUTH_EVENTS_PATH)
            truth_opened = any(event.get("event") == "FRESH_TRUTH_ROWS_OPENED" for event in events)
            write_json(STOP_PATH, {"schema": "ff-greenfield-i-development-evaluation-stop-v1",
                                   "status": "STOP_PRESERVED", "error_type": type(exc).__name__,
                                   "error": str(exc), "truth_opened": truth_opened,
                                   "truth_event_log_sha256": sha_file(TRUTH_EVENTS_PATH),
                                   "prediction_commit_sha256": sha_file(COMMIT_PATH) if COMMIT_PATH.exists() else None,
                                   "public_audit_sha256": sha_file(AUDIT_PATH) if AUDIT_PATH.exists() else None,
                                   "evaluator_sha256": sha_file(Path(__file__).resolve())})
        raise


if __name__ == "__main__":
    print(json.dumps(evaluate(), indent=2, sort_keys=True))
