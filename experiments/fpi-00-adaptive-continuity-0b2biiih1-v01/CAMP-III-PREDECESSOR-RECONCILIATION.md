# Camp III Predecessor Reconciliation (`Gate 00`, Append-Only)

**Disposition:** `RECONCILED_AND_CLEARED_FOR_H1` (`H0 causal equivalence verified`)

1. **`4.1` Portable Soft (`G13`) vs `G14` Donor Parity (`RECONCILED`):**
   - Verified directly from model forward passes on `Pop_C_G_Novel_89`: `G13_Portable_Soft` (`0.6110`) encodes full-native `C_omega(cat(h_end, P_end))` (`||h_end|| > 0`), whereas `G14_Same_Ckpt_Donor_Ref` (`0.6067`) encodes clean `P-only` `C_omega(cat(0, P_end))` (`0.0` discrepancy against respective source paths; mean TV between full and clean = `0.026127`).
2. **`4.2` Conditional Exact-Donor `98.6842%` / `8` Query Discrepancy (`RECONCILED`):**
   - Inspected `run_camp3_fit_and_eval.py` line 660: Camp III defined `d_exact_mask` (`38/89` episodes, `608` queries) using **modal coefficient argmax** (`argmax(omega_probs) == true_u`), whereas soft `compose_modular_probs` yields **`37/89` query-exact episodes**. On 1 of the `38` episodes, **BOTH `G14` AND `G09` miss the identical `8/16` queries (`600/608 = 0.986842`)**, with `0/608` argmax discrepancies between `G09` and `G14` (`max_abs_prob_diff = 2.38e-7`).
3. **`4.3` Step `t=3` Update Commutator (`RECONCILED`):**
   - Verified line `P_R_act_step = _exact_plastic_delta_step(T_P_bef, z_R_st[i], e_R_st[i], a_R_st[i])`: recipient's recorded `(z_R, e_R, alpha_R)` was applied directly onto transported donor prefix `T_P_bef = G_out P_D(t=3) G_in^T`. Stage `III-H1` evaluates both forced fixed-transition and full closed-loop updates from transported state.
4. **`4.4` Ridge Parameter Count & RAM Floors (`RECONCILED`):**
   - Verified `256^2 + 256 = 65,792` floats (`263,168` bytes). Camp III prose misstated `66,048` params in prose tables (`append-only correction: exact count is 65,792`, matching `263,168 B`!). Distinct RAM minimums (`6,630.31 MiB` main eval vs `7,604.12 MiB` verifier) preserved explicitly.
5. **`4.5` Statistical Crossed Dependencies (`RECONCILED`):**
   - `Pop_G` forms a bipartite crossed graph across `27` original & `26` transformed `DEV_TUNE` rules; `III-H1` computes 4,000-rep cluster bootstraps under **both** original-rule and transformed-rule clustering.
6. **`4.6` Evidence Custody (`PARTIALLY_RECONCILED`):**
   - Camp III delivered `66/66` files on disk, `64/66` V3-registered (`heldout` & `custody` filenames excluded by V3 allowlist), and `2` live verified pain signals whose IDs (`[null, null]` in Camp III manifest due to response-key lookup) are verified live (`agent:pain:fpi-00-0b2biii-v02-cross-seed-nonisometry-and-gl-explosion`, `agent:pain:fpi-00-0b2biii-v02-norm-infeasibility-and-task4305-scipy`).
