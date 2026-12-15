# NEGATIVE RESULTS & EMPIRICAL BOUNDARIES · MEMORPHOSIS M00

All negative hypotheses and regressions were preserved transparently per campaign charter:

1. **Coalesced `2.125 bpw` Bit-Sliced (`pos/neg/scale`) + `__dp4a` Lost to `1.75 bpw` K-Major SoA (`M-H02` Revised):**
   - Repacking `PTQ1_0` into separate `pos`/`neg`/`scale` planes expanded weight storage by `+21.4%` (`~1.24 GiB`), pushing desktop residency dangerously tight against active desktop GPU load AND performing slower on `17408x5120` (~83-85 us vs **~58.4 us** (`334.0 GB/s`) for zero-bloat 4-warp `1.75 bpw` K-major SoA).

2. **CPU 5800X3D L3 Prefix Attention Is Non-Competitive While KV Fits in VRAM (`B7` & `H_hybrid`):**
   - Even when warm inside 96 MiB 3D V-Cache (`1024 tokens FP16 = 64 MiB`), CPU AVX2+F16C prefix attention across 16 layers took **`~7.5 ms/step`** (dominated by online `expf` softmax and F16 decode), causing end-to-end hybrid tok/s (`29.9 tok/s` at 1024 tok) to trail all-GPU VRAM attention (`35.0 tok/s`). CPU prefix splitting is strictly a fallback when context exceeds free VRAM + Q4/Q8 GPU budgets.

3. **Sequential `k=1` Speculative MTP (`85-88%` accept) Loses to Graph AR Without Batched Verify (`G1`):**
   - Across `W1_prose` (`accept=7/8`, `88%`) and `W3_code` (`accept=11/13`, `85%`), sequential speculative verification (`36.93` / `33.09 tok/s`) trailed Graph AR (`46.97` / `50.35 tok/s`) because calling single-column `step_decode_graph` twice plus Q4_0 NextN draft + `156.8 MB` D2D snapshot reads trunk weights twice per step; batched `grid.y = K+1` verification is required to amortize ternary weight reads.

4. **Single-CTA `FWHT-1024`, Fused LM-Head Argmax, and Analytical Attention Prediction Model (`B2`, `B4`, `PREDICTION-ATLAS`):**
   - In single-vector microbenchmarks, 1-CTA `fused_rmsnorm_signs_fwht_5120` (`15.4 us`) nearly tied 1280-CTA dense `1024x1024` GEMM (`16.4 us`), and fused LM-head argmax (`888.8 us`) tied materialized logits (`880.6 us`) because `248,320 x 5,120` is strictly bandwidth-bound.
   - Similarly, pure-NVRTC `1.75 bpw` decode (`47-50 tok/s`) trails PrismML's hand-tuned CUDA MMQ assembly (`llama-bench tg64` = `86.33 tok/s`), and our 24-CTA `gqa_flash_decode_dyn_fp16_f32` kernel leaves 44/68 SMs idle at long contexts (`47.15 -> 18.93 tok/s` at `64 -> 3584` tok), producing the `62.99%` held-out analytical error.

5. **Unverified Baseline Trap Exposed in PrismML Default `llama-completion`:**
   - Running `llama-completion.exe` with default unguarded `n_ctx=62720` on the active desktop RTX 3080 triggered WDDM shared-memory spilling and collapsed decode to `15.25 tok/s` (vs `73.11 tok/s` when bounded by `-c 4096 -fa on`), directly validating MEMORPHOSIS's VRAM-budgeted `synthesize_execution_plan`.
