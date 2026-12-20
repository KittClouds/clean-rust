# FPI-00 Stage 0B.2B-I-S — Storage Versus Acquisition Responsibility Atlas (`Gate 06`)

## 1. Taxonomy Across `R0–R4`

| Strategy | State Content | What State Stores | Support Obs / State Mod Work | Operation Recovery Work | Query Execution Work | Accuracy (`B0/B1/B2/B3_r4`) |
|---|---|---|---|---|---|---|
| **`R0` Raw public retention** | `[(x_t, y_t)]` (`5*k` bytes) | Raw experiences | $O(k)$ append | Full `GF(3)` RREF deferred to query | Nullspace projection + `GF(3)` dot (`~150` scalar int ops) | **`1.0 / 1.0 / 1.0 / 0.5398`** |
| **`R1` Acquired coeff representation** | Identified `omega` (`5` uint8) or `None` | **Learnable/Computable Function** | Incremental canonical diff (on `B0/B1`) or incremental RREF (`B2`) | Zero at query (`0` ops) | `9` scalar int ops (`4` mul + `4` add + `mod 3`) | `1.0 / 1.0 / 1.0 / 0.3403*` |
| **`R2` Explicit rank-1 `P(omega)`** | `P = 0.5 * e1 * omega_pad^T` (`1024 B`) | **Executable Matrix Function** | Same GF(3) inference + `5` scalar writes | Zero at query | Unit-norm encode $z(q)$ + `1` row dot + `round(2 sqrt(17) u0) mod 3` (`~20` flops) | `1.0 / 1.0 / 1.0 / 0.3403*` |
| **`R3` Orthogonal `P_n` label storage** | `P_n` via `apply_P_delta_update` (`1024 B`) | **Decaying Observations** (NOT yet a function) | `k=5` rank-1 contractions + decay (`~2,560` flops/step) | **External decoder required:** `argmax(P e_j)` + `(y(e_i)-y(0)) mod 3` | External GF(3) or character evaluator | **`1.0 / 1.0 / 0.3403 / 0.3403`** |
| **`R4` Joint posterior constraints** | Reduced `GF(3)` RREF `(rowspan, nullspace)` (`<= 30 B`) | **Exact Belief / Constraint Manifold** | Incremental row-reduction per step (`<= 18` int ops/step) | Nullspace orthogonal test (`<= 5` cols) | Exact `p(y | q, S)` including `[1/3,1/3,1/3]` ambiguity | **`1.0 / 1.0 / 1.0 / 0.5398`** |

*\*Note: Canonical point-parameter representations `R1` and `R2` drop to chance on `B3_r4` unless paired with explicit joint/nullspace ambiguity tracking (`R4`). `R3` fails `B2` unless the external solver applies `GF(3)` elimination rather than canonical `e_i` lookup.*

## 2. Critical Scientific Distinction

- **`R3` stores evidence, not a reusable function:** When `P_n` holds positive-scaled observations `P_n e_{j-1} = alpha/(1+eps)*(1-lambda_P)^(n-j)*u(y_j)`, an **external decoder + modular arithmetic solver** is still performing all latent recovery and compositional query evaluation. Counting an external solver as functionality spontaneously acquired by `P` would be a category error.
- **`R2` vs `R1`:** Both store an already-recovered function $\omega$, differing only in embedding (`5` uint8 integers vs real matrix `P(omega)` requiring exact $z(x)$ normalization and modular rounding readout).
