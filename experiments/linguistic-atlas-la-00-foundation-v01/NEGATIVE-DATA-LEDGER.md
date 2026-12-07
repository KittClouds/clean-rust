# Negative Data & Exclusion Ledger (`NEGATIVE-DATA-LEDGER`)

**Campaign:** `linguistic-atlas-la-00-foundation-v01`  
**Principle:** Preserve failed, rejected, quarantined, and restricted findings honestly rather than omitting them.

## 1. Excluded & Rejected Data Sources

| Source / Subset | Disposition | Measured Cause & Scientific Reason |
|---|---|---|
| `knowledgator/GLINER-multi-task-synthetic-data` (`6744a82a...`) | **`REJECT_WITHIN_SCOPE`** | Pre-annotated with Llama 3 8B over Wikipedia. Violates Section 3.4 (*No hidden teacher*). Zero records imported into `Atlas-A`/`Atlas-B`. |
| `GUM/reddit` (`14` train + `2` dev docs) | **`QUARANTINE_LICENSE`** | Underlying text redacted (`___`) in `amir-zeldes/gum` (`V12.2.0`) and governed by Reddit User Agreement. Excluded prior to normalization. |
| `CrossNER/ner_data/conll2003` (`train/dev/test`) | **`QUARANTINE_LICENSE`** | Derived from Reuters RCV1 CoNLL-2003 (requires LDC/NIST license incompatible with CrossNER's MIT repo label). Excluded prior to acquisition. |
| Official Benchmark `test` / `test2` splits (all 6 corpora) | **`EXCLUDED_SPLIT_FIREWALL`** | Never downloaded onto Drive D: (`test_files_on_disk = 0`). Preserves public benchmark integrity (`LA-NC18`). |
| `knowledgator/gliclass-v3-logic-dataset` (`ee8e07d4...`) | **`METHODOLOGICAL_REFERENCE_ONLY`** | Sequence-classification/NLI dataset (`7,776` rows, Apache 2.0) without byte-offset NER spans. Used solely to design `TEACHING-RECORD-SCHEMA.json`. |

## 2. Methodological & Operational Caveats Recorded

1. **Token-Reconstructed Coordinates (`175,464 / 175,791` documents):** `Few-NERD`, `WNUT 2017`, `CrossNER`, and `MultiCoNER V2` ship pre-tokenized sequences without original raw document whitespace. Coordinates are deterministic `space_join_v1` `RECONSTRUCTED_TOKEN_BYTES`, never claimed as `ORIGINAL_SOURCE_BYTES`.
2. **Prospective `Atlas-B` Case-Variation Transform:** Marked `PROPOSED_UNVALIDATED` because lowercasing proper names in natural English can convert unambiguous names into common nouns (`May`, `Ford`, `Hope`) requiring independent semantic adjudication.
3. **Context Familiarity Operational Proxy (`DV-GENERALIZATION-COHORTS.json`):** Local `left-2-word + right-2-word` lexical window matching is an operational surface-context proxy only; matching short prepositions/articles (`in the`, `of the`) does not imply deep semantic context equivalence.
4. **Qualification Custody (`Atlas-Q`):** Left explicitly uninstantiated (`HOLD`) because no external Qualification Custodian process exists yet.
5. **WNUT 2017 UGC Restrictions:** Admitted under `ADMIT_RESTRICTED` (kept internal on Drive D:, excluded from Library full-text indexing) due to social-media `@user`/platform provenance.
