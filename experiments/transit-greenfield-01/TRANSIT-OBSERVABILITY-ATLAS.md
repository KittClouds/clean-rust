# TRANSIT · GREENFIELD I · Observability Gramian `G_obs` & Complementarity vs Disagreement

## 1. Synthetic Gramian Verification (`P2-04`)

| Pair Geometry | Task Null Residual `||L(I-H^+H)||` | Empirical MSE_L (512 noise trials) | Gramian Proxy `tr(L G^{-1} L^T)` |
| --- | --- | --- | --- |
| Complementary | 4.24e-16 | 0.02095 | 2.00 |
| Weak Complement | 1.65e-15 | 0.89769 | 90.50 |
| Same Output (Redundant) | 1.4142 | 1.87879 | 1999999937.5 |
| Cancelling (`H_2 = -H_1`) | 1.4142 | 2.02990 | 1999999937.5 |

## 2. Empirical Complementarity on `factorial` Unseen Entities (`N_tr=143, N_te=73`)

- Combining diverse input channels (`root_concept->impl` and `hyp->impl`: top-16 input principal angle cosine `0.4871`, output subspace cosine `0.9750`) reduces top-8 target residual ratio from **`0.7214` -> `0.6377`** and lifts held-out reconstruction cosine from `0.5619` (`MRR 0.0065`) to **`0.5777` (`MRR 0.0098`)**.
- Cross-encoder concatenation (`Gemma + Jina` on `root_concept`) reaches `cos = 0.5667` (`MRR 0.0079`), smaller gain because same-role encoder errors remain highly correlated (`rho ~ 0.965`).
