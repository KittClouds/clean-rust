# Stage 0B.2 Information-Boundary Instruments & Measurement Specification (`DESIGN_ONLY`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Authorization:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)
- **Machine Spec:** [INFORMATION-BOUNDARY-AND-METRICS-SPEC.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/INFORMATION-BOUNDARY-AND-METRICS-SPEC.json)

---

## 1. Information-Boundary Instruments (Section 5)

To keep observed model performance grounded against true public statistical identifiability without overclaiming universal bounds:

1. **Uniquely Identifiable Support Slice (`ID_UNIQUE_SUPPORT`):**
   - Support phase `(0..k_supp-1)` selects informative probe pairs guaranteed to satisfy $|\{\omega \in \Omega_{\text{decl}} : \omega \text{ consistent with } H_{\text{supp}}\}| = 1$.
   - The declared Bayesian tracker (`Oracle_Prior_PublicHypSolver_Omega`) achieves near-`1.00` accuracy here (posterior entropy $H(\Omega \mid H_{\text{supp}}) = 0$); model errors reflect genuine representational/optimization/plasticity limits.
2. **Irreducibly Ambiguous Twin-Prefix Slice (`ID_AMBIGUOUS_TWINS`):**
   - Constructs paired worlds $(w_A, w_B)$ sharing **bit-for-bit identical public histories** $H_{\text{supp}}(w_A) \equiv H_{\text{supp}}(w_B)$ (same observation vectors, lexical surface text, and delivered support labels), while differing in hidden $\omega_A \neq \omega_B$ such that held-out query $(a', b')$ has $y_A \neq y_B$.
   - **Hard anti-leak invariant:** Any learner obeying the public observation firewall (`E2-T` / `E2-OP`) **cannot** statistically exceed the declared Bayesian ambiguity bound (`~0.50` on balanced bimodal twins) in expectation; any arm exceeding exact Bayes optimal probability/accuracy on `ID_AMBIGUOUS_TWINS` flags an immediate pipeline leak (`FAIL_STOP`).
3. **Strict Terminology Boundary:**
   - Exact hypothesis-filter baselines (`PublicHistorySolver_0B2A_Prior` and `Oracle_Prior_PublicHypSolver_Omega`) establish **exact Bayes optimal performance relative to the declared hypothesis family $\Omega_{\text{decl}}$ and observation channel**. They are **NOT** called universal information-theoretic ceilings (since alternative hypothesis spaces or side information are outside scope).

---

## 2. Scientific Measurements & Statistical Reporting (Section 6)

Every future authorized Stage `0B.2` run must compute and report all 8 metric axes separately per seed (`s20261204`, `s20261205`) and width (`W64`, `W32`), with **12-cluster paired bootstrap `95%` confidence intervals (`4,000` resamples)**:

1. **Novel-Query Generalization (`E_qry` disjoint from `E_supp`, unseen combinations):**
   - `tie_aware_acc`, `forced_choice_acc`, `clipped_logloss`, `brier`, `ece_10bin_forced`, and `raw_logloss_inf_rate`.
2. **Experience Scaling Curve (`k_supp in {0, 4, 8, 16, 24, 32}`):**
   - Strictly separate `0B.2A` zero-retraining vs `0B.2B-Zero` vs `0B.2B-Meta` curves; check monotonicity with informative support size and convergence toward `Oracle_Prior_PublicHypSolver_Omega`.
3. **Transplant Contrasts (`T0`..`T5` across `C0`..`C3`):**
   - Compatible (`T2`) minus Incompatible (`T3`), Compatible (`T2`) minus Norm/Spectrum Sham (`T4`), Compatible (`T2`) minus Zero-P (`T1`), and Compatible (`T2`) minus Matched-M (`T5`).
4. **Content-State Removal Effect:**
   - Residual `T2 - T3` and `T2 - T4` under **`C3_FACTORIAL_FULL_CONTENT_RESET` (`M=0, h=0, trace=0`)** vs `C0_RETAIN_RECIPIENT_CONTENT`.
5. **Unrelated Responsibility Preservation & Targeted Isolation:**
   - `ctx1_late_acc` plus reconciled **`CI-09b` targeted `ctx0`-only perturbation** (freezing/zeroing `ctx0` `P` block while keeping `ctx1` active, verifying `delta ctx1_acc` and `KL(ctx1)` directly) alongside `<= 1e-12` recoding parity (`NC_09`).
6. **Causal Plasticity Dependence:**
   - `Native` vs `ZeroP` (`CI-01`) and `Native` vs `FreezeP_post_support` (`CI-02`).
7. **Reconciled Spectral & Functional Influence Anatomy:**
   - Report **both** Shannon perplexity over linear singular values (`eff_rank_1 = exp(H(sigma_i / sum sigma_j))`) AND squared-energy effective rank (`eff_rank_2 = exp(H(sigma_i^2 / sum sigma_j^2))`), per-block top-3 energy fraction (`mean ± std`), `||P||_F`, `clip_rate`, and `KL` / `TV` / `max |Delta p|`.
8. **Complete Lifecycle Compute & State Expenditure:**
   - Separate TRAIN CPU/wall (`0` for `0B.2A`/`0B.2B-Zero`), donor support CPU/wall, query confirm CPU/wall, peak `inc_rss_mib`, exact parameter/memory census, and `2,048`-byte transfer payload accounting. **No universal superiority claim** is permitted across unseen architectures or out-of-scope domains.
