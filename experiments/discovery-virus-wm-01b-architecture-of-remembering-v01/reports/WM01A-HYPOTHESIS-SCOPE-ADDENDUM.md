# WM-01A Hypothesis & Scope Addendum (`Stage B0`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Source Audit:** [WM01A-W1-W2-SOURCE-AUDIT.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/reports/WM01A-W1-W2-SOURCE-AUDIT.md)
- **Supporting B0 Receipts:**
  - [ORACLE-AUTHORITY-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/ORACLE-AUTHORITY-RECONCILIATION.json)
  - [WITNESS-CURVE-DENOMINATOR-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/WITNESS-CURVE-DENOMINATOR-RECEIPT.json)
  - [OCCURRENCE-CENSUS-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/OCCURRENCE-CENSUS-RECONCILIATION.json)
  - [CONTROLLED-FEATURE-TWIN-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01b-architecture-of-remembering-v01/receipts/CONTROLLED-FEATURE-TWIN-RECEIPT.json)

---

## 1. Scope Qualification of `WM-01A` Hypotheses `WA-H01`–`WA-H12`

All `WM-01A W1–W2` counts are **reproduced bit-for-bit** under `DVRVGEN2`, and the broad qualitative conclusions of `WM-01A` remain valid as **evaluator-addressed opportunity bounds**. However, Stage B0 establishes five critical scope boundaries that govern how `WM-01B` must interpret and test `WA-H01`–`WA-H12`:

1. **`WA-H01`, `WA-H04`, `WA-H05`, `WA-H09`, `WA-H12` (`L1`, `L2`, `L3` are `EVALUATOR_ADDRESSED`, NOT Target-Blind):**
   - `L1`, `L2`, and `L3` filter repair strictly to gold entity targets (`if !c.is_gold_entity { continue; }`) and retrieve witnesses using evaluator-only gold `identity_cluster_id` and gold `relationships`.
   - Consequently, `(Pred Adm - Exact TP)` is artificially frozen across `L0..L4` (`7,100` on `DA-REG`, `1,168` on `Re-DocRED`, `862` on `CRAFT`, `9,130` combined).
   - **WM-01B Consequence:** Target-blind situational memory in Phase II (`B1–B6`) CANNOT rely on gold target masking or gold coreference/edge links; it MUST pay the real false-positive and wrong-repair risk on non-gold spans (`233,081` TN + `7,100` FP in `DA-REG`), making net F1 gains strictly harder than `L3` (`+4.55 pp` DA-REG, `+3.90 pp` combined) unless gating/eligibility controls damage (`D`).

2. **`WA-H01` Accessible Opportunity Scope (`3,837` vs `2,619`):**
   - Of `5,552` operational-witnessed failures in `W1`, `1,715` are `FN_UNPROPOSED` (`diag == None`, structurally inaccessible to post-P6 repair), leaving **`3,837 / 11,241` (`34.13%`)** accessible witnessed failures.
   - Excluding `Bridging` edges (`-19`) and `MIS_TYPED` (`1,202` witnessed in W1, excluded from W2 `needs_repair`) leaves **`2,619 / 8,571` (`30.56%`)** W2 repair-eligible witnessed failures. Meanwhile, `1,202` accessible `MIS_TYPED` occurrences represent an untouched opportunity if `WM-01B` supports selective correction of low-margin `EntityTyped` predictions (with careful damage control).

3. **`WA-H07` Controlled Identifiability Scope (`Surface Ambiguity` vs `Local Limitation` vs `Feature-Exact Indistinguishability`):**
   - `WM-01A`'s `90` (`78` accessible) typed twin groups established **surface/lexical ambiguity**, NOT full native feature indistinguishability (`0` of `78` groups share `phi_base` or full `(phi_base, phi_RF3, phi_RF1)`).
   - Across all `245,935` evaluated P6 spans, full `(phi_base, phi_RF3, phi_RF1)` has **`0`** byte-identical ambiguous pairs, because `C1..C4` context plus `RF1` character affixes + `RF3` boundary shapes separate occurrences.
   - However, **admission-head `(phi_base, phi_RF3)` indistinguishability DOES exist** (`6` entity-vs-non-entity groups / `18` occs, including `1` `K=4` pair, e.g., `France` vs `Occupation` in `GUM_bio_moreau` with identical `q = 0.03672`), and `phi_base`-only collision occurs (`1` `K=4` group `Resting place` vs `Alma mater`; `64` entity-vs-non-entity groups / `194` occs) due to `OOV_SENTINEL` collapse.
   - **WM-01B Consequence:** `WA-H07` is re-scoped as three distinct empirical regimes:
     1. *Lexical/Surface Ambiguity* (`90` all-gold / `78` accessible `K=4` groups, context `phi` differs);
     2. *Local Information Limitation* (`74` accessible surface-twin groups with local failure outcomes, `327` occs, `146` with remote operational witnesses);
     3. *Indistinguishable-History Insufficiency* (`6` admission-head `(phi_base, phi_RF3)` collision groups where `q` is mathematically forced identical without `RF1` or remote memory, plus `0` full-triple `(phi_base, phi_RF3, phi_RF1)` collisions on current natural spans).

4. **`WA-H11` Single-Witness Curve (`k=1`) Precision & Double-Counting Erratum:**
   - Main W2 `L3` double-counted witnesses appearing in both `identity_cluster_id` and `doc.relations` (`5,493` vs `5,473` deduplicated on `DA-REG`; `1,248` vs `1,250` deduplicated on `Re-DocRED`).
   - Exact `k=1` Joint F1 retention vs deduplicated `k=all` is **`94.27%`** (`DA-REG`) and **`95.54%`** (`Re-DocRED`); Joint TP retention is **`95.46%`** (`DA-REG`) and **`97.01%`** (`Re-DocRED`); Joint F1 retention vs main `L3` is **`92.75%`** (`DA-REG`) and **`96.78%`** (`Re-DocRED`). The conclusion that a single nearest operational witness supplies `>92%` of multi-witness gain holds, with exact denominators now reconciled.

5. **Partial-Annotation Precision Bounds & `EntityOutOfOntology` Protection (`Re-DocRED` & `CRAFT`):**
   - `Re-DocRED` verified-only Joint P must subtract only unannotated `EntityTyped` predictions (`102` at L0 Official, giving `38.91%`, not `138`, which subtracted `36` non-typed `EntityOutOfOntology`/`EntityTypeUnknown` predictions to report `39.46%`).
   - `WM-01B` should NOT blindly overwrite `EntityOutOfOntology` (`HitExactOoo` on `DA-REG`/`CRAFT`) without ontology-consistency checks, as `W2` showed `+73` `pred_typed` inflation on `DA-REG` when `EntityOutOfOntology` was treated as `needs_repair`.

---

## 2. Stage B0 Gate Checklist
- [x] `DVRVGEN2` verified via `GenerationLifecycleManager` + `HashMapScalarRefVerifier` + bitwise `DV7CAP01` parity.
- [x] Zero `*fresh*`, `da_acq*`, `da_cal*`, `Atlas-Q`, `SciER` access; `StrictCrossBankComponentQuarantine` enforced (`326` `DA-REG`, `160` clean `DA-SELECT`, `1,285` `Re2 M1_LLM_ASSISTED` edges stripped).
- [x] Bitwise parity verified between live `DVRVGEN2` execution and `DV-RV-01` `W1`/`W2` receipts.
- [x] All 6 B0 deliverables written (`<= 2 MiB` each, clean ASCII/UTF-8).
