# Computational phase diagram

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

The machine-readable diagram is `manifests/COMPUTATIONAL-PHASE-DIAGRAM.json`. Every `measured` territory cites OK ledger cells, every
`measured_stop` cites a stopped cell, and every crossover cites two OK cells (verifier V10/V12). Labels are candidate classifications, assigned
only where the evidence supports them. **Maintenance-dominated** was not observed and is not assigned.

## Territories

| Territory | Regime | Evidence | Pareto mechanisms | Measured boundary |
|---|---|---|---|---|
| B-noisefree | Fixed-design-dominated | measured | A2_canonical | none within n<=128 (A2 lowest J at every price for n>=8) |
| D-noisefree | Fixed-design-dominated | measured | A2_canonical | none within 2^20 |
| B-noisy | Search-dominated | measured | A1_random (c_o<=1ms); R32_random_plus_exact (10-100 ms); CA_coordinate_ascent (1 s, n<=64) | fixed design collapses under noise already at n=4 (A2 +0.85 obs vs R32); recruiter choice is price-dependent |
| B-noisy-exhaustive | Resource-blocked | measured_stop | (none: A4 stopped) | A4 last OK n=8 (eps 0.1); n=12 stopped (1536 MiB cap; 300 s deadline at 4096 MiB) |
| C-unrestricted | Factorization-dominated | measured | factored posterior (exact) | no factorization boundary within 2.1e6 (factored = joint to <=1e-14) |
| C-permutation | Exact-dominated | measured | explicit joint posterior | factored marginals lose exactness under noise at every n (max |diff| up to 0.97); joint feasible to 3.6e6 (~1.7 GiB) |
| D-exhaustive | Search-dominated | measured | CA_coordinate_ascent; R32_random_plus_exact | A4 last OK 2^17, TIMEOUT at 2^20 (30 tasks) |
| E-small | Exact-dominated | measured | P4 memoised exact; P0/P3 when regret 0 | P4 exact within 2.3 s up to A16 h4 |
| E-deep | Foresight-limited | measured | P0; P1; P3 (regret unknown) | exact planners stop between h=4 (OK) and h=8 (P4 TIMEOUT 120 s at 4096 MiB; RESOURCE_STOP at 1024 MiB) |
| E-compiled-A16 | Resource-blocked | measured_stop | (none) | P5 compile completes at A=8 for h<=8; TIMEOUT at A=16 even for h=1 |
| F-C0 | Factorization-dominated | measured | independent local planning | joint coordination equal-valued and 11x (m=2) -> 18,600x (m=4) slower; joint TIMEOUT at m=8 |
| F-C1 | Approximation-favorable | measured | frontier allocation (regret 0 wherever exact reference exists); factored exact (m<=32 B2, m<=8 B3) | exact references stop at m=64 (B2 factored) and m=16 (B3 factored); joint at m=8 |
| F-C1xC2 | Approximation-favorable | measured | frontier allocation | factored exact reference to m=32 (B2) / m=8 (B3) |
| F-bounds | Unresolved | measured | Lagrangian (valid, 0 false certificates) | bound gap <= 0.1 but bound cost 4-73 s vs frontier 0.01-0.33 s |
| G-coupling | Unresolved | measured | explicit joint (exact); factored where regret 0 | exact cost tracks m (Spearman 0.97) not geometry; factored regret depends on geometry non-monotonically (chain 0.61, pairs 0.40, cycle 0.28, star/dense 0) |
| H-reuse | Reuse-dominated | measured | ordinary memo; canonical memo (marginal) | ordinary memo beats cold at every R; canonical beats ordinary on stream total by 0.8-1.6 s / 2000 queries after paying 1.1-1.9 ms canonicalisation per lookup |
| H-maintenance | Unresolved | measured | authenticated restore + generation refusal | no maintenance-dominated regime observed: restore 0.16-0.78 s per sample of <=64, revalidation 5-26 ms, generation-bumped artifacts refused 100% |
| I-constructive | Exact-dominated | measured | constructive DP (exact by construction) | no stop; DP <= 0.12 s everywhere; independent policy-enumeration reference only at m=1 and B<=2 (m=2 enumeration TIMEOUT 120 s) |
| F-joint-large | Resource-blocked | measured_stop | (none) | joint last OK m=4; m=8 stops (TIMEOUT 120 s; RESOURCE_STOP at 1024 MiB) |
| unobserved | Unresolved | unobserved |  | not executed |

## Crossovers (intervals between measured points)

| Crossover | Lower cell (OK) | Upper cell (OK) | Interval |
|---|---|---|---|
| B-noise-fixed-design-to-search | `B:eps0.0:A2_canonical:s0:4` | `B:eps0.1:A2_canonical:s0:4` | fixed design dominant at eps 0 vs dominated at eps 0.1 (same n=4): noise level between 0 and 0.1 |
| D-exhaustive-cost-dominates | `D:A4_exact_eig:s0:14` | `D:A4_exact_eig:s0:17` | A4 plan time per task exceeds 1 s between pool 2^14 and 2^17 |
| E-exact-foresight | `E:A16:P4:3` | `E:A16:P4:4` | P4 latency crosses 1 s between h=3 (0.47 s) and h=4 (2.2 s) at A=16 |
| E-memo-delay | `E:A16:P2:3` | `E:A16:P2:4` | unmemoised P2 jumps 0.9 s -> 16.5 s (memo P4 delays this by ~7x) |
| F-C0-joint | `F:C0:joint_C0:2` | `F:C0:joint_C0:4` | coordination penalty grows from 11x to 18,600x between m=2 and m=4 |
| F-factored-exact-B3 | `F:C1:factored_shared:B3:4` | `F:C1:factored_shared:B3:8` | factored exact crosses 1 s between m=4 (0.7 s) and m=8 (20 s) |
| H-canonical-hit-gain | `H:inventory:4096` | `H:inventory:cap4096:16384` | fresh-query canonical hit rate rises 0.027 -> 0.118 |
| C-joint-update | `C:unrestricted:eps0.1:6` | `C:unrestricted:eps0.1:7` | joint update crosses 0.1 s/obs between H=1.2e5 and 2.1e6 |

## Summary map

- **Exact mathematics is still cheap** for: the factored posterior over unrestricted maps (to 2.1e6), the explicit joint over permutations (to 3.6e6),
  memoised foresight to A16 h4 or A8 h8, factored shared-budget planning to m = 32 (B2), and constructive DP at every tested point.
- **Fixed design wins** whenever observations are noise-free (all n ≤ 128, all pools ≤ 2^20).
- **Recruitment wins** under noise and at large pools. R32 and CA share the frontier, chosen by observation price.
- **Coordination is pure overhead** in separable C0. Frontier allocation kept every distinction under shared budgets at the measured scales.
- **Resource-blocked:** explicit joint composition at m ≥ 8; exact foresight at A16 h ≥ 8; P5 compile at A = 16; exhaustive EIG at 2^20 (D) and
  n ≥ 12 under noise (B).
- **Unresolved:** coupling geometry beyond m = 8, the H × A interaction, reuse frequency × inventory, and the Lagrangian bound's economic role.
