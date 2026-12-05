# FPI-00 Stage 0B.2B-I-S — Canonical and Arbitrary Support Atlas (`Gate 02`)

## 1. Canonical Public-Support Basis Recovery

For the 5 canonical support vectors $x^{(0)} = 0$, $x^{(1)} = e_0$, $x^{(2)} = e_1$, $x^{(3)} = e_2$, $x^{(4)} = e_3$:

$$b = y(0) \bmod 3, \qquad w_i = (y(e_i) - y(0)) \bmod 3 \quad (i = 0,1,2,3)$$

- **Symbolic verification (`243 / 243`):** Recovers exact $(w, b)$ for all `243` affine functions from public $(x, y)$ observations alone.
- **Matrix identity:** Augmented canonical design matrix $A_{\mathrm{canon}} = \begin{bmatrix} 0 & 1 \\ I_4 & \mathbf{1}_4 \end{bmatrix}$ has $\det(A_{\mathrm{canon}}) \equiv 1 \pmod 3$, invertible over $\mathrm{GF}(3)$ with inverse $A_{\mathrm{canon}}^{-1} = \begin{bmatrix} -\mathbf{1}_4 & I_4 \\ 1 & 0 \end{bmatrix} \equiv \begin{bmatrix} 2\mathbf{1}_4 & I_4 \\ 1 & 0 \end{bmatrix} \pmod 3$.

## 2. Matched Disjoint Comparison (`B0` vs `B1` vs `B2` vs `B3`)

All four support regimes were evaluated across all `135` `DEV_TRAIN_0B2B` rules on **`2,160` queries per regime (`16` queries/rule)** verified strictly disjoint from the union $S_{B0} \cup S_{B1} \cup S_{B2} \cup S_{B3}$ (`matched_disjoint_union_verified: true`):

| Regime | Support Definition | Param Recovery | Identifiable Fraction | Query Acc | Proper Loss (CLL) |
|---|---|---:|---:|---:|---:|
| **`B0`** | Canonical rank-`5` (`0, e0, e1, e2, e3`, `k=5`) | **`1.000000`** | `1.000000` | **`1.000000`** | `0.000000` |
| **`B1`** | Canonical `5` + `3` redundant distinct inputs (`k=8`) | **`1.000000`** | `1.000000` | **`1.000000`** | `0.000000` |
| **`B2`** | Arbitrary non-canonical rank-`5` (`k=8`, missing `canon_5`) | **`1.000000`** | `1.000000` | **`1.000000`** | `0.000000` |
| **`B3_r4`** | Canonical rank-`4` (omits `e3`, free $w_3$) | `0.000000` | `0.281944` | `0.534722` | `0.788865` |

### `B3_r4` Exact Ambiguity Witness (`rule 81`: $w=(1,0,0,0), b=0$)
- Omitting $e_3=(0,0,0,1)$ leaves $3$ indistinguishable compatible rules in `DEV_TRAIN`: rule `81` ($w_3=0$), rule `84` ($w_3=1$), and rule `87` ($w_3=2$).
- Queries `(0,0,0,1)` and `(1,1,1,1)` assign counts `[1, 1, 1]` and uniform `[1/3, 1/3, 1/3]`.

## 3. Support-Presentation Order Witnesses

Permuting observation order (`B1` & `B2` across `27` rules × `3` permutations):
- **Exact finite-field invariance:** `gf3_exact_order_invariance = true` (zero difference across all recovered parameters, compatible hypothesis sets, and query predictions).
- **Floating-point solver sensitivity separation:** In contrast, real `float64` least-squares (`np.linalg.lstsq`) exhibits order-dependent numerical rounding variance up to `1.9096e-14` even on identical rank-5 supports (and iterative gradient/fast-weight decay learners depend strongly on order). Order invariance is an exact property of the GF(3) constraint set, not an automatic property of sequential floating-point updates.
