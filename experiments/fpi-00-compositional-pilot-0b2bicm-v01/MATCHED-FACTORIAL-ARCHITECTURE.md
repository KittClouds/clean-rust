# FPI-00 Stage 0B.2B-I-CM — Matched Factorial Architecture (`Gates 02–06`)

## 1. Shared Inherited Substrate (Identical Across `M00, M01, M10, M11`)

- Core module: unchanged `PlasticCTMFastPW64` (`W=64`, `T_within=4`, `8`-slot `M`, `512` `P` floats: `256` active `ctx0`, `256` zero `ctx1`).
- Inherited normalized delta constants verified exact: `ETA_0_DEFAULT = 0.35`, `LAMBDA_P = 0.02`, `EPS = 1e-4`, `Z_MIN_RAW = 0.25`, `Z_SKIP_TOL = 1e-4`, `P_MAX = 4.0`, `E_MAX = 4.0`.
- **Support-phase invariance (`Gate 02`):** In **all four arms**, `core.out_head` (`Linear(104, 3)`, `315` params) generates support predictions `p_src` before feedback delivery, so support-phase `P`, `M`, `h` update equations and parameter initialization (`model_state_sha256(core)`) are **identical** across `M00, M01, M10, M11` per `(seed, branch)`.

## 2. Operation-Invariant Coefficient Head & Ternary Circular Convolution (`Gates 03–04`)

- Support/query boundary state: `s_end = concat([h_supp_end, flatten(P_ctx0_end)], dim=-1)` in $\mathbb{R}^{320}$ (`64 + 256`).
- Linear coefficient head: `C_omega = nn.Linear(320, 15)` (`4,815` params), `omega_probs = softmax(reshape(C_omega(s_end), [N, 5, 3]))` for `[w0, w1, w2, w3, b]`. Query operands NEVER enter `C_omega`.
- Exact modular execution (`M10, M11`): for integer query `x = (x0..x3)`, coordinate distributions `[1,0,0]` (`xi=0`), `[p0,p1,p2]` (`xi=1`), `[p0,p2,p1]` (`xi=2`) are combined with `p_b` via exact ternary circular convolution `conv3(p, r)[k] = sum_i p[i] r[(k-i) mod 3]`.
- Exact parameter/byte census verified in [PARAMETER-AND-STATE-CENSUS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-compositional-pilot-0b2bicm-v01/PARAMETER-AND-STATE-CENSUS.json) (exposure- and substrate-matched, explicitly disclosing the `+4,815` coefficient-head parameters retained alongside `out_head`).

## 3. Factorial Matrix & Common Independent Query Policy (`Gates 05–06`)

| Arm | Query Execution | Offline Objective (`DEV_TRAIN` only) | Train Active Params | Eval Active Params | Primary Query Policy |
|---|---|---|---:|---:|---|
| **`M00`** | Original `core.out_head` (`T=4` GRU + `M` blend) | `L_query` | `43,457` (`173,828 B`) | `43,457` | Independent query forks |
| **`M01`** | Original `core.out_head` (`C_omega` diagnostic only) | `L_query + 0.20 * L_aux(omega)` | `48,272` (`193,088 B`) | `43,457` | Independent query forks |
| **`M10`** | Compositional `C_omega(s_end)` + `conv3` | `L_query` | `48,272` (`193,088 B`) | `48,272` | Independent / static `s_end` |
| **`M11`** | Compositional `C_omega(s_end)` + `conv3` | `L_query + 0.20 * L_aux(omega)` | `48,272` (`193,088 B`) | `48,272` | Independent / static `s_end` |
