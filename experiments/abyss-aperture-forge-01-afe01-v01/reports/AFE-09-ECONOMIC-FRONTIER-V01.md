# ABYSS · Aperture Forge I · Complete Before-and-After Economic Frontier (E-D09, E-D10)

**Campaign:** `abyss-aperture-forge-01-v01`  
**Engineering pass:** `AFE-01`  
**Matched benchmark source:** [AFE-09-ECONOMIC-FRONTIER-V01.json](../results/AFE-09-ECONOMIC-FRONTIER-V01.json) (16 counterbalanced rounds × 12 exposed W1 queries = 192 trials/arm, uninstrumented release binary)  
**Ablation source:** [AFE-06-ABLATION-SWEEP-V01.json](../results/AFE-06-ABLATION-SWEEP-V01.json)

## 1. Integrated Performance Frontier (Section 15.1)

| Metric | Original Exact (E0) | Optimized Exact (E2) | Original Eye (E1) | Optimized Eye (E3) |
| --- | ---: | ---: | ---: | ---: |
| Median latency (p50) | 1.411 ms (1,410,600 ns) | **0.048 ms (48,100 ns)** | 3.490 ms (3,490,100 ns) | **0.073 ms (72,900 ns)** |
| P95 latency | 1.982 ms (1,982,400 ns) | **0.075 ms (75,000 ns)** | 4.483 ms (4,482,600 ns) | **0.133 ms (133,000 ns)** |
| P99 latency | 2.603 ms (2,602,800 ns) | **0.176 ms (175,800 ns)** | 5.065 ms (5,065,100 ns) | **0.225 ms (224,500 ns)** |
| Exact rows refined (median) | 865.0 / 865 (100%) | 865.0 / 865 (100%) | 761.5 / 865 (88.0%) | **133.5 / 865 (15.4%)** |
| Logical exact bytes acquired | 2,657,280 B | 2,657,280 B | 2,339,328 B (88.0%) | **410,112 B (15.4%)** |
| 4 KiB page footprint (median) | 2,658,304 B (649 pgs) | 2,658,304 B (649 pgs) | 2,584,576 B (97.2%) | **743,424 B (28.0%)** |
| Per-query alloc count (`q0`) | 1,747 | **14** (output only) | 1,303 (med 1,566) | **14** (output only) |
| Per-query allocated bytes (`q0`) | 10,657,433 B | **743 B** (output only) | 7,905,460 B | **790 B** (output only) |
| Peak live heap (`q0` tracked) | 21,393 B | **743 B** | 97,370 B | **790 B** |
| Retained metadata bytes | 0 B | 6,920 B (`row_norms`) | 352,776 B | 366,616 B (`tq4`+`res`+`norms`) |
| One-time construction cost | 12.12 ms (open+hash) | +0.62 ms (`row_norms`) | +13.68 ms (`residuals`) | +15.59 ms (`residuals`+`norms`) |
| Ranking / enclosure mismatches | 0 | **0** | 0 | **0** |

### Principal Ratios (Section 12)
1. **Eye improvement (`E1 / E3`):** **47.88× faster** (`3.490 ms -> 0.073 ms`; `63.3 µs` in ablation sweep).
2. **Direct exact improvement (`E0 / E2`):** **29.33× faster** (`1.411 ms -> 0.048 ms`).
3. **Optimized Eye vs Optimized Direct (`E3 / E2`):** **`1.516×`** (`72.9 µs` vs `48.1 µs`, gap = `24.8 µs`).
4. **Optimized Eye vs Original Direct (`E0 / E3`):** **19.35× faster** (`1.411 ms -> 0.073 ms`).
5. **Warm-regime dispatch policy (`E2` selected for L3-resident payloads):** `48,600 ns` p50, `73,800 ns` p95, `139,100 ns` p99.

## 2. Stage-Level Improvements (Section 15.2)

- **Repeated work removed:** `z_norm` hoisted to generation metadata (`625.8 µs -> 0`); `q_f64` preconverted once per query.
- **Candidate selection & scheduling (AFE-04):** Top-10 center seeding + monotone `tau_low` pruning cut median refined rows from **761.5 (88.0%) -> 133.5 (15.4%)**, and 4 KiB page footprint from **97.2% -> 28.0%** (as low as **3.1% rows / 5.7% pages** on *Hopf orbital aperture polygon*). Eliminated 4 full 865-element String sorts and `HashSet` page hashing.
- **Reduced materialization & layout fusion (AFE-02, AFE-03):** Eliminated `row_z` decoding buffer (`496.3 µs -> 0`), traversed unmodified PHXTQ001 `codes` in sequential 4-block (32-lane) tiles matching its `[block][group][lane=8]` layout.
- **Kernel acceleration & AFE-06 native scorer audit:** Replaced scalar branchy `TwoSum` with 256-bit `vpshufb` 14-bit dual-`u8` LUT (`37.98 µs` scan avg, **3.9× faster than raw uncertified `tq.search(Auto)`**) plus AVX2 Hadamard/LUT prep (`9.60 µs` combined) and two-tier `f32`/`f64`/Shewchuk exact refinement (`17.86 µs` avg).
  - Auditing `compact.rs`'s 7-bit `u8` LUT (`E3d2`) established a valid deterministic worst-case LUT error enclosure, but global `max_span / 127` quantization inflated radii and pushed refined rows to **560.0 (64.7%)**. Upgrading to 14-bit dual-`u8` (`E3d8`) restored **133.5 rows (15.4%)** with `0` enclosure misses across all `10,380` W1 and `11,264` synthetic intervals.

## 3. Remaining Unavoidable Costs & Conceptual Decomposition (E-D10, Section 15.3)

Decomposing $C_{\mathrm{observed}} = C_{\mathrm{required}} + C_{\mathrm{avoidable}}$ on this host (`865 × 768`, warm 96 MiB L3 V-Cache):

1. **Avoidable waste removed:** `3,490.1 µs - 72.9 µs = 3,417.2 µs` (**97.9%** of original `E1`).
2. **Remaining inherent `E3` stage budget (avg `65.4 µs`):**
   - `f64` query rotation & norm (`prep`): `4.28 µs`
   - 14-bit dual-`u8` LUT construction (`lut`): `5.33 µs`
   - 256-bit `vpshufb` 4-bit aperture scan + bounds (`scan`): `37.98 µs`
   - Sequential monotone `f32`/`f64` refinement + verification (`refine`): `17.86 µs` (`6.8 µs` at 27 rows up to `43.0 µs` at 535 rows)
3. **Why direct `E2` still wins in warm L3 cache (`48.1 µs` vs `72.9 µs`):**
   - `E2` streams `2.65 MiB` through Zen 3's 96 MiB L3 V-Cache executing **1 AVX2+FMA per 8 coordinates** (`48.1 µs`).
   - `E3`'s irreducible 4-bit nibble-unpack + `vpshufb` LUT pipeline alone takes **`~47.6 µs`** (`prep + lut + scan`) *before refining a single row*, because 4-bit table-lookup scoring executes ~4–6× more vector instructions per coordinate than direct FMA.
   - Consequently, in warm L3 cache, even at 3.1% refinement (*Hopf*: `55.5 µs` vs `47.7 µs`), `E2` wins 12/12 queries (`0%` warm dense crossover).
4. **Where the Eye's 28.0% page footprint now has real leverage:**
   - Unlike `E1` (which touched 97.2% of pages and cost `101.3%` bytes), `E3` touches **28.0% of 4 KiB pages** (`743 KB` vs `2,658 KB`, saving `467.5` pages = `1.915 MB` median). If cold storage or bandwidth limits cost more than `~53 ns` per avoided 4 KiB page (~`77 GB/s` effective I/O threshold), `E3` crosses below `E2`. (Cold/device I/O remains unmeasured.)
