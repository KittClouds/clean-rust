# BC1-03 Allocation and Lifecycle Atlas — v04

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
