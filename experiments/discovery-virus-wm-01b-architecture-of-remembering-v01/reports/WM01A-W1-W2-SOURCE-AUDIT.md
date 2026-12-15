# WM-01A W1–W2 Source Audit & Scientific Instrument Reconciliation (`Stage B0`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01` (Stage B0)
- **Audited Source Instrument (Read-Only):**
  - [wm01a_rv01_run.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/bin/wm01a_rv01_run.rs) (`2,019` lines)
  - [consumers/mod.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs) (`2,509` lines)
  - [WM01A-W1-DISCOURSE-OPPORTUNITY-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/receipts/WM01A-W1-DISCOURSE-OPPORTUNITY-ATLAS.json) (Note: `WM01A-W1-DISCOURSE-CENSUS.json` does not exist in `DV-RV-01`; `WM01A-W1-DISCOURSE-OPPORTUNITY-ATLAS.json` is the canonical W1 receipt)
  - [WM01A-W2-ORACLE-SUFFICIENCY.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/receipts/WM01A-W2-ORACLE-SUFFICIENCY.json)
  - [WM01A-W1-W2-SCIENTIFIC-HANDOFF.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/reports/WM01A-W1-W2-SCIENTIFIC-HANDOFF.md)
- **Reconciliation Instrument & Live Verification:** [wm01b_b0_reconcile.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/src/bin/wm01b_b0_reconcile.rs) executed against `DVRVGEN2` (`DVRVGEN2:4c5ae2d2d9e1cd5f`, `877,755` bytes, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`) and live non-fresh `LA-02` + `DV-BANKV2-00` views (`326` `DA-REG`, `160` clean `DA-SELECT`, `1,285` `Re2` `M1_LLM_ASSISTED` edges stripped, `0` `*fresh*`/`da_acq*`/`da_cal*`/`Atlas-Q`/`SciER` paths accessed).
- **Live Parity Status:** **PASS (Bitwise Exact)** — All W1 and W2 counts under `DVRVGEN2` matched the saved `DV-RV-01` receipts to the integer across all strata (`DA-REG 326`, `Re-DocRED 154`, `CRAFT Clean 6`, `DA-SELECT 160`, `Combined 486`).

---

## 1. B0.1 — Trace of Populations, Residuals, Treatments, and `(Pred Adm - Exact TP)` Invariance

### 1.1 Authorized Natural Populations & Firewall Verification
- **`DA-REG` (`326` docs, `326` independent components):** `226` GUM + `100` LitBank (`atlas:document:gum:GUM_court_mental` excluded by `Wm01aConsumer::validate_doc_authority`, [consumers/mod.rs:583-585](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L583-L585)). Evaluates **`200,783`** `P6_UNION_B02` candidate spans and binds **`260,598`** total `all_spans`.
- **`DA-SELECT` (`160` strictly clean docs / `164` LA-02 canonical, `159` components):** `154` Re-DocRED (`153` components, `PARTIALLY_ANNOTATED`) + `6` CRAFT (`6` components, `0` `K=4` NE positives; excludes `4` `dv2:comp:0005/0011`-tainted CRAFT docs `15040800`, `16110338`, `16579849`, `17022820` at [consumers/mod.rs:591-600](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L591-L600)). Strips all **`1,285`** `Re2` `M1_LLM_ASSISTED` edges ([consumers/mod.rs:820-830](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L820-L830)). Evaluates **`45,152`** `P6_UNION_B02` candidate spans (`26,362` Re-DocRED + `18,790` CRAFT) and binds **`49,244`** total `all_spans`.
- **`Combined` (`486` docs, `485` components):** **`245,935`** `P6_UNION_B02` candidate spans and **`309,842`** total `all_spans`, containing **`26,759`** gold entities (`18,232` typed `K=4` + `8,527` OOO), of which **`16,825`** (`62.88%`) are `ACCESSIBLE_EXACT` and **`9,934`** (`37.12%`) are `FN_UNPROPOSED`.

### 1.2 Exact Implementation Proof of `(Pred Adm - Exact TP)` Constancy Across `L0..L4`
Receipt: [ORACLE-AUTHORITY-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/ORACLE-AUTHORITY-RECONCILIATION.json).

Across every tier `L0..L4` and both arms (`Official` and `OA10`), `pred_admitted - exact_tp` is strictly invariant:
- `DA-REG (326)`: **`7,100`** (`L0: 13,446 - 6,346` through `L4: 19,587 - 12,487`)
- `Re-DocRED (154)`: **`1,168`** (`L0: 3,056 - 1,888` through `L4: 4,376 - 3,208`)
- `CRAFT Clean (6)`: **`862`** (`L0: 1,284 - 422` through `L4: 1,992 - 1,130`)
- `Clean DA-SELECT (160)`: **`2,030`** (`L0: 4,340 - 2,310` through `L4: 6,368 - 4,338`)
- `Combined (486)`: **`9,130`** (`L0: 17,786 - 8,656` through `L4: 25,955 - 16,825`)
- `Unannotated Pred` (`score_doc_under_tier`): **`138`** on `Re-DocRED` / `Clean DA-SELECT` / `Combined` across `L0..L4`.

**Exact line-referenced proof in `src/consumers/mod.rs`:**
1. **Initialization (`L0` state):** [consumers/mod.rs:1611-1615](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1611-L1615) initializes `disps[i] = c.disposition_for(arm)` for all `i in 0..n`.
2. **Gold-Entity Target Guard (`!c.is_gold_entity` untouched):** Inside `if tier != OracleTier::L0BaselineFrozen` ([consumers/mod.rs:1617](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1617)), the repair loop `for i in 0..n` immediately skips every non-gold candidate at [consumers/mod.rs:1653-1655](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1653-L1655):
   ```rust
   if !c.is_gold_entity {
       continue;
   }
   ```
   Consequently, NO non-gold span (false positives `FP_BACKGROUND`, `FP_EXPANDED_BOUNDARY`, `FP_PARTIAL_BOUNDARY`, unannotated admitted predictions, or true negatives) is ever modified in `L1`, `L2`, `L3`, or `L4`.
3. **Symmetric `+1/+1` or `+0/+0` Admission Delta on Gold Entities:**
   - In `L1`, `L2`, `L3` ([consumers/mod.rs:1656-1664, 1715-1722](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1656-L1664)), only `needs_repair` (`NonEntity | EntityTypeUnknown | EntityOutOfOntology`) can be overwritten, and only to `EntityTyped(best_cls)` when `AccessibleExact`. Because `EntityTypeUnknown.is_admitted_entity() == true` and `EntityOutOfOntology.is_admitted_entity() == true` ([kernel_m2.rs:47-49](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/src/kernel_m2.rs#L47-L49)), repairing `EntityTypeUnknown` or `EntityOutOfOntology` changes `pred_admitted` by `0` and `exact_tp` by `0`. Repairing `NonEntity` flips `is_admitted_entity()` from `false` to `true` on a candidate with `c.is_gold_entity == true`, adding **`+1` to `pred_admitted` AND `+1` to `exact_tp`**.
   - In `L4` ([consumers/mod.rs:1666-1675](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1666-L1675)), every `AccessibleExact` gold entity is assigned `EntityTyped(gt)` or `EntityOutOfOntology` (never `NonEntity`), again adding `+1` to both `pred_admitted` and `exact_tp` for previously `NonEntity` gold spans and `0` to both for already-admitted gold spans.
4. **Counting Identity:** At [consumers/mod.rs:1734-1740](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1734-L1740), `pred_admitted - exact_tp` counts `{ i : disps[i].is_admitted_entity() && !c.is_gold_entity }`, and `unannotated_pred` counts `{ i : disps[i].is_admitted_entity() && !c.is_gold_entity && doc.partially_annotated && !c.overlaps_gold_entity }`. Because line `1653` freezes `disps[i]` for all `!c.is_gold_entity`, both `pred_admitted - exact_tp` and `unannotated_pred = 138` are mathematically constant across `L0..L4`.

---

## 2. B0.2 — Authority Classification & Instrument Anomalies

Every W1/W2 treatment is classified in [ORACLE-AUTHORITY-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/ORACLE-AUTHORITY-RECONCILIATION.json):

| Treatment | Authority Class | Source Location | Uses Gold Target Mask | Uses Gold Clusters/Edges | Uses Gold Class Labels |
|---|---|---|---:|---:|---:|
| `L0_BASELINE_FROZEN_OFFICIAL` | `OPERATIONAL_TARGET_BLIND` | `consumers/mod.rs:1611-1617` | No | No | No |
| `L0_BASELINE_OA10_NO_DEFERRAL` | `OPERATIONAL_TARGET_BLIND` | `consumers/mod.rs:299-307,1611-1617` | No | No | No |
| `OPERATIONAL_ANCHOR_FRONTIER` | `OPERATIONAL_TARGET_BLIND` | `wm01a_rv01_run.rs:872-928` | No | No | No |
| `MINIMUM_WITNESS_L3_CURVE_K0` | `OPERATIONAL_TARGET_BLIND` | `wm01a_rv01_run.rs:948-950` | No | No | No |
| `W1_OUTCOME_AND_ACCESSIBILITY_CENSUS` | `OPERATIONAL_TARGET_BLIND` | `consumers/mod.rs:1248-1300` | No | No | No |
| `L1_ENLARGED_LOCAL_WINDOW` (`W=1,3,5`) | `EVALUATOR_ADDRESSED` | `consumers/mod.rs:1653-1723` | **Yes** (`!c.is_gold_entity`) | **Yes** (`identity_cluster_id`, `doc.relations`) | No (uses operational `orig_disps[wi]`) |
| `L2_CAUSAL_OPERATIONAL_DISCOURSE` | `EVALUATOR_ADDRESSED` | `consumers/mod.rs:1653-1723` | **Yes** | **Yes** (`w.start_byte < c.start_byte`, no `OmniscientWriterGold`) | No |
| `L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE` | `EVALUATOR_ADDRESSED` | `consumers/mod.rs:1653-1723` | **Yes** | **Yes** (bidirectional, excludes `Bridging`) | No |
| `MINIMUM_WITNESS_L3_CURVE_K1..ALL` | `EVALUATOR_ADDRESSED` | `wm01a_rv01_run.rs:982-1037` | **Yes** | **Yes** (`BTreeSet` deduplicated) | No |
| `W1_WITNESS_REACHABILITY_AND_DISTANCE` | `EVALUATOR_ADDRESSED` | `consumers/mod.rs:1342-1444` | **Yes** | **Yes** (includes `Bridging`) | No |
| `L4_PRIVILEGED_GOLD_ORACLE_UPPER_BOUND` | `PRIVILEGED_ORACLE` | `consumers/mod.rs:1666-1675` | **Yes** | **Yes** | **Yes** (`gold_mapped_type`, `is_gold_ooo`) |
| `W1_CUE_FIDELITY_AND_SURFACE_TWINS` | `PRIVILEGED_ORACLE` | `wm01a_rv01_run.rs:774-823` | **Yes** | **Yes** | **Yes** (oracle-stratified diagnostics) |

### Additional Implementation Artifacts Discovered & Verified
1. **Cluster+Edge Double-Counting (`5,493` vs `5,473` on DA-REG; `1,248` vs `1,250` on Re-DocRED):**
   - `score_doc_under_tier` ([consumers/mod.rs:1699-1713](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1699-L1713)) calls `consider_witness` over `cluster_members` and then again over `edge_adj`, voting twice for any witness linked by both a cluster ID and an explicit discourse edge.
   - `compute_k_capped_l3_curve` ([wm01a_rv01_run.rs:997-1025](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/bin/wm01a_rv01_run.rs#L997-L1025)) deduplicates witnesses into `BTreeSet<usize> all_w` before voting.
   - Verified in `ORACLE-AUTHORITY-RECONCILIATION.json`: switching `score_doc_under_tier` `L3` to `BTreeSet` deduplication changes `DA-REG` `joint_tp` from `5,493` (`37.33%`) to **`5,473` (`37.20%`)** and `Re-DocRED` `joint_tp` from `1,248` (`42.44%`) to **`1,250` (`42.51%`)**, matching `k=all` to the exact integer.
2. **`EntityOutOfOntology` Repair Overwrite in `L1..L3`:**
   - [consumers/mod.rs:1660](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1660) includes `EntityOutOfOntology` in `needs_repair`. Preserving `EntityOutOfOntology` (repairing only `NonEntity | EntityTypeUnknown`) changes deduplicated `L3` `DA-REG` from `5,473 / 13,950` (`37.20%`) to `5,447 / 13,877` (`37.11%`) and `Re-DocRED` from `1,250 / 3,127` (`42.51%`) to `1,240 / 3,115` (`42.26%`).
3. **`Bridging` Edge Inclusion (W1) vs Exclusion (W2):**
   - `W1` includes `Bridging` edges ([consumers/mod.rs:1313](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1313)); `W2` and `compute_k_capped_l3_curve` exclude `Bridging` ([consumers/mod.rs:1632-1637](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1632-L1637)). Adding `Bridging` to deduplicated `L3` on `DA-REG` shifts `exact_tp` `8,439 -> 8,454` (`+15`) and `joint_tp` `5,473 -> 5,476` (`+3`).
4. **Verified-Only Precision Denominator Bug on Partial Re-DocRED (`138` vs `131` vs `102`):**
   - `W1` `outcome_census`: `UNANNOTATED_UNKNOWN_STATUS = 131` (excludes `7` admitted spans overlapping non-entity `gold_obs` rows).
   - `W2` `score_doc_under_tier` ([consumers/mod.rs:1738-1740](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1738-L1740)): `unannotated_pred = 138` (counts all `is_admitted_entity() && !is_gold_entity && partially_annotated && !overlaps_gold_entity`, including those `7` non-entity `gold_obs` rows AND **`36`** non-typed `EntityOutOfOntology`/`EntityTypeUnknown` predictions under Official, or `23` under OA10).
   - `summarize_counts` ([consumers/mod.rs:1778-1780](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L1778-L1780)) subtracts `138` from `pred_typed` (`2,713 - 138 = 2,575 -> 39.46%`), whereas `operational_anchor_frontier` ([wm01a_rv01_run.rs:902](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/bin/wm01a_rv01_run.rs#L902)) correctly subtracts only the `102` unannotated `EntityTyped` predictions (`2,713 - 102 = 2,611 -> 38.91%`).

---

## 3. B0.3 — Single-Witness Curve (`k=1`) & Denominator Reconciliation

Receipt: [WITNESS-CURVE-DENOMINATOR-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/WITNESS-CURVE-DENOMINATOR-RECEIPT.json).

| Stratum (`Official`) | `k=0` (`L0`) TP / F1 | `k<=1` TP / F1 | `k=all` (Dedup) TP / F1 | Main `L3` (W2) TP / F1 | `k=1` vs `k=all` (F1 / TP) | `k=1` vs Main `L3` (F1 / TP) |
|---|---:|---:|---:|---:|---:|---:|
| **`DA-REG` (`326`)** | 3,932 / 28.8916% | 5,403 / 36.7201% | 5,473 / 37.1959% | 5,493 / 37.3318% | **94.27%** (`7.8285/8.3043 pp`) / **95.46%** (`1,471/1,541`) | **92.75%** (`7.8285/8.4402 pp`) / **94.23%** (`1,471/1,561`) |
| **`Re-DocRED` (`154`)** | 1,016 / 37.1685% | 1,243 / 42.2717% | 1,250 / 42.5098% | 1,248 / 42.4418% | **95.54%** (`5.1033/5.3413 pp`) / **97.01%** (`227/234`) | **96.78%** (`5.1033/5.2733 pp`) / **97.84%** (`227/232`) |
| **`DA-SELECT` (`160`)** | 1,016 / 34.6049% | 1,243 / 39.3853% | 1,250 / 39.6071% | 1,248 / 39.5437% | **95.57%** (`4.7804/5.0022 pp`) / **97.01%** (`227/234`) | **96.79%** (`4.7804/4.9388 pp`) / **97.84%** (`227/232`) |
| **`Combined` (`486`)** | 4,948 / 29.9054% | 6,646 / 37.1908% | 6,723 / 37.6217% | 6,741 / 37.7224% | **94.42%** (`7.2854/7.7163 pp`) / **95.66%** (`1,698/1,775`) | **93.20%** (`7.2854/7.8170 pp`) / **94.70%** (`1,698/1,793`) |

**Handoff Errata Reconciled (Preserving Original Numbers):**
1. The handoff ([WM01A-W1-W2-SCIENTIFIC-HANDOFF.md:99,121](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/reports/WM01A-W1-W2-SCIENTIFIC-HANDOFF.md#L99)) reported `95.5% (DA-REG: +7.83 of +8.20 pp)` and `97.0% (Re-DocRED: +5.10 of +5.34 pp)`:
   - **`95.5%`** (`95.46%`, `1,471 / 1,541`) and **`97.0%`** (`97.01%`, `227 / 234`) are the **Joint TP** retention ratios against `k=all`, whereas the **Joint F1** retention ratios against `k=all` are **`94.27%`** (`~94.2%–94.3%`) on `DA-REG` and **`95.54%`** (`95.5%`) on `Re-DocRED`.
   - The `DA-REG` `k=all` F1 gain is `+8.3043 pp` (`37.1959% - 28.8916%`), not `+8.20 pp`.
   - Against **main W2 `L3`** (`5,493` DA-REG / `1,248` Re-DocRED), the `k=1` Joint F1 retention is **`92.75%`** (`~92.8%`, `DA-REG`) and **`96.78%`** (`~96.8%`, `Re-DocRED`).
2. **Handoff Line 114 Arithmetic Note:** For `DA-REG` `surface_match_counts` (`129` `CASE_VARIANT` + `2,370` `DISTINCT_ALIAS` + `28` `PRONOMINAL_OR_NOMINAL` + `2,253` `EXACT_SURFACE` = `4,780`), the non-exact-surface sum is **`2,527 / 4,780` (`52.87%`)**, not `2,541 / 4,780` (`53.2%`).

---

## 4. B0.4 — Occurrence Census & Accessible Failure Opportunity Reconciliation

Receipt: [OCCURRENCE-CENSUS-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/OCCURRENCE-CENSUS-RECONCILIATION.json).

### 4.1 `DA-REG` `200,783` Evaluated P6 Candidate Spans vs `233,081` W1 TN Count
`Wm01aConsumer::bind_document` ([consumers/mod.rs:692-698](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/consumers/mod.rs#L692-L698)) forms `all_spans` as the **union** of P6 evaluated diagnostic spans and all evaluator `gold_observations` (including non-entity / out-of-task spans such as unannotated nominals/pronouns in GUM):
- **`P6_UNION_B02` evaluated spans:** **`200,783`** = `12,487` `is_gold_entity` + `21,855` gold non-entity `obs` + `166,441` no-gold spans.
  - Of `200,783`: `13,446` admitted (`6,346` gold entities [`3,932 + 245 + 1,865 + 127 + 177`] + `7,100` FP [`6,647` no-gold + `453` non-entity gold obs]), leaving `187,337` rejected (`6,141` `FN_BELOW_TAU_EXIST + FN_BC1_PRUNED` + **`181,196`** rejected non-gold P6 spans [`159,794` no-gold + `21,402` non-entity gold obs]).
- **Gold-only unproposed spans (`diag == None`):** **`59,815`** = `7,930` `FN_UNPROPOSED` gold entities + **`51,885`** unproposed non-entity `gold_observations`.
- **Total bound `all_spans`:** `200,783 + 59,815 =` **`260,598`**.
- **Exact `TN_OUT_OF_TASK_OR_NON_ENTITY` (`233,081`):**
  `159,794` (rejected P6, no gold) `+ 21,402` (rejected P6, non-entity gold obs) `+ 51,885` (unproposed non-entity gold obs) `=` **`233,081`**.

### 4.2 Accessible Witnessed Failure Opportunities (`5,552 - 1,715 = 3,837 / 11,241 = 34.13%`)
Across `Combined (486)` under `OfficialDeferralOn`:
- **Total `ACCESSIBLE_EXACT` gold entities:** `16,825` = `5,584` exact hits (`4,948` `HIT_EXACT_TYPED` + `636` `HIT_EXACT_OOO`) + **`11,241` accessible failure opportunities** (`8,070` `FN_BELOW_TAU_EXIST` + `2,670` `MIS_TYPED` + `210` `MISROUTED_TO_OOO` + `192` `DEFERRED_UNKNOWN` + `99` `FN_BC1_PRUNED`).
- **W1 Operational-Witnessed Failure Opportunities (with `Bridging`):** **`5,552`** total (`1,852` contradictory + `1,287` W3 + `1,844` long-range + `569` same-sentence). Subtracting **`1,715`** witnessed `FN_UNPROPOSED` (`501 + 312 + 640 + 262`) yields **`3,837` accessible witnessed failure opportunities** = `3,837 / 11,241 =` **`34.134%`** (`~34.1%`).
- **W2 Repair-Eligible Decomposition (without `Bridging`):** Removing `Bridging` reduces `3,837` to **`3,818`**. Excluding `MIS_TYPED` (`1,202` witnessed in W1, untouched by W2 `needs_repair`) leaves **`8,571`** accessible `needs_repair` opportunities (`NonEntity | EntityTypeUnknown | EntityOutOfOntology`), of which **`2,619`** (`30.56%`) have an operational witness in W2 (`2,180` DA-REG + `414` Re-DocRED + `25` CRAFT).

---

## 5. B0.5 — Repaired Controlled Identifiability Findings (`DVRVGEN2`)

Receipt: [CONTROLLED-FEATURE-TWIN-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/CONTROLLED-FEATURE-TWIN-RECEIPT.json).

Using `DiagnosticAllHeads` on `DVRVGEN2`, we extracted exact native `(key_u64, fid_u32, val_f32)` sequences (`phi_base`, `phi_RF3`, `phi_RF1`) for all `245,935` evaluated P6 spans:
1. **`WM-01A` Surface-Twin Proxy Re-verified (`90` / `78`):** `90` all-gold `K=4` surface-twin groups (`745` occs) restrict to `78` `ACCESSIBLE_EXACT` `K=4` surface-twin groups (`544` occs). **`0` of those `78` groups** contain any pair with identical `phi_base` or full `(phi_base, phi_RF3, phi_RF1)`; `69` share `C0` (`C0_SHAPE + C0_SURFACE`), and `74` exhibit local failure occurrences (`327` occs, `146` with remote operational witnesses).
2. **True Native Feature-Byte Identifiability Across All `245,935` P6 Spans:**
   - `C0` (`C0_SHAPE + C0_SURFACE`) identical, `K=4` ambiguous: `130` groups (`12,513` occs).
   - **`phi_base` byte-identical, `K=4` ambiguous:** **`1` group** (`2` occs: `Resting place` [`PLACE`] vs `Alma mater` [`ORG`] in `GUM_bio_moreau` s0; both `phi_base` [`120` entries] and `phi_RF3` [`4` entries] are byte-identical with `q = 0.0121514698`, distinguished only by `phi_RF1`).
   - **`(phi_base, phi_RF1)` typing-head byte-identical, `K=4` ambiguous:** **`0` groups**.
   - **Full `(phi_base, phi_RF3, phi_RF1)` byte-identical (`K=4` or `entity vs non-entity`, sequence or canonical bag):** **`0` groups**.
   - **Admission-head `(phi_base, phi_RF3)` byte-identical, `entity vs non-entity` ambiguous:** **`6` groups (`18` occs; `1` `K=4` ambiguous group)** — e.g., `France` (`PLACE`, `has_remote_op_witness = true`) vs `Occupation` (`NON_ENTITY`) in `GUM_bio_moreau` s0 share byte-identical `phi_base` (`120` entries) and `phi_RF3` (`4` entries) and identical `q = 0.0367203700`.
   - **`phi_base`-only byte-identical, `entity vs non-entity` ambiguous:** **`64` groups (`194` occs)**.
