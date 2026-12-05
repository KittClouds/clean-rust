# Forced-Transition versus Closed-Loop Analysis

Synthesizes Ba et al. (2016), Schlag, Irie & Schmidhuber (2021) error-correcting delta programming, Yang, Kautz & Hatamizadeh (2025) selective state decay, and Camp III/H1 empirics:

1. **Where Forced Linear Transition Theory Is Exact:**
   - Under held-fixed `(z_t, e_t, alpha_t)` without `P_max = 4.0` clipping, $P_{t+1} = P_t R_t + B_t$ matches `PlasticCTMFastPW64.apply_P_delta_update` cleanly (`err <= 3.6e-15` in FP64), and forced observability $\mathcal{O}_H N_A$ predicts forced first-step reader displacement to `1.4e-15` (`0.40–0.59` mean L2 between `H01` and `H02`).
2. **Where Closed-Loop Runtime Dynamics Dominate:**
   - During actual continuation (`Gate 10–11`), $z_t$ and $p_{\text{src},t}$ depend nonlinearly on $u_{p} = P z$ inside `gru_obs` (`T_within = 4`) and `out_head`, which then shifts `delta_err = y_true - p_src`, `e_post = 2 tanh(W_e delta_err)`, and `alpha = eta_0 sigmoid(W_g gate_in)`.
   - Empirically at step `t=0`, closed-loop divergence amplifies reader displacement by **`3.4x–4.2x`** (`1.652–1.999` vs `0.399–0.587` forced linear) via `z_src_diff = 0.44–0.46` and `e_post_diff = 0.62–0.82`.
   - Across `4` suffix steps in `04->05 K`, `X02` hits **`102` matrix clipping events (`P_max=4.0`)** (`84` in `X03`, `24` in `X01`, `4` in native `H01`), directly invalidating global affine linearity (`Theorem 6.1` counterexample `F11`) and explaining why `X01` (`H0` reader-aligned but core-dynamically misaligned) fails closed-loop cross-seed learning while `X04` (`G05`) retains `0.427–0.456`.
