# GENESIS-GEN · GEN-03 Scientific Errata & Append-Only Reconciliation (v01)

**Closeout Disposition:** `SCIENTIST_1_GEN_03_MECHANISTIC_RESULTS_ACCEPTED__PROSPECTIVE_HANDOFF_RECONCILIATION_REQUIRED`  
**Preservation Guarantee:** All original `GEN-03` artifacts ([GEN_03_COMPOSITION_FLIGHT_REPORT.md](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/GEN_03_COMPOSITION_FLIGHT_REPORT.md), [EXP_3E_PRE_EXECUTION_FORECASTS_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/EXP_3E_PRE_EXECUTION_FORECASTS_V01.json), [EXP_3C_FACTORIAL_LOCK_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/EXP_3C_FACTORIAL_LOCK_V01.json), and `results/exp3*.json` / `gen03_execution_receipt_v01.json`), `GEN-02` Phase 2, `GEN-02b`, and canonical `phoenix-lexical-qps` (`4daf48d04c9930255f2df05139f97343cc0c0f04`) remain bit-for-bit unmodified.  
**Machine-Readable Reconciliation Artifacts:**
- Primary Reconciliation JSON: [gen03_scientific_reconciliation_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen03_scientific_reconciliation_v01.json)
- Complete `EXP-3B` Compatible Proposals Export: [gen03_exp3b_complete_proposals_reconciliation_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen03_exp3b_complete_proposals_reconciliation_v01.json)
- Scientist-Authored Forecast & Corrected Scorecard Addendum: [gen03_exp3e_scientist_authored_forecast_addendum_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen03_exp3e_scientist_authored_forecast_addendum_v01.json)

---

## R1 — Reconciliation of `PACKING_BUDGET_STARVATION` vs. `all_packed: true` (`EXP-3D`)

1. **Defect Identified:** In [exp3d_3e.rs](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/crates/gen_03_flight/src/exp3d_3e.rs#L251-L261), `PassageTrace::packed` checked `out_pack.contains(&pid)` and `AltDiagnosticTrace::all_packed` checked `req_ids.iter().all(|id| out_pack.contains(id))`. Because `out_pack` records **Phase 1 text-packed passage IDs (`packed_text`)**, this helper ignored `!w.requires_attachment || scratch.pack_att_docs.contains(pid)`.
2. **Physical Ground Truth Across All `8` Starved Traces (`fam_v2_ge_comp_1_q7`, `fam_v2_ge_comp_2_q0..q6`):**
   - `diagnostic_ge_v02` packet budgets: `item_budget = 24`, `byte_budget = 32,768 B`, `token_budget = 1,500`, `primary_depth = 24`.
   - Witness #1 (`requires_attachment = false`, `61 B` text, `0 B` attachment) sits at menu/pack rank `1/24` (`12.4107`).
   - Witness #2 (**`requires_attachment = true`**, `63 B` text, **`2,048 B` attachment**) enters `k=24` and packs its `63 B` **text** (`witness_2_text_packed = true`) at pack-order rank `17/24` (`comp_1_q7`) or `18/24..24/24` (`comp_2_q0..q6`).
   - All `24` text items consume only `1,510 B` (`245` tokens), leaving `31,258 B` entering Phase 2 attachment allocation. However, the **`15` earlier packed items** ahead of Witness #2 each claim `2,048 B` of attachments (`15 * 2,048 = 30,720 B`), leaving only **`rem_bytes = 538 B`** (`< 2,048 B` required).
   - Thus **`witness_2_att_packed = false`**, **`true_all_required_deliverables_packed = false`**, and **`first_failing_boundary = PACKING_BUDGET_STARVATION`** (specifically **attachment-phase byte-budget starvation**) is exact! Query `9/9` (`fam_v2_ge_comp_2_q7`) is `MENU_SELECTION_EVICTION_K24` (`pool = 25`, `true_all_required_deliverables_packed = false`).

---

## R2 — Initialization Capacity Growth vs. Warm Steady-State Growth (`EXP-3A`)

1. **Defect Identified:** In [exp3a.rs](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/crates/gen_03_flight/src/exp3a.rs#L150-L173), `EXP-3A` Part 1 ran only `1` query (`q0`) per split before capturing `snap0 = dscratch.alloc_snapshot()`, and then evaluated `if dscratch.alloc_snapshot() != snap0 { dscratch_grew[si] += 1; }` across every query without updating `snap0`.
2. **Exact Separation Measured:**
   - **Initialization growth (`1` event):** On `sentinels_v02` query #15 (`sent_p2_fullrep_0`), `by_field[0..1]` vector capacity grew **once** from constructor guess `256` (`128 + 128`) to `2,176` (`part1_actual_realloc_events_per_slot = 1`).
   - **Sticky counter artifact (`18` increments):** Because `snap0` was never refreshed after that single resize, query #15 and the remaining `17` queries in `sentinels_v02` (`18` total) permanently tripped `cur != snap0` across all `24/24` `(target, mode)` slots.
   - **Warm steady-state (`0` growth events):** Across a full-split warm pass after initialization (`part1_post_init_warm_growth_events_after_full_split_warmup = 0`) and across all `11` measured interleaved sweeps (`Sweeps 1..=11` after `Sweep 0`) on all `24/24` slots in `EXP-3A` Parts 2–3, warm `DenseScratch` reallocations equal **`0`**.

---

## R3 — Lock Digest Namespaces & Complete `EXP-3B` Proposal Records

1. **Digest Algorithm Naming Mismatch:** In [shared.rs](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/crates/gen_03_flight/src/shared.rs#L76-L85), `pub fn sha256_file` actually called `blake3::hash(&bytes)` rather than NIST SHA-256. Reconciled table:

| File | Bytes | NIST `SHA-256` (Charter / `gen03_execution_receipt_v01.json`) | `BLAKE3-256` (`shared::sha256_file` -> JSON `*_sha256*` field) |
|---|---:|---|---|
| [EXP_3E_PRE_EXECUTION_FORECASTS_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/EXP_3E_PRE_EXECUTION_FORECASTS_V01.json) | `15,124` | `4e4f4cda45692922887200aaf96f0b87786020f4d296640db78467808684893e` | `55ae2472a6e778aa49a3bc3ecdc135ecae6537cc8fc7c68a71f6ccecbce25781` (`pre_execution_lock_sha256`) |
| [EXP_3C_FACTORIAL_LOCK_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/EXP_3C_FACTORIAL_LOCK_V01.json) | `12,519` | `00662a477fa5c44b2994f0f43cb6e6752c0e880d06c5d05597244fbaae218a7c` | `8c63845b807fe882bff6c56168d47f6dea517943731866988c89375b89659a85` (`lock_sha256_expected`) |
| [GEN_03_COMPOSITION_FLIGHT_REPORT.md](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/GEN_03_COMPOSITION_FLIGHT_REPORT.md) | `9,308` | `4ae8bee2e5a3429a9dcc0d37b03ae5914c7f14cfeab139b3f148a98861f9609d` | `35ad1292f4e9e9cc0a4a3f0a017a996ac72cf2522388730cfadf85527d802c5e` |

2. **Complete `EXP-3B` Proposal Menus:** `exp3b_execution_conditioned_discovery_receipt_v01.json` serialized only the timed subset (`top_and_gate_proposals`). All `38`/`37` compatible proposal records per round across `OPT-DEV-POOLED R4` (`38`), `OPT-GEN R4` (`38`), `OPT-GEN R5` (`37`), `OPT-DEV-POOLED+META R4` (`38`), `OPT-GEN+META R4` (`38`), and `OPT-GEN+META R5` (`37`), plus the preserved `OPT-DEV-ORD R1` frozen early stop, are now exported in [gen03_exp3b_complete_proposals_reconciliation_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen03_exp3b_complete_proposals_reconciliation_v01.json).

---

## R4 — Nonlinear Aggregate `CVaR_0.20` vs. Underlying Per-Family Computational Interactions (`EXP-3C`)

Within any single family `f`, `family_active_utility(f)` is linear in `(comp, rank_ndcg10, excl, sens)`, so Möbius decomposition directly tests whether interactions exist *inside* individual families vs. inside the aggregate `CVaR_0.20` bottom-20% operator:
- **`ORD U TX` (`28` families, `m = 5.6` tail):** Mean per-family `max |Möbius comp dividend| = 0.000000`; mean per-family `max |Möbius utility dividend| = 0.000479` (`fam_v2_g3_comp_tx_0 = +0.008144`, `fam_v2_g3_comp_tx_1 = -0.008143`). Nearly **all** higher-order `ord_tx_cvar_0p20` synergy (`M04.1+M01.3 = +0.094404`, `M04.1+M06.2 = +0.065906`, `M06.2+M01.3 = +0.037780`) arises from **nonlinear tail-floor switching** across disjoint deficit families (`G1`, `G3`, `G5`).
- **`G-E` (`18` families, `m = 3.6` tail):** Aggregate `ge_cvar_0p20` exhibits large positive interactions (`M04.1+M01.3 = +0.167067`, `M04.1+M06.2+M01.3 = +0.107299`) driven by **both** genuine within-family utility synergy in `fam_v2_ge_comp_0..2` (`M04.1+M06.2 = +0.070209..+0.079868`, alongside `fam_v2_ge_comp_0` completeness saturation `-0.1250` on `M04.1+M06.2+M01.3`; mean per-family `max |utility dividend| = 0.012757`) **and** convex `CVaR_0.20` tail-floor switching across residual regimes.

---

## R5 — Scientist-Authored Pre-Execution Forecasts & Complete `12`-Row Scorecard

Original [EXP_3E_PRE_EXECUTION_FORECASTS_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/EXP_3E_PRE_EXECUTION_FORECASTS_V01.json) explicitly noted that no standalone numerical GEN-03 forecast JSON had been supplied before flight execution; its interval predictions (`[65, 84]`, `[84, 102]`, `[70, 87.5]`, `[89, 108]`, `comp Möbius > +0.02`, `R4 M05.2 = false`) were **agent-synthesized pre-execution formalizations** derived from prior GEN-02/GEN-02b docs, while [exp3e_forecast_adjudication_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/exp3e_forecast_adjudication_receipt_v01.json) attributed them directly to Scientist 1 / Scientist 2 and omitted `3` of the `9` scorable synthesized claims.

[gen03_exp3e_scientist_authored_forecast_addendum_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen03_exp3e_scientist_authored_forecast_addendum_v01.json) preserves the synthesized files untouched and records:
1. **Verbatim actual scientist-authored records predating `GEN-03`** (`GEN_02B_SCIENTIST1_CLOSEOUT_V01.md`, `GEN_03_FIVE_EXPERIMENT_SCOPE_RATIFIED`, `GEN_02_SCIENTIST_PREDICTIONS_V01.json`, `GEN_02_SCIENTIST_PREDICTIONS_ADDENDUM_V02.json`) — all `3` core operational hypotheses (`DirectDenseScratch` parity/speedup, `M01.2` `G5_LEN` short-decoy risk + `M03.1(da=0.50)` cure, `M05.2` passive rescue) **`CONFIRMED`**.
2. **All `9` synthesized claims scored without omission (`3` previously missing claims now scored):** `SYNTH_S1_EXP3B_R4_M052_ADMISSION_UNDER_DIRECT` (`expected false` vs `74.20 us ACCEPT`) -> **`FALSIFIED`**; `SYNTH_S2_EXP3A_DIRECT_GEN_PRIMARY_PARENT_P95` (`[70.0, 87.5]` vs `84.40 us`) -> **`CONFIRMED_IN_INTERVAL`**; `SYNTH_S2_EXP3A_DIRECT_GEN_PRIMARY_M052_P95` (`[89.0, 108.0]` vs `81.90 us`) -> **`FALSIFIED`**. All prior misses remain preserved without retrospective adjustment.
