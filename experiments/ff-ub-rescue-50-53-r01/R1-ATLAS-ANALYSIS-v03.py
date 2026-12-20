"""Retrospective R/Q/N matched-initial-state atlas under Owner GO v01.

Only the bound correctness ledger is used for the authorized truth field. The
program never opens any oracle, family-success, execution-error, or metrics file.
It emits aggregates only; no row-level correctness is written.
"""
from __future__ import annotations

from collections import Counter, defaultdict
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import sys


ROOT = Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02")
OUT = Path(__file__).resolve().parent
CONTRACT_PATH = OUT / "R1-ATLAS-CONTRACT-v03.json"
FREEZE_PATH = OUT / "R1-ATLAS-FREEZE-RECEIPT-v03.json"
RESULTS_PATH = OUT / "R1-ATLAS-RESULTS-v03.json"
FAMILY_PATH = OUT / "R1-ATLAS-FAMILY-ANATOMY-v03.jsonl"
OPPORTUNITIES_PATH = OUT / "R1-ATLAS-ENGINEERING-OPPORTUNITIES-v03.md"
RECEIPT_PATH = OUT / "R1-ATLAS-EXECUTION-RECEIPT-v03.json"
STOP_PATH = OUT / "R1-ATLAS-STOP-v03.json"
POLICIES = ("R", "Q", "N")
PATTERNS = tuple(f"{i:03b}" for i in range(8))
POPULATIONS = ("FRESH", "HISTORY", "UB42-12", "UB42-24", "UB42-36")
INCIDENT_CASE = ("FRESH", "UB53F:000:STOP")
TRUTH_OPENED = False
AUTHORIZED_TRUTH_HASH = None
FROZEN_CONTRACT_SHA = None


class StopAnalysis(RuntimeError):
    pass


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def read_json(path: Path):
    with path.open("r", encoding="utf-8") as stream:
        return json.load(stream)


def iter_jsonl(path: Path):
    with path.open("r", encoding="utf-8") as stream:
        for line_number, line in enumerate(stream, 1):
            if line.strip():
                try:
                    yield line_number, json.loads(line)
                except json.JSONDecodeError as exc:
                    raise StopAnalysis(f"invalid_jsonl:{path.name}:{line_number}") from exc


def packet_key(row):
    return (row["domain"], row["case_id"], row["surface"], row["condition"], int(row["current"]))


def map_key(row):
    return (row["domain"], row["case_id"], row["surface"], row["condition"], int(row["public_current_id"]))


def pct(numerator: int, denominator: int):
    return None if denominator == 0 else numerator / denominator


def summarize(rows):
    n = len(rows)
    correct_counts = {p: sum(bool(row["correct"][p]) for row in rows) for p in POLICIES}
    patterns = Counter("".join("1" if row["correct"][p] else "0" for p in POLICIES) for row in rows)
    pattern_counts = {pattern: int(patterns.get(pattern, 0)) for pattern in PATTERNS}
    policy_accuracy = {
        p: {"correct": int(correct_counts[p]), "decisions": n, "accuracy": pct(correct_counts[p], n)}
        for p in POLICIES
    }
    pairs = {}
    for left, right in (("R", "Q"), ("R", "N"), ("Q", "N")):
        disagreement = sum(row["actions"][left] != row["actions"][right] for row in rows)
        both_wrong = sum(not row["correct"][left] and not row["correct"][right] for row in rows)
        either_wrong = sum(not row["correct"][left] or not row["correct"][right] for row in rows)
        pairs[f"{left}-{right}"] = {
            "action_disagreement": {"count": int(disagreement), "denominator": n, "rate": pct(disagreement, n)},
            "both_wrong_error_overlap": {"count": int(both_wrong), "denominator": n, "rate": pct(both_wrong, n)},
            "either_wrong": {"count": int(either_wrong), "denominator": n, "rate": pct(either_wrong, n)},
        }
    union_correct = n - pattern_counts["000"]
    best = max(correct_counts.values(), default=0)
    strongest = [p for p in POLICIES if correct_counts[p] == best]
    anatomy = {p: {name: 0 for name in ("false_continue", "false_stop", "wrong_premise")} for p in POLICIES}
    for row in rows:
        n_candidates = row["candidate_count"]
        target_is_stop = row["target_index"] == n_candidates
        for p in POLICIES:
            if row["correct"][p]:
                continue
            choice_is_stop = row["choice_index"][p] == n_candidates
            if target_is_stop and not choice_is_stop:
                category = "false_continue"
            elif not target_is_stop and choice_is_stop:
                category = "false_stop"
            else:
                category = "wrong_premise"
            anatomy[p][category] += 1
    return {
        "matched_packets": n,
        "joint_correctness_pattern_order": "R,Q,N; bit 1 means correct",
        "joint_correctness_patterns": pattern_counts,
        "native_policy_accuracy": policy_accuracy,
        "pairwise": pairs,
        "oracle_union_ceiling": {
            "any_policy_correct": int(union_correct),
            "packets": n,
            "accuracy_ceiling": pct(union_correct, n),
            "interpretation": "Retrospective upper bound for selecting among these three actions with truth available; not a routeable policy or complete-rollout ceiling."
        },
        "arbitration_headroom_over_strongest_policy": {
            "additional_packets_at_oracle_union": int(union_correct - best),
            "packets": n,
            "headroom": None if n == 0 else (union_correct - best) / n,
            "strongest_policy_or_tie": strongest,
        },
        "error_anatomy": {
            p: {
                "false_continue": int(anatomy[p]["false_continue"]),
                "false_stop": int(anatomy[p]["false_stop"]),
                "wrong_premise": int(anatomy[p]["wrong_premise"]),
                "errors": int(n - correct_counts[p]),
            }
            for p in POLICIES
        },
    }


def group_summary(rows, key_name):
    groups = defaultdict(list)
    for row in rows:
        groups[row[key_name]].append(row)
    return {key: summarize(group) for key, group in sorted(groups.items(), key=lambda pair: str(pair[0]))}


def safe_stop(code: str, detail: str, contract_sha: str | None = None):
    effective_contract_sha = contract_sha or FROZEN_CONTRACT_SHA
    stop = {
        "schema": "FF_UB_RESCUE_R1_ATLAS_STOP_V03",
        "analysis_identity": "ff-ub-rescue-50-53-r01-r1-atlas-v03",
        "status": "STOP_PRESERVE_AND_REPORT",
        "stop_code": code,
        "detail": detail,
        "contract_sha256": effective_contract_sha,
        "truth_artifact_opened": TRUTH_OPENED,
        "truth_artifact_sha256": AUTHORIZED_TRUTH_HASH if TRUTH_OPENED else None,
        "no_additional_oracle_opened": True,
    }
    if not STOP_PATH.exists():
        STOP_PATH.write_text(json.dumps(stop, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": stop["status"], "stop_code": code, "detail": detail}), file=sys.stderr)
    raise SystemExit(2)


def main():
    global TRUTH_OPENED
    global AUTHORIZED_TRUTH_HASH
    global FROZEN_CONTRACT_SHA
    started = datetime.now(timezone.utc).isoformat()
    if any(path.exists() for path in (RESULTS_PATH, FAMILY_PATH, OPPORTUNITIES_PATH, RECEIPT_PATH, STOP_PATH)):
        raise StopAnalysis("output_exists_preserve_attempt_and_version_forward")
    if not CONTRACT_PATH.exists():
        raise StopAnalysis("frozen_contract_missing")
    if not FREEZE_PATH.exists():
        raise StopAnalysis("pretruth_freeze_receipt_missing")
    contract = read_json(CONTRACT_PATH)
    contract_sha = sha256_file(CONTRACT_PATH)
    FROZEN_CONTRACT_SHA = contract_sha
    AUTHORIZED_TRUTH_HASH = contract["input_sha256"]["authorized_truth_ledger"]
    code_sha = sha256_file(Path(__file__))
    freeze = read_json(FREEZE_PATH)
    if (freeze.get("status") != "FROZEN_PRETRUTH_ANALYSIS_IDENTITY"
            or freeze.get("analysis_identity") != contract.get("analysis_identity")
            or freeze.get("contract_sha256") != contract_sha
            or freeze.get("analysis_code_sha256") != code_sha
            or freeze.get("input_sha256") != contract.get("input_sha256")
            or freeze.get("truth_content_opened") is not False
            or freeze.get("other_oracle_files_opened") != []):
        safe_stop("FREEZE_BINDING_MISMATCH", "pretruth freeze receipt does not bind this contract, code, and inputs", contract_sha)
    if contract.get("analysis_identity") != "ff-ub-rescue-50-53-r01-r1-atlas-v03":
        safe_stop("ANALYSIS_IDENTITY_MISMATCH", "analysis identity differs from Owner GO v01", contract_sha)
    if code_sha != contract["analysis_code_sha256"]:
        safe_stop("ANALYSIS_CODE_HASH_MISMATCH", "analysis source hash differs from frozen contract", contract_sha)

    expected_packets = sum(contract["expected_packets_by_population"].values())
    if (contract.get("expected_initial_packets") != expected_packets
            or contract.get("expected_policy_rows") != expected_packets * len(POLICIES)):
        safe_stop("CONTRACT_COUNT_ARITHMETIC_MISMATCH", "frozen packet or policy-row totals do not reconcile", contract_sha)

    for name, expected_hash in contract["input_sha256"].items():
        path = Path(contract["input_paths"][name])
        if not path.is_file() or sha256_file(path) != expected_hash:
            safe_stop("INPUT_HASH_MISMATCH", f"bound input failed hash check: {name}", contract_sha)
    manifest = read_json(ROOT / "RUN-MANIFEST.json")
    if manifest.get("identity") != "FF-UB-53" or manifest.get("status") != "COMPLETE_AND_REPLAYED":
        safe_stop("RELEASE_IDENTITY_MISMATCH", "FF-UB-53 manifest identity or status differs", contract_sha)
    if manifest.get("files", {}).get("LOCAL-DECISION-LEDGER.jsonl") != contract["input_sha256"]["authorized_truth_ledger"]:
        safe_stop("TRUTH_HASH_NOT_BOUND", "ledger hash does not match authoritative manifest", contract_sha)
    if manifest.get("protected_evaluation_opened") is not False:
        safe_stop("EXPOSURE_STATE_MISMATCH", "release manifest protected-evaluation state differs", contract_sha)

    join_report = read_json(Path(contract["input_paths"]["public_join_report"]))
    if join_report.get("map_sha256") != contract["input_sha256"]["public_identity_map"] or join_report.get("map_rows") != 21120:
        safe_stop("PUBLIC_JOIN_BINDING_MISMATCH", "sealed public identity map binding differs", contract_sha)
    if join_report.get("pretruth_gate_status") != "INVALIDATED_BY_R1_PRETRUTH_ACCESS_INCIDENT":
        safe_stop("INCIDENT_STATUS_MISMATCH", "pretruth incident state is not preserved in join report", contract_sha)
    join_counts = join_report.get("counts", {})
    if join_counts.get("duplicate_request_keys_all_states") != 0 or join_counts.get("duplicate_public_case_keys") != 0:
        safe_stop("PUBLIC_JOIN_DUPLICATE_AUDIT_FAILURE", "public join report records duplicate request or case identities", contract_sha)

    incident = read_json(Path(contract["input_paths"]["incident_receipt"]))
    if incident.get("record_locator", {}).get("case_id") != INCIDENT_CASE[1] or incident.get("record_locator", {}).get("domain") != INCIDENT_CASE[0]:
        safe_stop("INCIDENT_LOCATOR_MISMATCH", "incident locator differs from frozen sensitivity identity", contract_sha)

    # Build the public initial-state index before opening the authorized truth file.
    public = {}
    for row in iter_jsonl(ROOT / "PUBLIC.jsonl"):
        _, record = row
        record["domain"] = "FRESH"
        if ("FRESH", record["case_id"]) in public:
            safe_stop("DUPLICATE_PUBLIC_CASE", "fresh public case identity is duplicated", contract_sha)
        public[("FRESH", record["case_id"])] = record
    for _, record in iter_jsonl(ROOT / "REGRESSION-PUBLIC.jsonl"):
        if (record["domain"], record["case_id"]) in public:
            safe_stop("DUPLICATE_PUBLIC_CASE", "regression public case identity is duplicated", contract_sha)
        public[(record["domain"], record["case_id"])] = record

    expected = {}
    for _, record in iter_jsonl(Path(contract["input_paths"]["public_identity_map"])):
        key = map_key(record)
        if key in expected:
            safe_stop("DUPLICATE_PUBLIC_MAP_KEY", "identity map contains duplicate packet keys", contract_sha)
        source = public.get((record["domain"], record["case_id"]))
        if source is None:
            safe_stop("PUBLIC_CASE_MISSING", "identity map key absent from public population", contract_sha)
        if int(source["start"]) != int(record["public_current_id"]) or int(source["goal"]) != int(record["public_goal_id"]):
            safe_stop("PUBLIC_ROLE_MISMATCH", "identity map Current/Goal differs from public case", contract_sha)
        premise_ids = [int(fact["premise_id"]) for fact in source["facts"]]
        if premise_ids != record["candidate_order"] or premise_ids != list(range(len(premise_ids))):
            safe_stop("PREMISE_ORDER_MISMATCH", "candidate order does not match native score index semantics", contract_sha)
        if len(premise_ids) != int(record["candidate_count"]):
            safe_stop("CANDIDATE_COUNT_MISMATCH", "candidate count differs from public menu", contract_sha)
        outgoing = [int(fact["premise_id"]) for fact in source["facts"] if int(fact["child"]) == int(record["public_current_id"])]
        if len(outgoing) > 1:
            safe_stop("PUBLIC_TARGET_AMBIGUOUS", "public Current has multiple outgoing premises", contract_sha)
        target_index = outgoing[0] if outgoing else len(premise_ids)
        expected[key] = {
            "key": key,
            "domain": record["domain"],
            "case_id": record["case_id"],
            "family_id": record["family_id"],
            "surface": record["surface"],
            "condition": record["condition"],
            "current": int(record["public_current_id"]),
            "goal": int(record["public_goal_id"]),
            "candidate_order": premise_ids,
            "candidate_count": len(premise_ids),
            "target_index": target_index,
        }
    if set(row["domain"] for row in expected.values()) != set(POPULATIONS):
        safe_stop("POPULATION_STRATA_MISMATCH", "not all five frozen population strata are present", contract_sha)
    expected_by_population = Counter(row["domain"] for row in expected.values())
    if dict(expected_by_population) != contract["expected_packets_by_population"]:
        safe_stop("POPULATION_COUNTS_MISMATCH", "identity map stratum counts differ from frozen contract", contract_sha)
    if len(expected) != contract["expected_initial_packets"]:
        safe_stop("INITIAL_PACKET_TOTAL_MISMATCH", "identity map total differs from frozen contract", contract_sha)
    incident_map_rows = [row for row in expected.values() if (row["domain"], row["case_id"]) == INCIDENT_CASE]
    if not incident_map_rows or any(row["family_id"] != contract["sensitivity"]["incident_family_id"] for row in incident_map_rows):
        safe_stop("INCIDENT_FAMILY_MISMATCH", "incident case family does not match frozen sensitivity identity", contract_sha)

    # Validate prediction-record coverage and retain only action indices, not logits.
    requests = {}
    extra_initial_requests = 0
    for _, record in iter_jsonl(ROOT / "REQUESTS.jsonl"):
        key = packet_key(record)
        if key in expected:
            if key in requests:
                safe_stop("DUPLICATE_INITIAL_REQUEST", "duplicate initial prediction request key", contract_sha)
            choices = record.get("choices", {})
            if set(choices) != set(POLICIES):
                safe_stop("REQUEST_POLICY_SET_MISMATCH", "initial request does not contain exactly R/Q/N outputs", contract_sha)
            if any(type(choices[policy]) is not int for policy in POLICIES):
                safe_stop("REQUEST_CHOICE_TYPE_MISMATCH", "initial request action indices are not native integers", contract_sha)
            if int(record.get("premise_count", -1)) != expected[key]["candidate_count"]:
                safe_stop("REQUEST_CANDIDATE_COUNT_MISMATCH", "request candidate count differs from public menu", contract_sha)
            requests[key] = {policy: choices[policy] for policy in POLICIES}
        else:
            source = public.get((key[0], key[1]))
            if source is not None and int(key[4]) == int(source["start"]):
                extra_initial_requests += 1
    if extra_initial_requests or set(requests) != set(expected):
        safe_stop("INITIAL_REQUEST_COVERAGE_FAILURE", "prediction requests do not exactly cover the public identity map", contract_sha)

    if len(requests) != contract["expected_initial_packets"]:
        safe_stop("INITIAL_REQUEST_TOTAL_MISMATCH", "initial prediction total differs from frozen contract", contract_sha)
    if "--pretruth-check" in sys.argv[1:]:
        print(json.dumps({
            "status": "PASS_PRETRUTH_IDENTITY_AND_PUBLIC_ALIGNMENT",
            "analysis_identity": contract["analysis_identity"],
            "matched_initial_packets": len(expected),
            "initial_prediction_rows": len(requests),
            "population_counts": dict(expected_by_population),
            "truth_artifact_content_opened": False,
            "truth_artifact_sha256_verified_only": AUTHORIZED_TRUTH_HASH,
            "other_oracle_files_opened": [],
        }, sort_keys=True))
        return

    # Only now open the single owner-authorized correctness artifact.
    counts = Counter()
    packet_predictions = {}
    ledger_initial_rows = 0
    unexpected_initial_policies = 0
    truth_semantic_mismatches = 0
    action_correspondence_mismatches = 0
    family_id_mismatches = 0
    extra_initial_ledger_rows = 0
    truth_field_consumed = 0
    TRUTH_OPENED = True
    for _, record in iter_jsonl(Path(contract["input_paths"]["authorized_truth_ledger"])):
        key = packet_key(record)
        policy = record.get("policy")
        if key not in expected:
            source = public.get((key[0], key[1]))
            if source is not None and int(key[4]) == int(source["start"]):
                extra_initial_ledger_rows += 1
            continue
        if policy not in POLICIES:
            unexpected_initial_policies += 1
            continue
        ledger_initial_rows += 1
        counts[(key, policy)] += 1
        if counts[(key, policy)] > 1:
            continue
        expected_row = expected[key]
        choice = record.get("choice")
        correct = record.get("correct")  # The sole authorized truth field consumed.
        truth_field_consumed += 1
        if type(choice) is not int or not (0 <= choice <= expected_row["candidate_count"]):
            truth_semantic_mismatches += 1
            continue
        if type(correct) is not bool or correct != (choice == expected_row["target_index"]):
            truth_semantic_mismatches += 1
        if choice != requests[key][policy]:
            action_correspondence_mismatches += 1
        if record.get("family_id") != expected_row["family_id"]:
            family_id_mismatches += 1
        action = "STOP" if choice == expected_row["candidate_count"] else f"PREMISE:{expected_row['candidate_order'][choice]}"
        packet_predictions.setdefault(key, {"correct": {}, "actions": {}, "choice_index": {}})
        packet_predictions[key]["correct"][policy] = bool(correct) if type(correct) is bool else False
        packet_predictions[key]["actions"][policy] = action
        packet_predictions[key]["choice_index"][policy] = choice

    missing_policy_records = sum(1 for key in expected for policy in POLICIES if counts[(key, policy)] == 0)
    duplicate_policy_records = sum(max(0, counts[(key, policy)] - 1) for key in expected for policy in POLICIES)
    if extra_initial_ledger_rows or unexpected_initial_policies or missing_policy_records or duplicate_policy_records:
        safe_stop("INITIAL_LEDGER_CARDINALITY_FAILURE", "authorized ledger does not contain exactly one R/Q/N row per mapped packet", contract_sha)
    if truth_semantic_mismatches or action_correspondence_mismatches or family_id_mismatches:
        safe_stop("INITIAL_LEDGER_SEMANTIC_FAILURE", "correctness or prediction-action correspondence checks failed", contract_sha)
    if truth_field_consumed != len(expected) * len(POLICIES) or len(packet_predictions) != len(expected):
        safe_stop("INITIAL_LEDGER_INCOMPLETE", "not all matched initial packet decisions were consumed", contract_sha)
    if ledger_initial_rows != contract["expected_policy_rows"]:
        safe_stop("INITIAL_POLICY_ROW_TOTAL_MISMATCH", "native ledger initial-row total differs from frozen contract", contract_sha)
    for key, packet in packet_predictions.items():
        if set(packet["correct"]) != set(POLICIES) or set(packet["actions"]) != set(POLICIES):
            safe_stop("PACKET_POLICY_COVERAGE_FAILURE", "packet lacks one result per policy", contract_sha)
        packet.update(expected[key])

    all_packets = [packet_predictions[key] for key in sorted(packet_predictions)]
    primary_by_population = group_summary(all_packets, "domain")
    if set(primary_by_population) != set(POPULATIONS):
        safe_stop("ANALYSIS_STRATA_LOST", "analysis output would omit a frozen population stratum", contract_sha)
    incident_family = contract["sensitivity"]["incident_family_id"]
    sensitivity_packets = [row for row in all_packets if not (row["domain"] == "FRESH" and row["family_id"] == incident_family)]
    excluded_packets = len(all_packets) - len(sensitivity_packets)
    if excluded_packets == 0:
        safe_stop("INCIDENT_SENSITIVITY_EMPTY", "incident-family sensitivity did not exclude any rows", contract_sha)
    sensitivity_by_population = group_summary(sensitivity_packets, "domain")

    family_groups = defaultdict(list)
    for row in all_packets:
        family_groups[(row["domain"], row["family_id"])].append(row)
    family_records = []
    for (domain, family_id), group in sorted(family_groups.items()):
        family_records.append({
            "domain": domain,
            "family_id": family_id,
            "matched_packets": len(group),
            "primary_included": True,
            "incident_family": domain == "FRESH" and family_id == incident_family,
            "sensitivity_included": not (domain == "FRESH" and family_id == incident_family),
            "metrics": summarize(group),
        })

    result = {
        "schema": "FF_UB_RESCUE_R1_DEVELOPMENTAL_ATLAS_V03",
        "analysis_identity": "ff-ub-rescue-50-53-r01-r1-atlas-v03",
        "lab": "Frozen Fabrique",
        "principal_engineer": "Fabbi",
        "classification": "RETROSPECTIVE_DEVELOPMENTAL_ENGINEERING_ANALYSIS",
        "qualification": "HOLD",
        "incident_disposition": "ACCEPTED_AS_DOCUMENTED_PREPARATION_FAILURE; ORIGINAL_CLEAN_PRETRUTH_GATE_REMAINS_INVALIDATED",
        "frozen_estimand_ref": "note_91818cb49109490b@rev1",
        "joint_pattern_order": "R,Q,N; bit 1 means correct",
        "primary": {
            "scope": "all matched initial packets, including the incident family",
            "overall": summarize(all_packets),
            "by_population": primary_by_population,
        },
        "incident_family_sensitivity": {
            "scope": "exclude every FRESH packet with the incident family_id; retain all other strata",
            "excluded_group": {"domain": "FRESH", "family_id": incident_family, "packets": excluded_packets},
            "remaining_packets": len(sensitivity_packets),
            "overall": summarize(sensitivity_packets),
            "by_population": sensitivity_by_population,
        },
        "family_error_anatomy_file": FAMILY_PATH.name,
        "engineering_interpretation_limits": [
            "Oracle union is a retrospective ceiling over R/Q/N actions, not an attainable public-only router or full-rollout ceiling.",
            "Family IDs are used only for aggregation and the authorized incident-family sensitivity; they are not routing features.",
            "Repeated surface/condition packets are clustered within families; packet counts are not independent-family counts.",
            "No confidence interval, inferential qualification, or prospective generalization claim is made.",
            "No later execution states or complete-execution outcomes enter the primary estimand.",
        ],
    }

    best_policy = max(POLICIES, key=lambda p: result["primary"]["overall"]["native_policy_accuracy"][p]["accuracy"])
    primary_summary = result["primary"]["overall"]
    headroom = primary_summary["arbitration_headroom_over_strongest_policy"]["additional_packets_at_oracle_union"]
    class_totals = Counter()
    for policy in POLICIES:
        class_totals.update(primary_summary["error_anatomy"][policy])
        class_totals.pop("errors", None)
    largest_error_class = max(("false_continue", "false_stop", "wrong_premise"), key=lambda name: class_totals[name])
    if headroom > 0:
        priority_one = (
            f"The three-policy oracle-union ceiling exceeds {best_policy} by at most {headroom} packets in this retrospective panel. "
            "If arbitration is pursued, the next bounded engineering comparison is a public-information-only deterministic arbiter on a separately authorized development partition."
        )
    else:
        priority_one = (
            "The observed three-policy union offers no packet-level headroom over the strongest single policy; prioritize shared failure reduction before arbitration."
        )
    opportunities = [
        priority_one,
        f"Across all policies, the largest aggregate error class is `{largest_error_class}` ({class_totals[largest_error_class]} policy-packet errors); use it to prioritize the next bounded operator responsibility, not as a causal explanation.",
        "Packets where all three policies are wrong cannot be recovered by choosing among R/Q/N; separate those from complementary errors when scoping the next build.",
        "Treat population and family tables as development diagnostics. Do not route on family identity, correctness labels, or the retrospective oracle-union assignment.",
    ]
    result["prioritized_engineering_opportunities"] = opportunities

    # Outputs are aggregates only. No row-level truth or prediction record is persisted.
    with RESULTS_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(result, stream, sort_keys=True, indent=2, allow_nan=False)
        stream.write("\n")
    with FAMILY_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        for item in family_records:
            stream.write(json.dumps(item, sort_keys=True, separators=(",", ":"), allow_nan=False) + "\n")
    with OPPORTUNITIES_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        stream.write("# FF-UB Rescue R1 — prioritized engineering opportunities\n\n")
        stream.write("**Classification:** retrospective developmental analysis. **Qualification:** HOLD.\n\n")
        for index, item in enumerate(opportunities, 1):
            stream.write(f"{index}. {item}\n")
        stream.write("\nThe oracle-union assignment is not an executable policy. Any learned or deterministic arbiter requires a separately frozen information boundary and authorization.\n")

    outputs = {}
    for path in (RESULTS_PATH, FAMILY_PATH, OPPORTUNITIES_PATH):
        outputs[path.name] = {"bytes": path.stat().st_size, "sha256": sha256_file(path)}
    finished = datetime.now(timezone.utc).isoformat()
    receipt = {
        "schema": "FF_UB_RESCUE_R1_ATLAS_EXECUTION_RECEIPT_V03",
        "analysis_identity": "ff-ub-rescue-50-53-r01-r1-atlas-v03",
        "lab": "Frozen Fabrique",
        "principal_engineer": "Fabbi",
        "contract_sha256": contract_sha,
        "analysis_code_sha256": code_sha,
        "owner_authorization_sha256": contract["input_sha256"]["owner_authorization"],
        "started_utc": started,
        "finished_utc": finished,
        "status": "PASS_RETROSPECTIVE_DEVELOPMENTAL_ATLAS_QUALIFICATION_HOLD",
        "input_sha256": contract["input_sha256"],
        "truth_artifact_opened": "LOCAL-DECISION-LEDGER.jsonl",
        "truth_artifact_sha256": contract["input_sha256"]["authorized_truth_ledger"],
        "truth_fields_consumed": ["correct"],
        "truth_rows_consumed": truth_field_consumed,
        "initial_packets": len(expected),
        "initial_policy_rows": ledger_initial_rows,
        "one_record_per_policy_per_packet": True,
        "prediction_action_correspondence_mismatches": action_correspondence_mismatches,
        "correctness_semantic_mismatches": truth_semantic_mismatches,
        "later_states_scored": False,
        "other_oracle_artifacts_opened": [],
        "family_ids_used_for_routing": False,
        "model_tokenizer_cuda_contact": False,
        "fitting_or_parameter_updates": False,
        "protected_evaluation": False,
        "qualification": "HOLD",
        "incident_family_sensitivity_packets_excluded": excluded_packets,
        "aggregate_output_hashes": outputs,
        "prohibited_or_unperformed_actions": [
            "additional oracle access", "complete-execution rescoring", "fitting", "model/tokenizer/CUDA contact",
            "encoder extraction", "deployment", "canonical promotion", "gold or family driven routing"
        ],
    }
    with RECEIPT_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(receipt, stream, sort_keys=True, indent=2, allow_nan=False)
        stream.write("\n")
    print(json.dumps({"status": receipt["status"], "analysis_identity": receipt["analysis_identity"],
                      "packets": len(expected), "policy_rows": ledger_initial_rows,
                      "incident_family_excluded": excluded_packets, "outputs": outputs}, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except StopAnalysis as exc:
        safe_stop("ANALYSIS_STOP", str(exc))
    except Exception as exc:
        detail = type(exc).__name__
        if not TRUTH_OPENED and isinstance(exc, KeyError) and exc.args:
            detail += ":" + str(exc.args[0])
        safe_stop("UNEXPECTED_EXCEPTION", detail)
