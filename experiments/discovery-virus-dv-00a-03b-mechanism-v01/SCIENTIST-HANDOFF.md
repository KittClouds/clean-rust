# Scientist Handoff — Discovery Virus IV (`DV-00A.3b-M · 35 Required Questions`)

**Campaign:** `discovery-virus-dv-00a-03b-mechanism-v01` | **Terminal Disposition:** `MECHANISM_SUPPORTED__COMPUTATIONAL_ECONOMY_UNRESOLVED`  
**Executive Executable Pin:** `executable_sha256 = f7ca04c3846e4b2a5c0458d8d4bcaf92e931f9e12b0da745a43e28517bb08198` (`rustc 1.96.0`)  
**Evidence Basis:** All answers below cite direct observed receipts (`STAGE-M0-ANATOMY.json`, `STAGE-M1-M9-RESULTS.json`, `STAGE-M5-SUPERVISION.json`, `RESOURCE-FRONTIER.json`, `MATHEMATICAL-VERIFICATION-RECEIPT.json`, `NEGATIVE-CONTROL-RECEIPT.json`, `ACQUISITION-ADAPTER-VALIDATION-RECEIPT.json`, `GATE-DISPOSITION.json`). Unrun/Atlas-blocked items are flagged explicitly.

---

## I. Admission and Representation (`Q1–Q8`)

1. **Was the parent failure primarily ranking-limited or calibration-limited?**  
   **Strictly ranking-limited (`RANKING_LIMITED`)** ([ADMISSION-RANKING-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/ADMISSION-RANKING-ATLAS.md)). In Stage M0.3 on `AR_FRESH`, `450` accessible rejected exact mentions had median `0.0633` (`T01`) / `0.1704` (`T11`), below `INCORRECT_PARTIAL_SPAN` (`max 0.8253 / 0.7308`), `DISJOINT_FALSE_POSITIVE` (`max 0.6968 / 0.6289`), and `EXPLICIT_NON_ENTITY` (`median 0.2258 / 0.2192`).
2. **Could any retrospective parent threshold satisfy AR-G4?**  
   **No.** `any_retrospective_tau_satisfies_arg4 = false` across all thresholds `tau in [0.00, 1.00]` for both `T01_FROZEN_A3` (best F1 `0.6076`, max novel recall `0.4400` at `P >= 0.80`) and `T11_RETRAINED_A3` (best F1 `0.6154`, max novel recall `0.4400` at `P >= 0.80`).
3. **Did independently trained admission outperform algebraic probability factorization?**  
   **Yes (`GA-H01 SUPPORTED`).** Under matched parent `C0..C4` ABI and `GA_ACQ` data, `M2_FACTORIZED_PARENT_ABI` achieved `eF1 = 0.8854 / jF1 = 0.6254` vs `M0_ALG_FACTOR_T11_050` (`eF1 = 0.5310 / jF1 = 0.3894`) and `M1_JOINT_ALG_FACTOR_050` (`eF1 = 0.7329 / jF1 = 0.5303`).
4. **Did it outperform matched multiclass refitting?**  
   **Yes.** `M2_FACTORIZED_PARENT_ABI` (`P = 0.9085, eF1 = 0.8854, jF1 = 0.6254`) and `M4_BALANCED_BC3` (`P = 0.9078, eF1 = 0.8813, jF1 = 0.6998`) substantially exceeded `M1_JOINT_REFIT_ARGMAX` (`P = 0.6077, eF1 = 0.6923, jF1 = 0.5551`).
5. **Which features caused excessive orthographic dependence?**  
   Raw capitalization/surface features in frozen `C0..C4` (`SHAPE_UPPER_START`, `SHAPE_ALL_UPPER`, cased literal tokens) collapsed `M0` lowercase recall to **`0/36` (`0.0000`)** on `GM01` and `0/16` counterfactual invariance (`M2_PARENT_ABI`). Enabling `Lane 6` `case_invariant_shape`, `char_affixes`, `context_backoff`, and `mask_orthography`/`mask_surface_identity` raised accessible lowercase recall to `0.7500` (`M4`)–`1.0000` (`M5`) and `M2_GEN_ABI = 0.8056`.
6. **Did counterfactual learning improve invariance?**  
   **Yes (`GA-H04 SUPPORTED`), via data augmentation + masked features — NOT via explicit `L_inv`.** Contrast invariance jumped from `0/16` (`M2_PARENT_ABI`) to **`16/16`** (`M3_CF_ORDINARY_NO_LINV`, `M3_CF_INVARIANT_WITH_LINV`, `M4_BALANCED`), while adding `L_inv` produced identical `0.8889` eF1 (`no additional gain`).
7. **Did valid label-changing contrasts remain distinguishable?**  
   **Yes, under balanced training (`M4_BALANCED`).** `M4_BALANCED` distinguished **`8/8` (`100%`)** label-changing contrasts (vs `2/8` in unbalanced `M3` and `0/8` in `M2_PARENT_ABI`).
8. **What information remained insufficient for reliable recognition?**  
   Three areas: (a) `GM02_ordinary_word_names` had **`0/36` accessible** in frozen `P6_B02` (structural sensing blind spot outside learner control); (b) `GM10` un-disambiguated ambiguous public twins lacked context to separate types (`0/72` abstained at `tau_type = 0.45`, though `72/72` admitted and recovered `24/24` exact once disambiguated); (c) `GM05` (`47/72`) & `GM04` (`63/72`) unseen contextual syntax.

---

## II. Boundaries and Typing (`Q9–Q15`)

9. **Did local compatibility remove incorrect partial spans?**  
   **Yes (`GA-H03 SUPPORTED`).** `M4_BALANCED_BC3` reached `P = 0.9078, eF1 = 0.8813` (`GM03_nested_vs_partial = 144/144`, `0` `explicit_ne_false_admissions`) vs `M1_JOINT` `P = 0.6077`.
10. **Were valid nested entities preserved?**  
    **Yes.** `BC3_PAIR_COMPAT` preserved **`144/144` (`1.0000`)** accessible nested gold entities across `GA_MECHANISM_FRESH`, whereas `BC2_UNARY` and `BC4_FLAT_DP` both collapsed nested recall to **`0/144` (`0.0000`)**.
11. **Did pair-dependent features add capability beyond unary ranking?**  
    **Yes.** Pairwise geometric features (`exact_nested`, `partial_overlap`, `left/right_margin`, `span_ratio`, `score_diff`, `anchor_cap_diff`) over `2,024` `LocalCandidateIndex` pairs lifted eF1 from **`0.7713` (`BC2_UNARY`) to `0.8813` (`BC3`)** (`+0.1100 eF1`, `nested 0.0000 -> 1.0000`).
12. **Did admission remain independent of type uncertainty?**  
    **Yes (`GA-H02 SUPPORTED`).** Admission depends solely on `q(x) = sigma(w_e^T x + b_e)`: on `GM08_entity_known_type_unknown`, `M4_BALANCED_BC3` admitted **`72/72` (`100%`)**, and across `GA_FRESH` issued `15/72` `ENTITY_TYPE_UNKNOWN` flags without suppressing entity admission.
13. **How was unsupported ontology distinguished from known type?**  
    Via an explicit observable feature-coverage / OOD support guard combined with entropy/margin checks (`EntityOutOfOntology`), NOT softmax confidence alone. On `GM09`, `M4` flagged `8/72` (`GA-H10 = PARTIALLY_SUPPORTED`, indicating stronger coverage separation is still needed).
14. **Did conditional typing generalize across unfamiliar markers?**  
    **Yes (`GA-G4 PASS`).** Identifiable admitted type accuracy reached **`0.9412`** (`M4_BALANCED_BC3`, vs frozen parent `0.5909`; `GM04 = 63/63`, `GM06 = 71/72`, `GM07 = 72/72`).
15. **What residuals remain in lowercase and nested populations?**  
    In lowercase `GM01` (`36` accessible / `72` gold), `M4` missed **`9/36`** accessible spans (`0.7500`), while **`36/72` (`GM01`) + `36/36` (`GM02`) = `72`** lowercase/ordinary gold spans were never proposed by frozen `P6_B02`. Valid nested mentions in `GM03` had **`0/144` residuals** under `BC3` (`144/144`).

---

## III. Supervision and Acquisition (`Q16–Q21`)

16. **Which selection policy purchased the most competence at matched label cost?**  
    In Stage M5 fixed `S32 + 32` docs: **`SG1_RANDOM_PERMISSIBLE` achieved highest exact F1 (`0.6395`)**, **`SG2_FIXED_DIVERSE_STRATA` achieved highest `AP = 0.8078`** (`eF1 = 0.5234`), and **`SG4_DIVERSITY_DENSITY` achieved highest diversity-weighted F1 among adaptive selectors (`0.5687`, recall `0.5423`)** — all beating `SG0` (`0.3303`) and `SG5` (`0.4412`).
17. **Did diverse supervision outperform random supervision?**  
    **Mixed (`No` on eF1, `Yes` on AP):** `SG2_FIXED_DIVERSE_STRATA` led in `AP = 0.8078` vs `SG1_RANDOM` `0.7762`, whereas `SG1_RANDOM` (`0.6395` eF1) outperformed `SG2` (`0.5234`) and `SG4` (`0.5687`) in single-threshold F1 at `S32`.
18. **Did informative additional labels outperform redundant labels?**  
    **Yes at `>= +16` docs (`GA-H06 SUPPORTED`):** On `160+`, `INFORMATIVE_SG4` reached **`0.6294` eF1 (`+16`)** and **`0.5605` (`+32`)** vs `REDUNDANT_SG5` **`0.4016` (`+16`)** and **`0.4575` (`+32`)** (at `+8`, redundant briefly edged `0.4120` vs `0.3894`).
19. **How much additional information was required to recover missing competence?**  
    Adding `+16` informative docs (`80` derived negatives, `214,848 B` retained) jumped eF1 from `0.3303` (`+0`) to `0.6294`; full `384`-doc `GA_ACQ` (`1,831` negatives, `242,788 B`) reached **`0.8813`**. For `GM10` twins, **`24` disambiguating docs** restored **`24/24` exact (`eF1 = 1.0000`, `jF1 = 0.8750`, `AP = 1.0000`)**.
20. **Did shared/local specialization outperform ordinary pooled learning?**  
    **No (`GA-H08 = NOT_SUPPORTED`).** `M5_SHARED_LOCAL_BC3` (`eF1 = 0.8670, P = 0.8253`) underperformed pooled `M4_BALANCED_BC3` (`eF1 = 0.8813, P = 0.9078`) and lost OOO/unknown abstentions (`0/72`).
21. **Which mechanisms failed to demonstrate their additional value?**  
    Three: (a) **`M5_SHARED_LOCAL`** (`0.8670 < 0.8813`); (b) **explicit `L_inv` loss in `M3_CF_INVARIANT`** (tied `M3_ORDINARY` at `0.8889`); (c) **`SG3_UNCERTAINTY_SELECTED` alone** (highest signature redundancy `183`, `eF1 = 0.5280` < random `0.6395`).

---

## IV. Computational Execution (`Q22–Q27`)

22. **Did independent recognition responsibilities share one physical scoring traversal?**  
    **Yes (`5`-channel `s(x) = [w_e^T; W_t] x + b` in `K3`/`K4`),** eliminating all scoring allocations (`0` allocs / `0 B` vs `2,546` / `5.06 MB` in `K0`/`K1`).
23. **Was optimized/reference parity established?**  
    **Yes (`GA-G10 PASS`).** `max |Δ logit| vs f64 K0 = 7.024e-7 <= 1e-4`, `0 / 1,799` decision mismatches, `fd_err = 3.265e-11`, `masked_label_zero_grad_verified = true`.
24. **What is the complete Shortrun p50 and p95?**  
    Under `PROVISIONAL_PARTIAL_ISOLATION` (`47.61%` background CPU): `P6_B02_M2_STREAMED_K3 = 53.709 / 71.643 ms`, `M2_COMPILED_K4 = 61.789 / 79.620 ms`, `M2_BC3_FULL_K4 = 69.900 / 79.608 ms` (**`GA-G9 FAIL`** vs `50 ms` p50 target).
25. **What retained state is required?**  
    **`242,788` bytes (`~237 KiB`)** for pooled `M4` sparse weights across `5` heads + `BC3` compatibility weights (`165–221 KiB` across M5 policies), zero neural checkpoints.
26. **What are the major stress-workload bottlenecks?**  
    `W10_nested_overlap_stress` (`44,447` cands, `219.74 ms p50`), `W7_long_sent_delimiter` (`22,842` cands, `216.00 ms p50`), `W9_entity_free_background` (`26,805` cands, `122.42 ms p50`), and preserved `W7_ORIG_RUNON_25K` (`stopped_by_bound = true` at `~60.5–61.0 ms`).
27. **What computational responsibilities should A5 investigate?**  
    **Selective execution / early candidate triage:** `P6_B02` extraction + feature assembly (`29,550` allocs / `8.59 MB` on `W1_shortrun`, `44,447` overlaps on `W10`, `26,805` on entity-free `W9`) dominates total time while kernel scoring takes only `~5.7–6.5 ms`. `A5` should investigate fast pre-filtering or gated `P6`/boundary dispatch on low-information windows.

---

## V. Atlas Readiness (`Q28–Q35`)

28. **Is the read-only acquisition adapter operational?**  
    **Yes (`GA-G11 PASS`).** `dv-acquisition-v1` validated **`12/12`** synthetic fixtures (`FIX01–FIX06` accepted producing `7` masked `TrainingExample` items; `FIX07–FIX12` rejected fail-closed).
29. **What annotation responsibilities does it require from the Atlas?**  
    Immutable UTF-8 byte offsets + SHA-256 (`coordinate_origin`), provenance (`annotation_contract_id`, `root_id`, `partition in {acquisition, calibration}`), `ontology_mapping_version = dv-ont-k4-v1`, nested `boundary_relations`, and explicit non-entity negative markers.
30. **Which supervision masks and provenance fields are mandatory?**  
    `document_id`, `document_content_sha256`, `root_id`, `partition`, `annotation_authority` (`model_generated` rejected), and per-observation `entity_supervision_available` + `type_supervision_available` boolean masks.
31. **Can the mechanism consume independently grounded data without architectural modification?**  
    **Yes for ingestion/training mechanics (`dv-acquisition-v1` + masked loss Verified); No without tuning for operating-point policies (`GA-G7`, `GM10`).** Architectural interfaces require zero changes to ingest Atlas `acquisition`/`calibration` manifests, though mixture calibration (`GA-G7`) and `tau_type` twin deferral (`GA-H10`) must be tuned empirically on admitted Atlas streams rather than assumed solved.
32. **What remains blocked by the unfinished Atlas?**  
    Real natural-language transfer metrics (`eF1`/`jF1` on human prose), real `P6_B02` candidate coverage on open-domain text (analog of `GM02`), natural ambiguity calibration rates, and real `CAL` transport across Few-NERD / GUM / LitBank partitions.
33. **Which experiments should be performed first at the rendezvous?**  
    (1) `dv-acquisition-v1` dry ingestion & `P6_B02` candidate-coverage census on Atlas `acquisition` (quantifying natural `GM02`-style uncapitalized misses); (2) matched-budget factorial (`S32`/`S128` natural vs synthetic, `SG1` vs `SG2`/`SG4`, `M4_BALANCED_BC3` vs `M1_JOINT`); (3) `DEV + Atlas-CAL` mixture calibration (`GA-G7` fix) & `tau_type` twin calibration; (4) quiet-host `< 10%` CPU `W1_shortrun` re-timing (`GA-G9`).
34. **Which findings are controlled-mechanism results rather than linguistic generalization?**  
    **All** measured F1, typing, contrast, and `S32/+16` gains (`M4 eF1 = 0.8813`, `idT = 0.9412`, `nested = 144/144`, `16/16` & `8/8` contrasts, `GM10 24/24`) are **controlled synthetic-mechanism proofs** on `GA_MECHANISM_FRESH` and `12` synthetic adapter fixtures (`0` natural Atlas documents touched).
35. **Is `DV-00A.3b-L` scientifically justified?**  
    **Yes — justified strictly as a gated, hypothesis-driven rendezvous (`MECHANISM_SUPPORTED__COMPUTATIONAL_ECONOMY_UNRESOLVED`).** The mechanism branch proved `q(x)` factorization (`0.8813` vs `0.6923`), `BC3` nesting (`100%`), masked `0.0` gradients, and `12/12` adapter validation, while honestly isolating `GA-G7`, `GA-G9`, `GM02` sensing, and `GM10` twin deferral as exact diagnostic targets for `DV-00A.3b-L` and `A5`.
