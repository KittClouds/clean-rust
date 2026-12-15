# CRYSTALLIS C01 · Arithmetic Contract and Frozen Protocol (lock before candidate execution)

Campaign `crystallis-c01-arithmetic-crystal-v01`. Qualification: **HOLD**. This file was written **before** any C01 candidate kernel was run or scored. Values below must not be edited after candidate results exist; any later change must be recorded as a dated amendment at the bottom.

## 1. Canonical contract

For rotated activations `X'[M,K]` (FP16 values) and the frozen packed weights `W_quant[i,j] = s[i,g] * c[z[i,j]]` (`s` stored FP16, `c` the frozen codebook, group width 256, 4-bit indices, lo nibble = even index):

`Y[m,i] = sum_g s[i,g] * sum_{j in G_g} X'[m,j] * c[z[i,j]]`

The contract is representation- and device-independent. Optimized kernels declare an **operand model** and an **accumulation model**; they never redefine the mathematics.

## 2. Four reference boundaries (all computed in FP64 on the host)

| Symbol | Definition |
|---|---|
| `Y0` | `X W^T` with the original FP32-decoded FP16 weights and the **unrotated** activations (original model projection) |
| `YQ` | `X' W_quant^T`, `W_quant = f64(s_f16) * f64(c_f32)` exact (ideal projection represented by the frozen quantized weights) |
| `YA` | arithmetic reference: FP64 evaluation with the arm's declared operand rounding (table below) |
| `YK` | actual kernel output (FP16 output buffer widened to FP64) |

`YK - Y0 = (YQ - Y0) + (YA - YQ) + (YK - YA)` = quantization + operand approximation + kernel arithmetic.

## 3. Declared operand models

| Operand model | Weight operand | Arms |
|---|---|---|
| A `exact_f32` | `s_f16 * c_f32` (FP32 FMA path) | G1 (C00 SIMT kernel) |
| B `fp16_product` | `RN_f16(f32(s) * c_f32)` | G2 cuBLAS, G3 decode+cuBLAS |
| C `scale_after` | `RN_f16(c_f32)`; scale applied in FP32 to each 256-group accumulator | MMA `sA` |
| D `scale_before` | `RN_f16(s_f16 * RN_f16(c))` via packed FP16 multiply | MMA `sB` |

All arms: activations FP16, accumulation FP32 (hardware Tensor Core or FMA), output rounded `RN_f16`. Split-K arms keep FP32 partials and round once after the reduction.

## 4. Gate A tolerances (frozen)

For every arm, fixture, shape and row count `M`:

* `relL2(YK - YA) <= 1.0e-3`
* `max|YK - YA| <= 2.0e-3 * max|YA|`

Rationale: FP16 output rounding contributes at most `2^-11 ~= 4.9e-4` relative per element; FP32 accumulation differences are orders of magnitude smaller. An arm that fails either bound is a **kernel defect**, not a quantization property, and may not advance.

Required Gate A controls: random/heavy-tailed/real-derived activations, all-zero activations, NaN in one row only (other rows must remain correct and NaN must not leak across rows), `M` in {1, 14, 17, 496}, a non-tile-multiple output width (`N=776`), synthetic uniform-random 4-bit codes with log-uniform scales including zero-scale groups, split-K composition equals single-pass, determinism (bitwise-identical repeated runs).

## 5. Gate B (model implementation fidelity)

Screening objective (provisional, from the owner commission): minimum cosine `>= 0.9999` of the C01 encoder versus the **same-recipe frozen C00 candidate** on the matched benchmark and on the 507-span/20-query and 5,040-span/28-query populations. This is an engineering screen, not semantic qualification. Arms with extra operand approximation (FP16 centroid, scale-before) report their additional divergence separately.

## 6. Gate C and the population audit (finding at lock time)

* Frozen **calibration** population: `calibration_texts()` (64 sequences) used for C6B block covariance in C00. Unchanged.
* **Developmental** relevance populations (already consumed in C00 for candidate selection or checking): `dev_queries_h0.json` (20 queries / 507 spans) and `dev_queries_h0_scale.json` (28 queries / 5,040 spans).
* **Not evaluable locally:** `dev_queries_b3_fresh_dev.json` (20 queries) and `dev_queries_p3_fresh_dev.json` (24 queries). Their relevant span IDs (35 and 43) are present in **neither** local corpus (0/35 and 0/43), so no relevance judgments can be scored. They may be used only as additional query texts for a **ranking-agreement control** against the 5,040-span corpus, and that control is explicitly *not* a relevance measure.
* Consequence: **no untouched relevance population exists locally for C01.** Gate C is therefore reported as developmental paired comparison versus the frozen C00 candidate, plus ranking agreement; the non-inferiority question is reported as **insufficient evidence** unless the paired interval happens to exclude the margin. Qualification stays HOLD.
* Provisional non-inferiority margin: `nDCG@10` absolute `0.01` versus the corresponding C00 candidate (paired bootstrap, 95% interval, 10,000 resamples, seed 20261213). With 20-28 queries this margin is unlikely to be resolvable; that is stated in advance.
* Severe-failure rule: a query whose `Recall@10` drops from `>0` (C00 candidate) to `0` counts as a severe regression and is reported per query; averages may not offset it.

## 7. Timing protocol (frozen)

* Primitive timing cells: 5 warm-up launches, 30 measured launches, per-launch CUDA-event timing, arms interleaved round-robin, weights cycled across 12 distinct device copies so the working set exceeds the 5 MB L2 (the real model sweeps 55 MiB per forward). Raw observations go to `RAW-MEASUREMENTS.jsonl`.
* Reported statistics: min, p50, p95, mean. Selection uses p50.
* Integrated encoder timing: matched C00 benchmark (`jina_bench_corpora`, 1 query / 32 queries / 24 documents), CUDA Graph replay, 7 (single query), 7 (Q32) and 5 (DOCS_24) measured replays after warm-up, median reported, identical tokenizer/prefix/pooling/dimension.
* Kernel-only numbers are never reported as end-to-end speedups.

## 8. Resource guards

Live GPU free memory is checked before every GPU run; abort below 2 GiB free VRAM. Host free RAM must exceed 4 GiB. No concurrent GPU campaign. Build outputs on `D:`. No model downloads, no training, no C00 workspace modification, no Sovereign/JINAI modification.

## 9. Measured / calculated / inferred / unavailable labelling

Every table in the deliverables labels quantities as **measured** (event timing, driver attributes), **calculated** (FLOP counts, byte counts, tile arithmetic), **inferred** (mechanism explanations), or **unavailable** (hardware counters such as achieved occupancy, L2 hit rate, bank conflicts: no profiler is available in this environment, so these are not claimed).

## Amendments

_(none at time of writing)_

- **Amendment 1 (2026-12-13, before any timing or Gate-A result was inspected):** the tile-tail control uses N=760 (95 output tiles of 8, not a multiple of any tested CTA tile width) instead of N=776, because the source q-projection has only 768 rows. Measured L2 capacity is 6,291,456 B (6 MiB), not the nominal 5 MB quoted in section 7; the 12-copy weight cycling still exceeds it for every shape except O (see atlas notes).
