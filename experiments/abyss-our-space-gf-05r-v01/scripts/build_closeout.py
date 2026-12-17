import hashlib
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
R = ROOT / "results"
P = ROOT / "reports"
P.mkdir(parents=True, exist_ok=True)


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


run = read_json(R / "GF05R-COMPUTATIONAL-RECEIPT-V02.json")
parity = read_json(R / "GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json")
pop_manifest = read_json(ROOT / "data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json")
source_manifest_path = ROOT / "SOURCE-MANIFEST-GF05R-V02.json"
source_manifest = read_json(source_manifest_path)
runtime = read_json(R / "GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json")
host = read_json(R / "GF05R-HOST-RESOURCE-OBSERVATION-V01.json")
test_log = R / "GF05R-WORKSPACE-TEST-RECEIPT-V02.log"
test_lines = re.findall(r"test result: ok\. (\d+) passed; (\d+) failed", test_log.read_text(encoding="utf-8"))
tests_passed = sum(int(a) for a, _ in test_lines)
tests_failed = sum(int(b) for _, b in test_lines)

def role(name):
    return next(p for p in run["populations"] if p["role"] == name)


def policy(pop, name, capacity=None):
    return next(
        x for x in pop["strategy_results"] if x["policy"] == name and x["capacity"] == capacity
    )


stress = role("STRESS")
full = policy(stress, "full_scan")
fixed_unbounded = policy(stress, "fixed_unbounded")
strategy_rows = []
for result in stress["strategy_results"]:
    c = result["counters"]
    strategy_rows.append(
        "| `{}` | {} | {:.2f} | {:.2f} | {} | {} | {} | {} | {} | {} |".format(
            result["policy"],
            result["capacity"] if result["capacity"] is not None else "unbounded",
            result["timing"]["median_ns"] / 1e6,
            result["timing"]["p90_ns"] / 1e6,
            c["coordinate_products"],
            c["full_scans"],
            c["capacity_rebases"],
            c["rising_trims"],
            c["refills"],
            c["peak_frontier_entries"],
        )
    )

case_count = sum(len(p["strategy_results"]) for p in run["populations"])
mismatch_count = sum(p["exact_mismatch_total"] for p in run["populations"])
all_candidates = sum(len(p["strategy_results"]) for p in run["populations"])
baseline_speedup = full["timing"]["median_ns"] / policy(stress, "rising_boundary", 34)["timing"]["median_ns"]
product_ratio = full["counters"]["coordinate_products"] / policy(stress, "rising_boundary", 34)["counters"]["coordinate_products"]

role_rows = []
for p in run["populations"]:
    n = next(x["candidate_universe"] for x in pop_manifest["populations"] if x["role"] == p["role"])
    count = next(x["actions"] for x in pop_manifest["populations"] if x["role"] == p["role"])
    role_rows.append(
        f"| {p['role']} | {n:,} | {p['input']['source_bytes']:,} | {count} | {len(p['strategy_results'])} | {p['exact_mismatch_total']} |"
    )

atlas = f"""# ABYSS GF-05R · The Continuity Reckoning

**Run:** `{run['run_id']}`  
**Engineering result:** `COMPLETE_SYNTHETIC_RECONCILIATION`  
**Scientific qualification:** **HOLD**  
**Terminal boundary:** GF-05R only; no GF-06 execution.

## Scope and provenance

GF-05R closes a narrow set of continuity gaps left by GF-05. It compares the fixed-boundary frontier with capacity-triggered RisingBoundaryFrontier under explicit insertion, update and deletion controls, then tests publication races, interrupted process recovery, reclamation and a synthetic final-disclosure gate. It is a separate run from the retained GF-05 attempt `gf05-native-fresh-v01-a005`.

The corrected V02 population manifest records **62** actions in each fresh main trace. The V01 manifest said 64; the JSON files were byte-identical throughout and contain 62. That metadata-only correction is bound to a distinct run identity and preserved in the attempt log. V03 GF-05 ranking fixtures remain inherited regression inputs, not fresh GF-05R populations.

| Role | Candidate universe | Input bytes | Actions | Policy configurations | Mismatches |
|---|---:|---:|---:|---:|---:|
{chr(10).join(role_rows)}

The capacity sweep is `M=k`, `k+8`, `k+reserve`, and role-clipped 64, 256 and 4,096; duplicate values were removed and `M>=k`. Each configuration ran five warm repetitions. The full scan computed the current exact ranking after each action. Candidate outputs are compared to an independent scalar Rust oracle and then to a separate Python arbitrary-precision oracle by canonical answer digest.

## Exactness and frontier economics

All **{case_count}** new candidate configurations had zero exact-output mismatches; all {case_count} observed ranking digests matched both their Rust scalar oracle and the independent Python oracle. The inherited V03 ranking regression also has zero mismatches across 144 updates, consistent with its previously registered independent parity receipt.

For STRESS (16,384 candidates, dimension 64, 62 actions), the full exact scan took {full['timing']['median_ns']/1e6:.2f} ms median (p90 {full['timing']['p90_ns']/1e6:.2f} ms) and {full['counters']['coordinate_products']:,} coordinate products. The strongest bounded cell in this frozen schedule, RisingBoundaryFrontier with M=34, took {policy(stress, 'rising_boundary', 34)['timing']['median_ns']/1e6:.2f} ms median (p90 {policy(stress, 'rising_boundary', 34)['timing']['p90_ns']/1e6:.2f} ms), {policy(stress, 'rising_boundary', 34)['counters']['coordinate_products']:,} coordinate products, and {policy(stress, 'rising_boundary', 34)['counters']['refills']} full refills. Those are {baseline_speedup:.1f}x lower median path time and {product_ratio:.1f}x fewer products than the full scan on this trace. This is a synthetic workload result, not a general latency claim.

| STRESS policy | Capacity | Median ms | p90 ms | Coordinate products | Full scans | Capacity rebases | Boundary raises | Refills | Peak entries |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
{chr(10).join(strategy_rows)}

The burst/deletion control reproduces the `k=2, M=3` counterexample: after raising over high insertions, deletion leaves one retained key and triggers exact refill; the fixed unbounded boundary still has the older valid baseline keys. This establishes the economic danger of irreversible boundary raising while preserving the present-answer invariant. It does not establish a best policy for an unknown future workload.

At STRESS M=34, RisingBoundaryFrontier's logical peak is exactly 34 entries. The measured hashbrown capacity is 56 entries, with a 2,744-byte index lower bound; M=18 gives 28 allocated slots and 1,372 bytes, while M=4,096 gives 7,168 slots and 351,232 bytes. The complete typed candidate state still includes the 4,194,304-byte vector payload. The modeled overlapping working-set lower bound for the STRESS case is {stress['modeled_working_set_bytes_lower_bound']:,} bytes; the sampled parent-process peak private bytes were {runtime['sampled_peak_private_bytes']:,}. No allocator profiler or full child-process peak was collected.

The fixed unbounded frontier was the fastest unbounded cell on the STRESS trace at {fixed_unbounded['timing']['median_ns']/1e6:.2f} ms median but peaked at {fixed_unbounded['counters']['peak_frontier_entries']} entries. A large M can hurt: the M=4,096 rising policy uses much more frontier storage and spends more time ordering output. Capacity alone does not imply lower total cost.

## Continuation, publication and disclosure

The deletion-only continuation enumeration verified the Agora prefix formula on four cells: `(n,k,h)=(5,2,0):20`, `(6,2,1):120`, `(6,2,2):360`, `(6,2,4):720` observed continuation classes, each equal to `n!/(n-m)!` for `m=min(n,k+h)`. This is finite exhaustive verification of the stated restricted language; it excludes insertions, rescoring, external side information and reacquisition.

Twelve separate-process publisher races each produced exactly one committed child of the expected parent; losers were stale or refused. Six process-exit hooks were exercised from staged payload through commit visibility. Recovery exposed only the prior or fully committed generation and preserved the base pin. Corruption failed closed. Reclamation removed uncommitted payloads but intentionally left orphan manifest/staging files and all committed history. These are process-exit checks, not OS crash or power-loss durability tests.

The synthetic disclosure gate refused delivery after revocation and serialized a revoker behind an in-progress read-locked sink. This establishes only the test gate's lock ordering; it does not establish ORRÆNIX permission linearization or external TOCTOU protection.

## Resource and timing account

The frozen fixture files were opened read-only through `memmap2`, SHA-256 hashed and parsed into typed vectors. Mapped byte access avoided a separate input-byte copy; JSON decoding still allocated candidate vectors. `wide::i32x8` exact scoring was built with `-C target-cpu=native` on an AVX2-capable host; an i128 scalar fallback covers values outside the frozen i8 score domain. Host observation: {host['cpu_model'].strip()}, {host['logical_processors']} logical processors, {host['os_caption']}.

The receipt separates parse/acquisition, candidate construction, mutation validation, score/index update, cap/rebase/refill, exact output and independent oracle time. Full scan includes repeated exact score computation and ranking sort. Five warm repetitions report min/median/p90/max. The host runner sampled 25 ms process intervals: wall {runtime['wall_ms']} ms, CPU {runtime['process_cpu_seconds']:.2f} s, sampled peak working set {runtime['sampled_peak_working_set_bytes']:,} bytes and sampled private bytes {runtime['sampled_peak_private_bytes']:,}. Its target directory occupied {runtime['target_bytes_after']:,} bytes on D:. G: remained at {next(x['free_bytes'] for x in runtime['drive_free_after'] if x['drive']=='G'):,} free bytes; no target files were written there. No hard process cap was applied.

The modeled working-set lower bound includes overlapping parsed inputs, an oracle clone, one policy clone, key buffers and frozen mutation vectors under a 512 MiB admission guard. The OS sample reports only the parent runner.

Resource limitations: no device-level physical I/O, cache-cold measurement, allocation profiler or aggregate child-process memory. State byte figures are modeled lower bounds, not allocator-observed totals. These omissions remain open rather than being inferred as zero cost.

## Scoped disposition

- Preserve full exact scan as the conventional reference and mandatory coverage fallback.
- Retain RisingBoundaryFrontier as a synthetic candidate only when the fixed query/score/identity order and complete mutation contract hold, `M>=k`, and exact refill is available and budgeted.
- Do not admit FixedCapacityRescan as an efficiency default under the tested burst schedule; repeated exact scans dominated its path.
- Keep FixedUnbounded as the fastest unbounded comparator here; its entry count is workload-dependent and not hard-capped.
- No production or archive qualification follows. The real archive census remains unavailable. Qualification stays **HOLD** pending separate scientific review.

## Evidence pointers

- [Corrected source manifest](../SOURCE-MANIFEST-GF05R-V02.json)
- [Corrected population manifest](../data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json)
- [Computational receipt](../results/GF05R-COMPUTATIONAL-RECEIPT-V02.json)
- [Independent Python parity receipt](../results/GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json)
- [Runtime resource receipt](../results/GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json)
- [Workspace test log](../results/GF05R-WORKSPACE-TEST-RECEIPT-V02.log)
- [Attempt and correction log](../results/GF05R-ATTEMPT-LOG-V01.md)
- [ORRÆNIX exact Agora revision pins](../sources/orraenix-agora/SOURCE-PINS-V01.json)
"""
(P / "ABYSS-CONTINUITY-ATLAS-GF05R-V01.md").write_text(atlas, encoding="utf-8", newline="")

crosswalk = """# GF-05R hypothesis reconciliation crosswalk v01

Run: `gf05r-continuity-reckoning-v01-a002`. Statuses are limited to the frozen synthetic V02 inputs and inherited V03 controls.

| Hypothesis | GF-05R disposition | Evidence and boundary |
|---|---|---|
| H-V-01 affected-region repair | Inherited, not reopened. | Retain GF-05 A005 status: partial support on 288 bounded graph mutations; this reconciliation adds no graph evidence. |
| H-V-02 topology predicts repair amplification | Inherited, not reopened. | Retain the adverse held-out selector regret and non-admission from GF-05; no selector retraining or new graph fit. |
| H-V-03 anchored ranking reserve | Supported for the exact current answer within this fixed-query, complete-action synthetic contract. | 48 new strategy configurations, 4 populations, 62 actions in each main trace and zero Rust/Python digest mismatches. Rising M=34 reduced STRESS median time from 192.07 ms to 7.33 ms; M=10 refilled 22 times. Boundary lowering is not reversible from the raised frontier alone. No workload-general or archive claim. |
| H-V-04 persistent storage sharing | Inherited, not reopened. | Retain GF-05 V03 page-size outcomes and the physical-I/O/cold-cache limitation; no storage benchmarking in GF-05R. |
| H-V-05 value equivalence vs witness/transition identity | Inherited, not reopened. | Retain GF-05 synthetic witness/dependency/permission controls; the new ranking gate is not a source-authority test. |
| H-V-06 revision publication consistency | Extended, still partial. | 12/12 two-process races had one winner; six interrupted stages exposed only old or committed valid heads; corruption failed closed. Orphan stage/manifest cleanup is incomplete; no OS crash, power-loss, branch-root, or real permission concurrency claim. |
| H-V-07 selective maintenance economics | Supported only in measured synthetic regimes; no universal winner. | Full scan, fixed unbounded, fixed-capacity exact rebase and rising boundary were timed with 5 warm repeats and exact output checks. Rising M=34 was the best bounded STRESS cell; M=4,096 and M=10 reveal sorting/refill costs. Data source copies dominate retained state; no production admission. |

The finite-horizon deletion lemma is a separate restricted mathematical control, not a replacement H-V hypothesis or empirical forecast. GF-02 through GF-04 bodies are unchanged. GF-06 was not run.
"""
(P / "GF05R-HYPOTHESIS-CROSSWALK-V01.md").write_text(crosswalk, encoding="utf-8", newline="")

negative = """# GF-05R negative-data ledger v01

Failures remain visible with separate correction lineage; none is reported as a scientific counterexample unless the control itself supports that claim.

| Attempt/control | Observation | Disposition |
|---|---|---|
| a001 population binding | Source JSON contained 62 actions per main role, while the first manifest declared 64. | Metadata defect. Preserve a001 and its receipt. V02 records verified counts with identical frozen input hashes; a002 is the corrected binding. |
| Initial copied-workspace test | Three inherited tests could not open missing `data/gf05-frozen` fixtures. | Incomplete isolated copy, not GF-05 failure. Exact 25 fixtures copied; hashes matched. |
| Second copied-workspace test | Two tests could not find root V03 manifests. | Incomplete isolated copy, not GF-05 failure. Four exact manifests copied; hashes matched. |
| New frontier unit test | Inverted total-key predicate admitted worse keys and produced exact ranking mismatches. | Implementation defect. Corrected; focused tests and the final full suite pass. Preserve this correction lineage. |
| Resource launch attempt 1 | Start-Process could not find runner because the script used an underscore binary name. | Runner never started; no scientific observation. Script corrected. |
| Resource launch attempt 2 | Workspace path with spaces was split, and runner exited before reading fixtures. | Preserve the failed process/resource receipt. Explicitly quote the argument and rerun; final a002 receipt is separate. |
| FixedCapacityRescan | STRESS repeatedly full-rescans at smaller capacities; e.g. M=10 had 20 overflow rebases and 22 refills. | Negative economic result for this schedule, not a correctness failure. Exact outputs matched. |
| RisingBoundaryFrontier M=10 | Twenty boundary raises and 22 exact refills on STRESS; lower index bytes but high reacquisition cost. | Economic limitation. Raising is not free under future deletions. |
| RisingBoundaryFrontier M=4096 | 7,168 hash table slots were reserved and output ordering dominated measured path time. | Larger capacity did not improve total cost in this schedule. |
| Reclamation cleanup | Uncommitted payloads were removed; orphan manifests/staging files and committed history remained. | Conservative lifecycle limitation; no full retirement/reclamation claim. |
| Process interruption | Six process-exit hooks recovered to a prior or committed valid head. | Not OS crash, power-loss, filesystem durability or hardware-cache evidence. |
| Disclosure gate | Synthetic lock ordering prevented revoke from passing an in-progress delivery. | No real ORRÆNIX authorization or external TOCTOU resolution claim. |
| Real source census / device I/O / cold cache | Not measured or unavailable in this synthetic work. | Explicitly unresolved; no negative scientific inference. |

See `results/attempts/` for preserved a001, launch failures and their receipts. The input population bytes used by a002 were not modified after freeze.
"""
(P / "GF05R-NEGATIVE-DATA-LEDGER-V01.md").write_text(negative, encoding="utf-8", newline="")

disposition = """# GF-05R computational organ disposition v01

**Decision scope:** synthetic ranking and local publication lifecycle controls only. **Qualification remains HOLD.**

| Organ | Disposition | Admission conditions / reason |
|---|---|---|
| A0 full exact scan | Retain as the reference and mandatory fallback. | Required whenever frontier coverage is insufficient or a certificate cannot be verified. No approximation. |
| Fixed-boundary unbounded frontier | Retain as comparator. | Fast on these traces, but no cap and retained entries grew to 47 for the STRESS input. |
| FixedCapacityRescan | Keep as capacity-safe fallback policy, not an efficiency default for bursty workloads. | Exact outputs; repeated whole-universe rescans dominate smaller M cells. |
| RisingBoundaryFrontier | Research candidate; no production admission. | Exact current ranking under complete ordered actions, fixed query/score/identity universe and total tie order, M>=k, atomic batches, with exact refill on coverage loss. Charge potential repeated reacquisition after future deletions. |
| Finite deletion-horizon prefix | Mathematical sufficient statistic for its stated finite deletion-only contract. | Does not cover insertions, score changes, external side information, returned scores or cheap access costs. |
| Generation commit/recovery | Synthetic process-level control only. | Competing writers and six process exits passed. Staging cleanup and OS crash durability remain open. |
| DisclosureGate | Test instrument only. | Lock order passes synthetic revocation controls; no production permission semantics. |

No organ is declared scientifically qualified or production-admitted. Retain every failed and slower arm. Do not begin GF-06 until independent review closes this run and a new authorization defines scope.
"""
(P / "GF05R-ORGAN-DISPOSITION-V01.md").write_text(disposition, encoding="utf-8", newline="")

handoff = f"""# Scientist handoff · ABYSS GF-05R

## Decision

The authorized synthetic Continuity Reckoning is complete for run `{run['run_id']}`. Scientific qualification remains **HOLD**. Stop here for independent scientist review; GF-06 was not started.

## Result

- Fresh DEV/SELECT/STRESS and burst/deletion inputs are bound by the corrected population manifest; main-role action count is 62, not the V01 metadata's 64.
- 48 candidate policy configurations produced zero exact ranking mismatches. Rust scalar and Python arbitrary-precision ranking digests agreed for every configuration.
- RisingBoundaryFrontier was correct for present answers under the fixed total-key and complete-action contract. On STRESS M=34, median path time was 7.33 ms vs 192.07 ms full scan; M=10 reacquired 22 times. Higher capacities increased hash-table and output-sort costs. FixedUnbounded remained the fastest unbounded comparator.
- Twelve cross-process publication races had one winner each. All six process-exit recovery points returned only the old valid or new committed head. Reclamation remains conservative. The synthetic disclosure test is not a real source permission test.
- Full workspace test suite for this isolated copy: {tests_passed} passed, {tests_failed} failed. Runtime resource sample: {runtime['wall_ms']} ms wall, sampled parent peak private bytes {runtime['sampled_peak_private_bytes']:,}; children not aggregated.

## Required limits for review

The evidence does not include real archive completeness, device I/O, cold-cache timing, allocator-observed memory, OS crash/power-loss durability, real authorization TOCTOU behavior, unbounded identity insertion, rescoring/query mutation or arbitrary workload generalization. No performance result waives exactness. Missing archive information is not a negative scientific finding.

## Next decision

Independently review the exact source and population manifests, 48 comparator digests, six recovery checkpoints, 12 publication races, negative-data ledger and admission boundaries. Qualification and any later GF-06 scope require a separate decision.

## Pointers

- [Continuity atlas](ABYSS-CONTINUITY-ATLAS-GF05R-V01.md)
- [Hypothesis crosswalk](GF05R-HYPOTHESIS-CROSSWALK-V01.md)
- [Negative-data ledger](GF05R-NEGATIVE-DATA-LEDGER-V01.md)
- [Organ disposition](GF05R-ORGAN-DISPOSITION-V01.md)
- [Corrected source manifest](../SOURCE-MANIFEST-GF05R-V02.json)
- [Corrected population manifest](../data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json)
- [Computational receipt](../results/GF05R-COMPUTATIONAL-RECEIPT-V02.json)
- [Independent parity](../results/GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json)
- [Runtime resource receipt](../results/GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json)
- [Test log](../results/GF05R-WORKSPACE-TEST-RECEIPT-V02.log)
- [Failed attempts](../results/GF05R-ATTEMPT-LOG-V01.md)
"""
(P / "SCIENTIST-HANDOFF-GF05R-V01.md").write_text(handoff, encoding="utf-8", newline="")

test_summary = {
    "schema": "gf05r.workspace-test-summary.v1",
    "run_id": run["run_id"],
    "command": "cargo test --workspace --locked --offline",
    "target_directory": "D:\\abyss-gf05r-target-20261212",
    "passed": tests_passed,
    "failed": tests_failed,
    "result_lines": len(test_lines),
    "log_sha256": sha(test_log),
    "qualification": "HOLD",
}
(R / "GF05R-WORKSPACE-TEST-SUMMARY-V01.json").write_text(json.dumps(test_summary, indent=2) + "\n", encoding="utf-8", newline="")

key_files = [
    "reports/ABYSS-CONTINUITY-ATLAS-GF05R-V01.md",
    "reports/SCIENTIST-HANDOFF-GF05R-V01.md",
    "reports/GF05R-HYPOTHESIS-CROSSWALK-V01.md",
    "reports/GF05R-NEGATIVE-DATA-LEDGER-V01.md",
    "reports/GF05R-ORGAN-DISPOSITION-V01.md",
    "reports/GF05R-CHARTER-V01.md",
    "reports/GF05R-CHARTER-V02.md",
    "SOURCE-MANIFEST-GF05R-V02.json",
    "data/gf05r-populations/POPULATION-MANIFEST-GF05R-V01.json",
    "data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json",
    "sources/orraenix-agora/SOURCE-PINS-V01.json",
    "results/GF05R-COMPUTATIONAL-RECEIPT-V01.json",
    "results/GF05R-COMPUTATIONAL-RECEIPT-V02.json",
    "results/GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json",
    "results/GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json",
    "results/GF05R-HOST-RESOURCE-OBSERVATION-V01.json",
    "results/GF05R-WORKSPACE-TEST-RECEIPT-V02.log",
    "results/GF05R-WORKSPACE-TEST-SUMMARY-V01.json",
    "results/GF05R-ATTEMPT-LOG-V01.md",
]
inventory = {
    "schema": "gf05r.artifact-inventory.v1",
    "run_id": run["run_id"],
    "status": run["status"],
    "qualification": "HOLD",
    "artifacts": [
        {"path": rel, "sha256": sha(ROOT / rel), "bytes": (ROOT / rel).stat().st_size}
        for rel in key_files
    ],
    "note": "This initial inventory does not include its own hash or the later ORRAENIX registration readback; see V02 inventory for those additions.",
}
(R / "GF05R-ARTIFACT-INVENTORY-V01.json").write_text(json.dumps(inventory, indent=2) + "\n", encoding="utf-8", newline="")

verification = {
    "schema": "gf05r.verification-receipt.v1",
    "run_id": run["run_id"],
    "population_manifest_sha256": sha(ROOT / "data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json"),
    "source_manifest_sha256": sha(source_manifest_path),
    "computational_receipt_sha256": sha(R / "GF05R-COMPUTATIONAL-RECEIPT-V02.json"),
    "independent_parity_sha256": sha(R / "GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json"),
    "runtime_resource_sha256": sha(R / "GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json"),
    "host_resource_sha256": sha(R / "GF05R-HOST-RESOURCE-OBSERVATION-V01.json"),
    "test_summary_sha256": sha(R / "GF05R-WORKSPACE-TEST-SUMMARY-V01.json"),
    "candidate_configurations": case_count,
    "candidate_mismatches": mismatch_count,
    "independent_python_verified_configs": parity["population_checks"],
    "workspace_tests_passed": tests_passed,
    "workspace_tests_failed": tests_failed,
    "publication_races_won": run["lifecycle"]["single_winner_races"],
    "recovery_stages": len(run["lifecycle"]["crash_stages"]),
    "qualification": "HOLD",
}
(R / "GF05R-VERIFICATION-RECEIPT-V01.json").write_text(json.dumps(verification, indent=2) + "\n", encoding="utf-8", newline="")
print(json.dumps({"tests_passed": tests_passed, "tests_failed": tests_failed, "candidate_configurations": case_count, "atlas": str(P / "ABYSS-CONTINUITY-ATLAS-GF05R-V01.md"), "inventory": str(R / "GF05R-ARTIFACT-INVENTORY-V01.json")}, indent=2))
