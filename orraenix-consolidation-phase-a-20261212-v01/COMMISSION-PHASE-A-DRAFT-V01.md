# ORRÆNIX · The Consolidation — Phase A: Census and Baseline

Status: **DRAFT for owner review.** Not authorised. Nothing here runs until the owner issues GO.

Commission ID (proposed): `ORRAENIX-CONSOLIDATION-PHASE-A-V01`

## 1. Purpose

Establish, before any change, exactly what the running Kammi Link L0 gateway (port 4196) does, what it costs, and how to measure it. Phase A is observation and measurement only. It produces the census, the baseline, and the qualification harness that Phases B and C will be judged against.

Phase A changes no running service, no configuration and no published index.

## 2. Context

- Recent live index publications: 1–4 new passages out of ~36,200 caused full derived-index rebuilds of 18.7–25.7 s and a new 616 MB generation each time. Embeddings were reused.
- Observed footprint (to be re-measured, not assumed): idle private memory ~2.54 GiB, peak working set ~3.12 GiB.
- The idle model unloader refuses to unload while the serving engine is resident. Whether that is a defect or a deliberate guard is unknown.
- Kammi Link L0 on 4196 is separate from the decommissioned V3 service. Agent notes from 2026-11-29 record a Kammi Live Library candidate (`e13579cd…`) built into the Kammi Link gateway, qualified but not deployed, and the live gateway running as a child of a Codex shell rather than its scheduled task. These notes may be stale and must be verified, not relied on.

## 3. Scope

### A1 · Identity of the running system

Record, read-only:
- process ID, image path, image SHA-256, parent process chain, start time, command line (credentials redacted);
- how it is started (scheduled task, service, shell child) and whether it would survive a reboot;
- whether the image is the Live Library candidate `e13579cd…`, the pre-change baseline, or something else;
- source tree and commit (or untracked-tree snapshot hash) it was built from, if recoverable;
- configuration files in effect, by path and SHA-256 (contents with secrets are not copied).

### A2 · Responsibility census

For every responsibility the gateway provides, record what it is, who consumes it, and whether another live ORRÆNIX component already provides it.

At minimum:
- every MCP tool and HTTP route, with request/response contract (schema, not payloads);
- index publication: triggers, inputs, generations, CURRENT pointer, pruning, rollback;
- search: lexical, vector, hybrid, graph traversal, scoring path;
- embedding model: identity, precision, normalisation, load/unload lifecycle;
- permissions, scopes, revocation enforcement;
- background work: watchers, refresh loops, schedulers.

Consumers are identified from configuration (MCP client configs, scheduled tasks, scripts) and, where safe, from observed connections. Each responsibility is classified:

| Class | Meaning |
|---|---|
| UNIQUE | Only this gateway provides it. |
| DUPLICATED | Another live component provides an equivalent. Equivalence is a claim to test in Phase C, not a finding here. |
| UNUSED | No consumer found. Not removable on that basis alone. |
| UNKNOWN | Could not be established. |

### A3 · Memory and cost census

Measure by component, not only process totals:
- private bytes, working set, and peak working set, reported separately;
- resident size of: embedding model, vector store, lexical index, graph, caches, snapshot copies;
- states: cold start, idle (after the configured idle interval), warm under matched query load, during publication;
- publication cost: wall time, CPU time, bytes read, bytes written, generation size, broken down by derived structure.

Attribution method (heap profiling, allocator counters, file-mapping sizes, or controlled differencing) must be stated with its limits.

### A4 · Unload refusal

Locate the code path that refuses idle unload while the serving engine is resident. Record the condition, any comment or commit explaining it, and whether unloading would be unsafe under in-flight queries. Classify as DEFECT, GUARD, or UNDETERMINED. No fix in Phase A.

### A5 · Baseline harness

Build a qualification harness that runs against a **separate copy** of the installation, never the live one:
- a frozen query workload (lexical, vector, hybrid, graph traversal, permission-denied and revoked cases), with recorded result IDs, ordering and score bits;
- a frozen publication workload: a fixed snapshot plus scripted additions of 1, 4, 32 and 512 passages, each followed by a full rebuild of the same corpus for comparison;
- resource capture for every run (A3 metrics);
- a parity checker that compares two installations' outputs bit for bit, including the shadow-rebuild check: an incremental publication must equal a full rebuild of the same corpus.

Run the harness on the incumbent copy at least three times to establish run-to-run variance. Any non-determinism found in the incumbent is itself a finding.

## 4. Rules

- **Read-only toward the live system.** No restart, stop, reconfiguration, rebuild in its target directory, or write to its stores. Processes are never stopped by image name.
- **Copies for measurement.** The harness runs on a copied installation under a separate port and data directory, with its own CARGO_TARGET_DIR if anything is built.
- **No credentials** are read into chat, printed, logged or stored. Token files are referenced by path only.
- **Metadata-only retention** unless a receipt states otherwise. Query payloads used in the frozen workload are synthetic or already-public corpus text.
- **Register every attempt** in the Kammi Library via the local V03 CLI, failures and aborts included. Review label: AI-only unless otherwise reviewed.
- **No optimisation work.** Findings that suggest a fix go to the Phase B backlog.

## 5. Deliverables

| ID | Deliverable |
|---|---|
| D-A1 | `receipts/RUNNING-IDENTITY-V01.json` |
| D-A2 | `reports/RESPONSIBILITY-CENSUS-V01.md` and `.json` (one row per responsibility, with class and consumers) |
| D-A3 | `reports/RESOURCE-CENSUS-V01.md` and raw measurements |
| D-A4 | `reports/UNLOAD-REFUSAL-FINDING-V01.md` |
| D-A5 | `harness/` with frozen workloads, parity checker and run instructions; `receipts/BASELINE-RUN-{1,2,3}.json` |
| D-A6 | `reports/PHASE-B-BACKLOG-V01.md`: candidate treatments ranked by measured cost, each with its exactness risk |
| D-A7 | `PHASE-A-DISPOSITION-V01.md` and Library registration result |

## 6. Dispositions

- **PHASE_A_COMPLETE:** all of A1–A5 delivered; baseline variance known; parity checker validated against itself.
- **PHASE_A_PARTIAL:** delivered, with named gaps (for example, components whose memory could not be attributed).
- **PHASE_A_BLOCKED:** identity of the running system or a safe copy could not be established.

## 7. Exit criteria for Phase B to be commissioned

1. The running binary and its source are identified.
2. Every responsibility is classified, with UNKNOWN items listed.
3. Baseline numbers exist for every target in the targets table, measured, not quoted.
4. The parity checker detects a deliberately injected one-bit score difference and a one-position ordering change.
5. The incumbent's own incremental-vs-full-rebuild parity is known.

## 8. Out of scope

Any change to the live gateway; Phase B treatments (allocation, residency, incremental publication, lifecycle); Phase C unification; decommissioning; deployment or cutover; changes to the embedding model.

## 9. Owner decisions needed before GO

1. Approve the working folder `experiments/orraenix-consolidation-phase-a-20261212-v01/`.
2. Confirm that copying the installation and its index store for measurement is acceptable (disk space: at least two generations, ~1.3 GB, plus model files).
3. Confirm the idle interval and the warm-workload definition to use.
4. Confirm whether observing live connections (for consumer identification) is permitted, or configuration-only discovery.
