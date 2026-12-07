# Scientist Handoff Report — Camp III-B.1 (`DV-00A.3a · The Accessibility Ridge`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Authorization:** `OWNER_GO__GENERALIZED_CANDIDATE_ACCESSIBILITY__BOUNDED_EXPLORATORY_RESEARCH`  
**Parent Run:** `research:run:discovery-virus-dv-00a-02r:dv-00a-02r-v01:a002` (`DV-00A.2R`, untouched)  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research only  
**Terminal Disposition:** **`GENERALIZED_ACCESSIBILITY_SUPPORTED__DOWNSTREAM_ADMISSION_LIMITED`**

---

## 1. Executive Synthesis

Camp III-B.1 (`DV-00A.3a`) tested whether native Discovery Virus can generalize candidate span accessibility beyond fixed `A0` lexical and `A1` compiled slot patterns without violating computational economy (`<= 50 ms p50 / <= 100 ms p95` Shortrun), losing `P0` candidates, or importing neural/external runtimes.

- **Accessibility Breakthrough (`AR-G1 PASS`, `AR-G2 PASS`):** On the prospectively frozen `960`-document out-of-distribution `AR_FRESH` panel (`0` root/template/US-surface leakage), frozen `P0_FROZEN_A0_A1` accesses only **`14.58%`** (`140/960` supported `1..=6` entities; **`13.46%`** of all `1,040`). Combining `DV-BF` cheap boundary field scoring (`BF5 = 91.67%`), structural orthographic shape proposals (`G1_SHAPE = 88.54%`), and frozen `P0` in **`P6_UNION`** achieves **`96.88%`** (`930/960` supported `1..=6`; **`89.42%`** overall including `80` out-of-scope `>6` entities) while preserving **`100%`** of `P0` candidates (`lost_p0_entities = 0`), **`81.25%`** lowercase recall in candidate space, and **`100%`** nested accessibility (`240/240` `AR06`). On `R5_EXPOSED`, accessibility jumps from **`40.00%`** (`128/320`) to **`100.00%`** (`320/320`).
- **Matched Economic Feasibility (`AR-G5 PASS`, `AR-G6 PASS [Provisional]`):** Across `B01..B05`, **`P6_UNION_B02`** (`13.26` cands/doc on `AR_FRESH`; `14,172` cands on Shortrun) achieves `96.88%` `1..=6` accessibility at **`p50 = 42.6601 ms`, `p95 = 46.0014 ms`, `max = 47.4000 ms`**, `29,631` allocs (`9.27 MB` allocated; `24.72 MB` peak WS), classified honestly as **`PROVISIONAL_PARTIAL_ISOLATION`** (`33` CPU windows: `median 26.83%`, `max 56.25%`).
- **Why Camp III-B.2 Is Still Mandatory (`AR-G4 FAIL`):** Exposing `930/960` true entities lifts raw frozen `A3_LOGISTIC` `exact_span_F1` more than `4x` on `AR_FRESH` (`T00 = 0.1026` -> `T01 = 0.4444`; `T11_RAW050 = 0.5053`), passing **`AR-G3`**, **but `AR-G4` FAILS**: frozen calibration threshold `tau_exist = 0.80` attains `100.00%` precision at only `18.00%` novel recall (`710` accessible entities rejected), while raw `0.50` gets `44.00%` novel recall and `55.81%` precision; lowercase/nested recall downstream remains `0%`; and conditional typing collapses to `18.75%–20.42%`.
- **Two Clean Empirical Falsifications Preserved:** Unlabeled association clustering **`P4_G2_ASSOCIATION`** (`4.17%`) loses to frequency-matched **`G_SHAM`** (`8.33%`) (`AR-H10 FALSIFIED`), and **`P5` boundary repair** recovers **`0`** exact entities while adding `68` false alternatives (`AR-H04 NOT_SUPPORTED`).

---

## 2. Structured Scientific Handoff Questionnaire (`H-Q01` .. `H-Q31`)

Every question across the 6 separated scientific dimensions, experimental stages (`Stage A..G`), hypotheses (`AR-H01..AR-H10`), gates (`AR-G0..AR-G9`), negative findings, and cross-lab lineage is answered directly from verified JSON receipts:

### A. Parent Reconciliation & Inaccessibility Anatomy (`H-Q01`–`H-Q05`)
- **`H-Q01` — Were parent `DV-00A.2R` (`DEV_ORIGINAL` + `R5_EXPOSED`) metrics faithfully reconstructed without mutating parent workspaces?**  
  **Yes (`STAGE-A`).** Parent checksums are pinned untouched (`source_hashes` in `SOURCE-FREEZE.json`), and `AR-A0` reconstructs `DEV_ORIGINAL` (`1,040` mentions, `784` entities, `784/784` `A1` TP, `775` `A3` joint TP, `110` FP, `9` FN, `0.9287` exact F1) alongside `R5_EXPOSED` (`7d8f1ceec24af501...`, `480` docs = `320` entities + `160` non-entities).
- **`H-Q02` — What is `P0`'s exact entity-only vs. all-mention accessibility on `R5_EXPOSED`?**  
  **`128/320` (`40.00%`) entity-only** vs **`144/480` (`30.00%`) all-mention** (`16/160 = 10.00%` on non-entities), confirmed by the independent UTF-8 bounded enumerator reaching **`320/320` (`100.00%`)**.
- **`H-Q03` — What mutually exclusive causes drive the `192` `R5_EXPOSED` entity misses?**  
  By `AR-A2`: **`ABSENT_ANCHOR = 112`** (`58.3%`), **`START_MISSING = 64`** (`33.3%`), and **`END_MISSING = 16`** (`8.3%`). Exactly **`80`** of the `192` have a recoverable partial overlap already emitted (`64 + 16`), whereas `112` have zero anchor presence whatsoever.
- **`H-Q04` — What end-to-end residual error mix existed before generalization on `R5_EXPOSED`?**  
  `112 ABSENT_ANCHOR` + `64 START_MISSING` + `16 END_MISSING` + `64 TYPE_ERROR` (`P(D|A)=1.00`, `P(T|D,A)=0.50` on the `128` accessible entities).
- **`H-Q05` — Was `AR_FRESH` cleanly separated from `DEV_ORIGINAL` and `R5_EXPOSED`?**  
  **Yes (`POPULATION-MANIFEST.json` + `INFORMATION-FIREWALL-RECEIPT.json`).** `AR_FRESH` (`seed = 2026`, `960` docs, `240` roots, `1,200` mentions = `960` `1..=6` + `80` `>6` + `160` NE) has **`0` root overlap**, **`0` template overlap**, and **`0` unseen-surface (`US`) overlap** against both training and `R5_EXPOSED`.

### B. Boundary Field (`DV-BF`), Sequence (`BILOU`), Geometry (`P4`), Repair (`P5`) & Unions (`P6`) (`H-Q06`–`H-Q14`)
- **`H-Q06` — Does independent boundary sensing (`DV-BF`) break the `P0` ceiling on unseen constructions (`AR-H01`)?**  
  **Yes (`SUPPORTED_WITHIN_SCOPE`).** On `AR_FRESH` (`1..=6`), **`BF5`** reaches **`91.67%`** (`880/960`, `7.49` cands/doc) and **`BF4`** reaches **`66.67%`** (`640/960`, `1.88` cands/doc) vs `P0 = 14.58%` (`140/960`). Baseline `BF0` structural alone hits `83.33%` (`11.58` cands/doc).
- **`H-Q07` — What do iterative components `BF1..BF5` add mechanistically?**  
  Start+End alone (`BF1`) yields `12.50%` on `AR_FRESH`; adding length prior (`BF2`) doubles to `28.12%`; cohesion (`BF3`) matches `28.12%`; sorted `partition_point` join gating (`BF4`) jumps to **`66.67%`** (`1,807` total cands, `0%` lowercase, `50%` nested, `80` `P0` dropped); cheap length-`1..6` interval scoring (`BF5`) lifts to **`91.67%`** (`7,190` cands, `50%` lowercase, **`100%` nested**, **`0` `P0` dropped**).
- **`H-Q08` — How does untyped `P3_BILOU` compare against interval `DV-BF`?**  
  **`P3_BILOU` is substantially weaker and structurally limited on overlaps.** Despite a larger `82,120 B` state, `P3_BILOU_GREEDY` gets `48.96%` (`0.00%` nested) and `P3_BILOU_CONSTRAINED_DP` gets `57.29%` (`50.00%` nested) vs `BF5 = 91.67%` (`100.00%` nested, `65,584 B` state).
- **`H-Q09` — Does `P4_G1_SHAPE` (orthographic shape) generalize without learned clusters (`AR-H03` part 1)?**  
  **Yes.** `P4_G1_SHAPE` reaches **`88.54%`** (`850/960`, `11.51` cands/doc) on `AR_FRESH`, **`81.25%`** lowercase (`0` `P0` lost), and **`100%`** nested.
- **`H-Q10` — Did unlabeled `P4_G2_ASSOCIATION` beat `G0_LITERAL` or `G_SHAM` (`AR-H03`, `AR-H10`)?**  
  **No — FALSIFIED.** `G2_ASSOCIATION` (`43,724 B`, `949` collisions) scores **`4.17%`** (`40/960`) on `AR_FRESH`, *worse than both* `G0_LITERAL` (`14.58%`) and frequency-matched **`G_SHAM` (`8.33%`, `80/960`)**.
- **`H-Q11` — Did `P5` bounded repair recover any inaccessible entities (`AR-H04`)?**  
  **No — `NOT_SUPPORTED`.** On both `AR_FRESH` and `R5`, `P5` achieved **`0`** partial-to-exact and **`0`** expand/shift recoveries while injecting **`68` false alternatives** and losing all `P0` gold spans in replacement evaluation.
- **`H-Q12` — Why is `P6_UNION` (`BF5 + G1_SHAPE + P0`) superior to individual families (`AR-H05`)?**  
  **`SUPPORTED_WITHIN_SCOPE`.** LOO ablation on `AR_FRESH` (`STAGE-B`) proves neither branch suffices alone: removing `BF` (`P6_LOO_NO_BF`) drops `96.88% -> 88.54%`; removing geometry (`P6_LOO_NO_GEOM`) drops `96.88% -> 75.00%` (`nested 100% -> 50%`); removing repair (`P6_LOO_NO_REPAIR`) stays exact at **`96.88%`** (`930/960`). Thus `BF5` and `G1_SHAPE` are genuinely complementary (+`5.21` to `+8.34` pts union lift).
- **`H-Q13` — What remains inaccessible inside `AR_FRESH` (`1..=6` vs `>6`)?**  
  Under `P6_UNION`, **`11/12` `AR` cohorts hit `100.0%` (`62.5%` on `AR03_lowercase_ordinary_names`: `50/80`)** — meaning **`30/30` supported-length misses** sit cleanly inside lowercase ordinary names (`AR03`), while all **`80/80`** all-length remaining misses sit structurally inside `AR09_long_spans_gt6`.
- **`H-Q14` — Does `BF5` beat a uniform same-budget baseline (`NC17` / random control)?**  
  **Yes (`4.17x` gain).** `CONTROL_RANDOM_SAME_BUDGET_B02` recovers **`21.98%`** (`211/960`) vs `BF5` **`91.67%`** (`880/960`) and `P6_UNION_B02` **`96.88%`** (`930/960`).

### C. Pareto Frontier `B01..B05`, Calibration & Factorial Decomposition (`H-Q15`–`H-Q21`)
- **`H-Q15` — How does accessibility trade against candidate density across `B01..B05` (`Stage D`, `AR-G5`)?**  
  Across `BF5`: `B01 (0.10) = 75.00%` at `3.19` cands/doc (`477.8` gains/1k extra cands); `B02 (0.25) = 91.67%` at `7.49`/doc; `B03 (0.50) = 92.60%` at `14.23`/doc; `B04 (1.00) = 95.94%` at `22.47`/doc. Across **`P6_UNION`**: `B01 = 66.67%` (`10.12`/doc); **`B02 = 96.88%` (`13.26`/doc, `49.3` gains/ms, `0` P0 lost)** — saturating all `930/960` recoverable spans cleanly without needing `B03` (`20.21`/doc) or `B04` (`26.25`/doc).
- **`H-Q16` — Does frozen `A3_LOGISTIC` stay competent on newly exposed spans (`AR-H06`)?**  
  **Yes (`SUPPORTED_WITHIN_SCOPE`).** Switching proposals from `P0` (`T00`) to `P6_UNION` (`T01`) with zero downstream weight changes lifts `AR_FRESH` `exact_span_F1` **`0.1026 -> 0.4444`** (`480` exact TPs vs `60`) and `R5` **`0.5714 -> 0.8649`** (`320/320` exact TPs).
- **`H-Q17` — Did matched retraining with mined negative spans (`789` derived negatives) help (`AR-H07`, `Stage E`)?**  
  **Mixed/Partially Refuted (`NOT_SUPPORTED` for Cal `tau=0.80`).** At raw `0.50`, `T11_RAW050` lifts `AR_FRESH` exact precision `0.4286 -> 0.5581` (`eF1 = 0.5053`, trailing partial FPs drop `420 -> 160`; `R5 eF1 = 0.8840`, trailing partials `16 -> 0`). Under frozen calibration `tau = 0.80` (`T11_CAL`), precision reaches `1.0000` (`0` FPs) on all tiers (`DEV_ORIGINAL eF1 = 0.9805`), **yet `AR_FRESH` recall plunges to `0.2115` (`eF1 = 0.3492`, `novel_recall = 0.18`)**, failing **`AR-G4`**.
- **`H-Q18` — Isolate `P(A)`, `P(D | A)`, and `P(T | D, A)` strictly (`AR-G7`)?**  
  - `AR_FRESH T01`: `P(A) = 0.8942` (`0.9688 <=6`), `P(D|A) = 0.5161`, **`P(T|D,A) = 0.1875`**.  
  - `AR_FRESH T11_RAW050`: `P(A) = 0.8942`, `P(D|A) = 0.5161`, **`P(T|D,A) = 0.2042`**.  
  - `AR_FRESH T11_CAL`: `P(A) = 0.8942`, **`P(D|A) = 0.2366`**, `P(T|D,A) = 0.2045`.  
  - `DEV_ORIGINAL T11_CAL`: `P(A) = 1.0000`, `P(D|A) = 0.9617`, **`P(T|D,A) = 1.0000`**.
- **`H-Q19` — Why does `AR-G4` fail while `non_entity_false_admissions` stays `0`?**  
  `neFA = 0` everywhere (`160/160` explicit non-entities rejected cleanly across all treatments). Failure concentrates on true entities whose unfamiliar context drives existence margins slightly below `Split::Calibration` `tau = 0.80`, *plus* `420` (`T01`) / `160` (`T11_RAW050`) trailing-partial spans and unseen type markers (`382–390` exact-span typing errors on `AR_FRESH`).
- **`H-Q20` — Did Stage F nested-safe suppression distort calibrated predictions?**  
  **No.** On both `DEV_ORIGINAL` (`754 == 754`) and `AR_FRESH` (`220 == 220`), Stage F suppression introduces zero regressions and preserves nested safety (`AR-F` sweep monotonic `0.6555 -> 0.9845` on `Split::Calibration`).
- **`H-Q21` — Why do downstream `lowercase_entity_recall` and `nested_entity_recall` read `0.0000` on `AR_FRESH`?**  
  Even when `P6_UNION` puts `81.25%` lowercase and `100%` nested entities in candidate space, frozen/S32 `A3_LOGISTIC` weights depend on capitalized initial-token cues and suppress sub-spans overlapping higher-scoring enclosing frames (`C0..C4` feature & margin structure). Fixing this belongs to downstream modeling (`DV-00A.3b`).

### D. Computational Economics, Prefix Reuse & First-Contact Scaling (`H-Q22`–`H-Q26`)
- **`H-Q22` — Does `P6_UNION` satisfy the `<= 50 ms p50 / <= 100 ms p95` Shortrun target (`AR-H08`, `AR-G6`)?**  
  **Yes at `P6_UNION_B02`** (**`42.6601 ms p50`, `46.0014 ms p95`, `47.4000 ms max`**; `BF5 = 34.74 / 45.38 ms`; `BF4 = 22.86 / 24.71 ms`), though `P6_UNION_B03` (`81.47 / 91.16 ms`) exceeds `50 ms`, and all measurements carry **`PROVISIONAL_PARTIAL_ISOLATION`**.
- **`H-Q23` — Did token-level prefix sum `F(i,j)` reduce end-to-end Shortrun time (`AR-H09`)?**  
  **Only partially.** Constructing `psi(i)` prefix tables in `prepare_doc` costs **`6.7135 ms`** vs **`0.2611 ms`** for naive slice rescanning without `prepare_doc` over `125,664` `len<=6` intervals (`a0_canon_tokenize = 5.9195 ms`, `downstream_c0_c4_a3 = 7.1168 ms`).
- **`H-Q24` — How does execution scale with bytes, OOV, triggers, long sentences & overlaps (`W0..W10`)?**  
  Linearly across `1x -> 2x -> 4x` bytes (`39.67 -> 81.43 -> 165.58 ms` on `P6_B02`). High-OOV same-doc `psi` adds sub-ms overhead (`2.02 -> 2.82 ms`), and full `W8_high_oov` hits `53.36 ms p50`. Only extreme candidate floods (`W6` `69.21 ms`, `W7` `130.08 ms`, `W9` `66.58 ms`, `W10` `110.37 ms`) push past `50 ms`.
- **`H-Q25` — What are exact retained memory & allocation profiles?**  
  Retained state: `DV-BF = 65,584 B`, `BILOU = 82,120 B`, `P4_G2 = 43,724 B` (`949` collisions). Peak WS on `W1_shortrun` = `24.72 MB` (`29,631` allocs / `9.27 MB` transient per scan for `P6_B02` vs `9,672` allocs / `3.23 MB` for `P0_A3`).
- **`H-Q26` — Is a selectivity layer (`A5`) empirically justified next?**  
  **Yes — selectively.** `BF5` + `P6_B02` already hit `<= 46 ms` on standard text, but reducing `W6..W10` (`22k–44k` cands) and `B03` (`35k` cands) back under `50 ms` motivates targeted `A5` candidate scheduling and fused tokenization/`psi` construction.

### E. Integrity, Controls, Cross-Lab Lineage & Next-Camp Disposition (`H-Q27`–`H-Q31`)
- **`H-Q27` — Did all 20 negative controls and deterministic replay pass (`AR-G0`, `AR-G8`)?**  
  **`20/20 PASS`** (`NEGATIVE-CONTROL-RECEIPT.json`), including `NC01` permutation drop (`1 -> 0`), `NC06..07` UTF-8 exact offsets (`bad_utf8 = 0`, `bad_slice = 0`), `NC18` identical two-pass SHA-256 (`81a0ed909bde599fb9f47376ea2254189845c21fc508a0751a7edc2d787f52cf`), and `NC20` zero production/Alex/parent edits.
- **`H-Q28` — Were source, dependency, and supervision provenance pinned (`AR-G9`)?**  
  **Yes (`SOURCE-FREEZE.json`, `SUPERVISION-LEDGER.json`, `POPULATION-MANIFEST.json`).** `[dependencies]` empty (`0` external crates, `cargo clippy` `0` warnings, `34/34` tests pass), `rustc 1.96.0 (ac68faa20 2026-05-25)`, `S8 = 40`, primary `S32 = 160` (`+ 592` P0 / `789` P6 derived negatives), `S128 = 640`, `0` protected eval/neural weights.
- **`H-Q29` — How do cross-lab lessons (FIREFLY `SBP-06`, `CA-3`, `FPI-SEAM-01G`, `Presentation Order`, `CLAUDIA`) constrain this design?**  
  Honored `SBP-06`/`FPI-SEAM-01G` admission vs evidence separation (`authority = proposed`), avoided fragile order-dependent greedy sequence collapse (`P3_BILOU` failing `AR06` nested spans like presentation-order pathology), and enforced hash-verified per-process randomized timing discipline (`Stage G`).
- **`H-Q30` — Were Camp III-B.1's scope boundaries respected without entering Camp III-B.2 (`DV-00A.3b`) or `A5` (`DV-00A.3c`)?**  
  **Strictly observed.** No type-generalization architecture (`DV-00A.3b`), dynamic adaptive scheduling (`DV-00A.3c`), `A6`, or generational mutation was implemented; execution stopped cleanly after `DV-00A.3a` closeout.
- **`H-Q31` — What is the formal terminal recommendation to Scientist 1 & Scientist 2?**  
  1. **Accept `P6_UNION_B02` (`BF5 + G1_SHAPE + P0`, `96.88%` `1..=6` accessibility, `0` P0 loss, `42.66 ms` provisional Shortrun p50)** as the verified candidate proposal substrate.  
  2. **Discard `P4_G2_ASSOCIATION` (`< G_SHAM`) and `P5` repair (`0` recoveries)** from future proposal pipelines.  
  3. **Commission Camp III-B.2 (`DV-00A.3b`)** to resolve OOD existence calibration (`tau = 0.80` over-abstention), lowercase/nested downstream recognition (`0%` in `A3`), and conditional typing collapse under marker shift (`P(T|D,A) = 0.20`), optionally paired with fused single-pass `psi` + selective `A5` filtering for dense (`W6..W10`) streams.

---

## 3. Gate Summary (`AR-G0` .. `AR-G9`)

| Gate | Requirement | Status | Key Measured Evidence |
|---|---|---|---|
| `AR-G0` | `20/20` negative controls + info firewall | **PASS** | `all_20_pass: true`, `firewall_pass: true` |
| `AR-G1` | Entity `1..=6` accessibility `>= 85%` on `AR_FRESH` | **PASS** | `P6_UNION_B02/B03 = 96.88%` (`930/960`); `BF5_B02 = 91.67%` |
| `AR-G2` | `0` lost `P0` candidates in union | **PASS** | `lost_p0_entities = 0` across `BF5` and `P6_UNION` |
| `AR-G3` | Fresh exact-span F1 improved over frozen `P0+A3` | **PASS** | `T01 = 0.4444`, `T11_RAW050 = 0.5053` vs `T00 = 0.1026` |
| **`AR-G4`** | Fresh precision `>= 80%` and novel recall `>= 60%` | **FAIL** | `T11_CAL`: Precision **`100.00%`**, Novel Recall **`18.00%`** (`T11_RAW050`: `55.81%` P / `44.00%` R) |
| `AR-G5` | Measured Pareto frontier `B01..B05` | **PASS** | `STAGE-D-FRONTIER.json` (`B01..B05` captured with deferral loss) |
| `AR-G6` | Full combined Shortrun `p50 <= 50 ms`, `p95 <= 100 ms` | **PASS** | `P6_UNION_B02`: **`42.6601 ms p50`**, **`46.0014 ms p95`** (`PROVISIONAL_PARTIAL_ISOLATION`) |
| `AR-G7` | Separate `P(A)`, `P(D\|A)`, `P(T\|D,A)` factorial attribution | **PASS** | `STAGE-E-FACTORIAL.json` across `T00/T01/T10/T11` |
| `AR-G8` | Deterministic execution & independent replay | **PASS** | `90/90` identical outputs; `replay_bf5_sha256` exact match |
| `AR-G9` | Complete supervision, source & population provenance | **PASS** | `SOURCE-FREEZE.json`, `POPULATION-MANIFEST.json`, `SUPERVISION-LEDGER.json` |
