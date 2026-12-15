# Partition Closure, Atlas-B & Nested Named-in-Named Audit (`LA-01R`)

**Receipts:** [PARTITION-CLOSURE-AUDIT.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/PARTITION-CLOSURE-AUDIT.json) · [ATLAS-B-CLOSURE-AUDIT.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/ATLAS-B-CLOSURE-AUDIT.json)

## 1. Document-Level Partition Closure (`175,791` Canonical Docs)

- **Exact & Structural Overlaps in V01:** `exact_norm_text_overlaps = 0`, `root_id_overlaps = 0`, `split_scoped_source_document_id_overlaps = 0`, `duplicate_family_overlaps = 0`, `sentence_substring_in_long_doc = 0`. *(Schema note: `few-nerd` `source_document_id` is a split-local 0-based sentence counter `train:0` vs `validation:0` and must always be scoped by `(source_id, source_split, source_document_id)`.)*
- **Near-Duplicate 6-Gram Prefix Cross-Partition Leaks Found & Quarantined:**
  - **`622`** cross-partition 6-gram prefix clusters detected (`312` `acq <-> dev_eval`, `318` `acq <-> cal`, `86` `cal <-> dev_eval`).
  - **`1,326` documents** quarantined via append-only `partition_closure_excluded = true` (`888` `NEAR_DUP_6GRAM_CROSSES_DEV_EVAL` + `438` `NEAR_DUP_6GRAM_CROSSES_CAL`).
  - **Post-Closure Residual Leakage:** **`0`** cross-partition near-duplicate clusters and **`0`** cross-partition `root_id` overlaps (`157,167` strict primary + `17,298` K1 + `1,326` excluded `= 175,791` conserved exactly).

## 2. `Atlas-B` (`9,500` Teaching Records + `3,500` GUM Complements) Remediation

- **Manifest Arithmetic Clarification:** V01 `ATLAS-B-MANIFEST.json` listed `total_teaching_records = 9,500` alongside `3,500` separate rows in `gum_grounded_non_entities.parquet` (`13,000` distinct rows across two files).
- **Critical Leakage Caught in V01 `teaching_records.jsonl` (`9,500` rows):**
  - **`2,538`** rows touched `calibration` or `developmental_evaluation` endpoints -> **EXCLUDED**!
  - **`407`** rows were `K1` (`MultiCoNER v2`) contaminated -> **EXCLUDED**!
  - **`44`** rows hit near-duplicate excluded docs -> **EXCLUDED**!
  - **Admitted Clean `admitted_teaching_records_v01.1.jsonl`:** **`6,511`** acquisition-closed rows (`3,379` `valid_nested_pair`, `1,952` `exact_vs_partial_boundary` [`D1`], `464` `entity_vs_common_nominal_same_surface`, `716` `conflicting_type_contrast`).
- **GUM `D1` Complement Concentration (`3,500` rows):** All `3,500` rows come from only **`49` unique GUM documents (`40` acquisition -> `2,751` admitted after removing `50` near-dup rows; `9` calibration; `0` dev_eval)**. Primary training in `DV-00A.3b-L` must pair `D1` with source-balanced candidate-conditioned negatives (`N2`/`N4`) and entity-only controls to avoid GUM-formatting confounding.

## 3. True `named-inside-named` Nesting Audit

- **V01 `Atlas-B` `4,000` `valid_nested_pair` pool:** **`3,315`** are verified `named_entity -> named_entity`; **`685`** contain common/pronominal/non-named spans (flagged explicitly via `la01r_named_in_named_verified`).
- **Full Corpus Verified `named_entity -> named_entity` Pairs (`10,443` total):**
  - **GUM:** `6,717` (`acq`), `1,218` (`cal`), `993` (`dev_eval`) — vs `14,338` `common_nominal -> common_nominal`.
  - **LitBank:** `1,109` (`acq`), `300` (`cal`), `106` (`dev_eval`) — vs `689` `common_nominal -> common_nominal`.
