# ABYSS · Aperture Forge I · AFE-01 Computational Autopsy & Waste Inventory (E-D02, E-D03)

**Campaign:** `abyss-aperture-forge-01-v01`  
**Engineering pass:** `AFE-01`  
**Hardware:** AMD Ryzen 7 5800X3D (8C/16T, Zen 3, AVX2 + FMA3, 4 MiB L2, 96 MiB 3D V-Cache L3)  
**Predecessor admission:** [AFE-01-PREDECESSOR-ADMISSION-V01.json](../results/AFE-01-PREDECESSOR-ADMISSION-V01.json) (`5e794d1a3b4a8d5826de9e9ed8a9481a778ce1cf91cfd4eb8d3703ee9ce36af0`, 1,046 files + 2 binaries, 0 mismatches)

## 1. Matched Baseline Reproduction & Instrumentation Overhead (E-D01)

Uninstrumented matched counterbalanced run (`afe01_bench`, 16 rounds × 12 W1 queries = 192 trials/arm):
- **E0 (Original Direct Exact):** `1,410,600 ns` (`1.411 ms` p50), `1,982,400 ns` p95, `865.0/865` rows, `2,658,304` page bytes.
- **E1 (Original Decoded-Center Eye):** `3,490,100 ns` (`3.490 ms` p50), `4,482,600 ns` p95, `761.5/865` rows (`88.0%`), `2,584,576` page bytes (`97.2%`), `0` ranking mismatches.
- **E1 / E0 ratio:** `2.474×` (consistent with historical `2.688×`).

Instrumentation overhead (`afe01_autopsy` with `CountingAllocator` + inner-loop `Instant::now()`):
- `CountingAllocator` added ~9.4% to E0 (`1,308,500 ns` -> `1,431,200 ns` in initial baseline autopsy).
- Inner-loop `Instant::now()` added ~14.8% to E1 (`3,407,600 ns` -> `3,912,700 ns`).

## 2. Heap Allocation Autopsy (Per Query `q0`)

| Arm | Heap Allocs | Allocated Bytes | Peak Live Bytes | Cause |
| --- | ---: | ---: | ---: | --- |
| E0 (Original Direct) | 1,747 | 10,657,433 | 21,393 | 865 × 2 `Vec<f64>` inside `exact_score` + `scores`/`order` |
| E1 (Original Eye) | 1,303 (med 1,566) | 7,905,460 (med 9,521,322) | 97,370 | 2 `Vec<f64>` per refined row + `qrot`/bounds/`HashSet`/4 sorts |
| E2 (Optimized Direct, `E2c`) | 14 | 743 | 743 | Output `QueryOutcome` `String`s and `certified_order` only |
| E3 (Optimized Eye, `E3d8`) | 14 | 790 | 790 | Output `QueryOutcome` `String`s and `certified_order` only |

## 3. E1 Fine-Grained Stage Profile & Computational Waste Inventory (E-D03)

Average stage timings across 12 W1 queries in `E1`:

| Stage | Avg Cost (ns) | Waste ID | Root Cause |
| --- | ---: | --- | --- |
| `prep_rot` + `prep_norm` | 14,624 | — | Scalar Hadamard + `Vec<f64>` allocations |
| `aperture_row_codes` | 496,341 | W-05 | Strided 8-byte nibble lookup + eager `768`-`f64` `row_z` materialization + `768` per-coord `scale` multiplies |
| `aperture_comp_dot` | 1,047,391 | W-04 | Branch-heavy scalar Ogita-Rump-Oishi `TwoSum` for `5e-13` error vs `0.14` residual |
| `aperture_z_norm` | 625,800 | W-01 | Recomputing `norm_upper(row_z)` across all 865 invariant rows on every query |
| `aperture_bounds` | 36,616 | — | Interval construction |
| `refine_rank` | 123,833 | W-06 | 3–4 full 865-element `String`-comparing sorts per query |
| `refine_scan_sel` | 6,000 | W-02 | **Eager Round-0 batch selection using unrefined `lows[kth]` (~`center - 0.14`), refining 761.5/865 (88.0%) instead of seeding top-10 first (~129.0–133.5 rows, 14.9%–15.4%)** |
| `refine_exact_score` | 1,046,983 | W-03, W-04 | 2 `Vec<f64>` allocs per refined row + repeated `q` conversion + scalar branchy `TwoSum` |
| `refine_pages` | 46,325 | W-07 | Per-page `HashSet::insert` inside timed refinement |
| `refine_verify` | 29,983 | W-06 | Extra full `rank_by` sort |

**Key finding:** Over **97.9%** of `E1`'s `3.490 ms` runtime (`3.417 ms`) was accidental implementation waste rather than inherent cost of the Numerical Eye mathematics.
