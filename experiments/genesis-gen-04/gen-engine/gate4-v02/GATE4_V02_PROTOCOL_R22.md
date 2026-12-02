# Gate 4 V02 — protocol R2.2 (feasibility-driven amendment)

**Status:** Amended protocol, preparation stage. Not yet frozen for selection. Issued under owner instruction (OWNER:GO, Selection Reconciliation, 2026-11-30, Option 1). Scored execution remains separately authorized after freeze.

**Relationship to earlier versions:** R2.2 is R2.1 with amendments A1–A5 below. Every section of R2.1 not named here stands unchanged, including the source universe, eligibility rules, selection mechanism, seed, excerpts per file, budgets, systems, contrasts, near-tie definition and independence rules. The R2.1 protocol file (`GATE4_V02_PROTOCOL_R21.md`, SHA-256 `d8f4a6da…`) is kept unchanged.

## 1. Basis of the amendment

This amendment is **feasibility-driven, not retrieval-outcome-driven.** It was determined from the selection universe alone, before any document was selected or any retrieval output existed for this corpus:

- Name-level enumeration of the universe (file names only, no content read) found four version-suffix groups with two or more files.
- Eligibility under the R2.1 rules reduced this to **three** families with two eligible members (selection attempt 2, recorded in `SELECTION_FAILURE_RECORD_R21.md`).
- The R2.1 minimum of eight families is therefore unreachable with the frozen universe, and the count does not depend on the seed.

No system has been run on this corpus. No amendment depends on any retrieval result.

## 2. Amendments

**A1 — Revision-family minimum.** Reduced from eight to **three authentic eligible families** (each with two or more eligible members). The family definition is unchanged: same-directory files whose names carry a version suffix `<base>[_-]?(v|r)NN.md`.

**A2 — Revision-sensitive questions.** Reduced from eight to **six**, with **no more than two per family**. Six questions over three families gives exactly two per family, the maximum.

**A3 — Complementary questions.** Increased from eight to **ten**. The freed questions from A2 are the source, so the total stays at 60.

**A4 — Reporting.** Revision-sensitive performance is reported **by family**, with the three-family diversity limit acknowledged in every table and claim. Any conclusion about revision handling is descriptive. No pooled revision claim is made from three families.

**A5 — Preservation of attempts.** Both earlier selection attempts are preserved:
- Attempt 1 (no seed in brief): recorded in `SELECTION_FAILURE_RECORD_R21.md`; nothing was inspected.
- Attempt 2 (seed committed, FAIL at family quota): recorded in `SELECTION_FAILURE_RECORD_R21.md`; nothing was written.
- The R2.1 stage-0 freeze (`STAGE0_FREEZE.json`) is retained as a record and is superseded for selection by the R2.2 stage-0 freeze.

## 3. Question counts (60 total)

| Category | R2 / R2.1 | R2.2 |
|---|---:|---:|
| Answerable (including low-overlap) | 12 | 12 |
| Directional | 8 | 8 |
| Identifier cross-notation | 8 | 8 |
| Complementary (and multipart) | 8 | **10** |
| Ambiguous | 8 | 8 |
| Revision-sensitive | 8 | **6** |
| Corpus-absent | 8 | 8 |
| **Total** | **60** | **60** |

## 4. Selection mechanism, seed and corpus size (unchanged)

- Source universe, path rules, protected-token rules, paragraph rules, exposed near-duplicate rule and within-corpus near-duplicate rule: unchanged.
- Mechanism: seed-ordered ranking by `SHA-256(seed | …)`, with revision families seeded first, then ordinary fill, at most two files per directory: unchanged.
- **Seed:** the previously committed seed, unchanged. Its commitment `ae19bad7…` is the commitment from the R2.1 stage-0 freeze. The seed is not changed, re-drawn or replaced.
- Corpus target: **50 files × 4 excerpts = 200 excerpts**, approximately as before.
- Revision-family seeding: the three eligible families are taken in full, two members each (six files), then ordinary fill to 50 files.

## 5. Authenticity and non-manufacture

- Families are identified from version-suffixed file names within one directory, as before. This is an existing selection rule, not a manufactured relationship.
- The selector's metadata review (R2.1 §3.4) records, per chosen file, whether the document itself states a version or date. A family whose members do not state versions is **still selected under the frozen rule**, but the receipt flags it so the revision claims can be scoped correctly. No version or validity metadata is inferred or added.
- No revision relationship, date, version or validity interval is created for any document.

## 6. Freeze and inspection order

1. R2.2 protocol written (this file), and its SHA-256 recorded.
2. The R2.2 selection script (`SELECT_GATE4_V02_R22.py`), identical in mechanism to the R2.1 script except the family minimum constant (three) and the stage-0 and output paths. Its SHA-256 recorded.
3. `STAGE0_R22_FREEZE.json` written with the R2.2 protocol hash, the R2.2 script hash, the seed commitment (unchanged), and the hashes of the two preserved attempt records. Written **before** any candidate document is inspected.
4. Independent selection under R2.2 (isolated selector, same seed).
5. Authoring, annotation, adjudication and freeze, as in R2.1 §9 and the role briefs, updated for the counts in §3.

## 7. Scope

No new retrieval mechanism, no scoring change, no coefficient change, no training, no entropy composition, no production change. The original Gate 4 material (`gate4/`) remains unopened.
