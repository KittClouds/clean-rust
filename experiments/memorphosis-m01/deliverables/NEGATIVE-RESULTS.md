# NEGATIVE RESULTS & EMPIRICAL BOUNDARIES · MEMORPHOSIS M01

1. **`A6` Multi-Row Causal Attention Register Spill (`288 B/thread` Local Memory):**
- `monoid_attn_stage_a_multirow_fp16` indexes `q_r[4][8]` and `u_r[4][8]` in NVRTC, causing **`288 B/thread`** of local stack spill and cutting occupancy to 18.8% (`306.18 us` for `b=2, r=3` and **`572.42 us`** for `b=4, r=6` at `L=3584`, vs `66.56 us` for single-row `A4_r6`):
  - `A6_mrow_b1_r6` (`r=6, C=128, b=1`): `120.83 us` (`p95=157.66 us`)
  - `A6_mrow_b2_r6` (`r=6, C=128, b=2`): `223.23 us` (`p95=234.50 us`)
  - `A6_mrow_b4_r6` (`r=6, C=128, b=4`): `572.42 us` (`p95=913.41 us`)
  - `A6_mrow_b1_r3` (`r=3, C=256, b=1`): `137.15 us` (`p95=160.77 us`)
  - `A6_mrow_b2_r3` (`r=3, C=256, b=2`): `306.18 us` (`p95=339.97 us`)
  - `A6_mrow_b4_r3` (`r=3, C=256, b=4`): `598.02 us` (`p95=954.37 us`)
- Multi-row batched verify attention is deferred to a register-unrolled/cutlass-style follow-up rather than enabling a spilled kernel.

2. **Stage B Merge Doubling at `L = 8192, C = 64` (`P = 128`, `MS-H03`):**
- At `L=8192`, shrinking tile size from `C=128` (`94.21 us`) to `C=64` (`120.83 us`) pushes `P` from `64` to `128`, nearly doubling Stage B composition time (`28.67 us -> 56.32 us`), proving an interior partitioning optimum.

3. **Zero-SMEM `r = 1` Independent Query Heads (`A1`) vs Grouped `r = 6` (`A4`):**
- Once SM coverage saturates (`CTAs >= 70`), `A1_r1` (`101.38 us` at `3584`, `189.44 us` at `8192`) loses to `A4_r6` (`61.44 us` / `94.21 us`) due to `6x` redundant KV DRAM requests.

4. **Hardware PMU Counters (`ncu.exe` / `nsys` Unavailable):**
- `cupti64_2025.1.1.dll` is present, but Nsight Compute (`ncu.exe`) is absent on this workstation; per-kernel `dram__bytes` and `l2__hit_rate` hardware PMUs are explicitly reported as `unavailable` rather than inferred, while driver `cuFuncGetAttribute` / `cuOccupancyMaxActiveBlocksPerMultiprocessor` and analytical `unique_kv_bytes / p50` provide verified bounds.

5. **Inherited M00 Negative Controls Preserved:**
- Ternary 1.75 bpw pure-NVRTC trunk GEMV still caps peak single-token 27B AR decode below PrismML's hand-tuned MMQ assembly; M01 eliminates attention degradation so 27B decode stays nearly flat out to 4K.
