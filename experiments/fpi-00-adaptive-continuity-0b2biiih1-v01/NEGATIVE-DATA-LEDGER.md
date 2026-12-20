# Negative-Data Ledger

Preserves all negative empirical results, failures, rejections, and corrections cleanly:

1. **Cross-Host `Class P4` Adaptive Continuity Fails Completely Across Every Cross-Seed Arm (`Decision A Cross-Host` REFUTED, `Decision D Interference`):**
   - Both `X01_G09_Reader_Bridge` (`0.2132–0.2544` acc, `1.365–1.426` CLL) and `X02_G10_Hybrid_Bridge` (`0.2382–0.2917` acc, `1.267–1.304` CLL) perform **worse** after 4 lawful resolving suffix observations than freezing (`0.323–0.353`) or starting empty (`0.322–0.362`), failing by `-29 to -43 pp` vs recipient-native `X06_Recip_Clean_P`.
2. **Randomized Nullspace (`X03`) Fails Equally Badly (`0.2088–0.2603` acc, `1.351–1.412` CLL):** Proving norm matching alone provides no cross-seed adaptive rescue.
3. **Closed-Loop State Dependence Breaks Linear Observability Extrapolation:** Step `t=0` actual closed-loop reader displacement (`1.652–1.999` same-ckpt) is `3.4–4.2x` larger than forced fixed-transition predictions (`0.399–0.587`).
4. **Heavy Norm Clipping During Cross-Seed Continuation:** `X02` hits `102` clip events and `X03` `84` clip events over `4` steps (`04->05 K`) vs only `4` in native `H01` and `24` in `X01`.
5. **Cross-Seed Prefix Norm Rejection:** `1/216` (`05->04 Pop_K`, `||p_0||_2 = 4.091512 > 4.0`) rejected prior to continuation (`P_installed = 0`, never clipped).
6. **Billed Prior Run Overhead:** Initial Gates `01–04` run (`54.4063 CPU-s` on default BLAS threads before explicit `OPENBLAS_NUM_THREADS=2` fix) and intermediate failed dev commands (`F11` clip threshold `0.05 -> 0.005`, `W1` threshold `1.0 -> 1e-4`, `h1_core` `sys.path`) are honestly recorded.
7. **Append-Only Predecessor Correction:** Camp III ridge map parameter count (`256^2 + 256 = 65,792` vs prose `66,048`) reconciled explicitly in Gate 00.
