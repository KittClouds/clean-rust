# FPI-00 Stage 0B.2B-I-S — Joint Posterior and Dependency Witnesses (`Gate 04`)

Executed in [run_0b2bis_gate00_04.py](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/scripts/run_0b2bis_gate00_04.py) with matching paired twin receipts in [STRUCTURED-PUBLIC-TWIN-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/STRUCTURED-PUBLIC-TWIN-RECEIPTS.json).

## 1. Exact Character Inversion Theorem

For any prior $\pi$ on $\Omega(S)$ and augmented query $q = [x_0, x_1, x_2, x_3, 1]$, define the conditional characteristic expectation at $\zeta = \exp(2\pi i / 3)$:

$$\chi(q) = \mathbb{E}_{\omega \sim p(\omega \mid S)}\!\left[\zeta^{q \cdot \omega}\right], \qquad p(y \mid q, S) = \frac{1 + 2\,\mathrm{Re}\!\left(\zeta^{-y}\,\chi(q)\right)}{3}$$

- **Verified exactness:** Across ranks `1..5`, maximum probability deviation from exhaustive counting is **`2.220e-16`** (`subspace_iff_violations = 0`).
- **Full uniform prior characterization:** When prior is uniform on $\mathrm{GF}(3)^5$, $\chi(q) = \zeta^{q\cdot \omega_0}$ with $|\chi(q)| = 1$ iff $a(q) \in \mathrm{rowspan}_{\mathrm{GF}(3)}(A)$, and $\chi(q) = 0$ otherwise.
- **Restricted-prior warning (`DEV_TRAIN S6` witness, rule `81`):** Under rank-4 support omitting $e_3$, the unrestricted `3^(5-r)` formula yields `3` rules and uniform `[1/3, 1/3, 1/3]` on query `e3`; under the restricted `S6` subset prior, only `1` rule (`81`) is compatible and exact joint character expectation yields **`[1.0, 0.0, 0.0]`**. Never apply the unrestricted uniform rank formula to non-uniform or restricted hypothesis priors.

## 2. Independent-Marginal Factorization Counterexamples (`Outcome C`)

### Witness A — Slope Coupling ($w_0 + w_1 \equiv 0 \pmod 3$, Rule `14` in `DEV_TRAIN`)
- **Rule:** $w = (0, 0, 1, 1), b = 2$.
- **Public support:** $(0,0,0,0)\mapsto 2,\ (1,1,0,0)\mapsto 2,\ (0,0,1,0)\mapsto 0,\ (0,0,0,1)\mapsto 0$.
- **Exact posterior state:** `3` compatible hypotheses where $b=2, w_2=1, w_3=1$ and $w_0 + w_1 \equiv 0 \pmod 3$.
- **Marginals:** `p(w0) = {0: 1/3, 1: 1/3, 2: 1/3}` and `p(w1) = {0: 1/3, 1: 1/3, 2: 1/3}` are **individually completely unresolved (uniform)**!
- **Test query $q = (1, 1, 1, 0)$ (true $y = 0$):**
  - Independent factorized marginals $\prod_i p(w_i \mid S)\, p(b \mid S)$ predict **`[1/3, 1/3, 1/3]`** (`NLL = 1.098612` nat).
  - Exact joint character expectation gives $\chi(q) = 1.0 + 0i$ -> **`[1.0, 0.0, 0.0]`** (`NLL = 0.0`).

### Witness B — Slope-Intercept Coupling ($w_0 + b \equiv 0 \pmod 3$, Rule `83` in `DEV_TRAIN`)
- **Rule:** $w = (1, 0, 0, 0), b = 2$.
- **Public support:** $(1,0,0,0)\mapsto 0,\ (1,1,0,0)\mapsto 0,\ (1,0,1,0)\mapsto 0,\ (1,0,0,1)\mapsto 0$.
- **Marginals vs Joint on $q = (1, 1, 1, 1)$ (true $y = 0$):** Individually $w_0$ and $b$ are uniform `{0,1,2}`, so factorized product predicts `[1/3, 1/3, 1/3]` (`NLL = 1.098612`), whereas $w_0 + b \equiv 0$ is identified and $\chi(q)$ gives **`[1.0, 0.0, 0.0]`** (`NLL = 0.0`).

## 3. Structured Public Twin Pairs (`6` `DEV_TRAIN` Pairs)

Constructed `6` matched public-history twin pairs (`[STRUCTURED-PUBLIC-TWIN-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/STRUCTURED-PUBLIC-TWIN-RECEIPTS.json)`) agreeing on `CANONICAL_5[:4]` and diverging on `e3 = (0,0,0,1)`.
- **Before resolving evidence:** `pre_resolution_max_prediction_diff = 0.0` (both hidden completions induce identical uniform predictions `[1/3, 1/3, 1/3]`).
- **After revealing $y(e_3)$:** Posterior immediately collapses onto `p(y_true) = 1.0` for all `3` evaluation queries in both twin arms.
