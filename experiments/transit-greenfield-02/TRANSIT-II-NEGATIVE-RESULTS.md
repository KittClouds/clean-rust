# TRANSIT · GREENFIELD II · Preserved Negative Results & Boundary Conditions

1. **Bi-Subspace (`U != V`) Non-Contraction Confirmed:** Clipping `K` (`||K||_op <= 1`) fails to bound `I + U(K - I)V^T` (`||M||_op = 2.188 / 2.072` empirically on Gemma; `norm_ratio > 2.4` in Rust unit test).
2. **Global Ambient Isometry (`bi_isometry` `R_0` over 768D) Destroys Identity:** Rotating ambient coordinates (`M3/M4 Hit@1 = 0.000` on Gemma 2-hop) corrupts the orthogonal entity complement.
3. **Two-Stage Anchor Shortlist Fails at >= 2–3 Hops:** `M5_shortlist20_rerank` drops from `1.000` (fused single-vector) to `0.438` (Gemma 2-hop) and **`0.000` (Gemma 3-hop)** because the target shifts out of the unshifted anchor top-20.
4. **Woodbury `W` Ablation in `M4_with_W_metric` Hurts Clean Multi-Domain `Hit@1`:** Drops Gemma 2-hop `0.604 -> 0.479` and Jina `0.729 -> 0.667` when corpus distraction comes from distinct entities rather than shared-template nuisance.
5. **`n ~ p` Sample-Covariance Overfitting (`Stage III` `factorial` `d=8`):** Estimating `56 x 56` `Omega_hat` from `N_cal ~ 54` template rows across `~7` entities causes GLS (`0.00683`) to trail best single probe (`0.00597`) and under-cover (`0.09..0.49`), recovering only at reduced state rank (`d=4`, `G7 = 0.00572`) or larger `N_cal` (`gf2_observatory`: `0.0716 -> 0.0452`).
6. **Factored `M5` Degrades Sparse/Noisy V3 Lineage (`kammi_produced`):** High-variance affine head pulls `M5_factored_k2` below plain cosine (`0.136` vs `0.364` Gemma), whereas orthogonal `M3` improves to `0.614`.
