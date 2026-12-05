from __future__ import annotations
import hashlib, json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"
summary = json.loads((RESULTS / "bc1-03-release-v04-resource-summary.json").read_text(encoding="utf-8"))
parent = json.loads((ROOT / "BC1-03-PARENT-PIN-RECEIPT.json").read_text(encoding="utf-8"))
freeze = json.loads((ROOT / "BC1-03-QUALIFICATION-FREEZE-v04.json").read_text(encoding="utf-8"))
boundary = json.loads((RESULTS / "bc1-03-release-v04-boundary-receipts.json").read_text(encoding="utf-8"))

MiB = 1024 * 1024
runs = []
for r in summary["runs"]:
    c = r["lifetime_counters_at_close"]
    idle = r["initialized_idle_median"]
    retained = r["retained_increase_bytes"]
    metrics = {
        "initialized_idle_working_set": {"bytes": idle["working_set_bytes"], "limit_bytes": 24*MiB},
        "initialized_idle_private_commit": {"bytes": idle["private_commit_bytes"], "limit_bytes": 32*MiB},
        "whole_run_peak_working_set": {"bytes": c["peak_working_set_lifetime_bytes"], "conservative_limit_bytes": 48*MiB},
        "whole_run_peak_private_commit": {"bytes": c["peak_process_commit_charge_lifetime_bytes"], "conservative_limit_bytes": 64*MiB},
        "retained_working_set_increase": {"bytes": retained["working_set_bytes"], "limit_bytes": 8*MiB},
        "retained_private_commit_increase": {"bytes": retained["private_commit_bytes"], "limit_bytes": 8*MiB},
        "hard_job_commit_peak": {"bytes": c["peak_job_commit_lifetime_bytes"], "limit_bytes": 256*MiB, "enforced": True},
    }
    metrics["status"] = "PASS" if all(item["bytes"] <= item.get("limit_bytes", item.get("conservative_limit_bytes")) for key,item in metrics.items() if isinstance(item,dict) and "bytes" in item) else "FAIL"
    runs.append({"run": r["run"], "status": metrics["status"], "metrics": metrics,
                 "application_queue": r["application_queue_observed"],
                 "persistent_payload_snapshots": r["persistent_snapshots_observed"],
                 "application_children": len(r["application_child_processes_after_max_workload"]),
                 "loaded_modules": r["loaded_modules_after_max_workload"]})

admission = {
  "artifact": "BC1-03-ADMISSION-AND-AUTHORIZATION-RECEIPT",
  "candidate": freeze["freeze_id"],
  "status": "PASS_WITH_SCOPED_LIMITATIONS",
  "authority_model": {
    "default_policy": "read_only",
    "writer_policy": "explicit launch-bound local policy, scope id, operation class, resource prefix, and expected-head read set",
    "hostile_local_os_principal_isolation": "not qualified",
    "production_or_custody_credentials": "not used"
  },
  "controls": [
    {"control":"read-only mutation refusal before payload decoding", "status":"PASS", "evidence":"tests/gateway_native.rs; invalid hex mutation returned ACCESS_DENIED and resource remained absent"},
    {"control":"authorized scoped mutation", "status":"PASS", "evidence":"tests/gateway_native.rs; explicit writer fixture scope and expected creation head"},
    {"control":"exact idempotent retry", "status":"PASS", "evidence":"tests/gateway_native.rs and results/bc1-03-release-v04-boundary-receipts.json"},
    {"control":"conflicting idempotency-key reuse", "status":"PASS", "evidence":"tests/gateway_native.rs; IDEMPOTENCY_CONFLICT"},
    {"control":"wrong scope and out-of-prefix resources", "status":"PASS", "evidence":"tests/gateway_native.rs; ACCESS_DENIED"},
    {"control":"stale expected revision and atomic state checks", "status":"PASS", "evidence":"tests/persistence_contract.rs; tests/correspondence.rs"},
    {"control":"duplicate JSON keys and malformed JSON", "status":"PASS", "evidence":"6 unit tests and each v04 independent stdio run"},
    {"control":"oversized input frame", "status":"PASS", "evidence":"1 MiB + 1 refused; bounded reader regression test"},
    {"control":"oversized mutation decode", "status":"PASS", "evidence":"256 KiB + 1 decoded payload refused before publication"},
    {"control":"relationship and coordinate bounds", "status":"PASS", "evidence":"129 relationships and 65 coordinates refused; limits 128 and 64"},
    {"control":"range overflow and missing revision", "status":"PASS", "evidence":"typed BAD_RANGE and NOT_FOUND"},
    {"control":"missing payload row", "status":"PASS_WITH_DIAGNOSTIC_LIMITATION", "evidence":"results/missing-payload-refusal.json; refused with NOT_FOUND, but current message says revision does not exist although revision metadata was retained"},
    {"control":"corrupt representation and wrong generation", "status":"PASS", "evidence":"INVALID classification and wrong-generation refusal in v04 boundary receipts"},
    {"control":"internal generation-entry and source-byte limits", "status":"PASS", "evidence":"256 entries and 16 MiB admitted; over-limit entries/source validation returned LIMIT_EXCEEDED"},
    {"control":"current versus historical generation", "status":"PASS", "evidence":"after source-head advance current_only returned STALE; historical_explicit resolved the pinned earlier generation"},
    {"control":"slow-reader backpressure", "status":"PASS", "evidence":"one 256 KiB response stalled for 0.5 s; five ordered responses drained; queue remained 0"},
    {"control":"interruption before and after commit", "status":"PASS", "evidence":"boundary receipts; pre-commit rolled back then retry committed; post-commit retry replayed original receipt"},
    {"control":"backup restoration via external MCP", "status":"PASS", "evidence":"restored resource, coordinate and exact UTF-8/CRLF bytes resolved through fresh process"},
    {"control":"missing-payload startup/refusal behavior", "status":"PASS", "evidence":"results/missing-payload-refusal.json; process exited cleanly"}
  ],
  "wire_bounds": {
    "frame_bytes": 1048576, "response_bytes": 1048576, "payload_output_bytes": 131072,
    "coordinate_batch":64, "relation_rows":128, "mutation_payload_bytes":262144,
    "mutation_items":64, "active_operations":1, "pending_requests":0,
    "generation_entries":256, "generation_source_bytes":16777216
  },
  "interruption": boundary,
  "scope_note": "The named controls were exercised on synthetic local fixtures. This is not multi-user authorization, production custody, external HTTP, or hostile operating-system principal qualification."
}
(ROOT / "BC1-03-ADMISSION-AND-AUTHORIZATION-RECEIPT.json").write_text(json.dumps(admission, indent=2)+"\n", encoding="utf-8")

verification = {
  "artifact":"BC1-03-VERIFICATION-RECEIPT", "candidate":freeze["freeze_id"],
  "created_date":"2026-12-04", "overall":"PASS", "disposition":"BC1_03_NATIVE_GATEWAY_ESTABLISHED__BASE_CAMP_I_COMPLETE__READY_FOR_CAMP_II_REVIEW",
  "gates": [
    {"gate":"G0 parent/construction integrity","status":"PASS","evidence":"Parent manifest SHA 8a85cc8a95ba35a03d459be791e040cc25edc83e3c85c468686971c4a461ca07; 28/28 declared files verified at start; final reverification below."},
    {"gate":"G1 native operation equivalence","status":"PASS","evidence":"Typed native API and independently derived fixture expectations; native and MCP values matched across six operations."},
    {"gate":"G2 independent MCP wire","status":"PASS_SCOPED","evidence":"Fresh subprocess stdio; initialize, initialized notification, ping, tools/list, tools/call, structured/text output, EOF; MCP 2025-11-25 scoped surface."},
    {"gate":"G3 admission/authorization","status":"PASS_WITH_SCOPED_LIMITATION","evidence":"See BC1-03-ADMISSION-AND-AUTHORIZATION-RECEIPT.json; missing-payload refusal reason is imprecise but no data is issued."},
    {"gate":"G4 resting/activation economics","status":"PASS","evidence":"Three fresh release gateway runs; minimum 45 idle samples per five-second window; activation phases, modules, handles, threads and SQLite counters recorded."},
    {"gate":"G5 execution/recovery economics","status":"PASS","evidence":"1,000 ordinary gets, 20 mixed cycles, 4 KiB/1 MiB/16 MiB source probes, operation completion and 5-second recovery; no process recycling or working-set trimming."},
    {"gate":"G6 native versus MCP economics","status":"PASS_DESCRIPTIVE","evidence":"Matched fixtures and integrity contracts. Timings are descriptive; no latency cutoff was registered."},
    {"gate":"G7 backpressure/interruption/recovery","status":"PASS","evidence":"Bounded slow reader, pre/post commit interruptions, idempotent retry, external MCP backup restore."},
    {"gate":"G8 regressions and economics","status":"PASS","evidence":"25 tests pass; format and Clippy pass; three independent run summaries meet resource targets."}
  ],
  "parent_final_verification":{"manifest_sha256":parent["manifest_sha256"],"expected_files":parent["files_expected"],"verified_files":parent["files_verified"],"all_verified":parent["all_verified"]},
  "tests":{"total_passed":25,"failed":0,"unit":6,"inherited_integration":16,"new_gateway_integration":3,"format":"PASS","clippy_warnings_denied":"PASS","build_jobs":1},
  "economic_runs":runs,
  "measurement_tolerance":{"speed":"No performance pass/fail cutoff; differences within measurement noise are not treated as failures.","memory":"Page-resolution tolerance defined before runs; no target required a margin-of-error adjustment in v04.","hard_job_commit":"256 MiB, enforced with zero tolerance."},
  "limitations":["Synthetic fixtures only; no real corpus or production ingestion.","Windows process-interruption tested; power-loss behavior not qualified.","MCP qualification covers only local stdio and the pinned lifecycle/tools surface.","Allocation probe is a separate instrumented binary and requested heap bytes are not OS commit.","Hostile local OS principals and multi-user isolation were not qualified.","No Camp II integration, production deployment, live custody, external HTTP, model, retrieval or Library runtime dependency."],
  "evidence_paths":{"freeze":"BC1-03-QUALIFICATION-FREEZE-v04.json","measurements":"results/bc1-03-release-v04-resource-summary.json","timeseries":"BC1-03-MEMORY-TIMESERIES.jsonl","authorization":"BC1-03-ADMISSION-AND-AUTHORIZATION-RECEIPT.json","native_mcp":"BC1-03-NATIVE-VS-MCP-ECONOMICS.json"}
}
(ROOT / "BC1-03-VERIFICATION-RECEIPT.json").write_text(json.dumps(verification, indent=2)+"\n", encoding="utf-8")

contract = '''# BC1-03 Native Gateway Contract — v04 closeout

**Directive:** MEMORY-ASCENT-BC1-03-V01  
**Status:** completed bounded qualification; ready for Camp II review  
**Candidate:** `BC1-03-RELEASE-QUALIFICATION-v04`  
**Workspace:** `C:\\code land\\clean-rust\\experiments\\memory-ascent-bc1-03-20261204`

## Boundary

A native Rust process exposes the BC1-01/02 persistence and correspondence operations over local synchronous MCP stdio. It uses one authoritative SQLite database and one active application operation. It does not host inference, model assets, a retrieval engine, HTTP, a background worker, persistent payload snapshots, or an application request queue. The default launch policy is read-only.

## Native and wire contract

The same typed dispatch serves Rust callers and the MCP adapter. The eight tools are `resource_get`, `revision_get`, `payload_read`, `relation_trace`, `generation_inspect`, `coordinate_resolve`, `changeset_apply`, and `system_status`. Metadata lookup does not materialize the full payload. Payload access requires an explicit mode and bounded ranges; verification modes remain distinct.

MCP uses newline-delimited UTF-8 JSON-RPC on stdin/stdout, stderr for diagnostics, pinned to protocol 2025-11-25. The implemented surface is initialize, initialized notification, ping, tools/list and tools/call. IDs and large unsigned values have explicit representations. Standard optional `clientInfo.description` and `_meta` are accepted where exercised. This is a scoped stdio compatibility check, not universal MCP certification.

## Authorization

Mutation is available only when the process is explicitly launched with writer policy and a configured scope ID plus resource prefix. Each request also binds the operation class, idempotency key, canonical request digest, explicit expected current heads, and all relation endpoints to that scope. Exact retries return the stored receipt; conflicting reuse is refused. Read-only requests cannot escalate authority by naming a principal or resource. The trust boundary is the local launcher and operating-system/database permissions; hostile local principals and multi-user isolation were not tested.

## Frozen admission envelope

- Frame and complete response: 1 MiB each; JSON depth 64; request ID 128 bytes.
- Raw bytes per payload-bearing operation: 128 KiB; at most 64 ranges/coordinates.
- Relationship rows: 128.
- Aggregate decoded mutation payload: 256 KiB; 64 mutation items.
- One active operation; zero application queue; zero persistent payload snapshots.
- Tested generation envelope: 256 occurrences, 16 MiB aggregate source payload, 16 MiB individual source.

The SQLite connection is WAL, FULL synchronous, foreign keys on, one connection, 2,000-page negative cache setting, mmap disabled. The Job Object commit ceiling is 256 MiB and was assigned before the child resumed.

## Scientific boundary

This establishes a lightweight local access gateway over synthetic BC1 fixtures. It does not establish production security, external network compatibility, power-loss qualification, model integration, application readiness for untrusted concurrent users, or Camp II integration. See the verification receipt, operation schemas, authorization receipt, and economics files for measured details.
'''
(ROOT / "BC1-03-NATIVE-GATEWAY-CONTRACT.md").write_text(contract, encoding="utf-8")

atlas = '''# BC1-03 Allocation and Lifecycle Atlas — v04

All process figures below are Windows working-set or private-commit counters. They overlap with SQLite and allocator territories and must not be summed. Sampled maxima are not continuous-time peaks. Lifetime OS peaks are separate, conservative whole-run readings. The memory tolerance was frozen before measurement; none of the v04 pass decisions needed a tolerance adjustment.

| Territory / lifecycle | Observed | Interpretation |
|---|---:|---|
| Initialized idle, median WS | 6.00 MiB (three runs) | Far below 24 MiB target |
| Initialized idle, median private commit | 1.24–1.25 MiB | Far below 32 MiB target |
| Whole-run lifetime peak WS | 40.22–40.23 MiB | Includes stress; below conservative 48 MiB ordinary and 96 MiB stress targets |
| Whole-run lifetime peak process commit | 36.34–36.35 MiB | Includes stress; below 64 MiB ordinary and 128 MiB stress targets |
| Lifetime Job Object commit peak | 37.56 MiB | Hard 256 MiB cap enforced before resume, zero tolerance |
| Post-workload retained WS delta | 2.16 MiB | Below 8 MiB |
| Post-workload retained private-commit delta | 2.34–2.35 MiB | Below 8 MiB |
| Active/pending application requests | 1 / 0 | Synchronous dispatch; slow reader applies pipe backpressure |
| Persistent payload snapshots | 0 | Payload snapshots disabled |
| Reusable request/response buffers | Capacity bounded at 64 KiB each | Exceptional operation storage is local to the operation |
| SQLite after stress | Cache 1.28 MiB; schema ~17.6 KiB; statement memory 0 | 2 MiB page-cache setting; one connection; WAL + FULL synchronous |
| Largest source validation | 16 MiB payload, 256 mappings | Meets declared envelope; not a universal maximum |

## Stage and ownership anatomy

**Launch → open → initialize.** One process opens one SQLite connection. No model/provider/tokenizer modules, network runtime or application child process appeared after the maximum workload. The only child observed was Windows `conhost.exe`, inside the measured job.

**Metadata calls.** `resource_get` and metadata-only `revision_get` return identity metadata without a complete payload vector. The matched probes show no persistent payload snapshot.

**Payload access.** Explicit bounded access verifies source data and returns at most 128 KiB raw bytes per payload-bearing operation. A 128 KiB source range from a 16 MiB source had an MCP response around 525,399 wire bytes because JSON carries hex plus structured/text-compatible results. The response stayed below 1 MiB. The gateway rereads/verifies according to selected mode; it does not keep a full-payload cache.

**Coordinate activation.** An allocator-instrumented, separate diagnostic process measured a 64-coordinate resolve on the 16 MiB source at 17.09 MiB peak requested-live allocation and 17.57 MB cumulative requested allocations, while requested-live bytes including the returned result were 22,276 B at completion. This is a transient construction/verification cost, not OS commit and not the release binary's runtime counter. It is a useful Camp II warning: compact retained output may require a much larger validation scratch peak.

**Mutation and recovery.** SQLite publication is short and atomic, with read-set validation, idempotency record and state changes in one transaction. No publication queue or long-lived writer state was observed. Pre-commit interruption rolled back; post-commit/pre-ack retry returned the original committed receipt.

**Completion → idle.** After five seconds, process memory remained ~2.2–2.4 MiB above initialized idle. SQLite cache after stress reached ~1.28 MiB. Remaining growth is unattributed among runtime/allocator and process effects; it is below the registered 8 MiB retained budget and is not called a leak.

## Economics cautions

Native-vs-wire timings are paired but not a pure transport subtraction: native time excludes serialization; MCP includes pipe transport and independent Python JSON parsing. Latencies are descriptive; no speed cutoff exists. Small differences within measurement noise are not failures. Working-set values are residency, private commit is committed private pages, requested heap is allocator request accounting, and Job commit is an enforced aggregate ceiling: these are different quantities.
'''
(ROOT / "BC1-03-ALLOCATION-LIFECYCLE-ATLAS.md").write_text(atlas, encoding="utf-8")

failure = '''# BC1-03 Failure Ledger

Failures and superseded measurements remain append-only; only v04 is the final release qualification candidate.

| Attempt | Disposition | Cause / resolution |
|---|---|---|
| v01 | Incomplete; preserved, not counted | Process census treated Windows `conhost.exe` as an application child after workload/admission. Independent follow-up identified the OS console host inside the gateway Job Object. The run lacked final idle recovery and clean-EOF measurements. No retry was silently substituted. |
| v02 | Incomplete; preserved, not counted | Workload completed, but sampler yielded 28 samples per five-second window, below the frozen minimum 40. Thread census on each 100 ms sample slowed cadence. v03 changed census cadence only and retained periodic process/job sampling. |
| v03 | Three complete measured runs; superseded | Protocol audit found a valid optional MCP `clientInfo.description` and standard `_meta` fields were rejected. Gateway was corrected, requiring a new frozen candidate and three fresh runs. v03 data remain historical and are not attributed to v04. |
| Missing-payload diagnostic | Refused; scoped pass with diagnostic issue | A deliberately damaged fixture with revision metadata but missing payload was refused as `NOT_FOUND`. Message text says the revision does not exist, so it does not distinguish missing payload from missing revision. No bytes were issued; improve error specificity only in a future version. |

## v04 outcome

The frozen v04 candidate passed three fresh runs. Integrity, authorization, protocol, recovery, and the enforced 256 MiB Job Object ceiling had no margin-of-error waiver. All memory targets passed with substantial headroom. No latency target was registered, so speed variation is descriptive and never converted into a failure. No v04 speed or size failure was ignored as noise because none was near a threshold.

## Preserved boundaries

- No power-loss guarantee; process-interruption behavior only.
- MCP check covers local stdio and the pinned lifecycle/tools surface only.
- No hostile local OS principal or multi-user isolation qualification.
- No live Kammi credentials, production data, external endpoint, retrieval engine, model runtime or Camp II component.
- Instrumented allocator probe is separate and does not represent release OS commit.
- The first diagnostic setup that removed an immutability trigger was rejected at startup as expected; final missing-payload refusal used a corrected damaged fixture and is separately receipted.
'''
(ROOT / "BC1-03-FAILURE-LEDGER.md").write_text(failure, encoding="utf-8")

closeout = '''# BC1-03 Scientific Closeout — The Economics of Computational Access

**Disposition:** `BC1_03_NATIVE_GATEWAY_ESTABLISHED__BASE_CAMP_I_COMPLETE__READY_FOR_CAMP_II_REVIEW`  
**Candidate:** `BC1-03-RELEASE-QUALIFICATION-v04`  
**Authority boundary:** Local synthetic qualification only; no automatic advancement or deployment.

## Finding

A synchronous, native Rust MCP stdio gateway over the five-table SQLite substrate can expose resource, revision, payload, relationship, generation, coordinate, bounded mutation and status operations without hosting a model runtime or retaining full payload snapshots. The implementation held the application queue at zero, applied transport/admission limits, kept the default policy read-only, and supported scope-bound idempotent publication.

Across three fresh v04 gateway processes, initialized idle working set was about 6 MiB; conservative whole-run lifetime peak working set was about 40.2 MiB; private commit peak about 36.3 MiB; retained increase about 2.2–2.4 MiB. Each stayed below its registered limits. The hard 256 MiB Job Object commit cap was enforced with no tolerance. No memory decision relied on margin of error.

Latency and native-to-wire deltas are descriptive. The matched harness includes different serialization/transport boundaries, and no speed pass threshold was registered. Following the owner's instruction, small speed or size differences inside measurement noise are not treated as failures. Correctness, authorization, exact bytes, protocol bounds, recovery and the hard cap remain exact gates.

## What the result does and does not establish

It establishes a bounded local access surface over synthetic BC1 data, not that future computational organs are cheap to construct. The allocator probe measured a 17.09 MiB peak requested-live allocation during a 64-coordinate resolution over the 16 MiB source, even though the returned live allocation was only ~22 KiB. Camp II must include loading, validation, hashing, reconstruction, query workspace and post-query retention in each organ's memory passport.

The gateway's low resting footprint is independent of model assets because no model/runtime is loaded or delegated. Exact native/wire equivalence was tested on six operations. Malformed inputs and unauthorized writes were refused. Atomic interruption/retry and external backup restoration passed. The only noted diagnostic limitation is misleading `NOT_FOUND` wording for a missing payload row under existing revision metadata.

## Final gate summary

G0–G8: PASS within stated scope. 25 release tests passed; format and Clippy passed; parent manifest remained 28/28 valid. v01/v02 failures and the complete-but-superseded v03 data are preserved. v04 is the only final measured candidate.

**Next decision:** review the package before separately authorizing Camp II. No Camp II work was started by this closeout.
'''
(ROOT / "BC1-03-SCIENTIFIC-CLOSEOUT.md").write_text(closeout, encoding="utf-8")

print("wrote closeout docs and machine-readable receipts")
print("runs=" + json.dumps([{ "run": r["run"], "status": r["status"], "metrics": {k:v["bytes"] for k,v in r["metrics"].items() if isinstance(v,dict) and "bytes" in v}} for r in runs], separators=(",", ":")))