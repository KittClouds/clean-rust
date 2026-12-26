# DENDRITE × AXON · `dendrite-axon-a001` Baseline Fairness Audit

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

- **Equal training maturity across arms:** All 4 `sleep_crucible` arms (`Always_NoGuard`, `Sleep_Naive`, `Sleep_PruneOnly`, `Sleep_Full_AXON`) use identical `LEARN_TICKS = 128`, identical 4-slot bank capacity, identical 12-epoch `3,600`-tick streams, and identical noise/inversion schedules (`32` seeds).
- **100% evaluation & wire billing:** Every active, probation-race, confirmation, and learning specialist evaluation is billed (`total_evals`). Every `AXON` data-plane message (`64 B + 8 B`) and control mutation (`WAKE`/`QUIESCE`/`GRAFT`/`DETACH`/`FENCE`, `16 B`) is billed.
- **Zero test-set leakage in `PRUNE`:** Canonical functional probes use a fixed public `SplitMix64(0xCAFE_BABE)` set of `32` 12-bit vectors, never touching held-out data or hidden law supports.
- **Timing quarantine:** All native wall-clock benchmarks live in `DA-A001-TIMING-SIDECAR.json` and never contaminate the byte-identical deterministic receipt (`DA-A001-RECEIPT.json`). Single-thread register-forwarding caveats are documented explicitly in `NEGATIVE-RESULTS.md`.
- **Non-claim:** Zero edits to frozen predecessors (`ocellus_abi_v2` slots `0..22` untouched). Review is `ai_only` (`HOLD`).
