# VERIFIER-ECONOMICS-ATLAS-V01

Successor: `experiments/genesis-foundry-i-b-assayer-return-20261205-v01`

This atlas turns the verifier timings and memory into cost rates, and states which costs are measured, which are extrapolated, and which are not measured at all. The per-phase tables are in `VERIFIER-COMPUTATIONAL-ANATOMY-V01.md`. The golden-verify comparison is in `receipts/ASSAYER-ECONOMIC-NONREGRESSION-V01.json`.

## 1. What each cost is a cost of

| Cost | Subject | Measured? |
|---|---|---|
| Independent verifier, SCALE100K | `scripts/assayer_verifier_v02.py` on the Casting-pinned v1 and v2 artifacts | yes, one run, 284.2 s wall |
| Independent verifier, S01 and LONGPROSE | same, small fixtures, plus 32 controls each | yes, one run each |
| Golden `verify`, dense v2 | Rust debug build; source build, v2 write, reopen, full query matrix, comparison | yes, 6 bash pairs and 6 PowerShell pairs (two sessions) |
| Rust release runtime at SCALE100K | the runtime that would serve queries | **no** |
| Query latency | serving | **no** (R-11) |

The verifier is a Python independent check. It is an audit cost, not a serving cost. Its rates say how long verification takes to run; they say nothing about runtime performance.

## 2. Rates at SCALE100K (verifier, wall time)

| Phase | Bytes | Wall s | Rate | Share of total |
|---|---:|---:|---:|---:|
| v1 metadata BLAKE3 (serial) | 26.2 MB | 51.606 | 0.48 MiB/s | 18.2% |
| v1 state BLAKE3 (6 workers) | 255.9 MB | 134.283 | 1.82 MiB/s | 47.2% |
| v1 state JSON parse | 255.9 MB | 11.712 | 21.9 MB/s | 4.1% |
| v1 logical validation | 6.41 M occurrences | 19.836 | 3.1 µs per occurrence | 7.0% |
| v1 canonical hash | state | 10.394 | — | 3.7% |
| v2 decode and validate | 148.1 MB | 43.093 | 3.4 MB/s | 15.2% |
| v2 canonical hash | state | 8.815 | — | 3.1% |

Overall: 284.2 s for 282.1 MB of v1 plus 148.1 MB of v2, about 1.0 s of verifier time per MB of v1 artifact.

Two rates are not directly measured and are labelled as such:

- **Parallel speed-up (extrapolated).** The LONGPROSE serial BLAKE3 rate is 0.33 MiB/s. Extrapolated to SCALE100K, serial state hashing would take about 736 s. The measured 134.3 s parallel run is therefore about 5.5× faster. This is an estimate from a smaller serial sample, not a measured serial run at SCALE100K.
- **Parallel-phase CPU.** The recorded `cpu_s` for the parallel phase is parent-process CPU only (C-1 in the anatomy report). It is not used as a cost measure.

## 3. Memory

| Phase | Working set (peak) | Private (peak) | Private bytes per artifact byte |
|---|---:|---:|---:|
| v1 state JSON parse | 2,670 MiB | 2,068 MiB | ≈ 8.5 per v1 state byte |
| v2 decode and validate | 2,670 MiB (carried) | 2,191 MiB | ≈ 15.5 per v2 byte |
| after v1 release | 128 MiB | 120 MiB | — |

Observations:

1. The verifier's peak is set by decoding the state into Python objects, not by hashing. Hashing streams the file.
2. The verifier releases the v1 state before decoding v2. Without release, the two decodes would stack. The release drops private memory from 2,071 to 120 MiB.
3. These are verifier memory figures. They do not measure the Rust runtime's memory at SCALE100K.
4. The 5 GiB envelope named in the closure brief is not enforced by any code path (R-15). The verifier peak of 2.67 GiB is inside 5 GiB, but that is a comparison, not a guarantee.

## 4. Golden verify economics (Rust, debug build)

Summarised from `ASSAYER-ECONOMIC-NONREGRESSION-V01.json`:

| Measure | Predecessor | Successor | Notes |
|---|---:|---:|---|
| Wall, mean, bash sessions (3 pairs each) | 88.7 s | 79.1 s | successor faster |
| Wall, mean, PowerShell run 2 (3 pairs) | 90.3 s | 85.4 s | successor faster |
| User CPU, mean, PowerShell run 2 | 74.3 s | 69.4 s | successor 6.6% lower |
| Peak working set | 29.4 MiB | 29.2 MiB | equal |

Reading: the successor is not slower on any measure, but the binaries differ in source tree and feature set, so the difference cannot be attributed to the closure repairs. Debug builds were measured; release economics were not.

## 5. What drives cost, in order

1. Pure-Python BLAKE3 over the artifact bytes (about 65% of SCALE100K verifier time).
2. v2 decode and validation (about 15%).
3. v1 state JSON parse, logical validation and canonical hash together (about 15%: 11.7 + 19.8 + 10.4 s of 284.2 s).

Reducing verifier cost would most plausibly come from parallelising the metadata BLAKE3 pass (51.6 s, serial today) and from a faster hash. Neither is in scope for this closure.

## 6. What is not measured

- Rust release runtime at SCALE100K, including load time, memory and query latency (R-10, R-11).
- The effect of the golden tool's 512 MiB decoded-state limit on SCALE100K (admission atlas G3).
- Verifier variance: every verifier number is a single run (anatomy C-2).
- Behaviour on a second machine or under contention.

## Sources

- `receipts/verifier-v02/scale100k-full.json`, `receipts/verifier-v02/s01.json`, `receipts/verifier-v02/longprose.json`
- `receipts/anatomy/anatomy-s01.json`, `receipts/anatomy/anatomy-longprose.json`
- `receipts/ASSAYER-ECONOMIC-NONREGRESSION-V01.json`
- `receipts/economics/timings.csv`, `receipts/economics/ps-timings.csv`, `receipts/economics/ps-timings-run2.csv`
