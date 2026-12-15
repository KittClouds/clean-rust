# CRYSTALLIS C00 · Negative Results & Rejected Hypotheses Ledger

Every mechanism below was implemented, executed against the actual local Jina checkpoint, and recorded as an empirical negative or bounded result.

1. **Undamped Block Covariance Optimization (`ActivationBlockCov` without ridge shrinkage):**
   - *Result:* In early Expedition B (`exp-ab`), minimizing $e^T \Sigma_{\text{rot}} e$ directly on rank-deficient/ill-conditioned empirical activation covariances (where raw input anisotropy reached `1.94e8`) caused coordinate descent to push weights into extreme codebook outliers to cancel calibration nullspace directions. `weight_rel_mse` degraded from `0.00890` to `0.01378` and projection MSE rose from `0.00881` to `0.0155`.
   - *Resolution:* Adding **5% diagonal ridge shrinkage** (`Sigma_damp = Sigma_rot + 0.05 * mean_diag * I`) + monotone loss acceptance fixed `ActivationBlockCov` and produced **`C6B_Q4_ACT_BLK` (`min_cos = 0.97017`**, beating `C5` `0.95609`, `C6` `0.95279`, and `ORT Q4F16` `0.96243`).

2. **2-Bit Static Transformer Quantization (`C8_Q2_OPT_SCALE`):**
   - *Result:* Despite exact verification of the symmetric bitplane identity ($c^T x = a \sum s_i x_i + (b-a)\sum s_i m_i x_i$) and `2.25×` arithmetic speedup over `Q2RegLut`, stacking 84 2-bit weight matrices across 12 nonlinear transformer layers catastrophically destroys embedding geometry: query `min_cos = 0.31680`, document `min_cos = 0.08068`, `nDCG@10` drops from `0.7154` to **`0.5070` (`-0.2083`)**, `R@1 = 0.550`, with severe retrieval failures (`R@10 = 0`) even on `507` spans.
   - *Disposition:* **Rejected** for uniform trunk inference.

3. **3-Bit Static Transformer Quantization (`C7_Q3_OPT_SCALE`, `C7A_Q3_ACT_BLK`, `C9B_MIXED_A4_M3`):**
   - *Result:* `C7_Q3_OPT_SCALE` (`41.38 MiB`) suffers severe cosine decay (`q_min = 0.78843`, `d_min = 0.71196`, `d_ndcg = -0.0303`). Damped `ActivationBlockCov` (`C7A`) recovers min cosine significantly (`0.90235`), yet `nDCG@10` drops `-0.0469` (`0.6685`). Furthermore, 3-bit packing introduces unaligned bit-extraction penalties on Zen 3 AVX2 (`SQ = 204.29 ms`, **`7.8×` slower than 4-bit `Q4_Avx2Int8Shuffle`**). `C9B_MIXED_A4_M3` improves to `0.93415` but still loses `-0.0497` `nDCG@10`.
   - *Disposition:* **Rejected** for CPU and general retrieval; preserved only as documented boundary.

4. **QJL 1-Bit Residual Inner-Product Estimator (`C10_Q4_QJL_RES`):**
   - *Result:* Applying a 1-bit random sign projection estimator of residual weights (`r = W_rot - W_quant`) increased active trunk footprint to `69.22 MiB` (`+14.34 MiB` over pure 4-bit) while *worsening* end-to-end fidelity (`min_cos = 0.92492`, `nDCG@10 = 0.6794`, `delta = -0.0360`) compared to `C5_Q4_OPT_SCALE` (`0.95609`, `0.7171`).
   - *Cause:* Randomized inner-product estimators add unbiased zero-mean variance $\propto \|r\|_2 / \sqrt{d}$ on every projection; stacked through 12 residual RMSNorm + SwiGLU + softmax blocks, that noise variance dominates quantization bias reduction.
   - *Disposition:* **Rejected** for static transformer weights (`§14` hypothesis falsified for internal trunk layers).

5. **SIMT Q4 LUT GPU GEMM vs Ampere FP16 Tensor Cores on Large Batches:**
   - *Result:* On `SM 8.6` (`RTX 3080`), 4-bit coalesced SoA SIMT decoding (`crystallis_q4_soa_gemm_f16`) reaches `1.857 ms` on single queries (`SQ`) and slashes VRAM delta (`186 MiB` host-pinned vs `~420+ MiB`), **but trails `cublasGemmEx` FP16 Tensor Cores by `~9–10×` on `Q32`/`D24`/`H0-Scale` batches (`42.5 ms` vs `4.04 ms`)** because FP32 SIMT FMA lacks tensor-core `hmma` peak compute (`~29.8 TFLOPS` FP16 TC vs `~14 TFLOPS` SIMT FMA + LUT unpack overhead).
   - *Disposition:* Use Sovereign CUDA FP16 for uncontended bulk batch throughput; use `CRY_GPU_HOST_Q4` when VRAM-constrained or latency-sensitive without paying `1.18 s` model load.

6. **Affine Linear CPU Planner Near Small $t$ (`PREDICTION-ATLAS.json`):**
   - *Result:* Unconstrained OLS fit over `t in {8, 32, 128, 512}` (`lat = -43.91 + 2.291 * t ms`) predicts negative `-7.26 ms` at `t = 16` (`actual = 25.36 ms`, `128.6%` error) and overpredicts `t = 256` by `31.4%` (`542.6 vs 412.8 ms`).
   - *Disposition:* Future planner fit (`Exp G`) must use a piecewise/dispatch-floored roofline `max(t0, a + b*t)` rather than unconstrained OLS.

7. **Display-Only Footprint Formula Typo in CLI Console (`Q2_F32RegLut`):**
   - *Observation:* In `exp_defg.rs:304` (`Exp D` console summary), `Q2_F32RegLut` displayed `trunk = 4.06 MiB` (`4,257,792 B`) because the inline lambda summed `x.0` (`q_proj` only) × `7 / 3` instead of using `bytes_q2_lut` from `to_cpu_packed` (`~28.76 MiB`). Raw packed Q2 weights are `27.88 MiB`; the printed `4.06 MiB` value is an accounting typo and not real 2-bit trunk storage.
