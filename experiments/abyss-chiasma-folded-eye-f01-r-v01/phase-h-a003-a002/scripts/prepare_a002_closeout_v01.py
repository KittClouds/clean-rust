import hashlib,json
from pathlib import Path
ROOT=Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01")
A=ROOT/"phase-h-a003-a002"; R=A/"results"; RUNS=ROOT/"resource"/"runs"
def readj(p): return json.loads(p.read_text(encoding="utf-8"))
def h(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def writej(p,o):
 with p.open("x",encoding="utf-8",newline="\n") as f: json.dump(o,f,indent=2,sort_keys=True); f.write("\n")
usage=[json.loads(x) for x in (R/"A002-USAGE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()]
usage=[x for x in usage if "run_id" in x]
def find(prefix):
 xs=[x for x in usage if x.get("step","").startswith(prefix)]
 return xs[-1] if xs else None
def stdout(row):
 return (RUNS/row["run_id"]/"stdout.log").read_text(encoding="utf-8") if row else ""
control_run=find("a002-h0-h4-controls-v03-current-binary")
test_run=find("a002-final-release-test-current-source-v11-process-cap-8")
timing_run=find("a002-timing-dev-warm-m1-rep1-quiet-host-gate")
overlap_run=find("a002-overlap-stress-v01")
resource=readj(R/"A002-RESOURCE-LEDGER-V01.json")
control_line=next((x for x in stdout(control_run).splitlines() if x.startswith("A002_CONTROL ")),None)
control=json.loads(control_line[len("A002_CONTROL "):]) if control_line else {}
parity=[readj(p) for p in sorted(R.glob("A002-INDEPENDENT-PARITY-*-V03.json"))]
overlap=readj(R/"A002-INDEPENDENT-OVERLAP-V02.json")
checkpoint=readj(R/"A002-INDEPENDENT-CHECKPOINT-V02.json")
pred=readj(R/"A002-PREDECESSOR-CUSTODY-V04.json")
timing=timing_run or {}
binary=Path(r"D:\abyss-chiasma-folded-eye-f01-r-target\release\f01r-a003-observatory-a002.exe")
quiet={"status":timing.get("status"),"run_id":timing.get("run_id"),"preflight_samples_percent":timing.get("quiet_host_samples"),
 "limit_percent":15.0,"preflight_pass":timing.get("quiet_host_preflight_pass"),
 "candidate_process_launched":timing.get("job_process_count",0)>0,"guard":timing.get("guard"),
 "cpu_debit_seconds":timing.get("conservative_cpu_debit_seconds"),"wall_debit_seconds":timing.get("conservative_wall_debit_seconds")}
writej(R/"A002-RESOURCE-ADMISSION-V01.json",{
 "schema":"CHIASMA-F01R-A003-A002-RESOURCE-ADMISSION-V01","target_directory":resource["target_directory"],
 "cpu_cap_seconds":resource["cpu_cap_seconds"],"wall_cap_seconds":resource["wall_cap_seconds"],
 "attempt_cpu_upper_seconds_before_closeout_verifier":resource["attempt_cpu_upper_seconds"],
 "attempt_wall_upper_seconds_before_closeout_verifier":resource["attempt_wall_upper_seconds"],
 "remaining_attempt_cpu_seconds_before_closeout_verifier":resource["remaining_attempt_cpu_seconds"],
 "remaining_attempt_wall_seconds_before_closeout_verifier":resource["remaining_attempt_wall_seconds"],
 "host_floor_bytes":6442450944,"available_memory_bytes":timing.get("available_memory_bytes"),
 "target_free_floor_bytes":4294967296,"d_free_bytes":timing.get("d_free_bytes"),"aggregate_rss_ceiling_bytes":2147483648,
 "affinity_logical_processors":1,"cargo_jobs":1,"g_drive_writes":"NONE_RECORDED",
 "quiet_host_gate":quiet,"decision":"TIMING_REFUSED_BEFORE_CANDIDATE_LAUNCH"})
writej(R/"A003-ECONOMIC-FRONTIER-V02.json",{
 "schema":"CHIASMA-F01R-A003-A002-ECONOMIC-FRONTIER-V02","status":"UNAVAILABLE_EVIDENCE__QUIET_HOST_GATE_FAILED",
 "qualification":"HOLD","disposition":"F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER",
 "planned_cells":{"populations":["DEV","SELECT","STRESS"],"fanouts":[1,4,16,64],
 "strata":["WARM_RESIDENT","COLD_FILE_BACKED_NO_BUFFERING"],"independent_processes_per_cell":3,"total_cells":72},
 "completed_timing_cells":0,"refused_or_aborted_cells":1,"quiet_host_attempt":quiet,
 "timing_statistics":{"p50_ns":None,"p95_ns":None,"p99_ns":None,"iqr_ns":None,"cross_process_spread_ns":None},
 "complete_cost_fields":{"producer_ns":None,"delivery_ns":None,"invalidation_ns":None,"consumer_ns":None,
 "fallback_rebase_ns":None,"certificate_emission_ns":None,"total_ns":None,"allocator_live_bytes_per_arm":None,
 "allocator_peak_bytes_per_arm":None,"allocation_count_per_arm":None,"peak_rss_per_timed_child":None,
 "serialized_checkpoint_bytes":checkpoint.get("checkpoint_bytes")},
 "no_crossover_claim":True,"physical_storage_traffic":"UNMEASURED","hardware_counters":"UNAVAILABLE","energy":"UNAVAILABLE",
 "overlap_control":{"arm_epoch_outputs":overlap["arm_epoch_outputs_checked"],"epochs_created":overlap["summary"]["epochs_created"],
 "stream_receipts":overlap["summary"]["stream_receipts"],"eyes_per_receipt":overlap["summary"]["eyes_per_receipt"],
 "payload_bytes_before_gc":overlap["summary"]["payload_bytes_before_gc"],
 "payload_bytes_while_pinned":overlap["summary"]["payload_bytes_while_pinned"],
 "payload_bytes_after_release_gc":overlap["summary"]["payload_bytes_after_release_gc"],
 "allocator_live_bytes_before_gc":overlap["summary"]["allocator_live_bytes_before_gc"],
 "allocator_live_bytes_after_gc":overlap["summary"]["allocator_live_bytes_after_gc"],
 "process_peak_working_set_bytes":overlap_run.get("peak_rss_bytes") if overlap_run else None,
 "interpretation":"bounded lifecycle control; not a six-arm economic table"},
 "accounting_note":"No timing or cost component is imputed."})
arms=[
 {"arm":"E0_DIRECT_EXACT","disposition":"REFERENCE","scope":"Exact full-vector score and RN32 output; parity verified."},
 {"arm":"E1_SCALAR_ALLOWANCE","disposition":"LIMITED_CANDIDATE","scope":"Nonnegative path bound with exact fallback when unresolved; economics unavailable."},
 {"arm":"E2_ASYNC_RELATIONAL","disposition":"REJECTED_AS_NAMED__EXACT_SPARSE_DELTA_ONLY","scope":"Uses exact sparse product deltas; lacks the specified asynchronous enclosure, persistent m-summary cache and nullspace/ULP skip."},
 {"arm":"E3_SIGNED_SPARSE_640","disposition":"EVALUATED_NATIVE_CANDIDATE","scope":"Certified exact sparse fold; Fraction/RN32 parity verified."},
 {"arm":"E4_HYBRID_PORTFOLIO","disposition":"UNAVAILABLE_CONSTRUCTION__FAILS_CLOSED","scope":"Frozen fixtures lack admitted multianchor lineage; current branch uses an empty channel placeholder and exact fallback."},
 {"arm":"E5_ADAPTIVE_REBASE","disposition":"LIMITED_MECHANISM","scope":"Operation-count selection chooses direct or E4; E4 falls back without anchor evidence; no measured cost selector."}]
writej(R/"A002-ARM-DISPOSITION-V01.json",{"schema":"CHIASMA-F01R-A003-A002-ARM-DISPOSITION-V01",
 "qualification":"HOLD","arms":arms,"lifecycle":{"receipt_transport":"Serialized frame and digest over process-local synchronous channel; no inter-process pipe economics.",
 "summary_cache":"m summaries are compiled then invalidated in the consumer loop; persistent reuse not demonstrated.",
 "allocator":"Counting allocator exists; per-arm counters were not collected because timing launch was refused.",
 "rss":"OS working set sampled on non-economic runs; no per-arm timed RSS."}})
neg=[
 {"id":"N01","finding":"Warm/cold crossover","status":"UNPERFORMED","evidence":"only timing attempt refused before candidate launch."},
 {"id":"N02","finding":"E0 advantage in warm resident regime","status":"UNRESOLVED","evidence":"no valid timing samples."},
 {"id":"N03","finding":"E1 exact fallback when scalar bound unresolved","status":"OBSERVED_BEHAVIOR_NOT_ECONOMIC_RESULT","evidence":"current code path; no timings."},
 {"id":"N04","finding":"E4 multianchor lineage","status":"UNAVAILABLE_EVIDENCE","evidence":"current fail-closed fallback."},
 {"id":"N05","finding":"E5 runtime economic crossover","status":"UNPERFORMED","evidence":"no timing; current selector is structural operation count."},
 {"id":"N06","finding":"Overlapping generation retention","status":"SUPPORTED_WITHIN_BOUNDED_CONTROL","evidence":"payload 30720 before GC, 18432 while pinned, 6144 after; allocator live 49873 to 24657 bytes."},
 {"id":"N07","finding":"No-buffering file reads reduce physical device traffic","status":"UNAVAILABLE_EVIDENCE","evidence":"parity used file-backed reads; device traffic was not measured."},
 {"id":"N08","finding":"Overlap verifier V01 tied-maximum selection","status":"VERIFIER_DEFECT_REPAIRED","evidence":"failed V01 preserved; V02 last-on-tie oracle passes 24 outputs."},
 {"id":"N09","finding":"Cargo process limits 1 and 4","status":"RESOURCE_REFUSAL_PRESERVED","evidence":"cap 8, cargo jobs 1, one-core bound then passed 3/3 tests."},
 {"id":"N10","finding":"Quiet host","status":"RESOURCE_REFUSAL","evidence":"latest samples 22.33, 16.06, 15.95 percent; limit 15."},
 {"id":"N11","finding":"Failed and aborted attempts","status":"PRESERVED","evidence":"usage ledger and run journals retain each attempt."}]
writej(R/"A002-NEGATIVE-DATA-LEDGER-V01.json",{"schema":"CHIASMA-F01R-A003-A002-NEGATIVE-DATA-LEDGER-V01",
 "entries":neg,"unperformed_is_not_negative":True,"qualification":"HOLD"})
binary_hash=h(binary)
atlas=f"""# CHIASMA F01-R · Phase H A002 Terminal Atlas V03

Attempt: phase-h-a003-a002  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Scientific qualification: HOLD  
Build target: D:\\abyss-chiasma-folded-eye-f01-r-target  
Candidate binary SHA-256: {binary_hash}

## Gate result

- HG0 predecessor custody passes within the mutable-ledger boundary. Pinned manifest identities match. The custody receipt verifies 161 immutable V01 entries and 424 immutable V02 entries; two shared resource-accounting entries evolved and reconcile.
- HG1 passes: 5/5 malformed or stale receipt controls refused; signed-zero identity preserved.
- HG2 passes: 20 invalidations, 5 conflict refusals, 0 stale-summary leaks.
- HG3 controls pass for oscillation, 10x query-norm scaling, low/high rebase and binade-crossing translation.
- HG4 passes for revoked and score-only anchor refusal, clean readmission, and separate-process checkpoint recovery. The checkpoint is 209 bytes; the independent exact-rational verifier passes 7/7 checks.
- HG5 is blocked. The single timing preflight sampled 22.33%, 16.06%, and 15.95% background CPU against a 15% ceiling. It failed before candidate launch. No latency percentile, crossover or per-arm economics is reported.
- HG6 local evidence is sealed by manifest V03. The ORRAENIX proposed registration/readback is a post-seal excluded record.

## Frozen parity and regression

The final A002 binary passes six DEV/SELECT/STRESS by warm/file-backed-no-buffering parity batches: 1,728/1,728 outputs, zero mismatches, 288 per population/stratum. Current A002 release tests pass 3/3. The inherited A003 review recorded its 18/18 native tests separately; those are not counted as A002 tests.

## Lifecycle observations

The bounded overlap control created 5 generations and 4 receipts, with 4 Eyes per receipt and 24 arm/epoch outputs. Payload retention was 30,720 bytes before GC, 18,432 while pinned and 6,144 after release and GC. Allocator-live bytes changed from 49,873 to 24,657. This is a bounded lifecycle control, not the required six-arm economic matrix.

Source review found three implementation gaps: E2 is exact sparse-delta evaluation instead of the specified asynchronous bound and persistent summary; E4 lacks admitted multianchor lineage and uses exact fallback; E5 uses an operation-count branch and cannot show cost-aware selection. The serialized receipt uses a process-local synchronous channel and digest check. No inter-process delivery economics were measured.

## Scientific boundary

Warm/cold crossover, E5-versus-E0 advantage, break-even horizon, physical-device traffic and energy conclusions remain unavailable. The negative ledger separates unavailable measurements from adverse results. No promotion, F02 execution or production integration is authorized.
"""
(A/"reports").mkdir(exist_ok=True)
(A/"reports"/"TERMINAL-ATLAS-V03.md").write_text(atlas,encoding="utf-8",newline="\n")
handoff=f"""# CHIASMA F01-R · Scientist Handoff V03

To: Myne · @Kammaria · Abyss / Our Space  
Attempt: phase-h-a003-a002  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Qualification: HOLD

## Established evidence

- Pinned manifest identities and the A001 binary match. Immutable predecessor artifacts verify; two mutable CPU/usage ledger entries reconcile with A002 execution accounting.
- HG0–HG4 controls pass on the current A002 binary. Six parity batches check 1,728/1,728 exact outputs and frame digests with zero mismatches. Current A002 release tests pass 3/3.
- Independent overlap and checkpoint checks pass. The overlap memory measurements and 209-byte checkpoint are recorded in the terminal artifacts.
- Current binary SHA-256: {binary_hash}. The build target is D:. No G: writes are recorded.

## Direct answers

Warm versus cold crossover is unavailable. The only timing preflight exceeded 15% background CPU at all three samples (22.33%, 16.06%, 15.95%). It refused before launching the candidate, so no latency or break-even data exists.

Overlapping generations retained 30,720 payload bytes before collection, 18,432 while pinned and 6,144 after release and collection. Allocator-live bytes fell from 49,873 to 24,657. This is one bounded control, not per-arm economics.

The counting allocator and OS working-set sampler are implemented. Per-arm heap and RSS economics are unavailable because the timing block did not launch.

E5 cannot be compared to E0 economically. Its present operation-count decision can choose direct execution or E4, but E4 lacks admitted multianchor evidence and falls back.

Evidence delivery serializes the receipt, sends it over a process-local synchronous channel, verifies SHA-256 and decodes it. Inter-process pipe cost was not measured.

## Correctness and limits

Corrected overlap verifier V02 passes 24 arm/epoch outputs. V01 remains preserved with its independent-oracle tied-maximum selection defect. Code audit finds E2 does not implement the specified asynchronous enclosure or persistent m-summary cache; E4 is unavailable without anchor lineage; E5 is a limited operation-count selector. Parity establishes correctness only for the implemented paths.

## Disposition

Stop with the explicit HG5 blocker. Do not infer an economic result from unavailable measurements. Qualification remains HOLD; no F02, promotion or production integration.
"""
(A/"reports"/"SCIENTIST-HANDOFF-V03.md").write_text(handoff,encoding="utf-8",newline="\n")
print(json.dumps({"prepared":True,"binary_sha256":binary_hash,"parity_receipts":len(parity),"parity_outputs":sum(x["candidate_rows_checked"] for x in parity),"predecessor_pass":pred["pass"],"overlap_pass":overlap["pass"],"checkpoint_pass":checkpoint["pass"],"quiet":quiet},separators=(",",":")))
