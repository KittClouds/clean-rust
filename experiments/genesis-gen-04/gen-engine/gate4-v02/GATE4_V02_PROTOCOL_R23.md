# Gate 4 V02 — consolidated protocol amendment R2.3 (owner-directed, final preparation)

**Status:** Consolidated amendment for independent question authoring, annotation, adjudication and the question and judgment freeze. **Not a scored-execution authorization.** Scored execution requires the freeze receipt and protocol hash returned to the owner and a separate authorization.

**Owner directive:** OWNER:GO · Gate 4 V02 — Final Preparation Reconciliation (2026-11-30). Accept Option 2.

**Lineage (all preserved, none edited):**
- R1 draft (`GATE4_V02_PROTOCOL_DRAFT.md`, superseded), R2 draft (`GATE4_V02_PROTOCOL_R2_DRAFT.md`, superseded), R2.1 (`GATE4_V02_PROTOCOL_R21.md`, `d8f4a6da…`), R2.2 (`GATE4_V02_PROTOCOL_R22.md`, `d246fa8d…`).
- Stage-0 records: `STAGE0_FREEZE.json` (R2.1, selection attempts 1 and 2), `STAGE0_R22_FREEZE.json` (R2.2).
- Selection records: `SELECTION_FAILURE_RECORD_R21.md` (attempts 1 and 2), `SELECTION_R22_RECORD.md`, `selection_v02\G4V2_SELECTION_RECEIPT_V01.json`, `selection_v02\G4V2_SELECTION_MANIFEST_V01.json`.
- Role briefs: `ROLE_BRIEFS_R21.md` (superseded), `ROLE_BRIEFS_R22.md` (superseded by R2.3 for allocation; the isolation and output rules carry forward).
- Pre-freeze receipt: `FREEZE_RECEIPT_PRECURSOR_R22.json` (metadata block dropped; carried into the final freeze receipt).

## 1. Corpus (accepted, unchanged)

- 200 excerpts from 50 files, selected by the R2.2 procedure under the committed seed.
- **Corpus SHA-256:** `f8f5d5da90b132d69b64f353c40d795274888c9ba8709c6b39e7eb095340adfd`.
- No reselection, no modification, no seed change.
- The three filename-level version families (`ssa-02/fit-preflight`, `fas-s12-observer-plane-causal-dependence-v01/fas-s12-protocol`, `ssa-02/ssa-cb-01-proposal`) remain ordinary corpus material. **They are not authenticated revision relationships** and must not be described as such.

## 2. Removals and their reason

- **Revision-sensitive category: removed.**
- **Conditional metadata-assisted block (GEN+META, GEN-ACQ v02+META): removed.**

**Reason, recorded:** source-metadata feasibility. The selector receipt found 0 of 50 chosen files with a labelled version field, 4 of 50 with a labelled date field, and 0 of 6 family members with a labelled version or date field (1 of 6 with a mechanical version-relation line). Authentic validity or revision metadata is therefore not available for a revision or metadata-assisted evaluation. **The reason is not retrieval performance.** No retrieval output was used in this decision.

## 3. Question allocation (60 questions)

| Category | Target |
|---|---:|
| Answerable (including low-overlap) | 14 |
| Directional | 10 |
| Identifier cross-notation | 8 |
| Complementary (and multipart) | 12 |
| Ambiguous | 8 |
| Corpus-absent | 8 |
| **Total** | **60** |

- Within answerable: **at least six genuinely low-overlap** questions, where the material supports them.
- These are **research targets, not fail-closed conditions.**
- If independent authors cannot naturally satisfy a category, redistribution toward answerable, complementary or directional questions is permitted **before the question freeze**. The actual distribution and reasons are recorded.
- Do not fabricate semantic relationships, identifier collisions, directional contrasts or evidence dependencies to meet a quota.
- Sparse categories are reported descriptively. Unsupported capabilities remain **unmeasured**, not declared absent.

## 4. Authoring and evidence boundaries

- Authors and annotators receive the selected excerpt corpus, the visible titles, and the annotation instructions.
- They **must not consult full origin documents** to supply missing evidence.
- Questions must be answerable from the selected corpus, unless deliberately assigned to the corpus-absent category.
- **Hidden source paths and provenance metadata are not answer evidence.** The `origin_path` field is audit metadata for the developer. Authors and annotators receive a **derived view** of the corpus with `origin_path` and `revision_family` removed (the view's SHA-256 is recorded). Any system given the corpus receives the same view. Provenance is never used as evidence unless it is equally accessible to all systems.
- Independent authorship, separate annotation sessions, separate adjudication.

## 5. Corpus-relative absence

- **Corpus-absent** means the selected 200 excerpts do **not establish** the requested answer. It does not mean the answer is absent from the Kammi Lab Library or the world.
- **Corpus-absence classification requires resolved judgments** (every pair of the question judged to a grade, not `unresolved`).
- **Unresolved judgments are not negative evidence.**
- If exhaustive judging reveals relevant material for a corpus-absent question, reclassify it **before the final freeze**, and record the change. This routine reclassification does not need an owner decision.

## 6. Complementary evidence

For each complementary or multipart question, the record distinguishes:

1. **Alternative witnesses:** excerpts that each independently establish the same required component.
2. **Joint witness sets:** excerpts whose members must be combined to establish a component. Represented explicitly as a joint set, or decomposed into separately judged required components.
3. **Related passages:** passages that do not establish a required component.
4. **Contradictory or insufficient evidence:** recorded as such.

- Redundant passages are **not counted as additional required components**.
- Each component is recorded with its supporting witnesses.
- Component definitions are finalized in adjudication and frozen with the judgments.

## 7. Measurement configuration

**Nine naked profiles, retained as registered:**

1. SQLite FTS5
2. Canonical Phoenix QPS V2.01
3. Frozen GEN
4. GEN-ACQ v02
5. V3-0
6. V3-A
7. V3-AB
8. E3b ADD-MEAN, with the full-precision frozen coefficient **μ = 0.25945169846921545** (`results/GEN_V3_ENTROPY_MU_V01.json`), not rounded and not recomputed
9. V3-ABC-RN

**Common delivery budgets (inherited):**
- 24 items
- 32,768 bytes
- 1,500 tokens under the common measurement rule (`passage_tokens_count`, title plus text)

**Preserved:** native acquisition capacities and structural scoring depths. No new scoring mechanism, no coefficient adjustment, no composition, no neural intervention.

## 8. Diagnostic atlas

- The **separate diagnostic pass** is retained, run outside the timed sweeps.
- It records the **first observable exclusion boundary** for every relevant document that is not delivered. The boundaries are: no posting visibility; eligibility exclusion; acquisition capacity exclusion; structural-depth exclusion; ranking or menu exclusion; adaptive selection exclusion; physical packing exclusion.
- **Top-ten ranking losses are kept distinct from delivery losses.** A document outside the top ten is not necessarily excluded from delivery.
- Component-level completeness and the available alternative witnesses are recorded.
- Where internal boundaries cannot be observed, they are reported as **unobservable**, never inferred.
- If the diagnostic instrumentation cannot reproduce a profile's normal output, **the normal evaluation is preserved** and that profile's stage attribution is reported as **unavailable**. Valid retrieval measurements are not discarded because an auxiliary diagnostic cannot be established.
- The diagnostic pass must not alter candidate membership, scores, ordering or delivery. This is checked by identity before any diagnostic result is reported.

## 9. Statistical interpretation

- Report actual question counts per category, paired differences, uncertainty intervals (paired bootstrap over questions) and per-category outcomes.
- **Acknowledge the dependence** between excerpts drawn from the same source file, and between questions that share excerpts.
- Where practical, include a **descriptive source-group sensitivity analysis** (for example, excluding one source group at a time). This is not an execution precondition.
- Keep the distinction between architectural comparisons (GEN and GEN-ACQ v02 against QPS, each bundling many differences) and isolated operator effects. Operator effects are not claimed from composite comparisons.
- The seeded filename-level families and the committed selection procedure are part of the **corpus sampling design**. **This corpus is not a representative random sample of the Library.** Results describe transfer to this corpus.

## 10. Operational discretion and escalation

The GEN developer may resolve routine preparation and harness issues without further owner consultation, provided that:
- the selected corpus remains unchanged;
- the authorized source boundary remains unchanged;
- retrieval mathematics and frozen configurations remain unchanged;
- all deviations are recorded;
- no decision is informed by fresh retrieval outcomes.

Failed attempts and their receipts are preserved. Operational defects are corrected transparently. No additional arbitrary quotas or qualification gates are introduced.

**Escalate only material changes** to the source boundary, the corpus, the retrieval mechanism, or the scientific interpretation.

## 11. Freeze sequence

1. **Question authoring** by independent authors (allocation in §3). Authors may be asked to rebalance, within §3, before the question freeze.
2. **Question freeze:** the question set, with its SHA-256, after validation (counts, unique ids, required fields, no duplicate question text, no excerpt quotation in questions, corpus-absent questions with an absence reason).
3. **Judging:** exhaustive grading of every question × excerpt pair (60 × 200 = 12,000 pairs), by two separate annotation sessions, each blind to the other and to system outputs. Resolved and `unresolved` grades are recorded per pair.
4. **Adjudication:** a separate adjudicator, in a separate session, resolves disagreements; unresolved cases are kept in their own list. Component definitions (alternative or joint, §6) are finalized here.
5. **Reclassification pass:** corpus-absent questions with relevant material found in judging are reclassified and the change recorded (§5).
6. **Final freeze:** corpus, question set, resolved judgments, unresolved cases, component definitions, system identities, resource contract and evaluation protocol, each with a SHA-256 and recorded in one freeze receipt.
7. **Return** the freeze receipt and the protocol hash to the owner for the separately authorized scored execution.

## 12. Not in this amendment

No corpus change. No new retrieval mechanism, scoring rule, coefficient or composition. No neural intervention. No production change. The original Gate 4 corpus (`gate4/`) remains unopened. No retrieval output for this corpus has been produced.
