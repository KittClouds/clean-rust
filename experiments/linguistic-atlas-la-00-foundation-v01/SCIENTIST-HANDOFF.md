# Scientist Handoff Report — THE LINGUISTIC ATLAS (`LA-00–LA-01`)

**Campaign:** `linguistic-atlas-la-00-foundation-v01`  
**Authorization:** `OWNER_GO__CONSTRUCT_GROUNDED_LINGUISTIC_ACQUISITION_BANK`  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research and dataset construction only  
**Terminal Disposition:** **`LINGUISTIC_ATLAS_V01_CONSTRUCTED__QUALIFICATION_CUSTODY_PENDING`**

---

## 1. Executive Synthesis

THE LINGUISTIC ATLAS (`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\`) has been constructed on Drive D: as an independently governed, multi-ontology grounded linguistic environment for Kinetic Kammi (`175,791` canonical documents, `4,583,181` tokens, `513,564` native observations, `9,500` contrastive teaching records, `3,500` grounded `NON_ENTITY` intervals, `142.96 MiB` total physical footprint). Every `DV-00A.3b` acquisition budget (`S8 = 40`, `S32 = 160`, `S128 = 640`, `S512 = 2,560`) is materialized via lightweight reference manifests (`1.43 MiB`) with zero shortfalls, zero hidden teacher labels, zero official benchmark `test` files on disk, `0` invalid UTF-8 byte intervals, and `25/25` integrity controls passing. Independent qualification (`Atlas-Q`) remains explicitly uninstantiated (`HOLD`) pending an authorized Qualification Custodian.

---

## 2. Terminal Scientist Handoff Answers (Section 22)

### A. Data Foundation
1. **Exact canonical Atlas location on Drive D:** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\` (verified no prior `Kinetic-Kammi\Research-Banks\` convention existed on Drive D:).
2. **Relevant existing laboratory banks:** `DEV_ORIGINAL` (`3,840` docs), `R5_EXPOSED` (`480` docs), and `AR_FRESH` (`960` docs) in `discovery-virus-dv-00a-03a-accessibility-ridge-v01` (referenced read-only in `Atlas-C`), plus `ff-s15-bank-*` / `bank-v5-methodology` / `ctg-01-bank-07-p0` methodology patterns (`0` natural-language text overlap, `0` mutations).
3. **Admitted public corpora:**
   - `ADMIT_PRIMARY`: **Few-NERD** (`supervised/train+validation`, `150,591` docs, `389,157` obs) and **GUM V12.2.0** (non-reddit `train+dev`, `227` docs, `64,461` obs).
   - `ADMIT_RESTRICTED`: **WNUT 2017** (`train+dev`, `4,403` docs, `2,811` obs — restricted internal Drive D: storage due to social-media UGC provenance).
   - `ADMIT_SECONDARY`: **LitBank** (`100` fiction docs, `13,912` obs), **CrossNER** (`5` target domains `train+dev`, `2,821` docs, `16,478` obs), **MultiCoNER V2 English** (`en_train+en_dev`, `17,649` docs, `26,745` obs).
4. **Restricted, quarantined, or rejected:**
   - `GUM/reddit` (`16` docs): **`QUARANTINE_LICENSE`** (text redacted `___` + Reddit User Agreement).
   - `CrossNER/conll2003`: **`QUARANTINE_LICENSE`** (Reuters RCV1 LDC license).
   - `knowledgator/GLINER-multi-task-synthetic-data`: **`REJECT_WITHIN_SCOPE`** (Llama 3 8B pre-annotated; violates No Hidden Teacher rule).
   - `knowledgator/gliclass-v3-logic-dataset`: **`METHODOLOGICAL_REFERENCE_ONLY`** (classification/NLI without byte-offset spans; used only for `TEACHING-RECORD-SCHEMA.json`).
   - All official `test` / `test2` splits: excluded at acquisition (`0` files on disk).
5. **Remaining licensing/provenance limitations:** GUM `essay`, `fiction`, `letter`, `podcast`, and `whow` carry `CC-BY-NC-SA` (non-commercial); `conversation` carries Santa Barbara Corpus non-commercial terms; WNUT 2017 carries UGC `@user` privacy / non-redistribution limits; CrossNER repo MIT tag coexists with Wikipedia `CC-BY-SA` underlying text.
6. **Available grounded natural-language supervision:** `513,564` total native observations (`386,271` `ENTITY_TYPED`, `68,406` `ENTITY_OUT_OF_ONTOLOGY`, `1,441` `ENTITY_TYPE_UNKNOWN`, `57,446` `UNANNOTATED` common/pronominal), plus `3,500` grounded `NON_ENTITY` spans and `9,500` `Atlas-B` contrastive records (`128,367` acquisition docs / `22,546` calibration docs / `24,878` dev-eval docs).
7. **Full documents vs. isolated sentences:** **GUM (`227` docs, `12,889` sentences)** and **LitBank (`100` docs, `8,562` sentences)** provide full multi-paragraph documents (`327` total); Few-NERD, WNUT17, CrossNER, and MultiCoNER V2 (`175,464` docs) are sentence-level.
8. **Meaningful nested annotations:** **GUM (`24,901` nested inner mentions)** and **LitBank (`2,143` nested inner mentions)** = **`27,044`** total nested inner spans inside `19,007` outer spans.

### B. Linguistic Coverage
9. **Territories absent from earlier DV synthetic populations:** Genuine natural-language prose across `24` registers/genres, recursive nested NPs (`27,044`), unannotated common/pronominal mentions (`57,446`), out-of-ontology categories (`68,406`), explicit unknown types (`1,441`), UGC social media noise, long-tail singletons (`201,276` distinct surfaces), and technical AI/science vocabulary.
10. **Lowercase entities:** `27,268` `ENTITY_TYPED` (`24,178` MultiCoNER V2 EN, `1,568` Few-NERD, `894` GUM, `407` WNUT17, `221` CrossNER).
11. **Ordinary-word names:** `2,794` `ENTITY_TYPED` spans matching 39 ambiguous ordinary words (`apple`, `may`, `march`, `ford`, `hope`, `bridge`, etc.) + `1,000` `entity_vs_common_nominal_same_surface` pairs.
12. **Singleton entities:** `201,276` singleton lowercase surfaces out of `264,553` distinct surfaces (`76.08%`).
13. **Nested entities:** `27,044` inner spans (`GUM` + `LitBank`) and `4,000` `valid_nested_pair` contrastive records in `Atlas-B`.
14. **Technical and scientific language:** CrossNER `ai` (`450` docs) + `science` (`650` docs) + GUM `academic` (`16` docs) + GUM `textbook` (`13` docs), contributing domain types (`algorithm`, `programlang`, `chemicalcompound`, `enzyme`, `protein`, `astronomicalobject`).
15. **Unfamiliar semantic types:** `68,406` `ENTITY_OUT_OF_ONTOLOGY` across `Disease`, `Symptom`, `Event`, `Time`, `Abstract`, `Substance`, `ChemicalCompound`, `AstronomicalObject`, `Award`, `Law`, etc., plus `1,441` `ENTITY_TYPE_UNKNOWN` (`CrossNER:misc`).
16. **Poorly represented DV failure territories:** Uncapitalized ordinary-word proper names in natural mixed-case prose remain sparse (`< 500`, since MultiCoNER's lowercase spans stem from benchmark lowercasing); only CrossNER explicitly labels `ENTITY_TYPE_UNKNOWN` (`0.28%`); GUM/LitBank multi-paragraph documents contain zero entity-free documents (no-entity docs come from sentence-level Few-NERD `20,220` + WNUT17 `2,547`).
17. **Genuinely complementary corpora:** All 6 corpora contribute non-overlapping capabilities (see `CROSS-SOURCE-COMPLEMENTARITY-ATLAS.md`).

### C. Annotation Integrity
18. **Where annotation contracts disagree:** GUM & LitBank include determiners (`the streets`), possessives, and common nominals (`the boy`), whereas Few-NERD, WNUT17, CrossNER, and MultiCoNER exclude common nominals and leading determiners (except fixed titles). Few-NERD excludes time/cardinals; GUM annotates `time`, `abstract`, `event`, `substance`, `animal`, `plant`.
19. **Clean DV mappings:** `person*`/`PER(named)` → `Person`; `organization*`/`ORG(named)` → `Organization`; `location*`/`GPE`/`LOC` → `Place`.
20. **Conditional mappings:** Few-NERD `building-*`, LitBank `FAC`, MultiCoNER `Facility`/`Station` → `Place`; WNUT `group` → `Organization`; `product*`/`object(named)`/`VEH(named)`/`algorithm`/`programlang` → `NamedArtifact`.
21. **Out-of-ontology categories:** `event-*`, `other-*`, `product-food` (Few-NERD); `abstract`, `event`, `time`, `substance`, `animal`, `plant` (GUM); `Disease`, `Symptom`, `AnatomicalStructure`, `Medication/Vaccine`, `MedicalProcedure`, `Food`, `Drink`, `Clothing` (MultiCoNER); `metrics`, `task`, `field`, `theory`, `chemical*`, `enzyme`, `protein`, `astronomicalobject`, `award`, `event` (CrossNER). (`misc` → `ENTITY_TYPE_UNKNOWN`).
22. **Unannotated vs. negative distinction:** `41,200` common nominals and `16,246` pronouns remain `UNANNOTATED`; `0` unannotated or out-of-ontology spans were converted to `NON_ENTITY`.
23. **Valid nested vs. incorrect partial spans:** `valid_nested_pair` (`4,000`) comes strictly from gold containment pairs (`parent_observation_ids`) in GUM/LitBank, whereas `exact_vs_partial_boundary` (`3,000`) truncates multi-token spans ONLY when the prefix is NOT an existing valid nested observation in that document.
24. **Independently justified negative supervision:** `3,500` sampled `NON_ENTITY` intervals extracted from GUM spans completely disjoint from ALL `Entity=` referring expressions (`GUM_COMPLETE_REFERRING_EXPRESSION_COMPLEMENT_V1`), plus `22,767` entity-free documents (`20,220` Few-NERD + `2,547` WNUT17 within named-entity scope).
25. **Original vs. reconstructed coordinates:** `227` GUM docs use `ORIGINAL_SOURCE_BYTES`; `100` LitBank docs use `SOURCE_CHARACTER_COORDINATES`; `175,464` token-only docs (`Few-NERD`, `WNUT17`, `CrossNER`, `MultiCoNER`) use `RECONSTRUCTED_TOKEN_BYTES` (`space_join_v1`).

### D. Acquisition and Teaching
26. **Reproducible `S8`, `S32`, `S128`, `S512` budgets:** Yes — `40`, `160`, `640`, and `2,560` grounded examples realized with **`0` shortfalls** across all 5 DV classes (`DV-SUPERVISION-BUDGETS.json`).
27. **Additional annotation exposure:** `S8` touches `39` docs (`+2,494` additional grounded annotations in those docs); `S32` touches `146` docs (`+6,444`); `S128` touches `539` docs (`+15,622`); `S512` touches `2,044` docs (`+32,080`).
28. **Economical recovery of natural contrastive examples:** Yes — `9,500` structured teaching records (`4,000` nested, `3,000` partial, `1,500` conflicting-type, `1,000` entity-vs-common) recovered deterministically in `< 22 s` without an LLM.
29. **Transforms requiring independent semantic validation:** `lowercase_entity_surface_transform_v1` remains `PROPOSED_UNVALIDATED` because lowercasing proper names can induce common-noun semantic ambiguity (`May`, `Ford`, `Hope`).
30. **Fair comparison of diverse vs. redundant supervision:** Matched `S128`/`S512` ID budgets contrasting `pool_diverse_refs.json` (round-robin across all 6 corpora & 24 genres) vs. `pool_redundant_refs.json` (repeated Wikipedia surfaces `freq >= 20`) while charging document-level annotation exposure in `SUPERVISION-LEDGER.json`.
31. **Priorities for future supervision acquisition:** (i) naturally lowercase proper names in mixed-case prose, (ii) additional `ENTITY_TYPE_UNKNOWN` / ambiguous boundary cases, (iii) domain-specific technical/scientific prose beyond CrossNER (`1,100` AI+Science docs), and (iv) custody-protected `Atlas-Q` natural evaluation documents.
32. **Ready for `DV-00A.3b` without neural teacher:** **Yes** for developmental acquisition, calibration, and dev-evaluation (`0` teacher labels; `25/25` integrity controls PASS); independent qualification awaits `Atlas-Q` custody.

### E. Governance and Economics
33. **Total physical storage footprint:** `149,904,529` bytes (`142.96 MiB`) on Drive D: (`6.98%` of `2.0 GiB` ceiling).
34. **Normalized representation footprint:** `67,159,812` bytes (`64.05 MiB`) across `documents.parquet` (`48.40 MB`), `observations.parquet` (`17.03 MB`), and `structural_layers.parquet` (`1.70 MB`).
35. **Task-specific view storage:** `1,495,361` bytes (`1.43 MiB`, `2.23%` of normalized size).
36. **Measured ingestion & retrieval costs:** Acquisition `26.10 s` (`54.57 MB`); normalization + UTF-8 check `110.70 s` (`801.8 MiB` peak traced mem); population/view build `22.04 s`; sequential `observations.parquet` scan `58.4 ms` (`8.79M obs/s`); `S512` view materialization `40.7 ms`; JSONL indexed random lookup `0.0214 ms` vs. Parquet predicate lookup `69.61 ms`.
37. **Shared documents without physical duplication:** Yes — verified (`1.43 MiB` view manifests referencing canonical Parquet IDs).
38. **All bulk files and caches retained on Drive D:** Yes — `LA-NC01` & `LA-NC02` PASS (`0` Drive C: session caches; pre-existing `2026-09-29` `gliclass` cache untouched).
39. **Remaining duplicate / cross-source contamination risks:** `8,451` normalized-text duplicate clusters (`20` cross-source) and `9,512` 6-gram prefix clusters exist *within* `Atlas-A`, clustered strictly inside single partitions (`0` cross-split norm duplicates). Surface vocabulary overlap across `acquisition` and `developmental_evaluation` (`17,512` lowercase types) is explicitly isolated into `G00`/`G01` vs. `G10`/`G11` cohorts rather than hidden.
40. **Unestablished qualification custody:** `Atlas-Q` (`ATLAS-Q-QUALIFICATION`) remains `HOLD` / `RESERVED_UNINSTANTIATED` pending an external Qualification Custodian.
41. **Protected evaluation boundaries preserved:** Yes — `0` official `test`/`test2` files downloaded, `0` sealed laboratory holdouts accessed.
42. **Unresolved scientific hypotheses:** Recognizer learning-curve efficiency (`ΔC(n)`), whether natural `S32`/`S128` rescues `DV-00A.3a` `AR-G4` (`tau = 0.80` calibration + lowercase/nested recall + conditional typing), and multi-organ runtime transfer remain open for `DV-00A.3b` and subsequent camps (`LA-H10` prospective only).
