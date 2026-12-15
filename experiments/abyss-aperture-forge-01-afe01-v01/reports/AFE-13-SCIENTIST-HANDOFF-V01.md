# Scientist Handoff · AFE-01 Engineering Polish (E-D13)

**Campaign:** `abyss-aperture-forge-01-v01`  
**Engineering pass:** `AFE-01 · The Removal of Computational Waste`  
**Qualification:** **HOLD** (unchanged; engineering pass over bounded exposed W1 diagnostic cohort and frozen synthetic controls)

## 1. Direct Answer to the Scientific Question

> *"The Numerical Eye is expensive" and "our implementation of the Numerical Eye is expensive" are not the same statement.*

Both statements turned out to contain distinct truths, now cleanly separated:

1. **97.9% of E1's 3.490 ms latency was accidental implementation waste.**
   - Removing repeated invariant `z_norm` computation, per-row `Vec<f64>` allocations, branch-heavy scalar `TwoSum`, strided `row_z` materialization, 4 full String sorts, and Round-0 eager batch refinement — replacing them with top-10 center seeding + monotone pruning, sequential 4-block 256-bit `vpshufb` 14-bit dual-`u8` LUT scoring, AVX2 Hadamard/LUT prep, and two-tier `f32`/`f64` refinement — reduced the Eye from **3.490 ms -> 0.073 ms (47.88× faster)**, reduced median refined rows from **88.0% -> 15.4%** (`761.5 -> 133.5`), and reduced median 4 KiB page footprint from **97.2% -> 28.0%** (`2,584,576 -> 743,424` bytes; as low as **5.7%** on *Hopf*).
2. **Simultaneously optimizing the direct exact competitor (E0 -> E2: 1.411 ms -> 0.048 ms, 29.33× faster) exposed the inherent cost floor of the 4-bit LUT mechanism in warm L3 cache.**
   - On Zen 3 (Ryzen 7 5800X3D, 96 MiB L3 V-Cache), `E2` executes 1 AVX2+FMA per 8 coordinates across `2.65 MiB` in `48.1 µs` p50.
   - `E3`'s irreducible 4-bit aperture prep + LUT build + 256-bit `vpshufb` scan alone costs **`~47.6 µs`** (`4.3 + 5.3 + 38.0 µs`) before any exact rows are refined, giving `E3` a warm p50 of **`72.9 µs` (`1.516×` E2)** across 12/12 W1 queries.
3. **AFE-06 Native Scorer Finding:**
   - A deterministic worst-case LUT error enclosure *was* established for `compact.rs`'s 7-bit `u8` LUT (`E3d2`), but global `max_span / 127` quantization slack inflated uncertainty radii and forced `64.7%` row refinement (`560/865`). Extending to 14-bit dual-`u8` (`E3d8`) restored `15.4%` refinement while running **~3.9× faster than raw uncertified `tq.search(Auto)`**.

## 2. Verification & Preservation

- **Predecessor preserved unmodified:** All 1,046 files and 2 binaries in `abyss-aperture-forge-01-v01` verified unchanged against manifest `5e794d1a3b4a8d5826de9e9ed8a9481a778ce1cf91cfd4eb8d3703ee9ce36af0`.
- **Correctness verified (`tests/afe01_verification.rs`):**
  - `0` ranking mismatches across all 18 variants on 12 W1 queries against exact Shewchuk expansion oracle.
  - `0` enclosure mismatches across `10,380` W1 intervals and `11,264` frozen synthetic intervals (`DEV`, `SELECT`, `STRESS`).
  - Zero-query tie refusal and non-zero exact duplicate tie refusal both fail closed (`UNRESOLVED_ARITHMETIC_MARGIN`).
  - Near-tie (`1e-6`) selective separation and NaN / `|x| > 2.0` rejection verified.

## 3. Implication for Next Science

- In **warm L3-resident regimes** at `N = 865, d = 768`, direct `E2` (`48.1 µs`) remains the optimal dispatcher choice because 4-bit LUT scoring has ~`47.6 µs` fixed decode overhead.
- Unlike `E1`, **`E3` now achieves genuine selective acquisition (15.4% rows, 28.0% 4 KiB pages)** and sits within `24.8 µs` of `E2`. Future investigation of **cold/storage-backed regimes** (where avoiding `467.5` 4 KiB pages saves > `24.8 µs`) or **tighter residual geometry** (Conditional Seam / larger `N`) now stands on an implementation without ~98% accidental overhead.
