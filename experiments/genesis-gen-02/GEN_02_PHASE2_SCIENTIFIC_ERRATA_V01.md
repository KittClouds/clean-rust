# GENESIS-GEN · GEN-02 Phase 2 Scientific Errata (Append-Only v01)

**Erratum Status:** `DUAL_SCIENTIST_ACCEPTED_APPEND_ONLY_ERRATUM`  
**Preserved Original Phase 2 Disposition:** `GEN_02_PHASE_2_COMPARATIVE_DISCOVERY_COMPLETE_READY_FOR_DUAL_SCIENTIST_REVIEW`  
**Original Phase 2 Artifacts Status:** **UNMODIFIED** (all 6 frozen trajectories, 837 transition ledger rows, exact configuration hashes, resource measurements, and original policy outcomes preserved bit-for-bit).

---

## E1 — Empty-Slice `cell_id` Mismatch on Cleanroom `G5` Flood Recovery (`diagnostic_ge_v02`)

1. **Defect Identified:** In [gen_02_phase2/src/main.rs](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/crates/gen_02_phase2/src/main.rs), post-freeze `evaluate_post_freeze_ge` filtered `q.cell_id == "G5_MULTI_PASSAGE_AND_LEXICAL_FLOOD"`, whereas all `24` cleanroom flood queries (`fam_v2_ge_flood_0`, `fam_v2_ge_flood_1`, `fam_v2_ge_flood_2`, `8` queries each) in `diagnostic_ge_v02` actually carry **`q.cell_id == "G5_FEASIBLE_FLOOD_PRESSURE"`**.
2. **Silent Zero Masking:** Because `g5f_n == 0`, `g5f_comp as f64 / g5f_n.max(1) as f64` and `g5f_ndcg / g5f_n.max(1) as f64` silently reported **`0.0000`** for both `ge_g5_flood_comp` and `ge_g5_flood_ndcg10` across all trajectories in [GEN_02_PHASE2_COMPARATIVE_DISCOVERY_REPORT.md](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/GEN_02_PHASE2_COMPARATIVE_DISCOVERY_REPORT.md) and headline JSON fields, while individual `ge_family_breakdown` rows in [gen02_phase2_discovery_report_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/results/gen02_phase2_discovery_report_v01.json) recorded the true family outcomes.
3. **Corrected Cleanroom `G5_FEASIBLE_FLOOD_PRESSURE` Outcomes (`24` queries across `3` families):**

| Descendant Group | Trajectories | Complete Delivery | `nDCG@10` | `any_foil_pack_rate` | `slot_foil_rate_micro` |
|---|---|---:|---:|---:|---:|
| **Ordinary-Only (`M00` & `M06.1`)** | `OPT-DEV-ORD`, `OPT-DEV-ORD+META` | **`0/24`** (`0.0000`) | `0.8316` | `1.0000` (`24/24`) | `0.5000` |
| **Composed Pooled (`M01.3+M04.1+M06.2` / `+M06.1`)** | `OPT-DEV-POOLED`, `OPT-GEN`, `OPT-DEV-POOLED+META`, `OPT-GEN+META` | **`24/24`** (`1.0000`) | `0.8316` | **`0.0000`** (`0/24`) | **`0.0000`** |

4. **Required Engineering Guardrail:** All future aggregators (`GEN-02b`, `GEN-03`, `GEN-04`) MUST reject empty-slice denominators fail-closed (`ensure!(count > 0, ...)`) rather than masking missing predicates with `.max(1)`.

## E2 — Supersession of Invalid Pain Signal (`pain-gen02-phase2-g5flood-unseen-cost`)

- `agent:pain:pain-gen02-phase2-g5flood-unseen-cost` attributed `G5_FLOOD = 0.0000` to `M03.1(da=0.50)` missing `P_cost = 0.008` in dev selection. That computational failure attribution is **INVALID** because all four composed terminal descendants actually achieved **`24/24` complete delivery and `0/24` any-foil packing** on `G5_FEASIBLE_FLOOD_PRESSURE` via `M01.3 + M04.1`.
- In Kammi V3, `agent:pain:pain-gen02-phase2-g5flood-unseen-cost` is superseded via `graph_supersede` by `agent:pain:pain-gen02-phase2-g5flood-erratum-superseded`, recording this pipeline-reporting guardrail cleanly without mutating the preserved Phase 2 artifacts.
