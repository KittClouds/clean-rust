# GMN-AEROSMITH-A001 · Negative Results, Crashes & Honest Boundaries

1. **Catastrophic Disconnected-Island Crashes (`W06 = 93 pm`, `W62 = 106 pm`):**
   - `ISLANDS_0W` without a Dorsal/Meta-CAP bridge (`NO_CAP`) leaves downstream readout Organ 6 completely isolated from sensory Island A (`{0,1,2}`), collapsing to `1/8 = 125 pm` random chance across all regimes regardless of whether the local island uses GOO (`W06`) or Chiralia (`W62`).
2. **Naked Sparse GOO Collapse Under Crater & Famine (`W00 = 446 pm`):**
   - `GOO_MYC + SPARSE_1W + NO_CAP` hits `1000 pm` clean, yet collapses to **`109 pm`** under a central crater cut (`R2`) and **`109 pm`** after 2,000-tick famine (`R4`, `K=104 → K=2` deadzone) because it lacks both crater detour and CAP rehydration.
3. **Nested Micro-CAPs Cannot Bridge Craters or Rehydrate Starved Bridges (`W47 = 646 pm`, `W45 = 646 pm`):**
   - `7_NESTED` micro-CAPs (`mean = 777 pm`, lowest of all active CAP modes!) trap predictions inside individual organs: `W47` (`TUB_IN_MYC + RUSSIAN_DOLL + 7_NESTED`) collapses to `125 pm` under crater cut, and `W45` (`GOO_MYC + BRAID_HELIX + 7_NESTED`) collapses to `109 pm` under 2,000-tick famine.
4. **Tubulina Tip-Launched Dynein Vulnerability Under Catastrophe Storms (`Arena 1`):**
   - While `4/4` base-launched Kinesins survive a 20-tick catastrophe storm (halted by the 5 tip-clustered GTP islands), `0/2` minus-end Dyneins launched right at `z = tip_len - 1` survive tip depolymerization (`crater_storm = 4/6 = 666 pm`, `prbs24 = 750 pm`).
5. **GOO 2D `w = 1, K = 2` Unrelayed Distance Wall (`Arena 1`):**
   - Even with `K = 2` cladding (`K = 104` core), unrelayed 1D GOO at `E = 1,024, s_u = 6` dies by `d = 8` (`d4 = 1000, d8 = 0, d16 = 0, d31 = 0`), requiring active relays (`GOO_RELAY_R6`: `d31 = 1000`) or Tubulina/Chiralia transport.
6. **Competing Dual CAPs Tug-of-War (`COMPETE_2 = 845 pm` vs `META_CAP = 883 pm`):**
   - Overlapping competing CAP constituencies oscillate under noise and split famine rehydration unless mediated by multi-physics `QUORUM_SYMBIO` or a hierarchical `META_CAP`.
7. **Honest Modeling Scope & Standing:**
   - Arena 1 executes full per-tick 1D/2D conserved lattice waves, 13-protofilament helical Tubulina motor tracks, 16×16 4-phase RLBL Chiralia packets, $Q_8$ Wilson loops, and Pythagorean Zeno rotations. Arenas 2 & 3 propagate real 3-bit discrete packets across 7-organ graphs parameterized directly by Arena 1's measured substrate capabilities (with explicit online CAP transition tables and `R5` random-null anti-cheating controls `<= 290 pm`). Full 3D spatial voxel simulation of all 64 wild configs simultaneously remains a future GPU (`Hephaestus`) follow-up. All results remain `proposed` / `HOLD` / `ai_only_self_audit` / `novelty: unassessed`.
