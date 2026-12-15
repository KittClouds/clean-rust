# MONOLITH · The Navigator & Scrooge — Flight Contract V01

Status: owner-authorized developmental engineering experiment. All results remain proposed evidence.

## Parent evidence and boundaries

This is a new append-only campaign. It does not rewrite or supersede IG-01M A003. A003's M3 native LONGPROSE trace and M5 offline replay are inherited as scoped development evidence only. The frozen R0/P1/P2 implementations, corpus seed, query population, and exact-result contracts remain the references. No protected holdout or production data is in scope.

## Separate treatments

1. **Navigation reuse (NAV-01):** Compare bounded query-local navigation state with unchanged P2 on the inherited LONGPROSE trace and source/query hashes. Reset state per query. Preserve operation results, payload bytes, ordering, and all result projections. Measure native header visits, bytes, latency, scratch/allocator cost, hit/fallback behavior. Offline replay predictions are not measured results.
2. **Exact-capacity reduction (CAP-01):** Independently compare the frozen applicable representation with a versioned post-build exact-capacity compaction treatment. Preserve every logical record and exact numerical bit pattern. Measure retained allocation, capacity/length anatomy, post-build compaction allocation and peak, build/compaction time, and exact behavioral parity. Do not combine with NAV-01.
3. **Restart directories (RST-01):** Evaluate only if the measured retained-memory screen for the relevant incumbent leaves room under the original retention criteria. Any directory is a separate implementation and accounting row; modeled bytes alone do not admit it.

## Measurement repair

Run the SCALE allocator lifecycle without compact-sidecar export for R0, P1, and P2 using matched corpus construction and configuration. Preserve A003's R0 result, and label new P1/P2 runs as economic-only until independently matched semantic comparison is available. Diagnose the prior incomplete export attempts from source and fresh captured errors; never infer their cause from absence of a report.

The compact-sidecar comparison is a separate large diagnostic export. It must be bounded, independently logged, and run only after the economic measurements. Diagnose and record any mismatch or interruption without invalidating allocator measurements that completed independently.

## Qualification and controls

- Verify counting allocator behavior with an allocation-positive control and an allocation-free control before using its counters.
- Test exact-capacity on small known vectors and all active layout families before scale execution; assert equal values, lengths, retrieval output, and float `to_bits()` values.
- Compare NAV-01 output to the unchanged P2 reference over every inherited query and access event; use fresh query-local state and verify cache-budget fallbacks are exact.
- Verify source, corpus, query, executable, config, and report hashes. Retain failed attempts and logs with unique identities.

## Resource envelope

Build, temp, and output are isolated under `D:\genesis-monolith-nav-scrooge-20261204`; the A003 reference artifacts remain read-only. Use the existing supervised Windows Job Object runner with a 4 GiB process/job memory limit, a 5,400-second cumulative execution ceiling for this flight, an 8 GiB sampled disk-growth early-stop threshold, and a 1 GiB sampled output-growth early-stop threshold. These are aggregate safeguards, not per-command invocation quotas. Preserve the original A003 cumulative ledger separately and include its retained outputs in host-capacity checks. The D: volume has ample free space; G: is not used for new build output.

## Decision rules

- A result is **measured** only when produced by the instrumented implementation under a matched run.
- A result is **modeled** when derived from offline traces or cost models.
- A representation remains **unevaluable** if exact behavior and resource accounting are not both adequately bound.
- Restart directories proceed only after the measured memory screen and memory budget support the added retained metadata.
- No aggregate memory saving is claimed from sidecar bytes, modeled capacities, or a partial run.

