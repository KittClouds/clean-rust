# METAPLASTICA-A003 · PALINGENESIS — Negative Results & Honest Boundaries

1. **Observational Identifiability Limit (`MP8` & `MP9` Pop 4 — Required Negative Control):**
   - When independent witness channel 2 is offline (`chan2_offline = true`), genuine maturation (`Twin A`, true world `B`) and joint channel capture (`Twin B`, true world `A` with `ch0 + ch1` spoofed) generate **byte-identical `Env_Receipt[24]` transcripts** (`pop4_obs_identical = true`).
   - Governed succession returns **`UNRESOLVED`** on both twins (`0` false promotions), leaving `Twin A` at stagnant accuracy (`500 pm`). No internal consensus or confidence heuristic can overcome observational non-identifiability.
2. **Stagnant & Drifting Anchor Failure Modes (`MP8`):**
   - Stagnant immutable anchors collapse to `500 pm` under legitimate regime change (`A -> B`).
   - Ungated drifting anchors suffer immediate false promotions on 1-bit transient sensor noise (`drifting_false_promos = 1`).
3. **Identity-Cache Immune Failure (`MP11`):**
   - Memorizing organ IDs (`Org 0 -> Org 1`) performs **worse than having no immune memory at all** (`total_cost = 155` vs `NoMem = 120`) because it suffers full repeat damage (`40`) on unfamiliar harmful pairs (`Org 5 -> Org 6`) AND inflicts a false-trigger penalty (`25`) when familiar pair `(Org 0 -> Org 1)` reconciles into a benign authorized relationship.
4. **Schedule-Only Ambiguity & DAG Representation Failure (`MP12-B` & `MP12-C`):**
   - Under an 8-schedule observation budget without pairwise interventions (`MP12-B`), 1 of 10 unordered operator pairs remains honestly **`UNRESOLVED`** (`resolved = 9, unresolved = 1`, `0` false prunes).
   - Under the 3-way history-dependent constraint `!(pos[0] < pos[1] < pos[2])` (`MP12-C`), no fixed pairwise DAG can reproduce the passing/failing observations without falsely pruning a valid schedule; the compiler explicitly rejects the DAG representation (`non_dag_rejected = true`) rather than fabricating an invalid partial order.
5. **Irreversible Recovery Scars vs. True Reversible Holonomy (`MP13` Track B):**
   - Conserved-lattice homeostatic decay (`-18`) is explicitly NOT an inverse of carving (`+48`): even in isolation (`24 + 48 - 18 = 54`), it leaves a `30`-unit residual scar. Strict reversible holonomy ($P^{-1}Q^{-1}PQ \ne \text{id}$ with `8/8` isolated inverse closure) is established solely in Track A ($\mathrm{GF}(2)^3$ and $\mathrm{GL}(3, \mathbb{F}_2)$).
6. **No-EXUVIA Destructive Molt Collapse (`MP14` Negative Control):**
   - Without crystallization into `Crystalline_Vault`, actively wiping `Plastic_Workspace` with `0xA5` and reallocating it to Task B destroys Task A (`500 pm` chance overlap).
7. **Unresolved Frontiers & Standing:**
   - All results remain `proposed` / `HOLD` / `ai_only_self_audit` / `novelty: unassessed`.
   - `MP10` assumes an uncompromised trusted lease issuer (`ISSUER_SECRET_KEY`); issuer-key compromise and multi-party threshold lease issuance remain open for future work.
   - `MP12-C` detects and rejects non-DAG constraints honestly, but does not yet compile higher-order automata / history-indexed planners for rejected non-DAG worlds.
