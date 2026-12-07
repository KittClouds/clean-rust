# DV-WM-01A · W0.4–W2 Scientific Handoff (`DV-RV-01` Deterministic Rendezvous Continuation)

- **Campaign:** `discovery-virus-wm-01a-discourse-anatomy-v01` bound into `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`
- **Parent Hold Run Key:** `research:run:discovery-virus-wm-01a-discourse-anatomy:wm-01a-w0-hold-v01:a001` (`FOUNDATION_RENDEZVOUS_HOLD`)
- **Current Disposition:** `W0_REVALIDATED__W1_W2_EXECUTED__STOPPED_BEFORE_PHASE_B`
- **Qualification:** `HOLD` (`authority_status: proposed`, zero `DA-FRESH` access, stopped cleanly BEFORE Phase B / learning `WM-01B`)
- **Primary Instrument:** `src/bin/wm01a_rv01_run.rs` (`GenerationLifecycleManager`, `DiagnosticAllHeads`, `ExactFrontendWorkspace`, `Wm01aConsumer`)

---

## 1. W0.1–W0.5 Revalidation & W0.4 Generation Binding (`WA-G1..WA-G5 PASS`)

1. **W0.4 Recognition Generation Bound (`WA-G1` Cleared, Zero Silent Waiver):**
   - Validated, materialized, verified (`HashMapScalarRefVerifier` / `REF_HASHMAP_SCALAR_F64_PROBE_V1`, `max_q_diff = 0.0`, `decision_diffs = 0`), and activated `DV7CAP01:4c5ae2d2d9e1cd5f` (`DV7-FROZEN-GENERATION.dv7cap`, `877,512 B`, SHA-256 `4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a`, `15,343 Base + 10,465 RF3 + 9,315 RF1 = 35,123` keys, `tau_exist = 0.24`, `tau_u = 0.50`, `tau_defer = 0.40`, `use_deferral = true`).
   - Verified sibling `DVEKGEN1:875f8916534eafac` (`frozen_gen_k3_v1.bin`, SHA-256 `875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277`, `15,343` Base keys) and atomically restored `DV7CAP01` via `GenerationLifecycleManager`.
   - Verified bit-exact parity between `DiagnosticAllHeads` (`DeferralOn` & `DeferralOffOa10`) and `diagnose_document_with_capsule` (`0` diffs), and verified `0` `EntityTypeUnknown` emissions under `OA10`.
   - Evidence: [WM01A-GENERATION-BINDING.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/receipts/WM01A-GENERATION-BINDING.json).

2. **Strict Data Firewalls & Cross-Bank Quarantine (`WA-G2`–`WA-G5` Revalidated):**
   - **Zero `DA-FRESH` Access:** `0` `*fresh*` files opened or inspected (`assert_no_fresh_path` enforced on every read/write).
   - **`DA-REG` (`326` eligible / `327` raw):** `226` GUM + `100` LitBank (`200,783` candidate spans evaluated; `GUM_court_mental` excluded).
   - **`DA-SELECT` (`160` strictly clean / `164` LA-02 canonical):** `Wm01aConsumer` with `StrictCrossBankComponentQuarantine` quarantined and rejected the `4` `dv2:comp:0005/0011`-tainted CRAFT docs (`atlas:document:craft-v5:15040800`, `16110338`, `16579849`, `17022820`), retaining `154` Re-DocRED + `6` CRAFT (`45,152` candidate spans evaluated).
   - **CRAFT Semantic Separation (`0` `K=4` NE Positives):** Across the `6` clean CRAFT articles, `0` observations had `type_supervision_available = true` or `mapped_type != None`; separated into `BIOMEDICAL_OOO_CONCEPT = 2,147`, `GROUNDED_NOMINAL_CONCEPT = 824`, and `COREFERENCE_ONLY = 3,730`.
   - **`SciER` / `Re2` `M1_LLM_ASSISTED` Firewall:** `0` `SciER` documents admitted; all **`1,285` `Re2` `M1_LLM_ASSISTED` edges** ingested from `DV-BANKV2-00` overlay were caught and stripped by `Wm01aConsumer::bind_document`.
   - Evidence: [WM01A-RESUMPTION-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/receipts/WM01A-RESUMPTION-RECEIPT.json).

---

## 2. W1 · Discourse Opportunity Atlas (`OfficialDeferralOn` vs `OA10`)

Full machine-readable bundle: [WM01A-W1-DISCOURSE-OPPORTUNITY-ATLAS.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/receipts/WM01A-W1-DISCOURSE-OPPORTUNITY-ATLAS.json).

### 2.1 Accessibility Ceiling & Frozen Recognition Residuals
| Stratum | Docs | Gold Entities (Typed / OOO) | `ACCESSIBLE_EXACT` | Top Structural Blockers | `HIT_EXACT_TYPED` (Off / OA10) | `DEFERRED_UNKNOWN` (Off -> OA10) | `MIS_TYPED` (Off -> OA10) | `FN_BELOW_TAU_EXIST` | `FN_UNPROPOSED` | `FN_BC1_PRUNED` |
|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|
| **DA-REG (`GUM`+`LitBank`)** | 326 | 20,417 (15,478 / 4,939) | 12,487 (61.16%) | StartMissing 2,620; Len>6 2,509; RepNotProp 820; SentGeom 689 | 3,932 / 3,975 | 127 -> 0 | 1,865 -> 1,949 | 6,061 | 7,930 | 80 (32 nested) |
| **DA-SELECT Re-DocRED** | 154 | 3,371 (2,754 / 617) | 3,208 (95.16%) | CompatRej 57; SentGeom 29; StartMissing 23; Len>6 21 | 1,016 / 1,029 | 63 -> 0 | 752 -> 802 | 1,301 | 163 | 19 (0 nested) |
| **DA-SELECT CRAFT Clean** | 6 | 2,971 (0 / 2,971) | 1,130 (38.03%) | RepNotProp 627; StartMissing 594; TokMismatch 339; EndMissing 173 | 0 / 0 (`HIT_OOO`: 367) | 2 -> 0 | 53 -> 55 | 708 | 1,841 | 0 |
| **Combined (`486` docs)** | 486 | 26,759 (18,232 / 8,527) | 16,825 (62.88%) | StartMissing 3,237; Len>6 2,530; RepNotProp 1,460; EndMissing 802 | 4,948 / 5,004 | 192 -> 0 | 2,670 -> 2,806 | 8,070 | 9,934 | 99 (32 nested) |

**Key W1 Findings:**
1. **Official Deferral vs `OA10`:** Disabling ambiguity deferral (`OA10`) converts the `192` `DEFERRED_UNKNOWN` occurrences into `+56` `HIT_EXACT_TYPED` (`29.2%`) and `+136` `MIS_TYPED` (`70.8%`), slightly lowering `JointF1` on both `DA-REG` (`28.89% -> 28.80%`) and `Re-DocRED` (`37.17% -> 36.50%`). Deferral is empirically net-protective.
2. **Long-Range & Cross-Paragraph Opportunity (`WA-H01`, `WA-H02`, `WA-H04`):** Under `OfficialDeferralOn` across all `486` docs (`21,175` target failure opportunities), `5,552` (`26.2%`) have at least one operational `EntityTyped` discourse witness:
   - `OPERATIONAL_WITNESS_SAME_SENTENCE`: `569` (`464` DA-REG, `102` Re-DocRED, `3` CRAFT)
   - `OPERATIONAL_WITNESS_ENLARGED_WINDOW_W3`: `1,287` (`956` DA-REG, `331` Re-DocRED, `0` CRAFT)
   - **`OPERATIONAL_WITNESS_LONG_RANGE` (`>3` sents)**: **`1,844`** (`1,665` DA-REG, `158` Re-DocRED, `21` CRAFT)
   - **`CONTRADICTORY_OPERATIONAL_WITNESS`**: **`1,852`** (`1,695` DA-REG, `144` Re-DocRED, `13` CRAFT)
   - `POTENTIAL_GOLD_WITNESS_ONLY`: `6,767` (cluster/edge partners exist, but none are operationally typed)
   - `NO_WITNESS`: `8,856`.
   - Distance & Surface: On `DA-REG`, **`3,262` (`68.2%`)** of resolved operational witnesses are **cross-paragraph (`p >= 1`)** (`LitBank`: `1,227/1,318 = 93.1%`; `GUM`: `2,035/3,462 = 58.8%`), and `DISTINCT_ALIAS` (`2,370`) exceeds `EXACT_SURFACE` (`2,253`). On `Re-DocRED`, `735/735` (`100%`) are `p0_same_paragraph` (reconstructed sentence geometry) and `EXACT_SURFACE` (`522`) dominates `DISTINCT_ALIAS` (`208`).
3. **Negative & Contradictory Witness Cues (`WA-H06`):** Among `is_gold_typed` opportunities that have operational witnesses, majority-vote operational witness agreement with the true gold `K=4` class is:
   - Combined (`486` docs): `3,186` correct vs **`1,390` wrong-type** (`28.3%` of witnessed cues) + `336` tied (`no_op_witness = 8,372`).
   - `Re-DocRED` (`154` docs): `310` correct vs **`264` wrong-type** (`43.1%` of witnessed cues) + `39` tied (`no_op_witness = 1,125`).
   - Contradictory operational clusters: `467` total (`357` DA-REG, `106` Re-DocRED, `4` CRAFT) under Official (`490` under OA10).
4. **Controlled Twins (`WA-H07`):** Across `486` docs, `171` lowercase surface groups (`1,208` occurrences, `807` with remote gold witness) exhibit cross-label ambiguity; restricting to `>=2` distinct `K=4` entity types yields **`90` surface groups (`745` occurrences, `493` with remote gold witness, `349` with remote operational witness)**.

---

## 3. W2 · Oracle Information Sufficiency & Grouped Component Bootstrap (`B=2000`, `2.0 pp` Precommitment)

Full machine-readable bundle: [WM01A-W2-ORACLE-SUFFICIENCY.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/receipts/WM01A-W2-ORACLE-SUFFICIENCY.json).

### 3.1 `DA-REG` (`326` Docs, `326` Independent Components — Exhaustive Grounded Evaluation)
| Policy Arm | Tier | Exact TP | Joint TP | Pred Adm | Pred Typ | Exact F1 | Joint P | Joint R | Joint F1 | ΔJointF1 vs `L1` (`95% CI`) | `P(>=2pp)` / Exceeds `2pp` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| **Official** | `L0_BASELINE_FROZEN` | 6,346 | 3,932 | 13,446 | 11,741 | 37.48% | 33.49% | 25.40% | 28.89% | — | — |
| **Official** | `L1_ENLARGED_LOCAL_WINDOW` (`W=3`) | 7,385 | 4,639 | 14,485 | 12,828 | 42.32% | 36.16% | 29.97% | 32.78% | ref | ref |
| **Official** | `L2_CAUSAL_OPERATIONAL_DISCOURSE` | 7,710 | 4,973 | 14,810 | 13,168 | 43.77% | 37.77% | 32.13% | 34.72% | `+1.94 pp [+1.43, +2.48]` | `0.399` / `false` |
| **Official** | `L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE` | 8,439 | 5,493 | 15,539 | 13,950 | 46.94% | 39.38% | 35.49% | 37.33% | **`+4.55 pp [+3.99, +5.10]`** | **`1.000` / `true`** |
| **Official** | `L4_PRIVILEGED_GOLD_ORACLE_UPPER_BOUND` | 12,487 | 10,292 | 19,587 | 16,236 | 62.43% | 63.39% | 66.49% | 64.91% | `+32.12 pp [+30.52, +33.78]` | `1.000` / `true` |
| **OA10** | `L0_BASELINE_FROZEN` | 6,346 | 3,975 | 13,446 | 12,129 | 37.48% | 32.77% | 25.68% | 28.80% | — | — |
| **OA10** | `L1_ENLARGED_LOCAL_WINDOW` (`W=3`) | 7,400 | 4,683 | 14,500 | 13,217 | 42.39% | 35.43% | 30.26% | 32.64% | ref | ref |
| **OA10** | `L2_CAUSAL_OPERATIONAL_DISCOURSE` | 7,726 | 5,014 | 14,826 | 13,552 | 43.84% | 37.00% | 32.39% | 34.54% | `+1.90 pp [+1.41, +2.43]` | `0.340` / `false` |
| **OA10** | `L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE` | 8,463 | 5,528 | 15,563 | 14,321 | 47.04% | 38.60% | 35.72% | 37.10% | **`+4.46 pp [+3.91, +5.00]`** | **`1.000` / `true`** |
| **OA10** | `L4_PRIVILEGED_GOLD_ORACLE_UPPER_BOUND` | 12,487 | 10,292 | 19,587 | 16,497 | 62.43% | 62.39% | 66.49% | 64.38% | `+31.73 pp [+30.15, +33.35]` | `1.000` / `true` |

### 3.2 `DA-SELECT Re-DocRED` (`154` Docs, `153` Components — `PARTIALLY_ANNOTATED`) & `DA-SELECT` Clean (`160` Docs, `159` Components)
| Stratum (Arm) | Tier | Exact TP | Joint TP | Unann Pred | Exact F1 | Joint P (Cons / Ver) | Joint R | Joint F1 | ΔJointF1 vs `L1` (`95% CI`) | Exceeds `2pp` |
|---|---|---:|---:|---:|---:|---|---:|---:|---|---|
| **Re-DocRED (Off)** | `L0_BASELINE_FROZEN` | 1,888 | 1,016 | 138 | 58.75% | 37.45% / 39.46% | 36.89% | 37.17% | — | — |
| **Re-DocRED (Off)** | `L1_ENLARGED_LOCAL_WINDOW` (`W=3`) | 2,175 | 1,192 | 138 | 64.79% | 39.54% / 41.43% | 43.28% | 41.32% | ref | ref |
| **Re-DocRED (Off)** | `L2_CAUSAL_OPERATIONAL_DISCOURSE` | 2,089 | 1,136 | 138 | 63.04% | 38.89% / 40.82% | 41.25% | 40.04% | `-1.28 pp [-1.97, -0.64]` | `false` (`P=0.000`) |
| **Re-DocRED (Off)** | `L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE` | 2,280 | 1,248 | 138 | 66.87% | 39.91% / 41.75% | 45.32% | 42.44% | `+1.12 pp [+0.60, +1.69]` | `false` (`P=0.003`) |
| **Re-DocRED (Off)** | `L4_PRIVILEGED_GOLD_ORACLE_UPPER_BOUND` | 3,208 | 2,657 | 138 | 82.82% | 73.76% / 76.70% | 96.48% | 83.61% | `+42.29 pp [+39.42, +45.19]` | `true` (`P=1.000`) |
| **Re-DocRED (OA10)** | `L0_BASELINE_FROZEN` | 1,888 | 1,029 | 138 | 58.75% | 35.68% / 37.47% | 37.36% | 36.50% | — | — |
| **Re-DocRED (OA10)** | `L1_ENLARGED_LOCAL_WINDOW` (`W=3`) | 2,184 | 1,201 | 138 | 64.97% | 37.66% / 39.36% | 43.61% | 40.42% | ref | ref |
| **Re-DocRED (OA10)** | `L3_BIDIRECTIONAL_OPERATIONAL_DISCOURSE` | 2,294 | 1,256 | 138 | 67.14% | 38.04% / 39.70% | 45.61% | 41.48% | `+1.06 pp [+0.57, +1.60]` | `false` (`P=0.001`) |
| **DA-SEL 160 (Off)** | `L0` -> `L1` -> `L2` -> `L3` -> `L4` | 2,310..4,338 | 1,016..2,657 | 138 | 43.25%..68.26% | 32.58%..67.20% | 36.89%..96.48% | 34.60%..79.22% | `L3-L1: +0.95 pp [+0.40, +1.54]` | `false` (`P=0.001`) |
| **Combined 486 (Off)** | `L0` -> `L1` -> `L2` -> `L3` -> `L4` | 8,656..16,825 | 4,948..12,949 | 138 | 38.86%..63.84% | 33.30%..64.14% | 27.14%..71.02% | 29.91%..67.40% | **`L3-L1: +3.90 pp [+3.39, +4.41]`** | **`true` (`P=1.000`)** |

**Local Window Sensitivity (`L1` Joint F1 / Exact F1):**
- `DA-REG`: `W=1 -> 31.18% / 40.33%`, `W=3 -> 32.78% / 42.32%`, `W=5 -> 33.85% / 43.44%`.
- `Re-DocRED`: `W=1 -> 40.28% / 62.77%`, `W=3 -> 41.32% / 64.79%`, `W=5 -> 41.91% / 65.93%`.

### 3.3 Minimum-Witness Curve (`WA-H11`, `WA-G12`) & Operational Anchor Frontier (`WA-H08`, `WA-G10`)
- **Minimum-Witness `L3` Joint F1 Curve (nearest `k` operational witnesses, `Official`):**
  - `DA-REG`: `k=0 (L0): 28.89% (3,932 TP)` -> **`k<=1: 36.72% (5,403 TP, +7.83 pp!)`** -> `k<=2: 36.25% (5,334 TP)` -> `k<=3: 37.11% (5,460 TP)` -> `all: 37.20% (5,473 TP)`.
  - `Re-DocRED`: `k=0 (L0): 37.17% (1,016 TP)` -> **`k<=1: 42.27% (1,243 TP, +5.10 pp!)`** -> `k<=2: 42.27% (1,243 TP)` -> `k<=3: 42.37% (1,246 TP)` -> `all: 42.51% (1,250 TP)`.
  - **Finding:** A **single (`k=1`)** nearest operational witness recovers **`~95.5%` (`DA-REG`) to `~97.0%` (`Re-DocRED`)** of the total multi-witness `L3` typed gain; `k=2` shows slight tie degradation on `DA-REG` when witnesses conflict.
- **Operational Anchor Frontier (`OfficialDeferralOn`):**
  - `DA-REG`: All `EntityTyped` (`11,741` preds) = `33.49%` P / `25.40%` R; `q>=0.50, tp>=0.60` (`3,389` preds) = `57.92%` P / `12.68%` R; `q>=0.75, tp>=0.80` (`238` preds) = **`69.75%` P / `1.07%` R**; `q>=0.85, tp>=0.90` (`13` preds) = `69.23%` P.
  - `Re-DocRED`: All `EntityTyped` (`2,713` preds) = `37.45%` cons (`38.91%` ver) P / `36.89%` R; `q>=0.50, tp>=0.60` (`803` preds) = `55.54%` cons (`56.17%` ver) P / `16.19%` R; `q>=0.75, tp>=0.80` (`109` preds) = **`74.31%` cons (`75.00%` ver) P / `2.94%` R**.

---

## 4. Hypothesis (`WA-H01`–`WA-H12`) & Gate (`WA-G0`–`WA-G14`) Dispositions

### 4.1 Hypotheses `WA-H01`–`WA-H12`
| ID | Hypothesis | Empirical Disposition | Key Measured Evidence |
|---|---|---|---|
| `WA-H01` | Accessible natural recognition failures possess useful remote evidence | **SUPPORTED** | `1,844` long-range (`>3` sents) + `1,287` local-window (`1..3`) operational witnesses across `486` docs; `3,186` majority-correct typed cues. |
| `WA-H02` | Exact surface association supplies useful situational knowledge | **SUPPORTED (STRATIFIED)** | `EXACT_SURFACE` accounts for `522/735` (`71.0%`) resolved witnesses in `Re-DocRED`, vs `2,253/4,780` (`47.1%`) in `DA-REG`. |
| `WA-H03` | Structural containment supplies boundary information | **SUPPORTED (BOUNDED)** | `40,981` containment edges & `9,597` nested gold entities (`99` `FN_BC1_PRUNED` incl. `32` nested in `DA-REG`); `BC1` rarely fires on Re-DocRED (`0` nested pruned). |
| `WA-H04` | Referential identity contributes beyond surface equality | **SUPPORTED** | `DISTINCT_ALIAS` (`2,589`) + `CASE_VARIANT` (`143`) + `PRONOMINAL_OR_NOMINAL` (`28`) = `2,760` (`49.7%`) of all resolved operational witnesses (`2,541/4,780 = 53.2%` in `DA-REG`). |
| `WA-H05` | Future witnesses expose additional offline recognition opportunity | **SUPPORTED** | Bidirectional `L3` beats causal `L2` on every stratum: `DA-REG` `37.33%` vs `34.72%` (`+2.61 pp`); `Re-DocRED` `42.44%` vs `40.04%` (`+2.40 pp`). |
| `WA-H06` | Observable regimes explain some recognition residuals | **SUPPORTED WITH RISK** | `DV-BANKV2-00` marks `100%` of `DA-REG`/`DA-SELECT` non-LLM edges `STANDARD_LOCAL`, yet `26.2%` (`DA-REG`) to `43.1%` (`Re-DocRED`) of operational witness cues carry wrong-type contradictions (`1,852` contradictory occurrences). |
| `WA-H07` | Identical local representations can require different decisions | **SUPPORTED** | `90` `K=4` typed twin surface groups (`745` occs, `349` with remote operational witness); `171` all-label ambiguous surface groups (`1,208` occs). |
| `WA-H08` | Frozen recognizer acquires a useful reliable-anchor population | **PARTIALLY SUPPORTED** | Confidence gating (`q>=0.75, tp>=0.80`) lifts precision to `69.75%` (`DA-REG`) / `75.00%` (`Re-DocRED`), but recall drops to `1.07%` / `2.94%`, showing frozen `DV7` anchors remain noisy without discourse-aware calibration. |
| `WA-H09` | Discourse evidence materially improves optimistic recognition frontier | **SUPPORTED** | `L4` privileged oracle reaches `64.91%` JointF1 on `DA-REG` (`+36.02 pp` over `L0`) and `83.61%` on `Re-DocRED` (`+46.44 pp` over `L0`). |
| `WA-H10` | Some observations remain information-insufficient | **SUPPORTED** | `9,934` (`37.12%`) gold entities are structurally inaccessible (`FN_UNPROPOSED`), and `8,856` failure occurrences have `NO_WITNESS` (`6,767` have `POTENTIAL_GOLD_WITNESS_ONLY` with zero operational witness). |
| `WA-H11` | A small number of independent witnesses supplies sufficient info | **SUPPORTED** | `k=1` nearest operational witness captures `95.5%` (`DA-REG`: `+7.83` of `+8.20 pp`) to `97.0%` (`Re-DocRED`: `+5.10` of `+5.34 pp`) of full `L3` gain. |
| `WA-H12` | Remote information provides value beyond enlarged local context | **SUPPORTED ON LONG-DOC (`DA-REG`), NULL ON SHORT-DOC (`Re-DocRED`)** | `L3 vs L1 (W=3)` passes `2.0 pp` precommitment on **`DA-REG` (`+4.55 pp`, `P=1.000`)** and **Combined (`+3.90 pp`, `P=1.000`)**, but falls below `2.0 pp` on **`Re-DocRED` (`+1.12 pp`, `P=0.003`)** where `W=3` already spans most short Wikipedia docs. |

### 4.2 Gates `WA-G0`–`WA-G14`
- `WA-G0`..`WA-G5`: **PASS** (Owner authority, `DV7`+`EK01` generation bound, `39/39` physical BankV2 integrity, cross-bank quarantine `160` clean `DA-SELECT` + `326` `DA-REG`, `0` CRAFT K4 positives, `1,285` M1 LLM edges stripped, `0` `DA-FRESH` access).
- `WA-G6`..`WA-G12`: **PASS** (Complete residual census, witness relationship integrity, controlled twins, `L0..L4` oracle sufficiency + `B=2000` bootstrap, anchor frontier, causal `L2` vs bidirectional `L3` vs `L1`, minimum-witness `k`-curve).
- `WA-G13`: **PASS** (`GenerationLifecycleManager` + `HashMapScalarRefVerifier` + `DiagnosticAllHeads` vs `diagnose_document_with_capsule` exact parity).
- `WA-G14`: **EXECUTING CLOSEOUT** (Stopped cleanly BEFORE Phase B / learning `WM-01B`).
