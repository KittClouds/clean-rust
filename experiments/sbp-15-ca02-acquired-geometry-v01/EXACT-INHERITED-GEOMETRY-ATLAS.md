# Exact Inherited Geometry Atlas (Stage A)

- **Overall Stage A Verification:** `PASS` (tolerance `1e-10`)

## A1 · Conditioning Amplification (`A = diag(1, delta)`, `H = diag(1, 2 delta)`, `B = I`)

| `delta` | `relF(B_hat, B)` | Expected `0.5/sqrt(2)` | Scaled Composite Residual |
|---:|---:|---:|---:|
| `0.1` | `0.3535533906` | `0.3535533906` | `0.00e+00` |
| `0.001` | `0.3535533906` | `0.3535533906` | `0.00e+00` |
| `1e-06` | `0.3535533906` | `0.3535533906` | `0.00e+00` |

## A2 · Perturbation Orientation & Exact Singular Cancellation

- Same Frobenius perturbation (`eps = 0.005`): weak-direction error `0.23570226` vs strong-direction `0.00351794` (amplification ratio `67.00x`).
- Exact weak cancellation singularity rejected as rank-deficient: `True`.

## A8 & A9 · Error Decomposition & Rank-One E-Optimal Bound

- Exact error identity `||(B_hat - B) - (E - B D) H^-1||_F = 8.51e-15`.
- E-optimal rank-one update `lambda_min(G + v v^T) = min(lambda_1 + 1, lambda_2)` attained by weak eigenvector for `d in {2,4,8}` (max diff `2.22e-16`).
