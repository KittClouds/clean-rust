# GENESIS-GEN · GEN-02 Phase 2 Comparative Discovery Report

**Disposition:** `GEN_02_PHASE_2_COMPARATIVE_DISCOVERY_COMPLETE_READY_FOR_DUAL_SCIENTIST_REVIEW`  
**Policy Lock Executed:** [GEN_02_DISCOVERY_POLICY_LOCK_V02.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/GEN_02_DISCOVERY_POLICY_LOCK_V02.json)  
**Canonical QPS Substrate (Unmodified):** `4daf48d04c9930255f2df05139f97343cc0c0f04`  
**Prospective / Tier-2 (`G-F`) Consumed:** `false` (strictly untouched; no automatic promotion)  
**Machine-Readable Artifacts:**
- Discovery Report JSON: [gen02_phase2_discovery_report_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/results/gen02_phase2_discovery_report_v01.json) (`82,411` B)
- Full Transition Ledger JSON: [gen02_phase2_transition_ledger_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/results/gen02_phase2_transition_ledger_v01.json) (`1,461,444` B, `837` candidate evaluations / compatibility records)
- Execution Receipt JSON: [gen02_phase2_execution_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/results/gen02_phase2_execution_receipt_v01.json)

---

## 1. Selection-Time Information Containment & `36`-vs-`40` Reconciliation

1. **Pre-Round-1 Containment Failure-Injection Verification:** `12/12 PASSED` via `verify_split_containment_before_round_1`:
   - `diagnostic_ge_v02` (`G-E`, `144` queries, `18` families, `20` sensitivity pairs) rejected at packet validation and metric auditing across ALL arms (`OPT-DEV-ORD`, `OPT-DEV-POOLED`, `OPT-GEN`).
   - `transfer_dev_v02` (`TX`, `144` queries, `18` families, `20` sensitivity pairs) rejected from `OPT-DEV-ORD` (`128` `ORD` queries / `16` families ONLY + common non-selection controls `sentinels_v02` and `diag_unobservable_v02`).
   - `NotApplicableInArmScope` strictly distinguished from `Missing` (fail-closed `MISSING_REQUIRED_METRIC` vs `SCOPE_VIOLATION_UNEXPECTED_NA`).
   - Pure `TX`-only `A0_INCUMBENT` `G4` `slot_foil_rate` measured as `0.2149` (floor `<= 0.2649`) directly on `transfer_dev_v02`, eliminating Preflight's cross-split (`0.1526`) `G-E` blend from `TX` ancestor gating.
2. **Root-Cause Reconciliation of `36`-vs-`40` Sensitivity-Pair Count:**
   - `gen_02_preflight` previously reported `structural_sensitivity_pairs_tx_ge = 36` due to a query-ID suffix heuristic (`_a` / `_ab`), omitting `4` `true_bag_identical` `negation_scope` pairs whose IDs do not end in `_a` / `_ab`.
   - Exact counting by unique `pair_group_id` yields: **`0`** pairs in `ordinary_dev_v02`, **`20` pairs (`40` queries)** in `transfer_dev_v02` (`4` each across adjacent, non-adjacent, clause-conditional, negation-scope, passive-voice), and **`20` pairs (`40` queries)** in `diagnostic_ge_v02` (`40` pairs / `80` queries across `TX + G-E`).
   - `validate_selection_packets` enforces `tx_sens_pairs.len() == 20` on every `OPT-DEV-POOLED` and `OPT-GEN` evaluation.

---

## 2. Primary Bracket: `NAKED_LEXICAL_POS` (Metadata-Free Discovery)

*Only the `12` metadata-free candidate forms (`M00`, `M01.1`, `M01.2`, `M01.3`, `M02.1`, `M02.2`, `M03.1`, `M04.1`, `M04.2`, `M05.1`, `M05.2`, `M06.2`) were proposed; `M06.1` was excluded.*

| Arm | Rounds Accepted | Frozen Terminal Descendant | Active DoF | Dev `J` | Dev `E_macro` | Dev `CVaR 0.20` | `e2e p95` (us) | `ORD / TX` `IndexBytes` | Stop Reason |
|---|---:|---|---:|---:|---:|---:|---:|---:|---|
| **`OPT-DEV-ORD`** | `0` | `M00_IDENTITY_INCUMBENT` | `0` | `0.8831` | `0.8831` | `0.8111` | `26.60` | `264,380` / `N/A` | Early stop `R1` (`best dJ = -0.0040 < 0.005`) |
| **`OPT-DEV-POOLED`** | `3` | `M01.3(l=0.25,a=0.25,b=0.25)+M04.1(q=0.85)+M06.2(f=0.10)` | `6` | `0.7768` | `0.8158` | `0.4755` | `85.30` | `310,533 (1.17x)` / `1,066,740 (1.62x)` | Early stop `R4` (`best dJ = 0.0000`) |
| **`OPT-GEN`** | `3` | `M01.3(l=0.25,a=0.10,b=0.25)+M04.1(q=0.85)+M06.2(f=0.10)` | `6` | `0.6607` | `0.8158` | `0.4755` | `87.90` | `310,533 (1.17x)` / `1,066,740 (1.62x)` | Early stop `R4` (`best dJ = 0.0000`) |

### Round-by-Round Lineages (`NAKED_LEXICAL_POS`)
- **`OPT-DEV-ORD`:** Incumbent already achieves `comp = 1.0000`, `ndcg10 = 0.9617` across all `16` ordinary families (`43` proposals in `R1`, `32` eligible; `M01.2` and `M02.1` fail `SEM_G5_LEN_FOIL_SPIKE: 0.8889 > 0.8000`; `M05.2`, `M04.2`, `M03.1` yield zero ordinary gain minus `P_cost`). Terminates cleanly via `M00_IDENTITY_INCUMBENT`.
- **`OPT-DEV-POOLED`:**
  1. `R1`: `+ M04.1(q=0.85)` (`J = 0.6811 -> 0.7408`, `dJ = +0.059664`, `additive`).
  2. `R2`: `+ M06.2(f=0.10)` (`J = 0.7618`, `dJ = +0.020974`, `additive`).
  3. `R3`: `+ M01.3(l=0.25,a=0.25,b=0.25)` (`J = 0.7768`, `dJ = +0.015032`, **`super_additive`** — `M01.2` alone is disqualified on `G5_LEN` `0.8889 > 0.8000` and `M01.1` alone hurts `-0.0204`, whereas composed `M01.3` clears `G5_LEN <= 0.8000`).
  4. `R4`: `M03.1(tw=1.25,da=0.50)` (`super_additive`, `dJ = -0.003301 < 0.005`), `M04.2` (`dJ = -0.0040`), `M02.1` (`dJ = -0.0024`), `M05.2` disqualified (`99.30 us > 88.80 us`, `dJ = -0.000331`). Retains parent.
- **`OPT-GEN`:**
  1. `R1`: `+ M04.1(q=0.85)` (`J = 0.4235 -> 0.5332`, `dJ = +0.109645`, `additive`).
  2. `R2`: `+ M06.2(f=0.10)` (`J = 0.5958`, `dJ = +0.062636`, `additive`).
  3. `R3`: `+ M01.3(l=0.25,a=0.10,b=0.25)` (`J = 0.6607`, `dJ = +0.064862`, **`super_additive`**).
  4. `R4`: Crucial policy contrast observed — **`M05.2(w=6,b=0.85)` achieved positive objective improvement `dJ = +0.007805 >= 0.005` under `OPT-GEN`** (unlike `-0.000331` in `OPT-DEV-POOLED`) thanks to `CVaR 0.20` tail + `P_gap` sensitivity valuation, **but was disqualified by the locked end-to-end latency ceiling (`102.60 us > 88.80 us`)** on top of `M01.3+M04.1+M06.2` (`87.90 us`). `M03.1(tw=1.25,da=0.50)` was eligible with **`super_additive`** interaction (`dJ = -0.001814`), short of `0.005` because `G5_FLOOD` is absent in `DEV`. Retains parent.

### Post-Freeze Unseen `diagnostic_ge_v02` (`144q`, `18` fams, `20` pairs) — Primary Bracket

*Evaluated strictly AFTER terminal freezing with zero feedback into discovery trajectories (`100%` `DenseIndex`-vs-`Gen02Index` parity, `0` warm alloc growth, deterministic `ge_det_blake3`).*

| Terminal Arm (`NAKED_LEXICAL_POS`) | `G-E` `comp` | `G-E` `nDCG@10` | `G-E` `MRR@10` | `G-E` `stale_excl` | `G-E` `E_macro` | `G-E` `CVaR 0.20` | `G2 Passive` | `G5_FLOOD` | `GE IndexBytes` | `GE e2e p95` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`OPT-DEV-ORD`** (`M00`) | `0.5556` | `0.6610` | `0.6708` | `0.7222` | `0.5733` | `0.0450` | `0.0000` | `0.0000` | `1,118,175 (0.998x)` | `24.30 us` |
| **`OPT-DEV-POOLED`** (`M01.3+M04.1+M06.2`) | **`0.9375`** | **`0.9020`** | **`0.9722`** | **`0.8889`** | **`0.8822`** | **`0.6566`** | `0.0000` | `0.0000` | `2,108,982 (1.882x)` | `63.80 us` |
| **`OPT-GEN`** (`M01.3+M04.1+M06.2`) | **`0.9375`** | **`0.9020`** | **`0.9722`** | **`0.8889`** | **`0.8822`** | **`0.6566`** | `0.0000` | `0.0000` | `2,108,982 (1.882x)` | `68.20 us` |

---

## 3. Secondary Bracket: `OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META` (Isolated)

*Contains `M06.1` (requires passage validity/revision metadata `validity_from_ms`, `validity_to_ms`, `revision_group`), mutually exclusive with `M06.2`. Evaluated purely as a separate information-matched comparison and NOT ranked as a peer of metadata-free `NAKED_LEXICAL_POS`.*

| Arm | Rounds | Frozen Terminal Descendant | DoF | Dev `E_macro` | Dev `CVaR` | `G-E comp` | `G-E stale_excl` | `G-E E_macro` | `G-E CVaR 0.20` | `GE IndexBytes` |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`OPT-DEV-ORD+META`** | `1` | `M06.1(HardFilter)` | `2` | `0.9162` | `0.8441` | `0.5556` | `1.0000` | `0.6336` | `0.1607` | `1,137,519 (1.015x)` |
| **`OPT-DEV-POOLED+META`** | `3` | `M01.3(0.25,0.25,0.50)+M04.1(0.85)+M06.1(HardFilter)` | `7` | `0.8470` | `0.4755` | **`0.9375`** | **`1.0000`** | **`0.9018`** | **`0.6735`** | `2,128,326 (1.899x)` |
| **`OPT-GEN+META`** | `3` | `M01.3(0.25,0.25,0.25)+M04.1(0.85)+M06.1(HardFilter)` | `7` | `0.8470` | `0.4755` | **`0.9375`** | **`1.0000`** | **`0.9018`** | **`0.6735`** | `2,128,326 (1.899x)` |

---

## 4. Foil / Non-Foil / Packed Item Telemetry (`G-E` & Selection Splits)

*All metrics strictly satisfy `foils_packed_total + non_foils_packed_total == packed_items_total` without modifying any frozen selection metric.*

| Trajectory | Scope / Slice | `n_queries` | `foils_packed` | `non_foils_packed` | `packed_items` | `slot_foil_rate` (macro / micro) | `any_foil_pack_rate` |
|---|---|---:|---:|---:|---:|---:|---:|
| `OPT-DEV-ORD` (`M00`) | `ORD` (dev) | `128` | `392` | `2,156` | `2,548` | `0.1941` / `0.1538` | `0.9844` |
| `OPT-DEV-POOLED` / `OPT-GEN` | `ORD` (dev) | `128` | `416` | `2,168` | `2,584` | `0.2004` / `0.1610` | `1.0000` |
| `OPT-DEV-POOLED` / `OPT-GEN` | `TX` (dev) | `144` | `194` | `1,777` | `1,971` | `0.0989` / `0.0984` | `0.5694` |
| `OPT-DEV-POOLED` / `OPT-GEN` | `G5_LEN` (dev `ORD`) | `16` | `128` | `32` | `160` | `0.8000` / `0.8000` | `1.0000` |
| **`OPT-DEV-ORD` (`M00`)** | **`G-E` (post-freeze)** | **`144`** | **`168`** | **`1,456`** | **`1,624`** | **`0.1598` / `0.1034`** | **`0.7917`** |
| **`OPT-DEV-POOLED` / `OPT-GEN`** | **`G-E` (post-freeze)** | **`144`** | **`118`** | **`1,514`** | **`1,632`** | **`0.0689` / `0.0723`** | **`0.4583`** |
| **`OPT-DEV-ORD+META`** | **`G-E` (post-freeze)** | **`144`** | `120` | `1,312` | `1,432` | `0.1447` / `0.0838` | `0.5139` |
| **`OPT-DEV-POOLED+META` / `OPT-GEN+META`** | **`G-E` (post-freeze)** | **`144`** | **`94`** | **`1,346`** | **`1,440`** | **`0.0608` / `0.0653`** | **`0.3472`** |

---

## 5. Scientific Conclusions, Empirical Gaps & Ledger Distribution

Across **`837`** logged transition evaluations (`13` accepted moves, `521` eligible candidates, `260` disqualified, `43` incompatible/no-op; composition taxonomy: `330` antagonistic, `200` null_standalone, `207` additive, `65` super_additive, `35` redundant):

1. **Exposure to Diverse Transfer Challenges Drives Generalization:** `OPT-DEV-ORD` (blinded to `TX`) immediately stalled at Round 1 on `M00_IDENTITY_INCUMBENT`, transferring poorly to unseen `G-E` (`comp = 0.5556`, `CVaR 0.20 = 0.0450`). Including `TX` (`OPT-DEV-POOLED` & `OPT-GEN`) discovered `M01.3 + M04.1 + M06.2`, lifting `G-E` completeness by **`+0.3819`** (`0.5556 -> 0.9375`) and `CVaR 0.20` by **`+0.6116`** (`0.0450 -> 0.6566`).
2. **Genuine Super-Additive Composition Verified:** Neither `M01.1` (`dJ = -0.0204`) nor `M01.2` (`SEM_G5_LEN_FOIL_SPIKE` `0.8889 > 0.8000` disqualified) succeeded alone, yet `M01.3` cleared the foil guard (`0.8000`) and unlocked multi-passage completeness on unseen cleanroom `G2_MULTI` and `G4`.
3. **Honest Null Separation Between `OPT-GEN` and `OPT-DEV-POOLED` Terminal Endpoints (+ Concrete Mechanisms Found):** Under `GEN-02-DISCOVERY-POLICY-LOCK-V02`, `OPT-GEN` and `OPT-DEV-POOLED` converged to the same 3-operator family in both brackets (`G-E` `0.9375`, `E_macro = 0.8822` / `+META 0.9018`). Two specific empirical causes blocked further separation:
   - **`M05.2` Latency-Ceiling Bottleneck (`G2_PASSIVE = 0.0000`):** `OPT-GEN` uniquely valued `M05.2` at **`dJ = +0.007805` (`> 0.005`)** while `OPT-DEV-POOLED` scored `-0.000331`, but composing `M05.2` onto `M01.3+M04.1+M06.2` pushed end-to-end `p95` from `87.90 us` to **`102.60 us > 88.80 us`**.
   - **Unseen `G5_FLOOD = 0.0000` Gap:** `M03.1(tw=1.25, da=0.50)` showed **`super_additive`** Round-4 behavior (`dJ = -0.001814` in `OPT-GEN`) but did not clear `0.005` because `G5_FLOOD` is excluded from dev selection splits.
4. **Inert Composition Operators:** `M02.2`, `M04.2`, and `M05.1` remained null or antagonistic across all tested parent compositions in this Phase 2 lattice.

**No Promotion:** Prospective qualification / Tier-2 `G-F` remains untouched (`prospective_consumed: false`). This Phase 2 artifact pack awaits Dual-Scientist Review before any prospective authorization.
