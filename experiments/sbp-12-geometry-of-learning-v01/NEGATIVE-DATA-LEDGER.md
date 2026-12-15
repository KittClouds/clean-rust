# NEGATIVE DATA & HONEST BOUNDARY LEDGER (`SBP-12`)

1. **Plain NLMS non-orthogonal undoing (`A1`):** single-sample NLMS with `eta=1, eps=0` produces exact residual `-1/sqrt(2)` on previously fit orthogonal sample `x1=e1` after training on `(e1+e2)/sqrt(2)`.
2. **Stochastic SGD misses worst-case deterministic SPD rate (`A2`):** fixed `eta=2/(1+kappa)` gives deterministic contraction `(kappa-1)/(kappa+1)` for full batch, not per-sample rank-1 updates.
3. **Coordinate preconditioning fails under orthogonal rotations (`A3`, `Stage B`):** `diag_ridge` and `adagrad` are coordinate-dependent (`MSE ~ 0.9+` on rotated spiked `d=64, kappa=100` where `dc_fd_fp64` clears `< 0.08`).
4. **Full `d=64` exact packed RLS blocked at `8 KiB` (`T8K`):** both `fp64` (`16,640 B`) and `fp32` (`8,320 B` + state) exceed `8,192 B` persistent cap; projected `d_free=60` `fp32` packed fits `E2` (`~7,900 B`) ONLY without a `10`-slot delayed origin queue (`E4` blows `8,192 B`).
5. **Zero-gap regimes (`B15 kappa=1`, `B12 d=8`):** when `kappa=1`, diagonal ridge ties compact sketch; when `d=8` or `32`, exact packed RLS fits inside `8 KiB` so compact sketching has zero advantage over exact `packed_rls`.
6. **Abstention vs Forced Prediction (`C3` & `E6` Twins):** Exact rank-2 public twins yield `forced_BA = 0.4875` regardless of algorithm capacity.
7. **Infeasible protected target changes (`D7` & `E5`, `r=0.03, cap=10`):** Target delta `1.0` requires norm `33.33 > 10`; safe learners MUST abstain (`coverage=0.0`, `prot=0.0`), whereas penalty/unconstrained break anchors.
8. **Nonlinear Jacobian leak (`D5`):** First-order tangent projection without finite-step trust-region rollback suffers anchor drift `> 0.0015`.
9. **High-leverage corruption vulnerability (`C4`):** Flipping signs specifically on top-quartile-norm `X` severely degrades naive Huber/clipped single-step methods relative to trimmed ridge or clean fits.
