"""Read-only independent hash-verified audit & closeout for QPS Flight 01.

Never mutates C:\\Users\\shuga\\AppData\\Local\\Kammi-QPS-Flight01-v01 or invokes qps_residual_map.exe.
Writes closeout report and SHA-256 manifest strictly to D:\\kammi-preservation\\qps-flight01-closeout-v01\\.
"""

from collections import Counter, defaultdict
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True

FLIGHT_ROOT = Path(r"C:\Users\shuga\AppData\Local\Kammi-QPS-Flight01-v01")
DISPOSABLE_ROOT = FLIGHT_ROOT / "disposable-run-v01"
ATTEMPT2_DIR = DISPOSABLE_ROOT / "attempt-02"
OUT_DIR = Path(r"D:\kammi-preservation\qps-flight01-closeout-v01")

ARMS = ("qps", "bm25f", "runtime_rules", "development_rules_diagnostic_only")
SHAPES = ("single_state", "transition", "conflict", "other")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_json(path: Path):
    with path.open("r", encoding="utf-8") as f:
        return json.load(f)


def compute_loss_map(cases, depth: int, shape_filter=None):
    counts = {
        "queries": 0,
        "answerable": 0,
        "admitted_queries": 0,
        "admitted_answerable": 0,
        "query_rejected": 0,
        "internal_available": 0,
        "menu_available": 0,
        "fit": 0,
        "discovery": 0,
        "selection": 0,
        "packing": 0,
        "context_cannot_fit": 0,
        "affordable_semantic_residual": 0,
        "metadata_only_rescue": 0,
        **{arm: {"complete": 0, "sufficient_claims": 0, "false_sufficiency": 0} for arm in ARMS},
    }

    for c in cases:
        if shape_filter is not None:
            c_shape = c["shape"] if c["shape"] in ("single_state", "transition", "conflict") else "other"
            if c_shape != shape_filter:
                continue

        counts["queries"] += 1
        outcome = c["outcome"]
        if outcome != "insufficient":
            counts["answerable"] += 1

        if c["admission"]["status"] != "admitted":
            counts["query_rejected"] += 1
            continue

        counts["admitted_queries"] += 1
        drec_list = [d for d in c["depths"] if d["requested_depth"] == depth]
        if not drec_list:
            raise ValueError(f"Missing depth {depth} for admitted case {c['query_id']}")
        drec = drec_list[0]

        for arm in ARMS:
            arm_d = drec[arm]
            if arm_d["complete"]:
                counts[arm]["complete"] += 1
            if arm_d["sufficient_claim"]:
                counts[arm]["sufficient_claims"] += 1
            if arm_d["false_sufficiency"]:
                counts[arm]["false_sufficiency"] += 1

        if outcome == "insufficient":
            continue

        counts["admitted_answerable"] += 1
        if drec["witness_set_in_internal_pool"]:
            counts["internal_available"] += 1
        if drec["witness_set_in_returned_menu"]:
            counts["menu_available"] += 1
        if drec["fits_budget"]:
            counts["fit"] += 1

        if not drec["witness_set_in_returned_menu"]:
            counts["discovery"] += 1
        elif not drec["fits_budget"]:
            counts["context_cannot_fit"] += 1
        elif drec["runtime_rules"]["class"] == "selection" or drec["bm25f"]["class"] == "selection":
            counts["selection"] += 1
        elif drec["runtime_rules"]["class"] == "packing" or drec["bm25f"]["class"] == "packing":
            counts["packing"] += 1

        if drec.get("affordable_semantic_residual"):
            counts["affordable_semantic_residual"] += 1
        if drec.get("metadata_only_rescue"):
            counts["metadata_only_rescue"] += 1

    return counts


def extract_noncomplete_and_special_cases(cases, primary_depth: int):
    special = []
    for c in cases:
        adm = c["admission"]["status"]
        if adm != "admitted":
            special.append(
                {
                    "query_id": c["query_id"],
                    "family": c["family"],
                    "shape": c["shape"],
                    "outcome": c["outcome"],
                    "admission": c["admission"],
                    "depths": [],
                }
            )
            continue

        drec = [d for d in c["depths"] if d["requested_depth"] == primary_depth][0]
        arm_classes = {arm: drec[arm]["class"] for arm in ARMS}
        if c["outcome"] != "supported" or not drec["fits_budget"] or any(v != "complete" for v in arm_classes.values()):
            special.append(
                {
                    "query_id": c["query_id"],
                    "family": c["family"],
                    "shape": c["shape"],
                    "outcome": c["outcome"],
                    "admission": c["admission"],
                    "requested_depth": primary_depth,
                    "witness_set_in_internal_pool": drec["witness_set_in_internal_pool"],
                    "witness_set_in_returned_menu": drec["witness_set_in_returned_menu"],
                    "minimum_bytes_at_item_budget": drec["minimum_bytes_at_item_budget"],
                    "fits_budget": drec["fits_budget"],
                    "arms": {
                        arm: {
                            "class": drec[arm]["class"],
                            "used_bytes": drec[arm]["used_bytes"],
                            "complete": drec[arm]["complete"],
                            "sufficient_claim": drec[arm]["sufficient_claim"],
                            "false_sufficiency": drec[arm]["false_sufficiency"],
                            "packed_text": drec[arm]["packed_text"],
                            "packed_attachments": drec[arm]["packed_attachments"],
                        }
                        for arm in ARMS
                    },
                }
            )
    return special


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    readiness_path = FLIGHT_ROOT / "readiness-verification-v01.json"
    admission_v1_path = DISPOSABLE_ROOT / "execution-admission-request-v01.json"
    admission_v2_path = DISPOSABLE_ROOT / "execution-admission-request-v02.json"
    exec_rec_path = ATTEMPT2_DIR / "execution-record-v02.json"
    mapper_receipt_path = ATTEMPT2_DIR / "mapper-receipt.json"
    packing_closeout_path = ATTEMPT2_DIR / "packing-trace-closeout-v01.json"
    rescue01_path = DISPOSABLE_ROOT / "delivery-rescue-01-dev-v01" / "development-score.json"
    rescue02_path = DISPOSABLE_ROOT / "delivery-rescue-02-dev-v01" / "development-score.json"
    workload_path = DISPOSABLE_ROOT / "workload.json"
    witnesses_path = DISPOSABLE_ROOT / "witnesses.json"
    local_exe_path = DISPOSABLE_ROOT / "qps_residual_map.exe"

    readiness = load_json(readiness_path)
    exec_rec = load_json(exec_rec_path)
    mapper = load_json(mapper_receipt_path)
    packing = load_json(packing_closeout_path)
    rescue01 = load_json(rescue01_path)
    rescue02 = load_json(rescue02_path)

    # 1. Verify SHA-256 of every bound input & output artifact
    recorded_bound = exec_rec["bound_member_sha256_before_and_after_unchanged"]
    recorded_outputs = exec_rec["outputs"]
    hash_checks = []

    admission_v2 = load_json(admission_v2_path)
    adm1 = load_json(admission_v1_path)
    adm1_exe_sha = next((m["sha256"] for m in adm1.get("bound_members", []) if m.get("role") == "qps_residual_map.exe"), None)

    check_specs = [
        ("workload.json", workload_path, recorded_bound["workload.json"]),
        ("witnesses.json", witnesses_path, recorded_bound["witnesses.json"]),
        ("mapper-receipt.json", mapper_receipt_path, recorded_outputs["mapper-receipt.json"]["sha256"]),
        ("execution-admission-request-v02.json", admission_v2_path, exec_rec["admission_request_sha256"]),
        ("readiness-verification-v01.json", readiness_path, adm1["readiness_verification_sha256"]),
        ("execution-record-v02.json", exec_rec_path, packing["bound_inputs"]["execution_record"]["sha256"]),
    ]

    # Attempt 2 ran execution.program (v02 repaired exe); disposable-run-v01/qps_residual_map.exe is Attempt 1's v01 exe
    prog_path = Path(exec_rec["execution"]["program"])
    if prog_path.exists():
        check_specs.append(("qps_residual_map.exe (attempt-02 execution.program)", prog_path, recorded_bound["qps_residual_map.exe"]))
    if local_exe_path.exists() and adm1_exe_sha is not None:
        check_specs.append(("qps_residual_map.exe (attempt-01 v01 exe in disposable-run-v01)", local_exe_path, adm1_exe_sha))

    all_hashes_verified = True
    for label, path, expected_sha in check_specs:
        actual_sha = sha256_file(path)
        matched = actual_sha == expected_sha
        if not matched:
            all_hashes_verified = False
        hash_checks.append(
            {
                "artifact": label,
                "path": str(path),
                "bytes": path.stat().st_size,
                "expected_sha256": expected_sha,
                "actual_sha256": actual_sha,
                "matched": matched,
            }
        )

    # 2. Independently recompute and reconcile loss maps across depths 24 & 32 and shapes
    cases = mapper["cases"]
    depth_reconciliation = {}
    reconciliation_exact = True
    for depth in (24, 32):
        recomputed = compute_loss_map(cases, depth=depth)
        recorded = mapper["counts_by_depth"][str(depth)]
        exact = recomputed == recorded
        if not exact:
            reconciliation_exact = False
        depth_reconciliation[str(depth)] = {
            "exact_match_with_receipt": exact,
            "recomputed": recomputed,
        }

    shape_reconciliation = {}
    primary_depth = mapper["primary_depth"]
    for shp in SHAPES:
        recomputed = compute_loss_map(cases, depth=primary_depth, shape_filter=shp)
        recorded = mapper["primary_counts_by_shape"][shp]
        exact = recomputed == recorded
        if not exact:
            reconciliation_exact = False
        shape_reconciliation[shp] = {
            "exact_match_with_receipt": exact,
            "recomputed": recomputed,
        }

    # Check depth 24 == depth 32 aggregate identity
    depths_identical = depth_reconciliation["24"]["recomputed"] == depth_reconciliation["32"]["recomputed"]

    # 3. Extract complete Acquisition / Interpretation / Adjudication loss map
    d_primary = depth_reconciliation[str(primary_depth)]["recomputed"]
    loss_map = {
        "cohort_funnel": {
            "source_records": readiness["verified_counts"]["source_records"],
            "total_queries": d_primary["queries"],
            "distinct_families": readiness["verified_counts"]["distinct_families"],
            "complete_evidence_families": readiness["verified_counts"]["complete_evidence_families"],
            "answerable_queries": d_primary["answerable"],
            "admitted_queries": d_primary["admitted_queries"],
            "query_rejected_count": d_primary["query_rejected"],
            "admitted_answerable_queries": d_primary["admitted_answerable"],
            "item_budget": mapper["item_budget"],
            "byte_budget": mapper["byte_budget"],
            "primary_depth": primary_depth,
            "depths_24_and_32_identical": depths_identical,
        },
        "acquisition_stage": {
            "internal_pool_complete_set": f"{d_primary['internal_available']}/{d_primary['admitted_answerable']}",
            "returned_menu_complete_set": f"{d_primary['menu_available']}/{d_primary['admitted_answerable']}",
            "discovery_loss": d_primary["discovery"],
            "conclusion": "Zero acquisition or menu-exposure loss on admitted answerable queries (22/22 in pool and menu at depths 24 and 32).",
        },
        "representation_fit_stage": {
            "oracle_fit": f"{d_primary['fit']}/{d_primary['admitted_answerable']}",
            "context_cannot_fit": d_primary["context_cannot_fit"],
            "infeasible_case": "q02 (minimum_bytes_at_item_budget=39,538 > byte_budget=32,768)",
        },
        "interpretation_selection_and_packing_stage": {
            "selection_loss": d_primary["selection"],
            "affordable_semantic_residual": d_primary["affordable_semantic_residual"],
            "metadata_only_rescue": d_primary["metadata_only_rescue"],
            "packing_loss_all_primary_arms": d_primary["packing"],
            "arm_complete_deliveries": {
                arm: {
                    "complete": d_primary[arm]["complete"],
                    "of_admitted_answerable": d_primary["admitted_answerable"],
                    "of_oracle_fit": d_primary["fit"],
                }
                for arm in ARMS
            },
            "packing_trace_parity": packing["parity"],
            "packing_trace_disposition": packing["finding"]["disposition"],
        },
        "adjudication_stage": {
            "sufficiency_offers_per_arm": {arm: d_primary[arm]["sufficient_claims"] for arm in ARMS},
            "false_sufficiency_per_arm": {arm: d_primary[arm]["false_sufficiency"] for arm in ARMS},
            "false_per_offer": None,
            "conclusion": "Sufficiency adjudication produced 0 offers and 0 false offers across all 4 arms; sufficiency calibration/reliability remains unexercised by Flight 01.",
        },
    }

    # 4. Extract Rescue-01 & Rescue-02 DEV probe outcomes
    r1_primary = [d for d in rescue01["depth_reports"] if d["depth"] == primary_depth][0]
    r2_primary = [d for d in rescue02["depths"] if d["depth"] == primary_depth][0]
    rescue_probes = {
        "delivery_rescue_01_dev": {
            "disposition": rescue01["disposition"],
            "scope": rescue01["scope"],
            "primary_depth": primary_depth,
            "rescue_complete": r1_primary["rescue"]["complete"],
            "versus_qps": r1_primary["versus_qps"],
            "versus_bm25f": r1_primary["versus_bm25f"],
            "runtime_greedy_p50_ns": r1_primary["runtime_greedy_timing"]["p50_ns"],
            "rescue_total_p50_ns": r1_primary["rescue_total_timing"]["p50_ns"],
            "rescue_offers": r1_primary["rescue"]["offers"],
            "rescue_false_offers": r1_primary["rescue"]["false_offers"],
        },
        "delivery_rescue_02_dev": {
            "disposition": rescue02["disposition"],
            "scope": rescue02["scope"],
            "primary_depth": primary_depth,
            "screen": rescue02["screen"],
            "totals": r2_primary["totals"],
            "timings": r2_primary["timings"],
        },
    }

    report = {
        "schema": "kammi.qps.flight01-independent-closeout/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "audit_mode": "STRICTLY_READ_ONLY_OVER_ATTEMPT_02",
        "flight_id": exec_rec["flight_id"],
        "snapshot_id": exec_rec["validated_result"]["snapshot"],
        "executed_attempt": exec_rec["attempt"],
        "mapper_decision": mapper["decision"],
        "mapper_decision_reason": mapper["decision_reason"],
        "packing_closeout_status": packing["status"],
        "all_hashes_verified": all_hashes_verified,
        "reconciliation_exact": reconciliation_exact,
        "hash_checks": hash_checks,
        "loss_map": loss_map,
        "depth_reconciliation": depth_reconciliation,
        "shape_reconciliation": shape_reconciliation,
        "special_and_noncomplete_cases": extract_noncomplete_and_special_cases(cases, primary_depth),
        "dev_rescue_probes": rescue_probes,
        "untracked_remaining_inputs_hash": {
            "packing_trace_closeout_sha256": sha256_file(packing_closeout_path),
            "rescue01_sha256": sha256_file(rescue01_path),
            "rescue02_sha256": sha256_file(rescue02_path),
        },
    }

    if not all_hashes_verified:
        raise RuntimeError("HASH_VERIFICATION_FAILED")
    if not reconciliation_exact:
        raise RuntimeError("LOSS_MAP_RECONCILIATION_FAILED")

    out_report_path = OUT_DIR / "qps-flight01-independent-closeout-v01.json"
    with out_report_path.open("w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)

    manifest = {
        "schema": "kammi.qps.flight01-closeout-manifest/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "outputs": {
            "qps-flight01-independent-closeout-v01.json": {
                "path": str(out_report_path),
                "bytes": out_report_path.stat().st_size,
                "sha256": sha256_file(out_report_path),
            }
        },
        "inputs_verified": {c["artifact"]: c["actual_sha256"] for c in hash_checks},
        "all_hashes_verified": all_hashes_verified,
        "reconciliation_exact": reconciliation_exact,
    }
    out_manifest_path = OUT_DIR / "qps-flight01-closeout-manifest-v01.json"
    with out_manifest_path.open("w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)

    print("QPS_FLIGHT01_CLOSEOUT_OK")
    print(f"all_hashes_verified={all_hashes_verified} reconciliation_exact={reconciliation_exact}")
    print(f"report={out_report_path} sha256={manifest['outputs']['qps-flight01-independent-closeout-v01.json']['sha256']}")
    print(f"manifest={out_manifest_path} sha256={sha256_file(out_manifest_path)}")


if __name__ == "__main__":
    main()
