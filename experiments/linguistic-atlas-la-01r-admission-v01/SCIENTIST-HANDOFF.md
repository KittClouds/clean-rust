# Scientist Handoff — LA-01R (`The Anatomy of Supervision · Overlay V01.1`)

**Campaign:** `linguistic-atlas-la-01r-admission-v01`  
**Terminal Disposition:** **`LA01R_ADMISSION_OVERLAY_VERIFIED__RENDEZVOUS_READY`**  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research & dataset admission only (zero model training or protected `Atlas-Q` access).

## 1. Resolution of Every `note_ab68aa20b2fa466a` Audit Item

1. **Zero Rebuild / Immutable V01:** All `11` canonical V01 files verified bit-for-bit unchanged before and after execution (`v01_immutability_verified = true`, `89.51 MiB` append-only overlay on Drive D:).
2. **MultiCoNER v2 (`K1`) Quarantine & License Reconciliation:** All `17,649` MultiCoNER v2 docs (`26,745` obs) reclassified as `K1` (KB-derived per EMNLP 2023 Findings App. B.1–B.6), conservatively reconciled to `CC-BY-SA-4.0`, and removed from all strict primary `H1/H2` views and `5`-seed budgets (`0` K1 in strict primary; retained in optional `kb_weak_k1_multiconer_acq_1024.jsonl`).
3. **Per-Document Licensing:** Explicit tiers (`PERMISSIVE_OPEN`, `SHAREALIKE_OPEN`, `SHAREALIKE_KB_WEAK_LANE`, `NONCOMMERCIAL_RESEARCH_ONLY` [`87` GUM docs], `INTERNAL_RESTRICTED_NO_REDIST` [`4,403` WNUT17 docs]) attached to all `175,791` docs.
4. **Partition Closure (`0` Residual Cross-Partition Leaks):** Audited all `175,791` docs (`0` exact norm/root/split-scoped-doc/sent-in-long-doc leaks; **`622` 6-gram prefix near-duplicate cross clusters** remediated by excluding **`1,326`** docs [`888` dev-eval crossing, `438` cal crossing] in the V01.1 overlay).
5. **`Atlas-B` (`9,500` -> `6,511`) & `named-in-named` Closure:** Caught and excluded **`2,538`** non-acquisition teaching records, **`407`** `K1` rows, and **`44`** near-dup rows; separated **`3,315`** verified `named-in-named` pairs from **`685`** non-named nested records; audited all **`10,443`** corpus `named_entity -> named_entity` pairs across GUM (`8,928`) & LitBank (`1,515`). Clarified `9,500 + 3,500 = 13,000` distinct rows across two files and documented GUM `D1` concentration (`49` GUM docs; `40` acq -> `2,751` admitted rows).
6. **Orthogonal Native Scope vs DV Masks:** Reclassified `41,200` common nominals and `16,246` pronouns out of literal `"UNANNOTATED"`, `1,441` `CrossNER:misc` as `NATIVE_MISC_CATCHALL_NOT_EPISTEMIC_UNKNOWN`, and `428` `unresolved_mention` rows under `U1`.
7. **5-Seed Strictly Nested `S8..S512` Budgets & `Atlas-C` Guard:** Audited V01 budget contamination (`3/9/43/163` `K1` and `0/3/8/26` near-dup leaks) and emitted clean 5-seed `V01.1` budgets (`0` K1, `0` leaks, `strict_nested_verified = true`) with full strict-seed vs document-level exposure ledgers. Locked `DEV_ORIGINAL eval`, `R5`, and `AR_FRESH` as `EXPOSED_REGRESSION_ONLY_NEVER_TRAIN`.
8. **Validated `dv-acquisition-v1` Handshake:** `20/20` controls & `9/9` gates PASS across `8,897` emitted records (`143,278` obs), and `views/discovery-virus/LA-01R-ADMISSION-OVERLAY.json` is ready for `DV-00A.3b-L` (`admission_l0.rs` gate check).

## 2. Next Authorized Boundary

`LA-01R` stops strictly after admission overlay verification and Library registration. Launching natural-language fitting (`DV-00A.3b-L` Stages `L1–L11`) awaits independent review of this `LA-01R` overlay and Owner authorization.
