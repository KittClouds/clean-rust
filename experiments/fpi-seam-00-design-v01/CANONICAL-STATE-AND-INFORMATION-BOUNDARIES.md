# Canonical State and Information Boundaries (`FPI-SEAM-00`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD`.

## 1. Taxonomy of Candidate Execution Representations (`e`)

While FPI `I-CM` through `III-C` used a `10`-contrast `C_omega` logit output (`40 B` FP32 = five `3`-way categorical distributions for `(w_0, w_1, w_2, w_3, b)`), **architecture design must separate host-specific coordinates from fundamental mathematical sufficiency**:

| Representation Class | Payload / Layout | Frame Invariant? | Represents Coupled Joint Constraints? | Exact `GF(3)` Reference Match? |
|---|---|---:|---:|---:|
| **E1: Host row-space coords** (`a = V^T p` from `A_host`) | `40 B` (`10` FP32) | No (tied to `A_host`) | No | No |
| **E2: Canonical logit contrasts** (`5 x 2` contrasts relative to logit `0`) | `40 B` (`10` FP32) | Canonical (needs `(B, t)` transform) | **No** (factorized marginals over `(w_0..w_3, b)`) | Only when rank = `0` or rank = `5` (`w_i, b` independent) |
| **E3: Factorized coeff probabilities** (`5 x 3` normalized categorical) | `60 B` (`15` FP32) | Canonical | **No** (`P(w_0..b) = prod_i p_i`) | Fails coupled rank `< 5` cases |
| **E4: Unconstrained full joint posterior** (`p(omega)` over all `243` `GF(3)^5` rules) | `972 B` (`243` FP32) | Exact under `w' = B^T w, b' = b + w^T t` permutation | **Yes** (exact joint distribution over `Omega`) | **Yes** (matches exact Bayes for any prior) |
| **E5: Exact symbolic constraint state** (`GF(3)` RREF `[M \| y]`, up to `5 x 5` trits) | **`30 B`** (up to `5` rows x `5` cols + rank) | Exact under `GF(3)` linear map | **Yes** (exact affine subspace) | **Exact incumbent (`30 B`)** — non-neural! |

## 2. Explicit Rank-Deficient Coupled-Posterior Counterexamples (`I-S` Verified Cases)

Why **E2 (`40 B` canonical contrasts) and E3 (`60 B` factorized probabilities) are provably insufficient** whenever partial observations correlate coefficients without pinning them individually:

- **Witness A (`DEV_TRAIN` Rule `14`: $w = (0,0,1,1),\ b = 2$):**
  Public rank-4 support `{(0,0,0,0)->2, (1,1,0,0)->2, (0,0,1,0)->0, (0,0,0,1)->0}` pins $b=2, w_2=1, w_3=1$ and imposes the coupled linear constraint **$w_0 + w_1 \equiv 0 \pmod 3$**. Individually, the marginals $p(w_0)$ and $p(w_1)$ are **both uniform `[1/3, 1/3, 1/3]`**.
  - **Factorized E2/E3 (`conv3`) prediction** on correlated query $q = (1,1,1,0)$ (true $y=0$): **`[1/3, 1/3, 1/3]` (`NLL = 1.098612` nats)**.
  - **Joint posterior E4 / Symbolic E5 prediction:** **`[1.0, 0.0, 0.0]` (`NLL = 0.0` nats)**!
- **Witness B (`DEV_TRAIN` Rule `83`: $w = (1,0,0,0),\ b = 2$):**
  Public rank-4 support imposes **$w_0 + b \equiv 0 \pmod 3$** while $p(w_0)$ and $p(b)$ are individually uniform `{1/3, 1/3, 1/3}`. On query $q = (1,1,1,1)$, factorized `E2/E3` gives `NLL = 1.098612` vs exact joint `0.0`!
- **Restricted-Prior (`DEV_TRAIN S6`, Rule `81`) Boundary:**
  Even on the *same* rank-4 support sequence, restricting the hypothesis prior from uniform `243` rules to a learned or subset prior alters exact query probabilities (`[1/3,1/3,1/3]` unrestricted vs `[1.0,0.0,0.0]` under `S6`). Therefore, `e` representation design MUST distinguish: (i) factorized modular `e` (`40–60 B`, suited only when `conv3` is the explicit inductive bias as in `SEAM-A/B`), vs (ii) joint / latent-constraint `e` (`SEAM-C`), and must never equate neural latent learning with exact `30 B` symbolic RREF!

## 3. Role of Developmental State (`d`, Proposed `d_dim in {0, 4, 8, 16, 32}`)

`III-C` proved that `k=4` to `16` orthogonal directions suffice for same-host `P_null` compression (`56–104 B` dormant), **NOT** that host-specific PCA modes are canonical! In `FPI-SEAM`, `d` is a **dedicated architectural slot** initialized cleanly and queried ONLY by `U(e, d, xi)` to track:
1. Unresolved hypothesis-span / excitation directions (so `e` updates only on informative directions);
2. Step-size / trust-region uncertainty conditioning (avoiding overconfident collapse on rank-deficient supports);
3. Preservation guards (`H2`/retention stability signals preventing new evidence from corrupting settled predictions);
4. Resource/norm utilization (`||d|| <= C_d` completely independent of `||e|| <= C_e`).
