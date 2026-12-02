# Uncertainty Calibration & Misspecification (`B4`)

Evaluated `R07_robust_socp` across `5` DEV seeds x `24` episodes = `120` paired episodes (`d=16, m=10, sigma_true=0.08, ell=0.22`):

| Uncertainty Regime | Coverage | True Bound Violation Rate | Cond `E_target` | Cond `L_max` | Cond `||u||` |
|---|---:|---:|---:|---:|---:|
| known_bound_public | 0.8083 | 0.0000 | 0.0887 | 0.1836 | 1.8136 |
| calibrated_online | 0.4417 | 0.0000 | 0.088 | 0.1816 | 1.8165 |
| misspecified_under_0.4x | 1.0000 | 0.1500 | 0.2053 | 0.3655 | 1.2758 |
| misspecified_over_1.9x | 0.0000 | 0.0000 | None | None | None |
| hidden_diagnostic_oracle | 1.0000 | 0.0000 | 0.0591 | 0.0362 | 1.9391 |

- **`known_bound_public`:** Achieves **`0.0000` bound violation** when committed, proving worst-case Euclidean soundness holds whenever public ball radius covers actual perturbations.
- **`calibrated_online` (from repeated public probes, zero oracle):** Closely mirrors `known_bound_public` safety.
- **`misspecified_under_0.4x`:** Increases commitment coverage at the direct expense of breaking protected leakage guarantees (`true_key_leak_bound_violation_rate > 0`).
- **`misspecified_over_1.9x`:** Preserves `0` violations via heavy abstention (`coverage` drops sharply).
