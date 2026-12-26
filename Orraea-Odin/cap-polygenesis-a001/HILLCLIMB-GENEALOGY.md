# CAP-POLYGENESIS-a001 · Hillclimbing Genealogy

**Campaign:** `cap-polygenesis-a001`  
**Policy:** All manual engineering hillclimbing iterations (`HC0`–`HC2`) were evaluated **strictly on Preflight & DEV splits** (`scratch_hc1`, `scratch_hc2`) prior to launching the 600-second Principal Reference Reactor. The final blind Phase V holdout (`900e9..949e9`) was executed once after locking the binary and freezing the 8-candidate roster strictly from DEV Phases I–III.

---

## Iteration Genealogy Table

| Iteration | Key Changes Made | Preflight Score | DEV Headline Observation | Disposition |
|---|---|---:|---|---|
| **HC0** (Initial Build) | First complete 5-branch native Odin implementation (`poly_types/worlds/kernels/preflight/reactor.odin`), live `credit`, `cbwa-v2`, `cap-frozen` imports | 13 / 15 | Caught 2 real defects: `G10` `s2_births=2/8` (missing coherence gate on pair coalitions) & `G11` `H19` algebraic rank-1 collapse + `coal_births=0` | Superseded by HC1 |
| **HC0.5** (Coherence + True H19) | Fixed `H19` to true rank-2 opposing cancellation; added `poly_coherence_gate_b` (`d^2 >= 15*tot_b`) to singles & pairs; added virtual-residual pair synthesis | 13 / 15 | `G10` fixed to `0/8` & `0/8`! Caught `G12` small-support regression (`tot_b=14 < 15`) and `G11` pair failure | Superseded by HC0.8 |
| **HC0.8** (4-State Joint + Small-Support Tail) | Added exact small-support binomial tail (`11/11`, `13/14`) + exact 4-state coupled `(uA,uB)<->(vA,vB)` optimizer + 2×2 integer Cramer solve + 3-pass bipartite closure | 14 / 15 | `G12` restored to **`topo_un=0 (hits=2)`**! Diagnosed `G11` (`l1a=400, l1b=-80`) -> exposed inherited column-blinding `poly_split_half` defect (`b=3,10,15` 0% in `Omega_A`!) | Superseded by HC1 |
| **HC1** (Avalanche Split + Cadence Scaling) | Replaced inherited 1-multiply `poly_split_half` with full SplitMix64 avalanche hash; scaled `cryst_mod = max(cryst_interval, obs_len/4)` and `r_step` for `N=16..128` (130× faster on `N=128`!) | **15 / 15** | `G11` **`coop_un=16` vs `greedy_un=200`**; `G01` **6/6 bit-exact Python world parity**; 10s DEV probe: `Full_Adaptive=1.079`, `Metron_L2=0.804`, `Trimmed_L2=0.846`, `0` drifts. Exposed `N=128` 192× cell-weight distortion in `select_frozen_roster` and static `OBJ_ADAPTIVE_AUTO` bug! | Superseded by HC2 |
| **HC2** (True Causal CAP-METRON + Equal-Habitat Macro MAE) | Upgraded `poly_select_causal_objective` to causal $\Omega_A$ tail-ratio switching + scale-adaptive `eff_trim` (preserving `H14` `scale=37`!); upgraded `select_frozen_roster` to exact integer Equal-Habitat-Weighted Macro MAE | **15 / 15** | 10s DEV probe: **`Topo_Lam_-4 = 0.787` DEV MAE (`26` exact, `0` false births, `89` coalitions, `56` wakes)** vs `Direct 4.495`, `Joint_LR 5.191`, `Greedy 1.285`; `0` drifts; `8/8` CbWA | **LOCKED FOR 600s PRINCIPAL REACTOR** |
| **Principal 600s Reactor** (Automated Phase III Evolution) | Locked HC2 binary (`ed2355fe...`); 606.8s 5-phase run (`50,676` trials, `85.08M` obs, `114` configs including 50 Phase III evolutionary mutants) | **15 / 15** | Frozen 8 DEV champions (`digest=51d7f67c4fe3f999`): `Champ0` (`P3_Hillclimb_42`) `1.015` DEV -> `1.038` blind Holdout (`0` false births, `0` drifts); beats all 6 ablations (`369W/39T/15L` vs Direct, `411W/0T/12L` vs Joint LR, `202W/126T/94L` vs No-Lifecycle, `165W/138T/119L` vs No-Coop) | **FINAL REFERENCE EVIDENCE (HOLD)** |
