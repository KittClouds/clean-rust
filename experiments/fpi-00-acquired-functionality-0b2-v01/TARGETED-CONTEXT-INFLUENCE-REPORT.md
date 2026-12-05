# Stage 0B.2A Targeted Context Influence & Recoding Report (`CI-09b` & `CI-09c`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Evaluated Scope:** All `CONTEXT_BOUND` late steps (`t >= T // 2`, across `3,024` worlds, plus `A1_3_CTX_COUPLED_DIST` disturbance slice) for `CI-09b`, and `216` re-rendered `dev_confirm_0b2a_c00` worlds for `CI-09c`.

---

## 1. `CI-09b` Targeted Single-Context Plasticity Perturbation Results

Crucial distinction from Stage `0B.1`: here **`ctx0`-only** and **`ctx1`-only** perturbations leave the other context's `P_t` block untouched (`freeze_drift == 0.0` verified on all branches). *Operational note:* Because `P_blocks` starts at `0.0` at `t=0`, freezing a context block from `t=0` (`freeze_ctx0`/`freeze_ctx1`) keeps that block identically `0.0` throughout the episode, coinciding identically with `zero_ctx0`/`zero_ctx1`.

| Arm | Branch (`0`-Drift) | Target Context Late Acc (`Nat -> Pert`) | Target Mean KL / TV / Max`\|Delta p\|` | **Non-Target** Context Late Acc (`Nat -> Pert`) | **Non-Target Mean KL / TV / Max`\|Delta p\|`** | `A1.3` `ctx1` Acc (`Nat -> Pert`) |
|---|---|---|---|---|---|---|
| `W64_s0` | `zero_ctx0` (`= freeze_ctx0`) | `ctx0`: `0.80850 -> 0.75172` | `0.258374` / `0.19263` / `0.9809` | `ctx1`: `0.99605 -> 0.99570` | **`0.013047` / `0.02324` / `0.7119`** | `0.98164 -> 0.98164` |
| `W64_s0` | `zero_ctx1` (`= freeze_ctx1`) | `ctx1`: `0.99605 -> 0.89256` | `0.170303` / `0.15116` / `0.9600` | `ctx0`: `0.80850 -> 0.80850` | **`0.032515` / `0.05110` / `0.9585`** | `0.98164 -> 0.81294` |
| `W64_s1` | `zero_ctx0` (`= freeze_ctx0`) | `ctx0`: `0.80255 -> 0.75395` | `0.254301` / `0.19079` / `0.9718` | `ctx1`: `0.99655 -> 0.99520` | **`0.012822` / `0.02295` / `0.8596`** | `0.98164 -> 0.97727` |
| `W64_s1` | `zero_ctx1` (`= freeze_ctx1`) | `ctx1`: `0.99655 -> 0.90968` | `0.145648` / `0.13770` / `0.9402` | `ctx0`: `0.80255 -> 0.80420` | **`0.026232` / `0.04660` / `0.8796`** | `0.98164 -> 0.83042` |
| `W32_s0` | `zero_ctx0` (`= freeze_ctx0`) | `ctx0`: `0.79732 -> 0.78490` | `0.219461` / `0.17901` / `0.9425` | `ctx1`: `0.99744 -> 0.99803` | **`0.005263` / `0.01449` / `0.6465`** | `0.98601 -> 0.98689` |
| `W32_s0` | `zero_ctx1` (`= freeze_ctx1`) | `ctx1`: `0.99744 -> 0.92497` | `0.128618` / `0.13630` / `0.8974` | `ctx0`: `0.79732 -> 0.80128` | **`0.018390` / `0.03986` / `0.7667`** | `0.98601 -> 0.83916` |
| `W32_s1` | `zero_ctx0` (`= freeze_ctx0`) | `ctx0`: `0.80281 -> 0.77498` | `0.241037` / `0.18340` / `0.9498` | `ctx1`: `0.99826 -> 0.99783` | **`0.005659` / `0.01429` / `0.7432`** | `0.99126 -> 0.99213` |
| `W32_s1` | `zero_ctx1` (`= freeze_ctx1`) | `ctx1`: `0.99826 -> 0.93070` | `0.131920` / `0.13243` / `0.9640` | `ctx0`: `0.80281 -> 0.80647` | **`0.015933` / `0.03647` / `0.8937`** | `0.99126 -> 0.85315` |

---

## 2. Scientific Conclusions on Functional Context Isolation

1. **Strong directional selectivity (~`20x` `W64` / `~42x` `W32` target-vs-nontarget KL ratio), yet NON-ZERO shared-trunk leakage:** Perturbing `ctx0` plasticity shifts `ctx0` predictions by `0.219–0.258 KL` while displacing `ctx1` by only `0.013 KL` (`W64`) / `0.0053–0.0057 KL` (`W32`). **However, non-target KL is nonzero (`max |Delta p|` on isolated events reaches `0.65–0.86`), proving directly that byte-identical non-target `P_ctx1` storage does NOT equate to zero cross-context functional leakage** because recurrent hidden state `h`, `M_t`, and feedback `gru_fb` transmit indirect cross-context state!
2. **`P_ctx1` is actively required to stabilize protected `ctx1` under `A1.3` disturbance:** Disabling `ctx1` plasticity (`zero_ctx1`) drops `ctx1` accuracy across `ALL` from `0.996–0.998` down to `0.893–0.931` and collapses `A1_3_CTX_COUPLED_DIST` `ctx1` accuracy from `0.982–0.991` down to **`0.813–0.853` (`-13.8 to -16.9 pp`)**.

---

## 3. `CI-09c` Address Recoding & Representation Parity

- **Semantic Lexical Token Renaming (`c00` `216` worlds -> completely fresh tokens `("zobax", "qumel", "tivak", "woren")`):** Canonical typed vector encoding max diff = **`0.0` (`<= 1e-12`)**; full `PlasticCTM_FastP_T4_W64_s0` trajectory max probability diff = **`0.0` (`<= 1e-12`)**.
- **Consistent Symmetric Block Relabeling (`Q_ctx <-> 1 - Q_ctx`, `FB_src_ctx <-> 1 - FB_src_ctx`):** Mean TV = **`0.0`**, verifying symmetric block-storage equivariance across blocks `0` and `1` (whereas unpermuted scrambling of `32`-dim numeric input channels `X_obs` without weight transformation would break `gru_obs` feature semantics cleanly).
