# CA-2 Catalog of 24 Counterexamples & Negative Boundaries

1. **CX-01 Conditioning Amplification (`A1`):** `A=diag(1, delta), H=diag(1, 2 delta)` yields exact zero composite residual yet `relF(B_hat, B) = 0.3535533906` independently of `delta`.
2. **CX-02 Orientation Asymmetry (`A2`):** Identical Frobenius norm error (`0.005`) along weak vs strong singular vectors causes a massive divergence (`weak/strong` ratio in Stage A).
3. **CX-03 Exact Singular Cancellation (`A2`):** Subtracting `s_min u_d v_d^T` creates exact rank deficiency that ordinary SVD rejects (`rank_deficient`) even under tiny perturbation.
4. **CX-04 Well-Conditioned Orthogonal Sham (`A3`):** `H = Rot(90 deg)` has ideal `kappa(H)=1` and zero composite residual yet `relF(B_hat, B) = sqrt(2)`.
5. **CX-05 Infinite-Sample Attenuation Bias (`A4`):** `h = 1.1 a` converges to `b_hat = 2/1.1` across `n=1, 8, 128` noiseless samples; more composite data cannot debias predecessor scale.
6. **CX-06 Continuous `GL(d, R)` Gauge Ambiguity (`A5`):** Unanchored chains admit arbitrary invertible gauge `(M_1 G^-1)(G M_0)` preserving all composite products.
7. **CX-07 Exact Rank-Deficient Partial Scope (`A6`):** Singular `A = diag(1, 0)` makes `B=I` and `B'=diag(1, 2)` indistinguishable without direct audits off `im(A)`.
8. **CX-08 Normal Equations Conditioning Squaring (`A7`):** At `kappa(A)=1e7`, normal equations degrade to `relF ~ 1.5e-3` whereas SVD stays at `6e-10`.
9. **CX-09 Non-Invariance of Ridge Under Whitening (`A7`):** Unregularized LS is invariant to invertible left preconditioning, whereas `||B||_F^2` ridge penalty changes solution drastically.
10. **CX-10 Shared Ancestry Non-Averaging (`A8`, `C5`):** Averaging across 4 descendants sharing one ancestral error preserves full variance (`4x` independent baseline, corr `-0.380`).
11. **CX-11 High-Noise Unaudited Reciprocal Collapse (`B`):** At `kappa=100, sigma=0.01`, `R2` loses full competence (`0.0%` comp) while `R0` isolated defers cleanly.
12. **CX-12 Spectrum-Matched Sham Failure (`B` `R7`):** Matching donor singular values with independent orientation yields near-zero downstream competence (`0.0%` at `k=10`).
13. **CX-13 Norm Projection Tradeoff (`B` `R10`):** Enforcing `||M_hat||_F = sqrt(d)` alters residual fit without resolving orientation/scale ambiguity.
14. **CX-14 TLS / Joint EIV `R9` Does Not Bypass Missing Anchors (`B`):** `R9` improves noisy alignment when anchored (`M_0` fixed by direct support), not unanchored gauges.
15. **CX-15 Support-Conditioning Compounding (`B` `kx=10`):** Ill-conditioned support `kx=10` multiplies with bridge `kappa`, raising `R2` error relative to `kx=1`.
16. **CX-16 Certificate Refusal Under High Inherited Ratio (`C` `k=100, s=0.01`):** When `eps_prev >= smin(D_hat)`, Stage C cleanly withholds finite bounds (`issued=0.0%` at `k=100,s=.001`).
17. **CX-17 Nominal Certificate Invalidation Under Bias (`C7`):** Rank-1 bias `0.01 u v^T X` violates nominal Gaussian guarantees (`uncond valid=0.0%`).
18. **CX-18 Shared-Source Noise Correlated Leakage (`C7`):** Shared `0.001 G_common` across stages degrades nominal union bounds (`uncond valid=0.0%`).
19. **CX-19 Strong-Direction Audit Ineffectiveness (`D4`):** Auditing the strongest singular direction leaves weak-direction error untouched (`k=100, b=1`: `D4 med relF=0.04913` vs `D3 weak 0.00949`).
20. **CX-20 Direction-Dependent Audit Noise Reversal (`D9`):** When `sigma(v)` spikes along `u_weak`, naive unweighted E-opt suffers (`0.00850` vs weighted `0.00765`).
21. **CX-21 Execution Competence != Teaching Competence (`E1`):** `1610` noisy links have donor `relF <= 0.10` yet downstream full competence fails.
22. **CX-22 Bridge Removal / Withheld Support Refusal (`E3`):** `LearnerWorker` refuses to hallucinate missing components (`100%` deferred cleanly when bridge removed or support withheld).
23. **CX-23 Donor-Off Access Denial + Exact Prior Retention (`E3`):** Disabling donor archive denies bridge pulls (`ACCESS_DENIED`) with `0` drift (`<= 1e-12`) on all previously committed maps.
24. **CX-24 Conditional vs Unconditional Policy Risk (`F`):** Naive `F0` commits invalid noisy maps while governed `F5` refuses downstream propagation when `eps_i > 0.10` (deferring `100.0%` of novel links at `k=100,s=.01`).
