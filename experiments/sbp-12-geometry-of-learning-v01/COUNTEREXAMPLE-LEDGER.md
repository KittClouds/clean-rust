# COUNTEREXAMPLE LEDGER (`Section 9 · 22 Items`)

| ID | Fixture | Status | Evidence Summary |
|---|---|---|---|
| CE-01 | Wrong algebra (real linear on GF2) | **demonstrated** | Stage 0B: XIII real learners failed GF2 (~0.47-0.48) vs GF2 elim 1.0000 |
| CE-02 | Insufficient support rank | **demonstrated** | Stage 0A: rank-3-at-8 fails vs full-rank-6 by K=6 (1.0000) |
| CE-03 | Coordinate rotation changes diagonal approx | **demonstrated** | Stage A3/B: diag_ridge shifts markedly between diag B07 & rot B08 |
| CE-04 | Equal spectrum, different target/rot direction | **demonstrated** | Stage B14 vs B08: geometric vs spiked identical trace d=64, different error |
| CE-05 | Non-orthogonal sample undoing | **demonstrated** | Stage A1: exact residual -0.707107 (-1/sqrt(2)) |
| CE-06 | Compact diagonal omission in Plain FD vs DC-FD | **demonstrated** | Stage B & E3 factorial: DC completion recovers residual variance dropped by truncation |
| CE-07 | Exact fit legally within cap when small d | **demonstrated** | Stage B04 (d=32): packed_exact_rls_fp32 fits <= 8 KiB and ties/beats sketch |
| CE-08 | Infeasible protected target delta | **demonstrated** | Stage A6/D7/E5: r=0.03 delta=1.0 requires norm 33.33 > 10 -> strictly infeasible |
| CE-09 | Norm blowup as r -> 0 | **demonstrated** | Stage A6: required norm 1/r diverges to infinity at r=0.00 |
| CE-10 | Finite nonlinear step leak at zero Jacobian | **demonstrated** | Stage A7 (theta^2 leak=step^2) & D5 (naive 1st-order tanh vs trust-region rollback) |
| CE-11 | Anchor uncertainty OOD / misspecified radius | **demonstrated** | Stage A7 (misspec 0.08 > 0.05 violates) & D4 (noisy 0.02 out-of-span drift) |
| CE-12 | Corrupt feedback detection without localization | **demonstrated** | Stage C1: d_min=4 detects e=2 but cannot uniquely decode (all_unique=False) |
| CE-13 | Code minimum distance boundary failures | **demonstrated** | Stage C1: d_min=8 uniquely decodes e<=3, first collision at e=4 |
| CE-14 | Stale origin-time vs current-time residual sign flip | **demonstrated** | Stage A7 (+1 vs -1) & C5 delayed cells |
| CE-15 | Duplicate / stale delivery guards prevent mutation | **demonstrated** | Stage C5 (4800 stale, 3600 dup) & E7 |
| CE-16 | One-event local vs cumulative closed-loop divergence | **demonstrated** | Stage C7: 1-step shadow diverges from cumulative policy trajectory |
| CE-17 | Public observational twins information ceiling | **demonstrated** | Stage C3 & E6: forced BA = 0.4875 |
| CE-18 | Stationary explicit no-op invariance | **demonstrated** | Stage E7: max drift = 0.00e+00 |
| CE-19 | Robust vs clean bias-variance tradeoff | **demonstrated** | Stage C4 & E2/E3: c parameter trades small-sample spiked gain vs corrupt rejection |
| CE-20 | Same-info simple comparator ties in E2/small d | **demonstrated** | Stage E2: reduced_packed_rls_fp32 (when queue<=1 fits) achieves exact reduced fit |
| CE-21 | Resource cap preflight rejects undercounted buffers | **demonstrated** | Stage 0E & E4: E4 delay queue pushes reduced_packed_rls_fp32 > 8,192 B while DC-FD fits |
| CE-22 | Post-switch delayed old-gen delivery | **demonstrated** | Stage C5/E4: cur_gen guard blocks pre-switch deliveries cleanly |
