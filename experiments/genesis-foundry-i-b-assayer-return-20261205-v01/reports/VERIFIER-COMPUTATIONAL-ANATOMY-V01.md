# VERIFIER-COMPUTATIONAL-ANATOMY-V01

Successor: `experiments/genesis-foundry-i-b-assayer-return-20261205-v01`
Subject: where the independent verifier (`scripts/assayer_verifier_v02.py`) spends its time and memory, on three inputs.

## Scope and method

- Inputs: S01 (150 documents), LONGPROSE (101 documents), SCALE100K (100,000 documents, 5,494,950 posting incidences, 55,956 dictionary terms).
- Source of phase numbers: `receipts/anatomy/anatomy-{s01,longprose}.json` (serial probe, every phase timed), and `receipts/verifier-v02/{s01,longprose,scale100k-full}.json` (the verifier itself).
- Wall time is the claimed quantity. `cpu_s` is reported as recorded but is not treated as whole-workload CPU for the parallel phase (see caveat C-1).
- The v1 and v2 artifacts verified are the Casting pins (`genesis-foundry-i-casting-20261205-v01/measurements/scale100k-v1.gnr`, sha256 `d18490bd…68d0c`; `scale100k-v2.gnrf`, sha256 `48a69520…057dca`). The successor writer did not regenerate SCALE100K (see residual R-SCALE-REGEN).

## Results

### SCALE100K full verification (verifier v02, result: pass)

| Phase | Wall s | Share of 284.2 s | Notes |
|---|---:|---:|---|
| v1 read | 0.108 | 0.0% | 282.1 MB |
| v1 whole-file SHA-256 | 0.174 | 0.1% | |
| v1 section SHA-256 | 0.179 | 0.1% | |
| v1 metadata BLAKE3 (serial) | 51.606 | 18.2% | 26.2 MB, about 0.48 MiB/s |
| v1 state BLAKE3 (6 workers) | 134.283 | 47.2% | 255.9 MB, about 1.82 MiB/s |
| v1 metadata JSON parse | 0.615 | 0.2% | |
| v1 state JSON parse | 11.712 | 4.1% | peak working set 2,670 MiB |
| v1 logical validation | 19.836 | 7.0% | 6,410,018 decoded occurrences |
| v1 canonical hash | 10.394 | 3.7% | |
| v1 state release | 1.039 | 0.4% | private memory falls 2,070 → 120 MiB |
| v2 read | 0.148 | 0.1% | |
| v2 decode and validate | 43.093 | 15.2% | 148.1 MB |
| v2 canonical hash | 8.815 | 3.1% | |
| **Total (sum of phases)** | **≈282.0** | | recorded `wall_seconds` 284.231 |

Result fields recorded: `all_checks_passed: true`; canonical computational state equal (v1 = v2 = `6b6dabb1…c6f7`); canonical metadata equal (`e5444d3a…f3e5`); document, dictionary and posting counts equal; v1 logical validity true; v2 structure and logical validity true; pinned whole-artifact SHA-256 for both artifacts true.

Negative controls on SCALE100K: `status: not_run` (the verifier runs controls only with `--controls small`). This is recorded as an open residual, not as a pass.

### Small fixtures (anatomy probe and verifier)

| Phase | S01 (wall s) | LONGPROSE (wall s) |
|---|---:|---:|
| v1 metadata BLAKE3, serial | 0.130 | 0.070 |
| v1 state BLAKE3, serial | 1.104 | 4.888 |
| v1 state BLAKE3, parallel (verifier) | 1.014 | 4.410 |
| v1 state JSON parse | 0.016 | 0.075 |
| v1 logical validation (positions dominate) | 0.096 + 0.011 | 1.491 + 0.029 |
| v2 decode and validate | 0.044 | 0.138 |
| v2 position validation | 0.104 | 1.536 |
| v2 canonical hash, state | 0.093 | 0.557 |
| Controls (verifier, 32 controls) | 1.924 | 7.664 |

Observed structure: on small artifacts the parallel BLAKE3 pass is only about 1.1× faster than serial (S01 1.104 → 1.014 s; LONGPROSE 4.888 → 4.410 s). Worker startup and chunk overhead dominate at these sizes.

## Findings

1. **The hash passes dominate the verifier.** On SCALE100K the two BLAKE3 passes together take 185.9 s, 65% of the 284 s total. Pure-Python BLAKE3 is the bottleneck; parallelism is the only lever in the current code.
2. **Parallel speed-up appears only at scale.** SCALE100K state: 255.9 MB in 134.3 s, about 1.82 MiB/s. The serial LONGPROSE rate, about 0.33 MiB/s, extrapolates to roughly 736 s serial, so the 6-worker run is about 5.5× faster. This extrapolation is not measured at SCALE100K; it is an estimate from the LONGPROSE serial probe.
3. **Memory peaks in JSON state parsing and validation, not hashing.** Working set rises from 370 MiB to 2,670 MiB while the state is parsed, then falls to 128 MiB after release. The verifier releases the v1 state before decoding v2, which is what keeps the v2 decode from stacking on top of the v1 state.
4. **v2 decode is about 2.2× the v1 logical validation at SCALE100K** (43.1 s against 19.8 s). Both are verifier procedures, not artifact runtimes. This is a cost of the independent decoder and does not measure the Casting runtime.
5. **Metadata hashing is serial and costs 51.6 s** (18.2%). Parallelizing it would reduce the total, but the current verifier does not do so.

## Caveats

- **C-1 (CPU accounting in the parallel phase).** `v1_state_blake3_parallel` records `cpu_s = 31.4` against 134.3 s wall. Six workers saturated for 134 s would account for far more CPU time than that. The figure is most likely parent-process CPU only. Wall time is the claim; CPU time for that phase is not reported as a measurement.
- **C-2 (single runs).** The verifier numbers come from one run per input. No repeat variance is claimed.
- **C-3 (machine).** Windows 11, shared workstation; Python standard library only; no pinning of cores.

## Residuals carried forward

- R-SCALE-REGEN: SCALE100K was not regenerated by the successor writer; the v1 and v2 inputs are the Casting pins.
- R-SCALE-CONTROLS: negative controls were not run at SCALE100K scale.
- R-ANATOMY-SCOPE: anatomy probes were run on S01 and LONGPROSE only, not on SCALE100K.

## Sources

- `receipts/anatomy/anatomy-s01.json`, `receipts/anatomy/anatomy-longprose.json`
- `receipts/verifier-v02/s01.json`, `receipts/verifier-v02/longprose.json`, `receipts/verifier-v02/scale100k-full.json`
- `receipts/verifier-v02/*.progress.jsonl` (per-phase progress with private and peak memory)
