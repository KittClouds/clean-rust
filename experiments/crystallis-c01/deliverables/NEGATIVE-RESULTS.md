# CRYSTALLIS C01 · Negative Results & Deferred Mechanisms

1. **`P6_pair_act_lut` (CPU Bounded Paired Activation-Product LUT, Camp 04):**
   - *Result:* Materializing `P_j[u] = x[2j]*c[u%16] + x[2j+1]*c[u/16]` (`128 × 256` FP32 entries = `128 KiB` per token-group) took **`618.23 ms` (`SQ`)**, **`23,954.65 ms` (`Q32`)**, and **`124,700.12 ms` (`D24`, `20.6 tok/s`)** — **`45×` slower** than `P5_proj_local_f32` (`936.4 tok/s`).
   - *Cause:* Generating `32,768` FP32 LUT values per `256`-coordinate group per token row requires `2 × 32,768 = 65,536` FLOPs + random scalar LUT indexing (`p_lut[u]`), whereas `N = 768..6144` rows only amortize `128` lookups per `u_j` — far below the ~32k-output break-even!
   - *Disposition:* **Rejected** for Jina transformer projections (`N <= 6144`).

2. **`P4_tile_f32_m4n2` (CPU AVX2 `vpermps` FP32 Register-LUT `4×2`):**
   - *Result:* `SQ = 61.36 ms`, `D24 = 5,755.30 ms` (`447.2 tok/s`) — `1.88×` slower than `P3_i8_m4n2` (`840.1 tok/s`) because Zen 3 `vpermps` + `vblendvps` across 8-lane FP32 registers decodes only 16 weights/iter vs `vpshufb + vpmaddubsw` decoding 64 weights/iter.
   - *Disposition:* **Rejected**; use `P3_i8_m4n2` for small `M` and `P5_proj_local_f32` for large `M`.

3. **Unconditional `Split-K > 1` on `M = 496` GPU `crystallis_q4_mma`:**
   - *Observation:* In `GPU-KERNEL-ATLAS.json`, `Split-K = 3 / 4` helps tiny `M` (`M = 8..16`) where CTA count `< 70` SMs, **but hurts `M = 496`** due to FP32 partial-buffer (`yp`) global writes + extra `crystallis_splitk_reduce` kernel launch.
   - *Disposition:* Keep `SPLITK = 1` in `TensorCrystalEngine` (`M = 14..2574`); retain `SPLITK > 1` only for `M <= 16` narrow `N` shapes if needed.

4. **Large GPU Register Tiles (`WM = 4, NT = 4`):**
   - *Observation:* `G5_mma_frag_sA_wm4_nt4_w4_sk1` used **`238` registers/thread** (`G4`: `243` regs, `2` blocks/SM), `34,816 B` shared memory, and compiled slower than `wm2_nt2` (`90` regs/thread, `5` blocks/SM, `17,920 B` SMEM), confirming MONOID's register-pressure lesson.

5. **`u_j = q_j + 127` Offset AVX2 Scheme with `cap = 127` (`INTEGER-SAFETY-RECEIPTS.json`):**
   - *Audit:* Confirmed `2 × 254 × 127 = 64,516 > 32,767` saturates `vpmaddubs_epi16`, whereas C00's `vpabsb(w) + vpsignb(x, w)` scheme keeps worst-case pair magnitude at **`32,258 <= 32,767`** cleanly with zero offset subtraction.

6. **`G2` / `G2b` Persistent Reconstructed FP16 (`392 MiB` VRAM):**
   - *Disposition:* Retained strictly as Camp 01 diagnostic controls; inadmissible as compact runtime (`+196 MiB` persistent FP16 bloat).

7. **Untouched Relevance Population Gap (`dev_queries_b3_fresh_dev`, `dev_queries_p3_fresh_dev`) & Deferred Arms:**
   - *Audit:* `0/35` (`b3`) and `0/43` (`p3`) relevant span IDs exist in local `authorized_corpus.json` (`507`) or `h0_scale_corpus.json` (`5,040`). Used strictly as a `44`-query **ranking-agreement control** (`top1_agree = 35/44`, `min_cos = 0.96735`), NOT relevance.
   - **Deferred:** GPU LLM generative coexistence (`no local LLM server active`), GPU INT8 MMA (`redundant since G5 FP16 MMA already hit 4.56–4.92 ms`), and Walsh codebook decomposition.
