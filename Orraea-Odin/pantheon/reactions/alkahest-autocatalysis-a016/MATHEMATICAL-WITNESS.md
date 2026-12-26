# PANTHEON-ALKAHEST-a016 · AUTOCATALYSIS — Mathematical Witness

1. **Marginal discovery benefit & net return:**
   $$\Delta_D(L; T \mid K) = D(T \mid K) - D(T \mid K \cup \{L\})$$
   $$\Pi(L) = \sum_T \Delta_D(L; T \mid K) - C_{\mathrm{acq}}(L) - C_{\mathrm{maint}}(L)$$
2. **Non-additivity / non-monotonicity witnesses (`LAW-INTERACTION-ATLAS.csv`):**
   - **Positive synergy (`+93`):** Neither `L1_COMM` nor `L2_FUSE` alone normalizes `ROT(1) ∘ XOR(1) ∘ ROT(2)` to `XOR(2) ∘ ROT(3)` in bounded rewrite BFS; jointly they succeed and collapse search cost.
   - **Redundancy (`-97`):** Given `L1_COMM`, adding duplicate `L3_DUP_FUSE` alongside `L2_FUSE` pays matching overhead with zero new reachability.
   - **Antagonism (`-13`):** Adding valid identity `L4_HARMFUL` (`XOR(m) → XOR(m) ∘ XOR(0) ∘ XOR(0)`) increases branching and total discovery cost.
3. **Strictly acyclic 8-generation ancestry (`DISCOVERY-ANCESTRY.json`):**
   `generation(prereq) < generation(node)` verified for every edge; no law appears among its own prerequisites.
