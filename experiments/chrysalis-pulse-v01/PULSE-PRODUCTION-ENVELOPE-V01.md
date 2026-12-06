# PULSE-PRODUCTION-ENVELOPE-V01

**Status: PROVISIONAL research limits. Not approved production requirements.** Production owners have not reviewed or accepted any value here. Every limit below bounds what this campaign measures and claims. None of them is a production commitment, and none may be cited as one.

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-00 · Date: 2026-12-05

## 1. Container and build

| Item | Research limit |
|---|---|
| Containers | `IncrementalFstSet` (primary), `IncrementalFstMap` (replication of the primary result, if PU-03 completes it) |
| Crate state | `rust/incremental-fst` at `f0009cca` plus the feature-gated instrument. Campaign results apply to the `pulse`-feature build and to production behaviour only by the equivalence argument in `PULSE-TRIGGER-SEMANTICS-V01.md` section 7. |
| Toolchain | rustc/cargo 1.96.0, `x86_64-pc-windows-msvc`. No toolchain pin exists in the repository. |
| Threading | Single-threaded harness. Lock contention and concurrent readers are not measured. |
| Persistence | None. The campaign does not touch the filesystem through the crate. Base sets are built with `from_data` from in-memory `fst::SetBuilder` bytes. |

## 2. Keys and values

| Item | Research limit |
|---|---|
| Key alphabet | lowercase ASCII (`a`–`z`) |
| Key length | 8–16 bytes: a random prefix of 2–10 letters plus a 6-letter base-26 suffix that encodes the universe index, so keys are unique |
| Map values | `u64`, derived from the trace (replication only) |
| Universe | sized to base + operations; no key is reused across the universe index |

## 3. Scale

| Item | Research limit |
|---|---|
| Base sizes | 50,000 and 200,000 keys |
| Trace length | 2 × base size operations per cell |
| Cells | 144 screening cells per container (4 policies × 6 workloads × 2 base sizes × 3 seeds) |
| Seeds | screening 1–3; confirmation 101–103 (unseen during selection) |
| Not run | million-key campaigns; any base above 200,000; any allocation approaching 4 GiB |

The f32 deletes-ratio test is exact for base sizes below 2²⁴ = 16,777,216 keys; above that, `n as f32` rounds and the comparison can disagree with the exact ratio (`PULSE-TRIGGER-SEMANTICS-V01.md` section 8, first disagreement at 16,777,217). The envelope sits far inside the exact region. Extending it past 2²⁴ would need its own pre-registration.

## 4. Memory

- **Reported, not bounded:** peak working set of each cell's process (`PeakWorkingSet64`, sampled after the timing pass).
- **Research ceiling:** a cell whose peak working set exceeds 2 GiB is recorded as a stop condition, not as a result. The ceiling is an experiment guard, not a production requirement.
- Arena and span capacity retained after a rebuild (RL-24) is reported as `data_capacity` and `span_capacity` (`PULSE-CAPACITY-RETENTION-REPORT-V01.md`, PU-04).

## 5. Responsiveness

Reported for every cell, not gated by a production number:
- p50, p99, p99.9 and maximum single-operation latency, from the **timing pass** only. Verification-pass timings are never used.
- Rebuild pauses appear as the tail of the latency distribution.

Selection rule (provisional, relative to the inherited baseline): a candidate policy's maximum single-operation latency, median over seeds at the same cell, may not exceed **1.5 × the P0 baseline's** at that cell. This prevents a policy from winning on the summed work proxy by making individual operations stall. It is a comparison to the inherited behaviour, not a latency requirement.

## 6. Correctness

- **Hard requirement inside the campaign:** zero oracle mismatches in the verification pass. Any mismatch makes the cell invalid, and the campaign stops for investigation.
- **Oracle:** `BTreeSet<Vec<u8>>`, updated from the same trace. Each mutation's reported change type is checked against the oracle. Full-state comparison runs at the end of each verification pass and at sampled points.
- **Failure paths:** exercised only through injected rebuild failure (controls C-FAIL and the PU-03 failure leg). The campaign does not claim recovery behaviour beyond what the injected cases show.

## 7. Work measures (deterministic, not production claims)

These measure work done by the engine on a fixed trace. They do not predict wall-clock time on any other machine.
- rebuild count, and keys merged across rebuilds (`persisted_len + live` per rebuild)
- span memmove proxy: buffer records present before each applied mutation (summed)
- base probes (`base_lookups`), no-op mutations, cancelled entries, compactions
- arena bytes copied and reclaimed by compaction (from `PulseCounters`)

## 8. Explicit non-claims

- No claim about production workloads, key distributions or sizes outside the campaign's generators.
- No claim about durability, crash recovery or checkpoint consistency beyond what the existing tests state.
- No claim about external FST validation (F14 residual). `from_data` checks the header only.
- No claim about concurrent use. The harness is single-threaded.
- No claim that any policy is approved for use. Selection in PU-06 is a recommendation for scientific review, not promotion.
