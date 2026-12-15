# INDEPENDENT SCIENTIST HANDOFF (`25` Evidence-Stratified Answers · FIREFLY XIV / `SBP-12`)

> **Stratification Tag Legend:** `[EXACT]` deterministic mathematical witness (`<= 1e-10`), `[VERIFIED]` independently cross-checked verifier, `[SCOPED]` 120-ep 5-family (`df=4`) empirical frontier, `[DIAGNOSTIC]` oracle/unconstrained intervention, `[UNRESOLVED]` negative/open limit.

1. **How does `SBP-12` resolve XIII `binary_gf2_d6` `K=8->16`?** `[VERIFIED]` Stage 0A constructs paired new fixtures showing rank-3-at-8 (`0.4631` -> `1.0000`) vs full-rank-6-at-6 (`1.0000`), leaving XIII untouched.
2. **Why did real learners fail GF(2) parity in XIII E2?** `[EXACT]` Algebra mismatch (XOR mod 2 vs $\mathbb{R}^d$ linear dot product), not step-size conditioning.
3. **Why does one-sample NLMS undo prior non-orthogonal fits?** `[EXACT]` `A1` proves `x1=e1, x2=(e1+e2)/sqrt(2)` yields exact residual `-1/sqrt(2)` (`err 1.11e-16`).
4. **Does full-batch `eta=2/(1+kappa)` contract at `(kappa-1)/(kappa+1)`?** `[EXACT]` `A2` verifies contraction across `kappa in {1,10,100,1000}` to `<= 1e-10`, unlike stochastic single-sample updates.
5. **Which learners are coordinate-transform invariant?** `[EXACT]` `A3` proves RLS in $\mathbb{R}^d$ (`max diff 8.88e-16`) and canonical GF(2) elimination are invariant; diagonal ridge, AdaGrad, and mistake-flip are NOT.
6. **Do RLS, batch ridge, and stacked QR produce identical fits?** `[EXACT]` `A4` verifies agreement within `<= 1e-10` across `alpha in {0.01, 0.10, 1.00}` and random rotations.
7. **Can `DC-FD` outperform ordinary compact learners on rotated covariance under `8 KiB / 16 KiB`?** `[SCOPED]` Primary `B08` (`d=64, rot, spiked k=100, K=128`): `dc_fd_metric_proj=0.11490` vs strongest feasible compact ordinary `bounded_replay_cg_fp32=0.10140` (`Gate B = False`, CI `[-0.04684, 0.01984]`).
8. **Where does the compact sketch advantage disappear or invert?** `[SCOPED]` At isotropic `kappa=1` (`B15`), diagonal covariance (`B05/B07`), or small dimension (`d<=32`) where `packed_exact_rls_fp32` fits legally inside `8 KiB`.
9. **What breaks exact `packed_rls` inside `8 KiB / 16 KiB`?** `[VERIFIED]` Ambient `d=64` requires `8,320 B` (`fp32`) / `16,640 B` (`fp64`), rejected before allocation (`AllocationCapError`); projected `d_free=60` `fp32` fits `E2` without a `10`-slot delay queue (`8,168 B` persist), failing `E4` once `10`-slot delay queue buffers (`2,560 B`) are billed.
10. **What does the known-`Q` oracle show?** `[DIAGNOSTIC]` `oracle_known_Q_diag` isolates eigenvector uncertainty from spectral conditioning.
11. **What governs GF(2) noisy error correction limits?** `[VERIFIED]` Exact minimum Hamming distance `d_min`: `d_min=4` (`e<=1` unique) fails at `e=2`, while `d_min=8` decodes all `e<=3` uniquely (`C1`).
12. **Can Bayesian posterior outperform majority & max-consistency under noisy GF(2)?** `[SCOPED]` `C2` (`d=6, K=32`) measures calibration, log-loss, and risk-coverage tradeoffs across `tau in {0.5, 0.75, 0.9, 0.95}`.
13. **What happens when hypotheses agree on every public query?** `[EXACT]` `C3/E6` Rank-2 twins hit the hard `0.5000` forced BA ceiling (`0.4875`).
14. **Can robust regression improve noisy `d=16, K=64` feedback without hidden flags?** `[SCOPED]` `C4` (`p=0.25` random sign flips): `Gate C = True` (`trimmed_ridge` beats `clipped_nlms` with clean NI `-0.00058 <= 0.02`).
15. **What remains unguarded in robust regression?** `[UNRESOLVED]` `C4` `high_leverage_topq_flip` disproportionately corrupts high-norm directions where unclipped Leverage hurts naive estimators.
16. **Does delayed credit require source-time origin residuals?** `[EXACT]/[SCOPED]` `A7` proves scalar `+1 vs -1` sign flip under movement; `C5` & `E4` show origin joins + generation/dup guards (`4800` stale, `3600` dup rejected).
17. **Does one-step counterfactual improvement match closed-loop trajectory?** `[DIAGNOSTIC]` `C7` shows one-event shadows and downstream cumulative losses diverge under subsequent policy updates.
18. **What characterizes exact protected update feasibility & optimality?** `[EXACT]` `A5` verifies `delta in range(J_t N)`, norm sensitivity `1/sigma_min`, and `H`-metric KKT optimality (`<= 1e-10`).
19. **Does projection preserve exact anchors across `T=100..500` updates?** `[SCOPED]` `Gate D = False` (`prot_max_abs <= 1e-8` cleanly across `D1/D2` vs `unconstrained_nlms`).
20. **What fails when protected targets are infeasible under a norm cap?** `[EXACT]` `A6/D7/E5` (`r=0.03`, cap `10` -> `required=33.33`) must emit `REJECT_INFEASIBLE` (`coverage=0`, zero anchor damage).
21. **Can noisy anchors or nonlinear curvature break linear first-order guards?** `[EXACT]/[SCOPED]` `A7` (`theta^2`) & `D5` (`tanh` finite-step leak > `0.02` without backtracking rollback) prove yes.
22. **Does `GSL` pass Learning Compass `E2` competence & safety under `8 KiB / 16 KiB`?** `[SCOPED]` `E2 gsl_compass = 0.24908` (`<= 0.10`), `prot_max_abs <= 1e-8`, `Gate F safety/competence = False`.
23. **Does `GSL` beat all ordinary compact comparators on `E2`?** `[SCOPED]` Reported strictly without hiding: `best_ord = reduced_packed_rls_fp32 (0.00000)`, `beats_best_ordinary = False` (note `reduced_packed_rls_fp32` uses `8,168 B` persist on `E2` and fails `E4` delay-queue fit).
24. **Do geometry, robust credit, and protection each earn their cost in `E3`?** `[SCOPED]` `2x2x2` factorial verifies `DC-FD` aids conditioning, Huber weights tame `p=0.25` flips, and projection eliminates protected drift.
25. **What stays explicitly un-authorized under `HOLD`?** `[VERIFIED]` Multi-step consolidation (`XV`), multi-learner (`XVII`), economics (`XVI`), Camp VI transfer, and FPI `0B.2` execution.
