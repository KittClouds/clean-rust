# THIST-RESIDUAL-ATLAS-V01 (reference Residual Atlas)

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer, exploratory.

## 1. What was built

- **Instrument:** `crates/thist-atlas` (Rust, standalone workspace, unmodified `phoenix-turboquant-owned` dependency) and `scripts/t01_fit.py` (numpy).
- **Representation:** per chart i, centre μᵢ, an orthonormal basis Uᵢ (r columns), coordinates zᵣ = Uᵢᵀ(xᵣ−μᵢ) (fp32, or int8 with per-row scale), and certificates ‖rᵣ‖ and ‖Uᵢᵀrᵣ‖ (f64, rounded up), where rᵣ = xᵣ − μᵢ − Uᵢzᵣ. Quantized atlases also store ‖z−ẑ‖.
- **Bound (no orthogonality assumption).** With p = Uᵀq and η ≥ ‖UᵀU−I‖₂:

  |s − ŝ| ≤ √(‖q‖² − (1−η)‖p‖²)·‖r‖ + ‖p‖·‖Uᵀr‖ (+ ‖p‖·‖z−ẑ‖) + 1e-9

  The chart envelope is H = min(c + ‖q‖ρ, c + ‖p‖(Zmax+Amax+Qmax) + q⊥·Rmax).
- **Certified top-k.** Visit charts by descending H and skip a chart when H < τ, where τ is the k-th lower bound. Every row whose upper bound reaches the final τ is refined with an exact f64 dot over stored f32. Ties follow First Breath (score desc, row asc).
- **Controls** (`results/T01-RUST-TEST-RECEIPT-V01.txt`, 7/7 pass): equals exact on isotropic and low-rank synthetic data (fp32/int8, 1/3/4 charts); duplicates and near ties follow the contract; full-rank score parity; deterministic; malformed atlas refused; wrong dimension refused.

## 2. Certificate soundness (independent numpy audit of the bound, every (query, row) pair)

| Split | Pairs audited | Violations | Bound / true error, p50 |
|---|---:|---:|---:|
| Selection, FOX (51 configs) | 82,878,264 | **0** | 29.7–32.8 |
| Selection, LIB (12) | 141,312 | **0** | 25.8–29.8 |
| Selection, NB (9) | 456,192 | **0** | 24.5–29.7 |
| Held-out TQ, FOX (6 selected) | 13,669,656 | **0** | 29.8–31.8 |
| Held-out TQ, LIB (3) / NB (3) | 56,832 / 245,760 | **0** | 24.6–30.2 |

Certified arms returned the exact top-10 with **zero certified omissions** on every held-out query of every family (TQ/TD/DQ × FOX/LIB/NB). The mathematics is sound. **Its economics are not.**

## 3. Economics on held-out TQ

| Arm | FOX Recall@10 | FOX refined rows | FOX p50 / p99 ms | LIB p50 ms | NB p50 ms |
|---|---:|---:|---:|---:|---:|
| B0-f32 exact scan | 1.000 | — | 4.64 / 5.32 | 0.113 | 0.113 |
| B1 First Breath refined32 (live payload) | 1.000 | 32/gen | **2.02 / 2.44** | **0.105** | **0.105** |
| B2 global PCA r32, certified | 1.000 | 100% | 12.06 / 19.82 | 0.277 | 0.276 |
| B7 4 charts r32, certified | 1.000 | 100% | 12.35 / 15.33 | — | — |
| B7q8 8 charts r32, int8, certified | 1.000 | 100% | 12.83 / 16.50 | — | — |
| B8 shared+chart r32, certified | 1.000 | 100% | 12.96 / 15.50 | — | — |

At every rank and chart count in the grid, certified search refined 95–100% of rows. In every certified run on the selection and held-out splits, the chart envelopes **never skipped a chart** (charts opened = 1.0 everywhere). `cert_noenv` was indistinguishable from `cert`. The certified Residual Atlas is an exact search that also pays for projection and bounds: **2.6× slower than the f32 scan and 6× slower than First Breath refined.**

The selection rule picked the lowest rank (r32) for every certified family except FOX B2q8 (r64, within timing noise of r32). With no pruning anywhere, the cheapest projection wins.

## 4. Approximate use of the same atlas (no certificate)

| FOX held-out TQ | Recall@10 | Top-1 | KI hit@10 (exact 0.727) | p50 ms |
|---|---:|---:|---:|---:|
| B1 First Breath approx (live) | 0.929 | 0.95 | 0.727 | 1.74 |
| B2 global PCA r96 | 0.416 | 0.27 | 0.343 | 1.38 |
| B6 query-aware r96 | 0.468 | 0.34 | 0.413 | 1.35 |
| B4 8 charts r96 | 0.488 | 0.29 | 0.308 | 1.84 |
| B8 shared+chart r96 | 0.448 | 0.27 | 0.315 | 1.66 |
| B2q8 global r192 int8 | 0.653 | 0.55 | 0.510 | 2.96 |
| B3 First Breath codec on PCA r192 | 0.645 | 0.51 | 0.503 | 0.54 |
| B5 First Breath codec, 8 charts r192 | 0.675 | 0.55 | 0.413 | 1.58 |
| B4q8 8 charts r192 int8 | 0.678 | 0.56 | 0.413 | 3.91 |

The best reduced-coordinate arm reaches 0.68 Recall@10. First Breath approximate on the full 768 dimensions (397 B/row) reaches 0.93, at 4-bit for every dimension. **The reduction step throws away more ranking information than 4-bit quantisation of all 768 dimensions.**

## 5. Regional charts

- **Reconstruction:** 8 charts lower FOX held-out RMS score error at r96 from 0.0173 to 0.0161 (−7%), and at r192 the p50 bound from 0.205 to 0.183.
- **Ranking:** +5 to +7 points of Recall@10 on approximate arms. Known-item hit@10 drops (0.343 → 0.308 at r96), and charted arms are slower.
- **Admissibility:** charts below 2r dev rows could not be admitted. LIB/NB m4 configs were all unavailable (smallest chart 21–43 rows), as was FOX m16 at r ≥ 96. A residual atlas with charts needs populations much larger than 512.

## 6. Shift control (global PCA r96 fitted on one habitat, applied to another; held-out TQ)

| Target ← source | own | ← FOX | ← LIB | ← NB |
|---|---:|---:|---:|---:|
| FOX | 0.416 | — | 0.222 | 0.258 |
| LIB | 0.676 | 0.389 | — | 0.600 |
| NB | 0.784 | 0.527 | 0.591 | — |

Approximate Recall@10 falls by 33–47% under cross-habitat shift. Certified arms stayed exact under shift (refining 100%), so the certificate does what it promises. **A single Shared Atlas across habitats is not supported within measured scope.**

## 7. Resources

Atlas runner peak working set: 97.5 MiB (FOX held-out TQ, 19 arms). All runs used RAYON_NUM_THREADS=2 and numpy BLAS 4 threads. Working data on D: is 631 MB. Atlas overhead per FOX row at r32 m1 is 128 B coordinates + 6.4 B basis/centre + 16 B certificates.
