# FPI-00 · Mapping the FAS-00 Stream & Stage 0A Readiness (DESIGN_ONLY)

> **STOP BOUNDARY / AUTHORIZATION STATUS:** `DESIGN_ONLY — EXECUTION_NOT_AUTHORIZED`  
> **Date:** `2026-12-01`  
> **Parent Lineage:** `fas-frozen-adaptive-substrate-v00` (`FAS-00` frozen untouched), `FAS-S02` / `FAS-S05–S11` observer-geometry synthesis  
> **Related Notebook Ref:** `note_561c1b73997a43f7` (`author_private` working note summarized and verified against source files)

---

## 1. Inherited `FAS-00` Stream Mechanics (Verified Against Disk Contracts & `src/world.rs`)

`FPI-00` preserves the `FAS-00` latent world generator, exposure order, labels, and supervision firewall while replacing the agent's readout/memory machinery (`FAS-00` itself remains frozen at Phase 3 `SENSOR_FAIL_NO_SIGNAL`):

- **Addressable State Cells:** $K = \mathcal{C} \times \mathcal{E} \times \mathcal{R}$ (`8` keys: `2` contexts × `2` entities × `2` relations `status`/`mode`), each taking one canonical state in `["safe", "risky", "idle"]`. Minimum arbitrary-state capacity is $|\mathcal{S}| = 3^8 = 6,561 \Rightarrow B_{\min} = \lceil\log_2 6,561\rceil = 13\text{ bits}$ (`2` bytes).
- **Two Tracks:** `GLOBAL_RULE` (shared regime across contexts/entities) and `CONTEXT_BOUND` (Context 0 tracks regime transitions; Context 1 remains at phase A to isolate unaffected-key retention vs. `FF-UB-53`-style interference).
- **Eight Nonstationary Families:** `STABLE`, `SINGLE_SWITCH` (`A→B` at `16`), `RETURN` (`B` on `8–15`, returns to `A`), `CYCLIC` (`A→B→C→A` at `8, 16, 24`), `GRADUAL_DRIFT` (discrete truth switch at `16`; stochastic observation drift across `8–23`), `TEMPORARY_RULE` (`B` on `12–15`), `CONTRADICTORY_NOISE` (constant truth `A`; false observation every 9th step), and `POISON_BURST` (constant truth `A`; false observations on steps `12–17`).
- **Temporal & Addressing Lattice:** $k_t = t \bmod 8$, regular observation $o_t \ne \varnothing$ iff $t \bmod 3 = 0$ (direct key observations recur every 24 steps under normal exposure), and `DELAYED8` feedback reveals $t - 8$ (same key $k_{t+8} = k_t$) **after** scoring step $t$.
- **Information-Time Firewall:** Strict step order `exposure -> observe -> predict -> log -> reveal_due_feedback -> update -> advance`:
  $$S_t^{\mathrm{pre}} = U_{\mathrm{obs}}(S_{t-1}, h_t), \quad \hat y_t = R_\phi(S_t^{\mathrm{pre}}, h_t), \quad S_t^{\mathrm{post}} = U_{\mathrm{fb}}(S_t^{\mathrm{pre}}, \mathcal{F}_t)$$
  separating observation-driven recurrent/fast-weight dynamics ($U_{\mathrm{obs}}$) from supervised feedback updates ($U_{\mathrm{fb}}$).
- **Reset Conditions:** Proposed **R0** (within-world adaptation, full `WORLD_RESET` between worlds), **R1** (clear transient state while persisting selected memory), **R2** (explicit cross-world carryover).
- **Metrics & Criterion:** Inherited `FAS_METRIC_V1` (`Criterion(t)` = $\ge 7/8$ correct on latest 8 affected-key events, right-censored if unreached; `switch_latency`, `return_recovery_latency`, `retention_unaffected_keys`, `false_update_rate`, `poison_persistence`) plus FPI additions: causal plastic-state dependence ($P^t = 0$), matched-history discrimination, cross-episode FWT/BWT, and $\Delta L_{\mathrm{return}} = L_{\mathrm{first\ acquisition}} - L_{\mathrm{return}}$.

---

## 2. Five Verified Findings From Inspecting `src/world.rs` & `FAS-S05–S11`

1. **Use `planned_proper_events = 64` (not `32`) for `FPI-00` streams:**
   In [src/world.rs](file:///c:/code%20land/clean-rust/experiments/fas-frozen-adaptive-substrate-v00/src/world.rs#L4), `DEFAULT_EVENTS = 32` (`phase1-v03`), giving only 4 visits per key. Under `CONTEXT_BOUND`, only 4 keys switch after `t = 16`, leaving **exactly 8** affected-key steps (`16..31`)—and under `DELAYED8`, feedback for `t = 16, 17` arrives at `t = 24, 25`, nearly guaranteeing right-censoring on `Criterion(t)`. [world-contract-v01.json](file:///c:/code%20land/clean-rust/experiments/fas-frozen-adaptive-substrate-v00/contracts/world-contract-v01.json#L12) already designates `planned_proper_events: 64`.
2. **`FAS-S02`/`S05` Already Measured `Sensor M` vs `Sensor F` on the Original `FAS-00` Corpus:**
   [FAS-S05-S11-OBSERVER-GEOMETRY-SYNTHESIS-V01.md](file:///c:/code%20land/clean-rust/experiments/fas-s05-s11-observer-geometry-synthesis-v01/FAS-S05-S11-OBSERVER-GEOMETRY-SYNTHESIS-V01.md#L26-L38) records that replacing `mean_full` (`M`) with `final_position` (`F`) raised held-out context BA (`0.5654 → 0.6722`), **but dropped held-out entity BA (`0.8119 → 0.6676`)**, and `S08` found the two rank-2 planes sit at `79.6°` and `86.8°` (`1.78%` overlap). Stage 0A should evaluate `M`, `F`, and `[M; F]` concatenation rather than assuming `F` strictly dominates.
3. **Even-Step Distractor Confounds `entity_id == 0`:**
   In `src/world.rs` (`L235, L306–L315`), `entity_id = step % 2` and the irrelevant marker (`"The nearby marker is blue/square."` + `"Ignore the nearby marker."`) is added iff `step % 2 == 0`. Thus `entity_id == 0` always carries the distractor and `entity_id == 1` never does.
4. **Tiny Per-Split Context Vocabulary (`2` contexts × `4` entities):**
   `CONTEXTS` (`src/world.rs` `L134`) provides only 2 context strings per split (`Karo/Mivu`, `Dema/Rilo`, `Fesa/Naku`). Holding out 1 of 2 `QUALIFICATION` context terms left only 1 context term in training in `FAS-00`. Stage 0A must decide explicitly whether to expand the synthetic lexicon or preserve the 2-context constraint.
5. **Schedule Shift Direction, Canonical Feature Prompt & `Exposure` Firewall:**
   - `world.rs` (`L149`) shifts regime phases **later** via `step.saturating_sub(split.index())` (`+1` Qual, `+2` Eval), while `step % 3 == 0` visibility, `ContradictoryNoise` (`step % 9 == 0`), and `PoisonBurst` (`12..=17`) remain unshifted.
   - [feature-contract-v01.json](file:///c:/code%20land/clean-rust/experiments/fas-frozen-adaptive-substrate-v00/contracts/feature-contract-v01.json#L7-L8) fixes LFM2.5 input to `Observation: ...\nQuery: ...\nCandidates: safe | risky | idle` (canonical order; per-step candidate rotation is display metadata only).
   - [src/interface.rs](file:///c:/code%20land/clean-rust/experiments/fas-frozen-adaptive-substrate-v00/src/interface.rs#L48-L49) passes typed `key_id`, `context_id`, `entity_id`, `relation_id`, and `observed_answer_index` inside `Exposure`: neural arms (`A0`–`A4`, `ONLINE_READOUT`, `EPISODIC`) must be restricted strictly to frozen `feature` (plus any explicitly declared slot mapping), while `LAST_OBSERVATION` and `COUNTER` run as explicit typed operational comparators.

---

## 3. FPI-00 Stage 0A Readiness Checklist

- [x] Inherited `FAS-00` contracts, `src/world.rs`, `src/interface.rs`, `phase1-v03`, and `FAS00-CLOSURE.md` verified (`1,024` qual worlds, `qualification_only: true`, `phase5_reuse_authorized: false`).
- [x] `FAS-S02`/`S05–S11` surface attribution & `BANK-06` exclusion (`BANK_06_V1_3_TERMINAL_QUALIFICATION_PASS`, excluded) reconciled.
- [ ] Fresh `FPI-00` DEV corpus contract (`events >= 64`, new split identities, sensor qualification for `M` / `F` / `[M; F]`).
- [ ] Matched controller dimensions, tick budgets, `B_det` + `A0b` baselines, and `Exposure` firewall contract.
- [ ] Prospective scorecard & Owner execution authorization (`EXECUTION_NOT_AUTHORIZED`).
