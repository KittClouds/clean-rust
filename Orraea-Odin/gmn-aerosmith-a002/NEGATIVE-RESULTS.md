# GMN-AEROSMITH-A002 · Negative Results, Clashes & Honest Boundaries

1. **The Self-Silencing Paradox of Unpaired `E2_SYMPH` (`delta = -21` across 64 chimeras; `-4` in Arena 3):**
   - On its own (`C13`, Arena 3 `+E2_SYMPH`), Symphonia's storm-freezing pacemaker boosted `R1_STORM` (`484 → 781 pm`), yet **misinterpreted `R7_FAST_SHIFT` law inversions as storm noise**, freezing CAP updates for 10 ticks and slashing `R7` from **`875 → 546 pm`**.
   - Stacking `E1_PALIN × E2_SYMPH` produced an **antagonistic clash (`I = -37`)** because `E1_PALIN` already scrubs 2-bit storm bursts cleanly without `R7` lag. Only pairing `E2_SYMPH × E4_JESTER` (`I = +31`) cured the self-silencing lag.
2. **Lone `E4_JESTER` Has Zero Leverage Without an Independent Witness (`+0` in Arena 3):**
   - On `ISLANDS_2_0W + 1_DORSAL` with `0` bridge wires and no `E5_GEL`/`E3_MIMESIS`, Jester cannot prove whether the lone Dorsal CAP is lying (`R6p = 250 pm`). Adding `E5_GEL` unlocked the #1 super-additive reaction (`I = +78`).
3. **Palindromia Rewind Is Blind to Consistent Persistent Lies (`Arena 1C`):**
   - Verified directly in `pf_palindromia_2bit_and_lie_check`: while 1-tick rewind repairs `8/8` 2-bit transient storm bursts, a Byzantine adversary replacing both payload and local parity note passes local rewind (`palin_lie_blind = true`), proving why `E4_JESTER` or `PARASITIC_CAP` is structurally required.
4. **Total Void Crash Controls Collapse to Pure `1/8` Chance Without CAPs (`P11 = 124`, `C15 = 95`, `C27 = 106`, `C46 = 114`, `C54 = 114`):**
   - Zero-wire topologies (`TOTAL_VOID_7I`, `ISLANDS_3_0W`) with `NO_CAP` fail across every regime even when loaded with 3–4 effects (`C27`, `C54`).
5. **Pure Wireless Gel Moat Dies on Crater & Famine (`Arena 1B` & `C21 = 571 pm`):**
   - Verified on the conserved `16×16` lattice (`gel_crater_rx = 0`, `gel_famine_rx = 0`, `err = 0`): `C21` (`GHOST_MOAT_0W + NO_CAP`) collapses to `R2 = 171 pm` and `R4 = 140 pm`.
6. **Redundant `E3_MIMESIS × E5_GEL` Antagonism on 2-Island Graphs (`I = -45`):**
   - Both rescue `R5_CAP_DECAP` independently on `ISLANDS_2_0W`, causing sub-additive overlap — though on `TOTAL_VOID_7I` (`0` wires anywhere), `E3` physically *needs* `E5`'s wireless heartbeat to sense `raw_sym` after decapitation.
7. **Kitchen-Sink Bloat Penalty (`C14 = eff 203` vs `C42 = eff 473` & `C04 = eff 559`):**
   - Stacking all 7 effects (`E = 482`) loses Pareto efficiency to surgical 2–4 effect chimeras while scoring no higher (`982` vs `984`).
8. **Honest Modeling Scope & Standing:**
   - Arena 1 executes full per-tick spatial/helical/Floquet/Wilson-loop integer kernels; Arenas 2–4 propagate real 3-bit discrete messages across 7-organ graphs with strictly causal online lookup tables (zero future law peeks) parameterized by Arena 1's measured physics. Full 3D GPU spatial voxel simulation of all 64 weird chimeras remains future work. Standing remains `proposed` / `HOLD` / `ai_only_self_audit` / `novelty: unassessed`.
