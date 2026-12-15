# FPI-00 Stage 0B.2B-I-S — Inherited-Law Constructive Reachability (`Gate 05`)

Executed in [run_0b2bis_gate05_08.py](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/scripts/run_0b2bis_gate05_08.py) against live `PlasticCTMFastPW64.apply_P_delta_update` with exact receipts in [FAST-WEIGHT-REACHABILITY-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/FAST-WEIGHT-REACHABILITY-RECEIPTS.json).

## 1. Exact Inherited Update Law Parameters Preserved

| Parameter | Inherited Value | Verification |
|---|---|---|
| `ETA_0_DEFAULT` | `0.35` | Exact match to `fpi_0b1_models.py` |
| `LAMBDA_P` | `0.02` | Pre-decay factor `0.98` |
| `EPS` | `1e-4` | Denominator `max(||z||^2, 0.25^2) + 1e-4` |
| `Z_MIN_RAW` / `Z_SKIP_TOL` | `0.25` / `1e-4` | Exact skip guard verified (`||z||=5e-5 -> 0` mutation) |
| `P_MAX` / `E_MAX` | `4.0` / `4.0` | Verified clipping & no-clip regimes |

## 2. Canonical Orthogonal Support Fixture (`z_j = e_{j-1}`, `n = 5`)

Starting from $P_0 = 0 \in \mathbb{R}^{16\times 16}$, fixed uniform public support prediction $p_{\mathrm{src}} = [1/3, 1/3, 1/3]$, orthogonal support addresses $z_j = e_{j-1}$ (`||z_j||_2 = 1.0`), and constant gate $\alpha = \eta_0 \sigma(0) = 0.175$:

- **Privileged Constructive Parameterization Disclosure:** Because $\sum_{y=0}^2 \delta_{\mathrm{err}}(y) = 0$ when $p_{\mathrm{src}}$ is uniform, $W_e, b_e, W_g$ are explicitly constructed (not discovered by any predecessor checkpoint):
  - **`onehot3` (`b_e != 0` via inherited `nn.Linear(3, 16, bias=True)`):** Setting $W_e[0:3, 0:3] = 3.0\, I_3$ and $b_e[0:3] = 1.0$ yields exact nonnegative orthogonal unit-axis vectors $u(y) = 2\tanh(3.0)\,e_y \approx 1.99011\,e_y$ (`||u||_2 < E_MAX = 4.0`).
  - **`char2d` (`b_e = 0`):** Zero-bias projection onto 2D ternary character roots $(\cos(2\pi y/3), \sin(2\pi y/3))$ preserves exact `120 deg` ternary separability.

- **Exact Closed-Form Reachability Theorem (Once-Written Orthogonal $z_j$, No Clipping):** For step $j \in \{1..n\}$ ($n=5$):

$$P_n e_{j-1} = \frac{\alpha}{1 + \varepsilon}(1 - \lambda_P)^{n - j}\, u(y_j)$$

| Verification Check (`135` `DEV_TRAIN` rules) | Measured Result |
|---|---:|
| Max runtime vs closed-form error (`onehot3`) | **`2.396e-8`** (float32 machine precision) |
| Max runtime vs closed-form error (`char2d`, `b_e=0`) | **`5.457e-8`** |
| Max observed `||P_5||_F` / expected analytic bound / `clip_hits` | `0.748451` / `0.748451` / **`0`** (`< P_MAX=4.0`) |
| Public support labels recovered via `argmax(P_5 e_{j-1})` | **`675 / 675` (`100.0%`)** |
| Affine rules `(w, b)` recovered via `y(e_i) - y(0) mod 3` | **`135 / 135` (`100.0%`)** |
| Disjoint queries executed via modular character eval | **`2,160 / 2,160` (`100.0%`)** |
| Skip guard (`||z|| = 5e-5 < 1e-4`) bitwise identity | `true` (`skipped_count = 1`) |

## 3. Extended Support Diagnostics (Where the Simple Formula Breaks)

1. **Repeated Orthogonal Address (`z_6 = e_0`):** Contraction reduces prior content by $(1 - \frac{\alpha}{1+\varepsilon})(1 - \lambda_P)$ and adds $\frac{\alpha}{1+\varepsilon}u(y_6)$, differing from naive once-written decay `(1 - lam)^5` by `||diff|| = 0.68459` (yet matching the exact contraction recurrence to `1.509e-8`).
2. **Non-Orthogonal 6th Support Write (`z_6 = normalize(e_0 + e_1)`):** Cross-talk along $z_6^\top e_0 \neq 0$ corrupts column $e_0$ (`||diff|| = 0.22050`), showing why arbitrary redundant support cannot reuse the once-written orthogonal slot formula without an external skip/ortho guard.
3. **Norm Clipping (`P_MAX = 4.0`):** Pushing `16` orthogonal updates at `||u|| = E_MAX = 4.0` triggers `clip_hits = 7 / 16` clipping steps and caps `||P||_F = 4.0` globally.
