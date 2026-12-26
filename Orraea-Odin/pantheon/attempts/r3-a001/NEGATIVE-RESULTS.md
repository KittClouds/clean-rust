# PANTHEON-R3-a001 · Negative Results & Honest Boundaries

1. **Residual Far-Edge Blind Spot Beyond 15-Tick Audit Horizon (`R3-G4`):**
   On a `20`-port Line, flipping edge `(17, 18)` (`> 7` hops from origin `0`) produces **identical** `(257, 263)` origin moments for all `t ∈ [0..15]` (`line20_far_edge_blind = true`). The 1-probe `ISO_D_FULL_AUDIT` catches **100% (`56/56`)** of over-budget miscalibrations inside the `7`-hop horizon of `4×4` tori, but cannot see beyond `floor((MOMENTS - 1) / 2) = 7` hops from a single origin.

2. **Non-Affine Sensor Distinction (`R3-G4` Bring-Up Finding):**
   A quadratic AND sensor `y = (x_{u+1} & x_{u+2}) ^ b` evaluated on the distance-3 probe schedule only disagrees with the affine zero function on **one** check probe (`xc_0`), so `pr.aegis_decide(..., k=1)` legally explains it as a single-domain fault (which `ISO_D`'s echo audit catches downstream rather than `AEGIS` itself). Using a multi-probe non-affine threshold sensor `y = (popcnt(x_mask) >= 2) ^ b` breaks all `r` parity-check probes and triggers **`10/10` `CAUGHT_OVERBUDGET_AEG`** directly inside Prismatic.

3. **Correlated Same-Domain Fault Boundary (`prismatic` N08):**
   All `r3_build_ft_probes` probes are assigned independent fault domains (`domain = u8(pi)`). Two faulty readings placed in the same fault domain share a single domain budget in Prismatic; conversely, independent domains make `k + 1 = 2` faults exceed `k = 1`, which `ISO_D_FULL_AUDIT` caught `56/56` (`100%`).

4. **Host & Review Caveats:**
   Microbenchmark p50/p95 timings (`41.2–52.1 µs` on `N = 16`) were measured on a shared desktop host and are reported for orientation only. This run is `proposed` / `HOLD` / `ai_only_self_audit`.
