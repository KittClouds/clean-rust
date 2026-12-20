"""Truth-opening developmental analysis and one-time P0 scoring."""
from __future__ import annotations

from pathlib import Path
import hashlib
import json
import gf1_p0_core as core
import gf1_p0_execute as execution

RUN = execution.RUN
file_sha = execution.file_sha
load_contract = execution.load_contract
def _outcome_correct(policy: dict[str, Any], valid_ids: set[str], goal_reached: bool, noapp: bool, terminal_expected: str) -> bool:
    kind = policy.get("kind")
    if terminal_expected == "COMPLETE":
        return kind == "COMPLETE"
    if terminal_expected == "BLOCKED":
        return kind == "BLOCKED"
    if valid_ids:
        return kind == "CONTINUE_CANDIDATE" and policy.get("candidate_id") in valid_ids
    return kind == "UNKNOWN"


def analyze() -> dict[str, Any]:
    contract, seal, source_map = load_contract()
    commit_path = RUN / "PILOT-PREDICTION-COMMIT.json"
    commit = json.loads(commit_path.read_text(encoding="utf-8"))
    if commit.get("status") != "COMMITTED_BEFORE_TRUTH_OPENING" or commit.get("escrow_opened") is not False:
        raise RuntimeError("PREDICTION_COMMIT_NOT_VALID")
    if file_sha(RUN / "OBSERVER-RECEIPTS.jsonl") != commit["observer_receipts_sha256"]:
        raise RuntimeError("OBSERVER_RECEIPT_HASH_MISMATCH")
    truth_receipt = RUN / "TRUTH-ACCESS-RECEIPT.json"
    if truth_receipt.exists():
        raise RuntimeError("TRUTH_ACCESS_ALREADY_ATTEMPTED")
    access = {
        "schema": "ff-gf1-p0-truth-access-v1",
        "run_identity": commit["run_identity"],
        "artifact_path": str(RUN / "population" / "escrow" / "DEV-A-TRUTH.jsonl"),
        "permitted_purpose": "developmental DEV-A action and terminal scoring under OWNER:GO GF1-P0",
        "prediction_commit_sha256": file_sha(commit_path),
        "opened_after_prediction_commit": True,
        "protected_evaluation": False,
        "DEV-B_DEV-C_TERMINAL_access": False,
        "single_access_attempt": True,
    }
    core.write_new(truth_receipt, access)
    public = core.load_jsonl(RUN / "population" / "public" / "DEV-A-PUBLIC.jsonl")
    truth = core.load_jsonl(RUN / "population" / "escrow" / "DEV-A-TRUTH.jsonl")
    if file_sha(RUN / "population" / "escrow" / "DEV-A-TRUTH.jsonl") != json.loads((RUN / "population" / "PILOT-POPULATION-MANIFEST.json").read_text())["escrow_rows_sha256"]:
        raise RuntimeError("ESCROW_TRUTH_HASH_MISMATCH")
    truth_by_id = {row["request_id"]: row for row in truth}
    public_by_id = {row["request_id"]: row for row in public}
    observer_rows = core.load_jsonl(RUN / "OBSERVER-RECEIPTS.jsonl")
    metrics: dict[str, dict[str, Any]] = {}
    per_cell_metrics: dict[str, dict[str, Any]] = {}
    comparator_rows = []
    for policy_name in ("R", "R_INCIDENCE_MASKED", "Q", "N_PUBLIC_U0", "N_PUBLIC_U1", "GF_C0_LEGACY_U0", "GF1_TYPED_U0", "GF1_TYPED_BINARY_ADAPTER_U0", "EXACT_GOAL_ENDPOINT", "PUBLIC_TEXT_RELATIONAL", "PRIVILEGED_GRAPH_REFERENCE"):
        for size in core.MENU_SIZES:
            metrics[f"{policy_name}|{size}"] = {"denominator": 0, "correct": 0, "false_stop": 0, "false_continue": 0, "wrong_candidate": 0,
                                                    "valid_continue": 0, "coverage_opportunities": 0, "opportunities": 0,
                                                    "goal_reached_denominator": 0, "goal_reached_complete": 0,
                                                    "noapp_denominator": 0, "noapp_blocked": 0,
                                                    "unknown_count": 0, "legacy_stop_count": 0}
    for result in observer_rows:
        req = result["request_id"]
        public_row = next(row for row in public if row["request_id"] == req)
        hidden = truth_by_id[req]
        size = result["menu_size"]
        candidates = public_row["candidates"][:size]
        valid_ids = set(hidden["valid_candidate_ids"]).intersection(row["candidate_id"] for row in candidates)
        goal_reached = public_row["current"] == public_row["goal"]
        noapp = bool(size == 36 and public_row["inventory_complete"] and
                     not any(core.parse_fact(row["fact"])[0] == int(public_row["current"][6:])
                             for row in candidates))
        expected_terminal = "COMPLETE" if goal_reached else "BLOCKED" if noapp else None
        outputs = dict(result["raw_observers"])
        outputs.update(result["compositions"])
        outputs["EXACT_GOAL_ENDPOINT"] = core.exact_endpoint(public_row, candidates, result["terminal_evidence"])
        outputs["PUBLIC_TEXT_RELATIONAL"] = core.public_graph_comparator(public_row, candidates, result["terminal_evidence"])
        outputs["PRIVILEGED_GRAPH_REFERENCE"] = core.privileged_graph_reference(public_row, candidates, hidden)
        for policy_name, output in outputs.items():
            if policy_name == "GF1_TYPED_BINARY_ADAPTER_U0":
                metric_key = policy_name
            elif policy_name in ("EXACT_GOAL_ENDPOINT", "PUBLIC_TEXT_RELATIONAL"):
                metric_key = policy_name
            elif policy_name == "GF_C0_LEGACY_U0":
                metric_key = policy_name
            else:
                metric_key = policy_name
            current = metrics[f"{metric_key}|{size}"]
            current["denominator"] += 1
            selected = output.get("candidate_id") if output.get("kind") in ("SELECT", "CONTINUE", "CONTINUE_CANDIDATE") else None
            if selected is not None and selected in valid_ids:
                current["valid_continue"] += 1
            false_stop_case = bool(output.get("kind") in ("STOP", "BLOCKED", "UNKNOWN") and valid_ids and not expected_terminal)
            false_continue_case = bool(selected is not None and (not valid_ids or selected not in valid_ids or expected_terminal is not None))
            if output.get("kind") in ("STOP", "BLOCKED", "UNKNOWN"):
                current["legacy_stop_count"] += output.get("kind") == "STOP"
                current["unknown_count"] += output.get("kind") == "UNKNOWN"
                current["false_stop"] += false_stop_case
            if false_continue_case:
                current["false_continue"] += 1
                if valid_ids and selected not in valid_ids:
                    current["wrong_candidate"] += 1
            if expected_terminal is None and valid_ids:
                current["opportunities"] += 1
                current["coverage_opportunities"] += selected is not None
            if expected_terminal == "COMPLETE":
                current["goal_reached_denominator"] += 1
                current["goal_reached_complete"] += output.get("kind") == "COMPLETE"
            if expected_terminal == "BLOCKED":
                current["noapp_denominator"] += 1
                current["noapp_blocked"] += output.get("kind") == "BLOCKED"
            if policy_name in ("GF1_TYPED_U0", "EXACT_GOAL_ENDPOINT", "PUBLIC_TEXT_RELATIONAL"):
                correct = _outcome_correct(output, valid_ids, goal_reached, noapp,
                                           expected_terminal or ("CONTINUE" if valid_ids else "UNKNOWN"))
            elif policy_name == "GF_C0_LEGACY_U0" or policy_name == "GF1_TYPED_BINARY_ADAPTER_U0":
                correct = ((output.get("kind") == "CONTINUE" and output.get("candidate_id") in valid_ids)
                           or (output.get("kind") == "STOP" and not valid_ids))
            else:
                correct = ((selected in valid_ids) if valid_ids and expected_terminal is None
                           else (selected is None if not valid_ids else False))
            current["correct"] += bool(correct)
            cell_key = f"{hidden['construction_cell']}|{policy_name}|{size}"
            cell_value = per_cell_metrics.setdefault(cell_key, {
                "denominator": 0, "correct": 0, "false_stop": 0, "false_continue": 0,
                "wrong_candidate": 0, "valid_continue": 0, "opportunities": 0,
                "coverage": 0, "complete_denominator": 0, "complete_correct": 0,
                "blocked_denominator": 0, "blocked_correct": 0,
            })
            cell_value["denominator"] += 1
            cell_value["correct"] += bool(correct)
            cell_value["false_stop"] += false_stop_case
            cell_value["false_continue"] += false_continue_case
            cell_value["wrong_candidate"] += bool(valid_ids and selected is not None and selected not in valid_ids)
            cell_value["valid_continue"] += bool(selected is not None and selected in valid_ids)
            if expected_terminal is None and valid_ids:
                cell_value["opportunities"] += 1
                cell_value["coverage"] += selected is not None
            if expected_terminal == "COMPLETE":
                cell_value["complete_denominator"] += 1
                cell_value["complete_correct"] += output.get("kind") == "COMPLETE"
            if expected_terminal == "BLOCKED":
                cell_value["blocked_denominator"] += 1
                cell_value["blocked_correct"] += output.get("kind") == "BLOCKED"
        comparator_rows.append({
            "request_id": req, "menu_size": size, "construction_cell": hidden["construction_cell"],
            "valid_candidate_ids": sorted(valid_ids),
            "privileged_graph_reference": outputs["PRIVILEGED_GRAPH_REFERENCE"],
            "exact_endpoint": outputs["EXACT_GOAL_ENDPOINT"],
            "public_text_relational": outputs["PUBLIC_TEXT_RELATIONAL"],
        })
    summary = {
        "schema": "ff-gf1-p0-first-light-results-v1",
        "campaign": "ff-ub-greenfield-00-v01",
        "run_identity": commit["run_identity"],
        "contract_seal_root": seal["seal_root"],
        "population_manifest_sha256": file_sha(RUN / "population" / "PILOT-POPULATION-MANIFEST.json"),
        "prediction_commit_sha256": file_sha(commit_path),
        "qualification": "HOLD",
        "claims": {"relational_understanding": False, "qualification": False, "prospective_terminal": False, "protected_evaluation": False},
        "n_initial_states": 32,
        "menu_views_per_state": [12, 24, 36],
        "decision_rows": len(observer_rows),
        "per_policy_menu_metrics": metrics,
        "per_construction_cell_policy_menu_metrics": per_cell_metrics,
        "terminal_truth_counts": {
            "GOAL_REACHED": sum(row["construction_cell"] == "GOAL_REACHED" for row in truth),
            "UNIQUE_APPLICABLE": sum(row["construction_cell"] == "UNIQUE_APPLICABLE" for row in truth),
            "MULTIPLE_APPLICABLE": sum(row["construction_cell"] == "MULTIPLE_APPLICABLE" for row in truth),
            "COMPLETE_INVENTORY_NO_APPLICABLE": sum(row["construction_cell"] == "COMPLETE_INVENTORY_NO_APPLICABLE" for row in truth),
            "GOAL_REACHED_AND_NO_APPLICABLE_COEXIST": sum(
                row["construction_cell"] == "GOAL_REACHED" and
                not any(core.parse_fact(candidate["fact"])[0] == int(public_by_id[row["request_id"]]["current"][6:])
                        for candidate in public_by_id[row["request_id"]]["candidates"])
                for row in truth
            ),
        },
        "escrow_truth_opened_after_prediction_commit": True,
        "source_ladder_fitting": False,
    }
    core.write_new(RUN / "FIRST-LIGHT-RESULTS.json", summary)
    core.write_jsonl_new(RUN / "COMPARATOR-DETAILS.jsonl", comparator_rows)
    report = [
        "# GF1-P0 Comparator Analysis",
        "",
        "Developmental DEV-A comparison only. This is not qualification or evidence of general relational understanding.",
        "",
        f"Prediction commit: `{file_sha(commit_path)}`",
        f"Population root: `{file_sha(RUN / 'population' / 'PILOT-POPULATION-MANIFEST.json')}`",
        "",
        "The lexical comparator requires exactly one candidate premise with Current as child and Goal as parent. The public-text relational comparator parses only the active public candidate view and selects the earliest candidate on a shortest directed Current-to-Goal path. The privileged graph reference uses the separately escrowed full graph and is never a runtime input.",
        "",
        "Metrics are reported by policy and menu size in `FIRST-LIGHT-RESULTS.json`; each policy/menu endpoint has 32 states, and the combined receipt contains 96 decisions per policy across all three views. Valid-action sets are set-valued where multiple next actions lead to Goal. BLOCKED is witnessed only in the complete 36-candidate view; terminal outcomes are counted separately from raw observer action accuracy.",
        "",
        "## Per-policy results",
        "",
        "| Policy | Menu | Correct / N | False stop | False continue | Wrong candidate | Coverage / opportunities | COMPLETE / goal states | BLOCKED / no-applicable states |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for key, value in metrics.items():
        name, menu = key.rsplit("|", 1)
        report.append(f"| {name} | {menu} | {value['correct']} / {value['denominator']} | {value['false_stop']} | {value['false_continue']} | {value['wrong_candidate']} | {value['coverage_opportunities']} / {value['opportunities']} | {value['goal_reached_complete']} / {value['goal_reached_denominator']} | {value['noapp_blocked']} / {value['noapp_denominator']} |")
    report += ["", "Candidate-action correctness does not imply rollout success. This pilot executes no multi-step trajectories."]
    (RUN / "COMPARATOR-ANALYSIS.md").write_text("\n".join(report) + "\n", encoding="utf-8", newline="\n")
    return summary


