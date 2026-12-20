# FPI-00 Stage 0B.2B-I-P — Developmental Transformation Anatomy

Structural & numerical anatomy of the normalized delta fast-weight matrix `P` in `P1_PlasticCTM_FastP_T4_W64` on `DEV_TUNE_0B2B` (`geometry_anatomy_by_k`), plus span conservation and contraction verification.

## 1. Fast-Weight Spectrum & Update Dynamics by Support Length (`k in {4, 8, 16, 24, 32}`)

| Seed | `k_supp` (`eps`) | Nonzero `P` | `eff_rank_1` | `eff_rank_2` | Top-1 Spec Share | Spec Norm (`||P||_2`) | Frob Norm (`||P||_F`) | Mean `||Delta P||` | `cos_align` | Clip Rate | Max Contraction Err |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `20261204` | `4` (`48`) | `48/48` | `2.0354` | `1.5057` | `0.87495` | `1.3375` | `1.4289` | `0.59905` | `+0.15397` | `0.0` | `4.8e-7` |
| `20261204` | `8` (`72`) | `72/72` | `2.3053` | `1.6167` | `0.85105` | `1.8700` | `2.0296` | `0.56556` | `+0.10876` | `0.0` | `2.4e-7` |
| `20261204` | `16` (`48`) | `48/48` | `2.3708` | `1.6135` | `0.85291` | `2.3695` | `2.5758` | `0.52764` | `+0.06719` | `0.0` | `4.8e-7` |
| `20261204` | `24` (`48`) | `48/48` | `2.3692` | `1.6402` | `0.84613` | `2.5617` | `2.8019` | `0.50472` | `+0.03402` | `0.0` | `4.8e-7` |
| `20261204` | `32` (`24`) | `24/24` | `2.4295` | `1.6948` | `0.82013` | `2.6604` | `2.9611` | `0.50170` | `-0.00534` | `0.0` | `3.6e-7` |
| `20261205` | `4` (`48`) | `48/48` | `1.7751` | `1.2366` | `0.94908` | `0.7913` | `0.8116` | `0.28817` | `+0.33260` | `0.0` | `7.2e-7` |
| `20261205` | `8` (`72`) | `72/72` | `1.9293` | `1.2504` | `0.94836` | `1.2458` | `1.2790` | `0.27260` | `+0.27159` | `0.0` | `4.8e-7` |
| `20261205` | `16` (`48`) | `48/48` | `1.9707` | `1.2544` | `0.94749` | `1.7311` | `1.7798` | `0.25006` | `+0.16507` | `0.0` | `4.8e-7` |
| `20261205` | `24` (`48`) | `48/48` | `1.9048` | `1.2537` | `0.94627` | `1.9789` | `2.0376` | `0.23498` | `+0.11638` | `0.0` | `4.8e-7` |
| `20261205` | `32` (`24`) | `24/24` | `1.9605` | `1.2700` | `0.94120` | `2.1158` | `2.1855` | `0.23149` | `+0.05839` | `0.0` | `4.8e-7` |

## 2. Subspace Span Audit (`k = 32`, `ambient_dim = 16`, `matched_tol = 1e-6`)

- **Seed `20261204`:** `rank_Z = 16`, `rank_E = 15`, `rank_P = 12`, `Z_proper_subspace = false`, `E_proper_subspace = true`, `bound_holds = true`, `out_col_span_rel = 2.956e-8`, `out_row_span_rel = 1.109e-15`, `P_frob_norm = 2.79867`.
- **Seed `20261205`:** `rank_Z = 16`, `rank_E = 14`, `rank_P = 9`, `Z_proper_subspace = false`, `E_proper_subspace = true`, `bound_holds = true`, `out_col_span_rel = 3.589e-8`, `out_row_span_rel = 5.114e-16`, `P_frob_norm = 2.11774`. *(Exact audit row `s20261205`: `rank_Z=16, rank_E=14, rank_P=9`.)*

## 3. Mechanistic Diagnosis of Why `P` Did Not Acquire `GF(3)^4 -> GF(3)`

1. **Spectral Rank-1 Dominance:** Despite numerical rank `9–12` (`rank_Z = 16`), **`82.0–94.9%` of `P`'s energy sits in its top single singular vector (`eff_rank_2 = 1.24–1.69`)**. Encoding a general `GF(3)^4 -> GF(3)` linear map `(w0..w3, b)` requires preserving `~5` orthogonal coordinate directions across sequential updates; rank-1 accumulation overwrites prior coordinate axes (`cos_align` drops monotonically toward `0`).
2. **Low-Epoch Train Memorization Overwhelming Meta-Objective:** Across `8` epochs (`240` AdamW steps), `P1` increases its plastic update norms (`delta_p_norm: 0.528 -> 0.649` on `s20261204`, `0.266 -> 0.436` on `s20261205`; clip hits rise `0 -> 72` and `0 -> 8`) to memorize `DEV_TRAIN_0B2B` split signatures (`train_acc: 0.3963` vs `0.3669` `P0`), causing monotonically worse `DEV_TUNE_0B2B` NLL (`1.1056 -> 1.1402`).
3. **Algebraic Mismatch of Single-Bilinear Continuous Readout to `mod 3` Check:** Under `lr=3e-3` and `240` meta-steps without auxiliary curriculum or explicit basis decoding, a `64`-wide continuous GRU+P loop does not spontaneously assemble modular residue arithmetic in `240` updates.
