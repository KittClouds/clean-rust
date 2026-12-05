# FPI-00 Stage 0B.2B-I-L — Constructive Rank-One Expressivity Witness

Deterministic mathematical fixture executed in [EXACT-EXPRESSIVITY-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-failure-localization-0b2bil-v01/EXACT-EXPRESSIVITY-RECEIPTS.json). Preserved strictly as an external mathematical reference—not injected into native execution or architecture.

## 1. Symbolic Proof Across Complete `243`-Rule Affine Family

For any $\omega = [w_0, w_1, w_2, w_3, b] \in \{0, 1, 2\}^5$ padded to $\omega_{\mathrm{pad}} \in \mathbb{R}^{16}$ and any $x = (x_0, x_1, x_2, x_3) \in \{0, 1, 2\}^4$:

$$z(x) = \frac{1}{\sqrt{17}}\big[x_0, x_1, x_2, x_3, 1, \sqrt{16 - \|x\|_2^2}, 0, \dots, 0\big]^\top, \qquad P(\omega) = \frac{1}{2} e_1 \omega_{\mathrm{pad}}^\top$$

1. **Exact Unit Operand Norm:** Since each $x_i \in \{0, 1, 2\}$, $\|x\|_2^2 \le 4 \cdot 4 = 16$, so $\sqrt{16 - \|x\|_2^2}$ is real and nonnegative, and $\|z(x)\|_2^2 = \frac{1}{17}(\|x\|_2^2 + 1 + 16 - \|x\|_2^2) = 1$. Verified max numerical error: `1.11e-16`.
2. **Matrix Rank at Most One (Zero at All-Zero Vector):** $P(\omega) = \frac{1}{2} e_1 \omega_{\mathrm{pad}}^\top$ is rank `0` iff $\omega = [0,0,0,0,0]$ (explicitly verified: rank `0`, `||P||_F = 0.0`, `81/81` exact) and rank `1` for every nonzero $\omega$.
3. **Strict Norm Bound Inside $P_{\max} = 4.0$:** $\|P(\omega)\|_F = \frac{1}{2}\|\omega\|_2 \le \frac{1}{2}\sqrt{5 \cdot 2^2} = \frac{\sqrt{20}}{2} \approx 2.236068 < 4.0$.
4. **Exact Modular Affine Execution:** $(P(\omega)z(x))_0 = \frac{1}{2\sqrt{17}}(w_0 x_0 + w_1 x_1 + w_2 x_2 + w_3 x_3 + b)$, so
$$f(x) = \mathrm{round}\!\big(2\sqrt{17}(P(\omega)z(x))_0\big) \bmod 3 = (w \cdot x + b) \bmod 3$$

## 2. Executable Fixture Result (`135` Authorized `DEV_TRAIN` Rules × `81` Points)

- **Total evaluations:** `10,935` (`DEV_CONFIRM` completely untouched/unmaterialized).
- **Exact matches:** **`10,935 / 10,935` (`100.0%`)**, max rounding residual `1.776e-15`, max `||P||_F = 2.236068 < 4.0`, ranks `{0, 1}`.

## 3. Interpretation Boundary

Establishes representability under a constructive operand encoding and modular readout. Does **not** prove representability by frozen pilot checkpoints, reachability via the inherited normalized delta rule, or transferable acquisition.
