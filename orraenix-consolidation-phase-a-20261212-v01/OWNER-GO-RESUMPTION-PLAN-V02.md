# ORRÆNIX Consolidation — Resumption Plan V02

**Date:** 12 December 2026  
**Scope:** Complete Phase A, then proceed through isolated Phases B and C under the existing ABC mission.  
**Status:** Plan only. No further campaign execution is authorized under the exhausted V01 resource envelope.

## Current position

- Phase A is **PARTIAL**. Phase B and C have not started.
- The approved 5,400 seconds of supervised execution is exceeded by a minimum estimated 200.684 seconds. The corrected stop receipt is `receipts/SOURCE-REPRO-BUILD-INTERRUPTION-V02.json`; the original V01 receipt remains preserved. The estimate may undercount.
- No campaign process remains running. The live gateway, its task, routing and published store were not modified by the isolated work.
- The pinned deployed executable is SHA-256 `bd9ee4b6242a317eda86555153f1561dab59046e7de5a64d4166b4b8389452a1`. Its exact source and lockfile binding is not yet established.
- In the tested 36,205-record case, incremental and same-input rebuilt graph state matched logically, and the eight ranked result records matched in score bits and order. The graph files differed in bytes; this comparison used the production runtime decoder, so it is not independent-format verification.
- Current measured misses: warm private memory about 1.2 GiB versus 750 MiB; a one-span publication about 616 MB versus 10 MB; derived build about 40–41 seconds versus 3 seconds. Idle memory, full lifecycle peak and broad mode/permission coverage remain unmeasured.

## Owner action to resume

Issue one renewed aggregate resource envelope for the remaining campaign. The old time budget is exhausted and the prior disk and output totals were not fully reconciled. Before execution, measure current experiment-owned disk and diagnostic usage, subtract retained artifacts from the cumulative limits, and publish the resulting remaining allowance.

**Recommended envelope for owner review:** retain the 16 GiB hard process-group commit cap, 32 GiB cumulative experiment-disk cap and 2 GiB cumulative diagnostic-output cap; add a fresh **21,600 seconds (6 hours)** of supervised execution for the remaining A/B/C work, allocated as A 10,800 seconds, B 7,200 seconds and C 3,600 seconds. The phase allocations are planning reserves, not stop gates: continue autonomously across A/B/C while within the approved aggregate ceilings. Stop before any hard ceiling is crossed. Reforecast before starting a phase if the remaining measured workload cannot fit.

The 6-hour recommendation is based on the observed 2,775-second no-reuse attempt, roughly 40-second derived builds, repeated workload requirements, and implementation/qualification work still outstanding. It is a proposed budget, not a measured completion-time guarantee.

## Execution sequence and gates

### R0 — Safe resumption preflight

1. Preserve the V01/V02 receipts, source logs, failed compile, partial build and all measured artifacts as immutable evidence.
2. Reconcile campaign disk and log totals; verify the free space and resolve all junctions. Keep new reports outside watched roots. Reconfirm the clone cannot resolve live sources and writes only to its dedicated store.
3. Reconfirm binary, model, source snapshot, configuration and generation hashes. Bind all copy paths to the frozen manifest. Enforce the 16 GiB cap on every build and runtime process tree; monitor cumulative wall time, output and disk.
4. Freeze the scorecard and workload before collecting any new candidate results. Keep the 60-second hybrid batch setting fixed.

### A — Close Phase A

1. **Identity:** recover and hash the exact source tree, dependency lock and toolchain for the deployed `bd9…` binary. Attempt reproduction only inside the capped clone. If its exact source binding is unrecoverable, preserve that as a blocker and ask for a reference amendment before treating a different source build as the incumbent.
2. **Harness repair:** explain the copied gateway's exit code 1 after successful responses. Make the harness distinguish a valid response followed by clean shutdown from a gateway failure; demonstrate this with the pinned copied binary.
3. **Responsibility census:** enumerate all MCP tools, HTTP routes, schemas, permission gates, jobs, watchers, refresh/publication paths, consumers and rollback behavior. Classify each UNIQUE, DUPLICATED, UNUSED or UNKNOWN with evidence. Unknown consumers remain protected.
4. **Bounded correctness workload:** exercise lexical, vector, hybrid and graph operations; positive and empty results; denied and revoked access; stale revisions; partial/incomplete work; backend identity; source references; score bits and tie ordering. Run bit-flip, adjacent-order-swap, missing-row and malformed-score controls against actual captured outputs.
5. **Matched baseline:** perform three independent runs for the fixed 1/4/32/512-passage workloads, with each incremental result compared to the same final population's clean derived build. Separate (a) embedding work and cache reuse from (b) derived-index construction using identical vector bits. Retain the no-reuse attempt already measured; do not repeat expensive inference merely to duplicate the derived-index comparison.
6. **Resource scorecard:** measure 600-second idle plus the following 60-second maximum; warm private bytes for one and four clients; concurrent lifecycle working-set peak including helpers and overlapping generations; allocated durable bytes, logical I/O, temporary bytes and verified-publication time for one and four additions; and event-to-visible freshness. Record CPU, private bytes, working set, commit, mappings, page faults, disk and physical I/O separately where available.
7. **Registration:** publish metadata-only receipts through the currently authorized unified ORRÆNIX route and verify exact readback. If unavailable, preserve a pending receipt; do not route through decommissioned V3.

**A exit gate:** exact incumbent identity or an explicitly amended reference; complete responsibility matrix; all five baseline metrics; three-run workload; known incumbent incremental-versus-clean-rebuild outcome; actual-result checker controls; exact source, revision, permission and failure semantics; reconciled resource accounting; disposition and backlog. Any incumbent mismatch is isolated and reported, not normalized away.

### B — Optimize one measured cost at a time

Start only after A passes. Preserve the incumbent and each failed treatment. Each change is a separate selectable build, compared to both its immediate parent and the frozen incumbent. Run correctness and lifecycle checks before retaining a treatment.

1. **B1 allocations/publication peak:** measure allocation overlap; remove only demonstrated duplicate materializations or copies. Preserve normalization order, artifact identity and score bits.
2. **B2 idle release:** use query/refresh leases; unload only after all readers release. Race slow queries, refresh, revocation and concurrent wakeups. Measure idle bytes and wake latency.
3. **B3 warm residency:** target the largest measured owner. Test immutable sharing or mapped sections only if allocation anatomy supports it; validate identity, lifetime and bounds before access. Report private, resident and mapped bytes separately.
4. **B4 incremental publication:** reuse immutable segments under a versioned manifest, rebuilding the full dependency closure for global scoring and graph changes. Atomically publish only a fully validated generation; use full-build fallback when closure is uncertain.
5. Keep only treatments with zero unexplained computational or permission mismatches. Report every target independently; the best exact candidate may miss resource targets.

### C — Compare responsibilities and qualify the combined candidate

1. For every `DUPLICATED` claim, replay the same identities, revisions, scopes and inputs through the clone and the existing ORRÆNIX operation. Compare output, errors, permissions, freshness and lifecycle. Use disposable stores for mutation tests; never remove an existing provider based on assumed equivalence.
2. Combine only B treatments that independently passed. Repeat the frozen query and publication workloads, then exercise readers during replacement, interrupted construction, failed validation, restart, rollback, retry and reclamation.
3. Rehearse recovery on the clone: restore incumbent executable, launcher, configuration and readable generation; reconcile queued changes; verify identical reads, denied access and a subsequent successful publication. Record exact commands, duration and stop conditions.
4. Package the best verified candidate, incumbent rollback package, source/configuration/artifact hashes, workload, raw receipts, scorecard, known limitations and metadata registration readback.

**Boundary:** This plan does not authorize changes to live port 4196, its task, tunnel, routing, model, store, or production installation. Deliver a candidate and rehearsed rollback for a separate release decision.

## Completion report

Return each gate separately as PASS, PARTIAL or BLOCKED. Show baseline, each retained and rejected treatment, combined candidate, run variation, absolute latency and resource costs, exact parity coverage, failures, artifact identities, rollback evidence and the remaining limits. Do not claim a target is met unless the prescribed measurement passes.
