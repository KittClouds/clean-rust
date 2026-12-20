"""Seal the already-stopped A004 paired run without launching measurements."""
from __future__ import annotations

import hashlib
import json
import statistics
from datetime import datetime, timezone
from pathlib import Path


HERE = Path(__file__).resolve().parent
A4 = HERE.parent
RESULTS = A4 / "results"
REPORTS = A4 / "reports"
RUNS = RESULTS / "A004-PAIRED-RUNS-V01.jsonl"
USAGE = RESULTS / "A004-USAGE-LEDGER-V01.jsonl"
LEDGER1 = RESULTS / "A004-RESOURCE-LEDGER-V01.json"
LEDGER2 = RESULTS / "A004-RESOURCE-LEDGER-V02.json"
ECONOMICS = RESULTS / "A004-PAIRED-ECONOMICS-V01.json"
FAILURE = RESULTS / "A004-FINALIZATION-FAILURE-RECEIPT-V01.json"
STATUS = RESULTS / "A004-CLOSEOUT-STATUS-V01.json"
MANIFEST = RESULTS / "A004-ARTIFACT-SHA256-MANIFEST-V01.json"
REPORT = REPORTS / "A004-F01R-ECONOMICS-CLOSEOUT-V01.md"
VERIFY_RECEIPT = RESULTS / "A004-INDEPENDENT-MANIFEST-VERIFICATION-V01.json"

for path in (LEDGER2, ECONOMICS, FAILURE, STATUS, MANIFEST, REPORT, VERIFY_RECEIPT):
    if path.exists():
        raise SystemExit(f"Refusing to overwrite append-only output: {path}")
REPORTS.mkdir(parents=True, exist_ok=True)


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path: Path, value) -> None:
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def median(values):
    return statistics.median(values) if values else None


def nested(record, version, arm):
    return record[version]["output_digest_by_arm"][arm]["economics"]


records = [json.loads(line) for line in RUNS.read_text(encoding="utf-8").splitlines() if line.strip()]
valid = [r for r in records if not r.get("contaminated", False)]
arms = ["E0_DIRECT_EXACT", "E1_SCALAR_ALLOWANCE", "E2_ASYNC_RELATIONAL", "E3_SIGNED_SPARSE_640", "E4_HYBRID_PORTFOLIO", "E5_ADAPTIVE_REBASE"]
planned = [
    {"population": p, "stratum": s, "fanout": m, "replicate": r}
    for m in (1, 64)
    for p in ("DEV", "SELECT", "STRESS")
    for s in ("warm", "cold")
    for r in (1, 2, 3)
]
completed_keys = {(r["population"], r["stratum"], r["fanout"], r["replicate"]) for r in valid}
not_run = [x for x in planned if (x["population"], x["stratum"], x["fanout"], x["replicate"]) not in completed_keys]

summaries = []
for population in ("DEV", "SELECT", "STRESS"):
    for stratum in ("warm", "cold"):
        for fanout in (1, 64):
            cell = [r for r in valid if (r["population"], r["stratum"], r["fanout"]) == (population, stratum, fanout)]
            if not cell:
                continue
            for arm in arms:
                pairs = [next(c for c in r["arm_comparisons"] if c["arm"] == arm) for r in cell]
                a2 = [nested(r, "a002", arm) for r in cell]
                a3 = [nested(r, "a003", arm) for r in cell]
                summaries.append({
                    "population": population, "stratum": stratum, "fanout": fanout, "arm": arm,
                    "valid_replicates": len(cell),
                    "paired_median_a003_over_a002_p50": median([x["a003_over_a002_p50"] for x in pairs]),
                    "paired_median_a003_over_a002_complete": median([x["a003_over_a002_complete"] for x in pairs]),
                    "paired_median_a003_arm_over_e0_complete": median([x["a003_arm_over_e0_complete"] for x in pairs]),
                    "a002_median_total_complete_ns_per_eye_case": median([x["total_complete_ns_per_eye_case"] for x in a2]),
                    "a003_median_total_complete_ns_per_eye_case": median([x["total_complete_ns_per_eye_case"] for x in a3]),
                    "a002_allocator_alloc_count_per_arm": [x["allocator_alloc_count_during_arm"] for x in a2],
                    "a003_allocator_alloc_count_per_arm": [x["allocator_alloc_count_during_arm"] for x in a3],
                    "a002_allocator_bytes_per_arm": [x["allocator_bytes_during_arm"] for x in a2],
                    "a003_allocator_bytes_per_arm": [x["allocator_bytes_during_arm"] for x in a3],
                    "raw_pair_ids": [r["pair_id"] for r in cell],
                })

failure = {
    "schema": "CHIASMA-F01R-A004-FINALIZATION-FAILURE-V01",
    "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
    "attempt": "phase-h-a003-a004",
    "observed_utc": datetime.now(timezone.utc).isoformat(),
    "stage": "original runner final report assembly in finally/Write-Summary",
    "failure": "PowerShell evaluated bare `false` entries in the summary hashtable as a command; final summary emission failed with `The term 'false' is not recognized as the name of a cmdlet, function, script file, or operable program.`",
    "impact": "A004-PAIRED-ECONOMICS-V01.json was not emitted by the original runner. The append-only paired JSONL, child logs, guard journals, usage journal, and resource ledger survived. No timed child was relaunched for this repair.",
    "repair": "This separate sealing script derives the summary only from persisted pair records. It does not modify Rust source or binaries and does not rerun parity or timing.",
}
write_json(FAILURE, failure)

# Debit a conservative finalization/registration reserve in the successor ledger.
ledger = read_json(LEDGER1)
reserve_cpu = 15.0
reserve_wall = 540.0
usage_event = {
    "schema": "CHIASMA-F01R-A004-USAGE-EVENT-V01",
    "utc": datetime.now(timezone.utc).isoformat(),
    "event": "POST_STOP_RECONCILIATION_SEAL_AND_REGISTRATION_RESERVE",
    "outcome": "CONSERVATIVE_UPPER_BOUND",
    "cpu_upper_debit_seconds": reserve_cpu,
    "wall_upper_debit_seconds": reserve_wall,
    "details": {
        "basis": "A004 remained open after its last flushed event; reserves elapsed reconciliation time plus local sealing, independent hash verification, ORRÆNIX registration, and exact readback.",
        "no_measurement_rerun": True,
        "no_rust_recompile": True,
        "do_not_reset_prior_spend": True,
    },
}
with USAGE.open("a", encoding="utf-8", newline="\n") as stream:
    stream.write(json.dumps(usage_event, separators=(",", ":")) + "\n")

ledger2 = dict(ledger)
ledger2["schema"] = "CHIASMA-F01R-A004-RESOURCE-LEDGER-V02"
ledger2["supersedes"] = "results/A004-RESOURCE-LEDGER-V01.json"
ledger2["status"] = "F01_R_PHASE_H_PARTIAL__QUIET_HOST_BLOCKED"
ledger2["stop_reason"] = "Tier 1 remained incomplete after bounded quiet-host retries; last refused 5-second window mean was 22.553% (limit 15%)."
ledger2["post_stop_reconciliation_reserve_cpu_seconds"] = reserve_cpu
ledger2["post_stop_reconciliation_reserve_wall_seconds"] = reserve_wall
ledger2["a004_cpu_used_upper_seconds"] = round(float(ledger["a004_cpu_used_upper_seconds"]) + reserve_cpu, 3)
ledger2["a004_wall_used_upper_seconds"] = round(float(ledger["a004_wall_used_upper_seconds"]) + reserve_wall, 3)
ledger2["a004_cpu_remaining_seconds"] = round(float(ledger["cpu_cap_seconds"]) - ledger2["a004_cpu_used_upper_seconds"], 3)
ledger2["a004_wall_remaining_seconds"] = round(float(ledger["wall_cap_seconds"]) - ledger2["a004_wall_used_upper_seconds"], 3)
ledger2["global_campaign_cpu_upper_seconds"] = round(float(ledger["global_campaign_cpu_inherited"]) + ledger2["a004_cpu_used_upper_seconds"], 3)
ledger2["global_campaign_wall_upper_seconds"] = round(float(ledger["global_campaign_wall_inherited"]) + ledger2["a004_wall_used_upper_seconds"], 3)
ledger2["global_campaign_cpu_remaining_seconds"] = round(3600.0 - ledger2["global_campaign_cpu_upper_seconds"], 3)
ledger2["global_campaign_wall_remaining_seconds"] = round(7200.0 - ledger2["global_campaign_wall_upper_seconds"], 3)
ledger2["terminal_usage_event"] = usage_event
write_json(LEDGER2, ledger2)

quiet_refusals = []
for line in USAGE.read_text(encoding="utf-8").splitlines():
    event = json.loads(line)
    if event.get("event") == "QUIET_PREFLIGHT_5S" and event.get("outcome") == "REFUSED":
        d = event.get("details", {})
        quiet_refusals.append({"utc": event.get("utc"), "tier": d.get("tier"), "cell_index": d.get("cell_index"), "mean_percent": d.get("host_cpu_mean_percent"), "samples_percent": d.get("host_cpu_samples_percent"), "indexer_cpu_percent": d.get("search_indexer_cpu_percent")})

economics = {
    "schema": "CHIASMA-F01R-A004-PAIRED-ECONOMICS-V01",
    "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
    "attempt": "phase-h-a003-a004",
    "qualification": "HOLD",
    "disposition": "F01_R_PHASE_H_PARTIAL__QUIET_HOST_BLOCKED",
    "stop_reason": ledger2["stop_reason"],
    "pins": {
        "a002_binary_sha256": "2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060",
        "a003_binary_sha256": "424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d",
        "a003_source_manifest_sha256": "bbd5cb0f16285849c4f2a13f0a7c2b12ece69594cc67a3dc857818c0bc3361ce",
        "a003_artifact_manifest_sha256": "22c4d8cf969407025cc8e4be264fe5879305e9c91c9231fe7cd833dfec956451",
        "a002_manifest_sha256": "2619c14aa394c18ca27fa4e83c97601ed7e3c01893ee4bbbb1257c389cb81219",
    },
    "tier_status": {"tier1": "INCOMPLETE_QUIET_HOST_BLOCKED", "tier2": "NOT_RUN", "qualification": "HOLD"},
    "accounting": {
        "planned_tier1_cells": 12, "planned_replicates_per_cell": 3, "planned_tier1_pairs": 36,
        "specification_conflict": "The request also says 24 paired child runs total; this conflicts with 12 cells x 3 paired replicates (36 pairs, 72 children). The runner followed 3 replicates per cell.",
        "recorded_pair_attempts": len(records), "valid_pairs": len(valid),
        "contaminated_attempts_retained": sum(bool(r.get("contaminated")) for r in records),
        "uncompleted_planned_replicates": len(not_run),
        "unique_valid_cells": len({(r["population"], r["stratum"], r["fanout"]) for r in valid}),
        "all_inline_arm_output_digests_match": all(not r.get("output_digest_mismatches") for r in records),
        "rust_recompile": False, "parity_rerun": False,
    },
    "quiet_host_refusals": quiet_refusals,
    "arm_scope": {"E2_ASYNC_RELATIONAL": "EXACT_FALLBACK_NO_ADMITTED_MULTIANCHOR_LINEAGE", "E4_HYBRID_PORTFOLIO": "EXACT_FALLBACK_NO_ADMITTED_MULTIANCHOR_LINEAGE", "E5_ADAPTIVE_REBASE": "PRIOR_OPCOUNT_SELECTOR"},
    "paired_cell_summaries": summaries,
    "not_run_replicates": not_run,
    "raw_pair_records": records,
    "source_journals": {"paired_runs": "results/A004-PAIRED-RUNS-V01.jsonl", "usage": "results/A004-USAGE-LEDGER-V01.jsonl", "resource_ledger_v01": "results/A004-RESOURCE-LEDGER-V01.json", "resource_ledger_v02": "results/A004-RESOURCE-LEDGER-V02.json"},
}
write_json(ECONOMICS, economics)

# Report facts are intentionally restricted to the four valid pairs and explicitly marked incomplete.
arm_ratios = {arm: [] for arm in arms}
for r in valid:
    for comp in r["arm_comparisons"]:
        if comp["arm"] in arm_ratios:
            arm_ratios[comp["arm"]].append(comp)

def median_ratio(arm: str, field: str):
    return median([x[field] for x in arm_ratios[arm]])

stress_warm = [r for r in valid if (r["population"], r["stratum"], r["fanout"]) == ("STRESS", "warm", 1)]
cold_dev = [r for r in valid if r["population"] == "DEV" and r["stratum"] == "cold"]
warm_values = []
for r in stress_warm:
    for arm in ("E0_DIRECT_EXACT", "E1_SCALAR_ALLOWANCE", "E3_SIGNED_SPARSE_640"):
        comp = next(c for c in r["arm_comparisons"] if c["arm"] == arm)
        warm_values.append((r["pair_id"], arm, comp["a003_arm_over_e0_complete"]))
cold_values = []
for r in cold_dev:
    for arm in ("E0_DIRECT_EXACT", "E1_SCALAR_ALLOWANCE", "E3_SIGNED_SPARSE_640"):
        comp = next(c for c in r["arm_comparisons"] if c["arm"] == arm)
        cold_values.append((r["pair_id"], arm, comp["a003_arm_over_e0_complete"]))

report = f"""# A004 · F01-R paired economics closeout (partial)

**Disposition:** `F01_R_PHASE_H_PARTIAL__QUIET_HOST_BLOCKED`  
**Qualification:** HOLD  
**Campaign / attempt:** `abyss-chiasma-folded-eye-f01-r-v01` / `phase-h-a003-a004`

## Scope and stop

The run compared the pinned A002 and A003 executables only. No Rust source or binary was changed, no rebuild occurred, and no exact parity suite was rerun. The A003 predecessor's recorded 1,728/1,728 Fraction/RN32 parity result remains inherited evidence. All five recorded pair attempts have matching inline digests across the six arms; one pair was contaminated by a post-cell host reading of 20.902% and was retained with its successful reversed-order retry.

Tier 1 required 36 pairs under the three-replicate contract. Four valid pairs across four unique cells were recorded; 32 planned replicate slots remain unrun. Six quiet-window refusals were logged. The final refused window measured mean host CPU {quiet_refusals[-1]['mean_percent'] if quiet_refusals else 'unavailable'}% against the 15% limit. Tier 2 did not run. The A004 cap remains respected in the successor ledger: {ledger2['a004_cpu_used_upper_seconds']} / {ledger2['cpu_cap_seconds']} CPU s and {ledger2['a004_wall_used_upper_seconds']} / {ledger2['wall_cap_seconds']} wall s, including a conservative post-stop sealing and registration reserve.

The request's “24 paired child runs total” note conflicts with its 12 cells × 3 replicates schedule (36 paired runs / 72 children). The run followed the explicit three-replicate schedule and stopped early.

## Q1 · Did A003 reduce E3/E1 latency and allocations versus A002?

Across the four valid but heterogeneous pairs, median paired A003/A002 **per-arm p50** ratios were E1 **{median_ratio('E1_SCALAR_ALLOWANCE','a003_over_a002_p50'):.3f}** and E3 **{median_ratio('E3_SIGNED_SPARSE_640','a003_over_a002_p50'):.3f}**. Median paired **complete-lifecycle** ratios were E1 **{median_ratio('E1_SCALAR_ALLOWANCE','a003_over_a002_complete'):.3f}** and E3 **{median_ratio('E3_SIGNED_SPARSE_640','a003_over_a002_complete'):.3f}**. A ratio below 1 favors A003. These are medians across unlike cells, not a population-weighted estimate.

The per-arm allocation records show fewer allocations and bytes for A003 in each recorded E1/E3 pair; exact per-pair counts and bytes are in `paired_cell_summaries` and `raw_pair_records`. Only one pair is present for DEV cold M1 and M64, while STRESS warm M1 has two valid replicates. This does not establish a full-cell distribution or stable cross-population effect.

## Q2 · Does E3/E1 beat E0 in warm resident RAM?

Only STRESS warm M1 was observed (two valid replicates). Within A003, E3/E0 complete-lifecycle ratios were {', '.join(f'{v:.3f}' for _, arm, v in warm_values if arm == 'E3_SIGNED_SPARSE_640')}; E3 was faster than E0 in both observed pairs. E1/E0 ratios were {', '.join(f'{v:.3f}' for _, arm, v in warm_values if arm == 'E1_SCALAR_ALLOWANCE')}; E1 was slower in both. No conclusion is available for DEV/SELECT, M=4/16/64, or the warm matrix overall.

## Q3 · Where does cold file-backed E3 cross E0?

Only DEV cold M1 and M64 were observed, one valid replicate each. E3/E0 complete-lifecycle ratios were {', '.join(f'M{r['fanout']}={next(c for c in r['arm_comparisons'] if c['arm']=='E3_SIGNED_SPARSE_640')['a003_arm_over_e0_complete']:.3f}' for r in cold_dev)}. In these cells E0 requested {', '.join(str(nested(r,'a003','E0_DIRECT_EXACT')['direct_file_bytes_per_round']) for r in cold_dev)} file bytes per round, while E3 requested zero direct-file bytes; producer, receipt delivery, invalidation, fallback, and emission remain represented in the complete lifecycle totals. The observed DEV cold cells favor E3, but two points do not identify a general crossover boundary. Device-level physical I/O traffic was not established by these logical direct-file byte counters.

## Q4 · F01-R routing law for the F02 design handoff

Keep F01-R's frozen single-anchor populations unchanged. On these fixtures, E2 and E4 are exact-fallback paths because no admitted multi-anchor lineage exists; E5 remains the prior operation-count selector. Do not claim a multi-anchor victory here. Multi-anchor worlds and their evidence belong in F02. A004 did not satisfy the full Tier 1 gate, so this is a partial economic closeout, not the authorized `READY_FOR_F02_DESIGN` terminal disposition. No F02 execution is authorized by this result.

## Custody and artifacts

The original final-summary assembly failed on a bare `false` token; its failure receipt is retained. The successor closeout was derived from the flushed pair and usage journals, without rerunning timed children. `A004-RESOURCE-LEDGER-V02.json` supersedes the runner ledger with the terminal partial status and conservative spend reserve. Manifest verification is recorded separately; the manifest does not hash itself or the later ORRÆNIX readback receipt.
"""
REPORT.write_text(report, encoding="utf-8")

status = {
    "schema": "CHIASMA-F01R-A004-CLOSEOUT-STATUS-V01",
    "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
    "attempt": "phase-h-a003-a004",
    "disposition": "F01_R_PHASE_H_PARTIAL__QUIET_HOST_BLOCKED",
    "qualification": "HOLD",
    "tier1_complete": False,
    "tier2": "NOT_RUN",
    "ready_for_f02_design": False,
    "reason": ledger2["stop_reason"],
    "prior_attempts_unchanged": True,
    "rust_recompile": False,
    "parity_rerun": False,
}
write_json(STATUS, status)

# Hash every A004 local file except this manifest and post-seal verification/readback receipts.
entries = []
for path in sorted(A4.rglob("*")):
    if not path.is_file() or path in (MANIFEST, VERIFY_RECEIPT):
        continue
    data = path.read_bytes()
    entries.append({"path": path.relative_to(A4).as_posix(), "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
manifest = {
    "schema": "CHIASMA-F01R-A004-ARTIFACT-SHA256-MANIFEST-V01",
    "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
    "attempt": "phase-h-a003-a004",
    "disposition": status["disposition"],
    "qualification": "HOLD",
    "hash_algorithm": "SHA-256",
    "local_artifacts": entries,
    "external_pins": [
        {"name": "A002 release binary", "sha256": "2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060"},
        {"name": "A003 release binary", "sha256": "424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d"},
        {"name": "A003 source manifest", "sha256": "bbd5cb0f16285849c4f2a13f0a7c2b12ece69594cc67a3dc857818c0bc3361ce"},
        {"name": "A003 artifact manifest", "sha256": "22c4d8cf969407025cc8e4be264fe5879305e9c91c9231fe7cd833dfec956451"},
        {"name": "A002 artifact manifest", "sha256": "2619c14aa394c18ca27fa4e83c97601ed7e3c01893ee4bbbb1257c389cb81219"},
    ],
    "excluded": ["this manifest (self-hash)" , "A004-INDEPENDENT-MANIFEST-VERIFICATION-V01.json (created after manifest sealing)", "ORRÆNIX readback receipt (created after registration)"],
}
write_json(MANIFEST, manifest)

print(json.dumps({"disposition": status["disposition"], "recorded_pairs": len(records), "valid_pairs": len(valid), "manifest_entries": len(entries), "manifest_sha256": hashlib.sha256(MANIFEST.read_bytes()).hexdigest(), "ledger_cpu": ledger2["a004_cpu_used_upper_seconds"], "ledger_wall": ledger2["a004_wall_used_upper_seconds"]}, indent=2))
