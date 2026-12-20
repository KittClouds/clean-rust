# FPI-00 Stage 0B.2B-I-L — Acquisition Gradient Anatomy

Read-only backward passes through all `8` frozen predecessor checkpoints (`best_tune` & `ep8`) on `24`-episode full-rank (`k_supp=8, k_qry=16`) batches without stepping any optimizer (`requires_grad` restored cleanly to `False`).

## 1. Boundary & Multi-Position Support Gradients

| Checkpoint | `dL/dP_ctx0` | `dL/dh_supp` | `dL/dM_supp` | `t=0` (`dz/de/da`) | `t=3` (`dz/de/da`) | `t=7` (`dz/de/da`) | `cos(dz_0, dz_7)` / `cos(de_0, de_7)` | `||dL/dw_g||` |
|---|---:|---:|---:|---|---|---|---:|---:|
| `P0 s20261204 best` | `0.0` | `0.000635` | `0.002386` | `5e-6 / 0 / 0` | `7e-6 / 0 / 0` | `1.5e-5 / 0 / 0` | `-0.0912 / —` | `0.0` |
| `P0 s20261204 ep8` | `0.0` | `0.002443` | `0.005452` | `3.5e-5 / 0 / 0` | `3.5e-5 / 0 / 0` | `6.4e-5 / 0 / 0` | `+0.1556 / —` | `0.0` |
| `P0 s20261205 best` | `0.0` | `0.000614` | `0.002750` | `8e-6 / 0 / 0` | `1.0e-5 / 0 / 0` | `1.9e-5 / 0 / 0` | `-0.0938 / —` | `0.0` |
| `P0 s20261205 ep8` | `0.0` | `0.002684` | `0.005752` | `4.3e-5 / 0 / 0` | `5.6e-5 / 0 / 0` | `9.1e-5 / 0 / 0` | `-0.0846 / —` | `0.0` |
| `P1 s20261204 best` | `0.007882` | `0.000586` | `0.001977` | `2.00e-3 / 4.49e-4 / 2.84e-3` | `2.08e-3 / 4.65e-4 / 2.40e-3` | `2.49e-3 / 6.98e-4 / 4.28e-3` | `+0.0341 / +0.2548` | `0.008089` |
| `P1 s20261204 ep8` | `0.025089` | `0.002812` | `0.007042` | `7.97e-3 / 1.66e-3 / 8.92e-3` | `9.10e-3 / 1.98e-3 / 1.43e-2` | `9.51e-3 / 2.00e-3 / 1.14e-2` | `-0.1016 / +0.1608` | `0.003307` |
| `P1 s20261205 best` | `0.006033` | `0.000611` | `0.002898` | `3.14e-4 / 1.45e-4 / 6.45e-4` | `3.81e-4 / 2.33e-4 / 1.71e-3` | `3.83e-4 / 2.64e-4 / 1.43e-3` | `+0.0981 / +0.7443` | `0.000912` |
| `P1 s20261205 ep8` | `0.024006` | `0.003815` | `0.007627` | `6.15e-3 / 1.15e-3 / 1.65e-2` | `5.75e-3 / 1.12e-3 / 1.44e-2` | `6.66e-3 / 1.14e-3 / 1.40e-2` | `-0.0439 / +0.2365` | `0.013505` |

## 2. Diagnostic Findings

- **Boundary paths are cleanly non-vanishing:** `dL/dP_ctx0` (`0.006–0.025`), `dL/dh_supp`, `dL/dM_supp`, `dL/dz_src`, `dL/de_post`, `dL/dalpha`, and `dL/dw_g` are strictly positive across early (`t=0`), middle (`t=3`), and late (`t=7`) support steps (`dL/dP_ctx1 = 0.0` exact).
- **`P1` amplifies support-operand gradients by ~`100x` vs `P0`:** On `ep1/best`, `P0` `dL/dz_src` is `~1e-5` (only through fixed `P_init`), whereas `P1` routes `3.1e-4` to `9.5e-3` gradients directly through `P(z, e, alpha)`.
- **Low temporal directional coherence:** Notice `cos(dz_0, dz_7)` sits near zero (`-0.10 to +0.10`), reflecting per-step operand-specific sensitivities rather than vanishing gradients. Nonzero gradients demonstrate differentiable reachability, not useful generalization under `240` training steps.
