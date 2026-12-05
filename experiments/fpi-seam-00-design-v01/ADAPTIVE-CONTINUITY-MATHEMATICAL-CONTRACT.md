# Adaptive Continuity Mathematical Contract (`FPI-SEAM-00`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD`. Mathematical contracts below specify prospective design invariants and witness tests; none constitute executed experimental findings.

## 1. Two Strictly Distinct Continuity Contracts (`H0` vs `H1`)

Let `T` denote a lawful state isomorphism or host-coordinate adapter mapping donor organ state `S = (e, d)` to recipient representation `T(S) = (T_e e, T_d d)`.

1. **Static Execution Equivalence (`H0` Portability):**
   $$Q_R(T_e e, x_R) = Q_D(e, x_D) \quad \forall x \in \mathcal{X}_{\text{valid}}, \quad \|Q_R - Q_D\|_\infty \le 10^{-6}.$$
   - Holds purely on `e` (`d` plays zero role). Already achieved in Camp III (`G09/G10`) and `III-C` (`<= 3.58e-7`) via reader contrast alignment.
2. **Dynamical Continuation Equivalence (`H1` Adaptive Commutativity):**
   For any admissible lawful event sequence `xi_0, xi_1, ..., xi_{T-1}`:
   $$T\,U_D(S, \xi_t) = U_R(T S, \xi_t).$$
   By structural induction over step `t = 0..T-1`, pairing one-step commutativity with `H0` parity guarantees identical trajectories `(S_t)` and identical query outputs `Q_R(e_{R,t}, x) = Q_D(e_{D,t}, x)` at every continuation step.

### Crucial Mathematical Distinction: Shared `U` vs Independently Trained `U_D != U_R`

| Regime | Algebraic Condition | Realizability | What Proof Establishes |
|---|---|---|---|
| **Case 1: Canonical Shared `U`** (`U_R == U_D == U`, `T = I` in canonical coordinates) | `U(S, xi)` operates deterministically on canonical `(e, d)` and canonical `xi` independently of surrounding neural weights. | Exact (`max_diff <= 1e-6` modulo FP32 rounding) by construction (`T = I`). | Host decoupling & deterministic organ portability (`SEAM-B/C`, `SEAM-03` gate) — **NOT** cross-seed convergence! |
| **Case 2: Independently Trained `U_R != U_D`** (separate random seeds) | Linear/orthogonal transport `(T_e, T_d)` satisfies `T U_D(S, xi) \approx U_R(T S, xi)` within tolerance `epsilon`. | Empirical hypothesis (`SEAM-04`); **cannot** be proved a priori from shared-`U` induction! | Genuine cross-host adaptive compatibility across independent learners. |

## 2. Exact Public Affine Coordinate Transform (`G1` Frames)

Under an invertible public affine frame transform $x = B u + t$ over $\mathrm{GF}(3)^4$ ($B \in \mathrm{GL}_4(\mathrm{GF}(3)),\ t \in \mathrm{GF}(3)^4$):
$$w^\top x + b \equiv w^\top (B u + t) + b = (B^\top w)^\top u + (b + w^\top t) \pmod 3.$$
Therefore, for canonical affine parameters $(w, b)$, the exact mapped rule in host frame $u$ is:
$$w' = B^\top w \pmod 3, \qquad b' = b + w^\top t \pmod 3.$$
Any `FPI-SEAM` host adapter or canonical probability table (`40 B`, `60 B`, or `972 B` joint posterior) MUST apply $(w, b) \mapsto (B^\top w, b + w^\top t)$ across hypotheses (or transform `(x, B, t)` consistently to canonical `x`) — zero raw cross-frame state mixing permitted.

## 3. Prospective Mathematical Witnesses (`W1..W4`, Pre-Execution Design Only)

- **`W1` (`H0` Purity & Read-Only Invariance):** `d`-perturbation leaves `Q(e, x)` identical to `0.0` (`max_prob_diff <= 1e-13` FP64); queries leave `(e, d)` bitwise unchanged.
- **`W2` (`SEAM-B` Canonical Commutativity):** Identical deterministic `U` across two distinct host adapters `(B_1, t_1)` and `(B_2, t_2)` reproduces identical `(e_T, d_T)` up to FP32 tolerance (`<= 1e-6`).
- **`W3` (`I-S` Coupled Rank-4 Witness):** Witness A (`w_0 + w_1 == 0 mod 3`, rule `14`) and Witness B (`w_0 + b == 0 mod 3`, rule `83`) verify exact `0.0` vs `1.0986` nat separation between `SEAM-C` joint-belief capability and factorized `SEAM-A/B` heads.
- **`W4` (`Idempotence, Withheld & Contradiction`):** `xi.authority = WITHHELD` produces `||S^+ - S|| == 0.0`; exact replay preserves monotonicity/no-explosion; contradiction triggers conflict deferral without silent corruption of determined coordinates.
