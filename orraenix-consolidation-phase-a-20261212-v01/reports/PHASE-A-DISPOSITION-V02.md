# Phase A disposition V02

**Status: PARTIAL — execution ceiling reached. Phase B and Phase C did not start.**

The live gateway on port 4196, its task, routing and published store were not changed by this work. The isolated copy and publication stores are on D:. New reports and tools are under the repository-root campaign directory, outside the live `experiments/` watcher root.

## Qualified within the completed scope

- The copied deployed binary is SHA-256 `bd9ee4b6242a317eda86555153f1561dab59046e7de5a64d4166b4b8389452a1`. The copied gateway completed three 100-query warm hybrid TQ4 runs with stable result rows and no fallback. It measured p50 131.059–143.573 ms, p95 283.523–308.692 ms, p99 374.443–682.194 ms, and throughput 4.384–4.539 requests/s. This covers hybrid only.
- One added span produced a 36,205-span generation in 39.809 seconds; a separate same-input derived rebuild took 41.337 seconds. Each artifact was about 615.95 MB. The copied gateway returned the synthetic added span on the expected TQ4 hybrid backend without changing its store pointer.
- The canonical same-input comparison found exactly equal node records, typed-edge sets, accepted-edge counts, adjacency sets, counterevidence and all four graph indexes: 36,205 nodes and 1,718,558 edges. The two graph files were equal-sized but hashed differently because the ordered edge and adjacency hashes differ. Sorted logical-state hashes match. The compared result rows also matched exactly in rank and score bits.
- Full details are in `reports/GENERATION-REBUILD-PARITY-V02.md` and `receipts/GENERATION-REBUILD-PARITY-V02.json`.

## Resource findings

- The 750 MiB warm-private target is missed: measured warm private memory was about 1.2 GiB.
- The 10 MB small-publication target is missed: a one-span publication emitted about 616 MB of durable generation data.
- The three-second build target is missed: the one-span derived builds took about 40–41 seconds, before end-to-end refresh and event-to-visibility timing.
- The warm runs observed process working-set peaks around 1.25 GiB; the required full lifecycle peak including helpers and overlapping generations was not measured, so that gate is open.
- Idle memory and component-level allocation attribution were not measured.
- A full no-reuse source-to-index build was interrupted after 2,775 seconds without a published generation. Its partial receipt and staging files remain preserved.

## Open Phase A gates

- Bind the deployed binary to its exact source and dependency lock. The source-reproduction build was stopped before an executable hash comparison. The live `bd9…` and historical qualified `e13579…` binaries are distinct; the current package lock is modified by four dependency entries and remains a disclosed workspace deviation.
- Finish the route/tool, permission, background-job and consumer census.
- Extend the query workload to lexical, vector, graph, deny, revoked, no-hit, stale and partial cases. Diagnose why both copied generation-query processes returned the expected query response but recorded gateway exit code 1.
- Complete the 1/4/32/512-span, three-run paired workload, per-stage I/O/resource attribution, clean rebuild questions, bit-flip/swap controls on captured responses, idle/reactivation and full lifecycle measurements.
- Complete the append-only ORRÆNIX metadata registration and exact readback.

## Phase B/C disposition

No optimization treatment, ORRÆNIX duplicate-operation comparison, combined release, rollback rehearsal or release candidate was produced. Phase A exit criteria remain open, so no Phase B/C acceptance claim is made. The measured priorities for a resumed run are idle model release after query leases, peak allocation overlap during publication, and generation data reuse; these remain hypotheses, not implemented treatments.

## Resource stop

`receipts/AGGREGATE-RESOURCE-LEDGER-V01.json` estimates 5,600.684 seconds of accounted supervised execution against the approved 5,400-second envelope. The estimate uses recorded run durations plus inferred durations for the baseline and interrupted compiler attempt, and may undercount. The source-reproduction build was stopped; no further campaign execution should proceed under this envelope.
