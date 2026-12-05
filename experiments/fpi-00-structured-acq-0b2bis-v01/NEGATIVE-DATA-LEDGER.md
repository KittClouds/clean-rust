# FPI-00 Stage 0B.2B-I-S — Negative Data, Limitations & Failures Ledger

## 1. Scientific Limitations & Counterexamples Established

1. **Independent Marginal Factorization Fails Under Coupled Hypotheses (`Outcome C`, Gate 04):** On `DEV_TRAIN` rules `14` (`w0 + w1 ≡ 0 mod 3`) and `83` (`w0 + b ≡ 0 mod 3`), individual coefficient marginals remain completely uniform `{0,1,2}` so independent factorized posteriors predict uniform `[1/3, 1/3, 1/3]` (`NLL = 1.098612` nat) while exact joint character expectation `chi(q)` predicts `p = 1.0` (`NLL = 0.0`). Similarly, unrestricted rank formulas (`3^(5-r)`) mispredict `[1/3, 1/3, 1/3]` under restricted `S6` subset priors (`rule 81` exact `p = 1.0`).
2. **Misspecified Real-Linear Comparator Failure (Gate 08):** Ordinary `float64` real linear regression (`np.linalg.lstsq` treating `{0,1,2}` continuously without modular reduction) fails badly on modular ternary composition (`B0`: `0.4657` / `2.4698` NLL; `B1`: `0.3426` / `3.0344`; `B2`: `0.3708` / `2.9049`; `B3_r4`: `0.3662` / `2.9261`).
3. **Storage vs Function Boundary (`R3` Limitation, Gate 06–07):** Under privileged `(W_e, b_e, W_g)`, canonical orthogonal `P_n` (`R3`) achieves exact label storage (`675/675`) on `B0`/`B1`, yet drops to uniform chance (`0.34028`) on arbitrary `B2` or `B3_r4` without an external `GF(3)` elimination solver, and `R3` requires an explicit label decoder rather than directly executing unfamiliar queries on native `PlasticCTMFastPW64` (`Outcome D`).
4. **Inherited-Law Extended Failure Receipts (`Outcome E`, Gate 05):** Repeated writes (`||diff|| = 0.68459`), non-orthogonal cross-talk (`||diff|| = 0.22050`), and `P_MAX = 4.0` Frobenius clipping (`7/16` hits under `E_MAX=4.0` orthogonal bursts) break naive once-written storage unless guarded or handled via constrained gating.
5. **Predecessor `0B.2B-I-D` Clarifications (Gate 00):** `Q1_M_readonly` failed to rescue `P0 L4` (`0.62934` / `0.57812`) vs `Q2_h_reset` (`0.92708` / `0.68316`), ruling out pure `M` erosion; `rank_P = 8` out of `8` rank-1 updates is merely the update-count bound; `4,000`-template pooling implies `~5.42x` template reuse during training with `0` overlap into diagnostic suites.

## 2. Failed Execution Attempts & Honest CPU Billing ([RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/RESOURCE-LEDGER.jsonl))

1. **Failed Dev Attempt 1 (`Gate 00` schema key lookup):** `KeyError: 'num_rank_P_mean'` (`span_audit['rank_P']` nested under `span_audit`) in initial `run_0b2bis_gate00_04.py` — billed conservatively `1.5 CPU-s` (`2.0 s` wall).
2. **Failed Dev Attempt 2 (`Gate 05` `char2d` enumeration offset):** Missing start index `1` in `enumerate(ys_canon, 1)` caused `P5c[:2, -1]` slice check — billed conservatively `2.0 CPU-s` (`5.5 s` wall).
- **Clean Verified Execution:** `11.7812 CPU-s` (Gates 00–04) + `4.4375 CPU-s` (Gates 05–08) = `16.2187 CPU-s`.
- **Total Billed:** **`19.7187 / 600.0 CPU-s`** (`580.2813 CPU-s` unused), `max_inc_rss = 458.94 MiB`, `min_avail_ram = 5,503.8 MiB`.
