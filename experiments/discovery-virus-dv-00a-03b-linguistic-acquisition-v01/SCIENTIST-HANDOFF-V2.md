# DV-00A.3b-L · Scientist Handoff & Complete Section 23 Adjudication (V2)

**Campaign:** `discovery-virus-dv-00a-03b-linguistic-acquisition-v01`  
**Authorization:** `OWNER_GO__LA01R_ADMITTED__RESUME_GROUNDED_LINGUISTIC_ACQUISITION`  
**Terminal Disposition:** `LINGUISTIC_ACQUISITION_LIMITED__SUPERVISION_OR_REPRESENTATION_RESIDUALS`  
**Qualification:** `HOLD` · **Authority:** `proposed` exploratory research (AI-only execution; pending Scientist 1 & Scientist 2 independent review)  
**Bound LA-01R Overlay:** `LA-01R-ADMISSION-OVERLAY.json` (SHA-256 `a7043827d4ac3708f53c0e33d316e85cfef96483fcddb8770e336ef8e3b172c1`; `art_6f605791b6aa02cd`)  
**Gate Summary:** `11 / 14` PASS (`RV-G0..G3, G5..G6, G8..G10, G12..G13`), `3 / 14` FAIL (`RV-G4, RV-G7, RV-G11`)  
**Negative Controls & Determinism:** `30/30` `RV-NC` PASS (`RV-NC25` permuted `0.1429` vs real `0.3507`); replay deterministic (`True`, SHA-256 `cc9bb7f92f1c3c18...`).

---

## Section 23 · Direct Answers to Groups A–G

### Group A · Data Admission, Preflight & Representation Integrity
- **LA-01R Binding & Integrity:** Rust preflight (`CONSUMER-PREFLIGHT-RECEIPT.json`) verified `LA-01R-ADMISSION-OVERLAY.json` and SHA-256 hashes of all `7` canonical Drive D: streams (`0` UTF-8 errors). Bulk data and materialized consumer views stay strictly on Drive D: (`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\consumers\dv-00a-03b-l-v01\`).
- **Fail-Closed Partition & Leakage Controls:** The training/calibration loader programmatically rejected `eval_only/dev_eval_strict_primary_1500.jsonl` (`eval_only_rejected_by_training_loader: true`). Sanitized strict-seed projections physically stripped masked rows; masked-label perturbation invariance verified **`max_weight_diff == 0.0`**.
- **Stream-Count Reconciliation:** Authoritative machine counts are `68,615` acq / `15,421` cal / `1,554` K1 (`143,278` total across `8,897` stream doc occurrences), superseding earlier prose typos.

### Group B · Natural Accessibility & Proposal Ceiling (`Stage L1`)
- **Does frozen `P6_UNION_B02` transfer to natural language without retraining?** **Yes — decisively (`RV-H01 SUPPORTED`).** Across `1,540` natural docs (`5,181` supported typed entities), frozen `P6_UNION_B02` achieves **`83.71%`** (`4,337/5,181`; `88.20%` of `1..=6` representable) vs frozen `P0` at **`7.03%`** (`364/5,181`; `+76.68 pp`).
- **Where does `P6_UNION_B02` fail?** Three clean, quantified pockets: (1) **Lowercase entities** (`19.39%` mixed-case docs, `20.00%` global-lowercase docs), (2) **Long mentions `>6` native tokens** (`152` mentions = `2.93%`), and (3) **`GUM` original-coordinate multi-word/nominal spans** (`61.81%`, vs `94.75%` `Few-NERD` / `90.50%` `CrossNER`).

### Group C · Mechanism vs Data Attribution & Negative Supervision (`Stages L2–L4`)
- **2×2 Factorial (`S32 = 160` matched):** Both natural data (`Delta_data_eF1 = +0.1084`, 95% CI `[+0.0881, +0.1309]`) and factorized mechanism (`Delta_mech_eF1 = +0.1510`, 95% CI `[+0.1355, +0.1661]`) yield large gains over `L00` (`0.2073`). On natural `S32`, `L11` (`M2`) beats `L01` (`M1`) by **`+0.0342` eF1** (`[+0.0255, +0.0430]`), `+0.0656` precision, `3.3×` lower ECE (`0.0263` vs `0.0856`), and `jF1` `0.1669` vs `0.1667` (`RV-G5 PASS`).
- **Partial-Label & `K1` Weak Lane:** `M_PL` attains highest S32 oracle typing (`51.26%`), while quarantined `K1` (`MultiCoNER v2`) collapses (`P=0.1156, eF1=0.1796, AP=0.1173`).
- **Negative Supervision (`RV-H05 REFUTED`):** Positive-to-negative prior alignment (`pos:neg ~ 0.25–0.33:1`) dominates negative sampling heuristic (`N1` `0.3126` > `N2/N4` `0.2728` when `pos:neg = 2.52:1`; strict-seed `S512` `0.4261` > `4096` `0.3507`).
- **Natural `BC3` Boundary Compatibility (`RV-H07 SUPPORTED`):** Unlike synthetic `DV-00A.3b-M` (`0` diffs), `BC3` modified **`1,607` spans** on natural text, raising Precision `+5.63 pp` (`0.3315 -> 0.3878`), eF1 `+0.66 pp` (`0.3507 -> 0.3573`), and jF1 `+0.65 pp` (`0.2615 -> 0.2680`).

### Group D · Scaling, Transfer & Generalization (`Stages L5–L6`)
- **5-Seed Strict-Seed Scaling (`RV-H06 SUPPORTED`):** Monotonic eF1 (`0.3333 ± 0.0388` -> `0.3735 ± 0.0237` -> `0.3958 ± 0.0102` -> **`0.4261 ± 0.0032`**), doubling jF1 (`0.1402 -> 0.2731`), `50.10%` novel-surface recall at `S512`, and compact state (`283.5 KiB -> 706.5 KiB`).
- **Cross-Source Transfer & `G00..G11` (`RV-H08 SUPPORTED`):** Unfamiliar surface × unfamiliar context (`G11`, `n=2,170`) retains `34.47%` exact recall and `24.15%` joint recall. Zero-cal LOSO transfers meaningfully (`CrossNER 0.3907`, `Few-NERD 0.2708`, `LitBank 0.2671`, `GUM 0.2464`, `WNUT17 0.1662`), and paid target calibration adds `+0.0888` eF1 on `Few-NERD` (`0.3596`). Typing scales strongly with entity volume (`oracle_type = 70.99%` on `4,096`, `85.01%` on `LitBank`).

### Group E · Informative Experience, Out-of-Ontology Separation & Calibration (`Stages L7–L9`)
- **Experience Selection (`RV-H09 REFUTED`):** `SG-S` (`0.3165`) and `SG-G` (`0.3093`, best `jF1=0.1839`) beat random (`0.2707`), but `SG-X` (`0.4171`) exposed the `pos:neg` prior confound under fixed doc+neg caps.
- **Out-of-Ontology Separation (`RV-H11 SUPPORTED`):** Explicit 6th binary channel **`U4` achieves `0.6076` OOO AP** (`+0.3469 AP` over `U0` closed-set softmax `0.2607`) at `177.6 KiB` extra state.
- **Calibration & Retention (`RV-G7 FAIL`):** Same-model `CAL4_POOLED` (`0.3596` eF1) beats `CAL2_DEV_ONLY` (`0.3355`, ECE `0.3337`) and `CAL0` (`0.2658`). Mixed `DEV_S32 + Natural` restores `DEV_ORIGINAL` from `0.0805` to **`0.8350`** (`P=0.9437`, `jF1=0.8307`), short of `0.9605`.

### Group F · Physical Economics & `A5` Opportunity (`Stages L10–L11`)
- **Compact State (`RV-G10 PASS`):** Full 11-component state = **`1,507,608` bytes (`1.44 MiB`)**, `0` bound stops across `60` benchmark cells.
- **Latency (`RV-G11 FAIL`, Provisional):** `W1_shortrun K3 p50 = 66.07 ms, p95 = 74.91 ms` at `28.12%` median host CPU (`PROVISIONAL_PARTIAL_ISOLATION`).
- **`A5` Opportunity (`Stage L11`):** Candidate scoring consumes **`58.2%–82.2%`** of full-path time while **`61.1%–93.6%`** of candidates are rejected (`93.58%` on Shortrun) — providing a crisp quantitative specification for a future bounded `A5` fast-rejection cascade + flat perfect-hash kernel.

### Group G · Terminal Scientific Verdict & Next Expedition Recommendations
- **Verdict:** **`LINGUISTIC_ACQUISITION_LIMITED__SUPERVISION_OR_REPRESENTATION_RESIDUALS`** (`Qualification: HOLD`). The Rendezvous succeeded as a scientific instrument: it proved frozen `P6` transfers cleanly to capitalized natural language (`83.71%`), factorized `M2/M4` + `BC3` + `U4` outperform joint/closed-set baselines on natural text, strict-seed learning scales smoothly to `0.4261 eF1` / `50.1%` novel recall at `706 KiB`, and conditional typing reaches `71%` (`85%` on `LitBank`). However, natural exact-span precision (`~0.33–0.39`) and Shortrun latency (`66 ms`) remain below promotion gates (`RV-G4`, `RV-G7`, `RV-G11`).
- **Highest-Leverage Next Targets (for Scientist 1/2 review — NOT authorized here):**
  1. **Prior-Matched Negative & Boundary Training:** Enforce constant `pos:neg ~ 1:4` candidate-conditioned negatives (especially overlapping partial spans paired with `BC3`) during `M4` training so `4,096`-doc volume combines `71%+` typing with `S512`'s superior admission boundary.
  2. **Richer Local Subword/Context Representations (Still Transformerless):** Add character n-gram / prefix-suffix / 2-token contextual conjunction features and lowercase-robust boundary cues to lift natural AP above `0.35` and fix the `19.4%` lowercase accessibility cliff.
  3. **Bounded `A5` Fast-Rejection + Zero-SipHash Compiled Kernel:** Replace `HashMap<u64, u32>` per-feature lookup during `K4` scoring with a sorted/open-addressed or two-stage `A5` cascade to cut the `58%–82%` scoring share below the `45 ms` Shortrun ceiling.
