# Gate 4 V02 — expanded fresh-transfer protocol, revision R2 (DRAFT FOR OWNER APPROVAL)

**Status:** REVISED DRAFT R2. Not frozen. **No corpus construction, question authoring, annotation, system run or diagnostic run may begin until the owner approves this revision and the items in §12.** Supersedes `GATE4_V02_PROTOCOL_DRAFT.md` (R1), which is kept unchanged for the record.

**Purpose:** establish (a) which of GEN's existing capabilities are portable to naturally written technical questions, and (b) an empirical atlas of the capabilities still missing, with the first observable exclusion boundary for every relevant document not delivered. This is observation, not a new retrieval mechanism.

## 0. Record and preservation

- **Flight 04 reconciliation addendum: accepted.** `ARMORFORGE_GEN_V3_ENTROPY_ADDENDUM_V01.md` (revision package `research:gen-v3-entropy-00-reconciliation-20261130-7ee23045`). Its corrections are part of the scientific record: E3b and E4 differ on one query's top-10 membership (Q26) and one nDCG value (Q16); E2 changed delivered membership on five queries with unchanged relevant counts; the PCI negative result is scoped to the tested rate-based weighting on these instruments. Original numerical results in `GEN_V3_ENTROPY_RESULTS_V01.json` are preserved unchanged.
- **Original Gate 4 preserved unopened** in `gate4/` (183 excerpts, protocol V01, manifest, builder, freeze script, preparation receipt). No excerpt, question, judgment or run result from it has been read, used or scored. Its paths may appear in exclusion rules; its receipt may be read for hashes. It is not frozen, not rebuilt, and not overlap-checked by reading its text.
- The original protocol's §7 forbids changing arms after its hash. This R2 is a new versioned protocol with a different fresh set, the remedy §7 prescribes.

## 1. Scope constraints

- No new training, no coefficient adjustment, no entropy composition, no new scoring, no new retrieval mechanism, no production modification.
- Frozen coefficients are used as registered, including E3b's frozen `μ = 0.259452`, recorded from S01 query strings (`results/GEN_V3_ENTROPY_MU_V01.json`) and **not recomputed** on the fresh corpus.
- Canonical QPS, Phoenix production, the six frozen profiles and all earlier flight artifacts are unchanged.

## 2. Corpus

- **Size:** approximately 200 excerpts.
- **Revision families:** at least eight, each with two or more versions of the same material.
- **Source:** subject to owner approval of source access (§12, item S1).
- **Selection:** independent (§6). The selection rule, seed and exclusion procedure are frozen before any document is inspected.
- **Exclusions:** all exposed development families (NEON S01 and its origin directories; GEN-04 Dev V02; GEN-00 G-E and unobservable packets; GENESIS-GEN charters and any held-out, sealed, custody, credential or confirmatory material; the original Gate 4 corpus). **Near-duplicate revisions** of excluded material are excluded by content-hash similarity, not by reading excluded text.
- **Overlap check:** by content hash against the hashes already recorded in each exposed instrument's metadata. No excerpt text from any exposed or protected instrument is read.
- **Receipt:** corpus hash, per-document content hashes, rule text hash, seed, selector identity, exclusion counts by reason. No excerpt text in the receipt.

## 3. Questions — 60, independently authored

| Category | Count | Capability it probes |
|---|---:|---|
| Answerable (includes low-overlap) | 12 | Accessibility |
| Directional | 8 | Correspondence |
| Identifier cross-notation | 8 | Identity |
| Complementary | 8 | Complementarity; compression |
| Ambiguous | 8 | Additive near-tie discrimination |
| Revision-sensitive | 8 | Revision-version correctness |
| Corpus-absent | 8 | Insufficient-evidence behaviour |
| **Total** | **60** | |

- **Compression** is evaluated on the complementary category and on **pre-identified multipart** questions. Multipart status is fixed in the question record before judging. The count of multipart questions is taken from the complementary and ambiguous categories and recorded in the freeze receipt; it is not an extra category.
- **Labels:** observability (`lexically_observable`, `low_overlap`, `zero_overlap`, `corpus_absent`), requested operation, intended reading (ambiguous), required components (complementary and multipart), and version identity (revision-sensitive).
- **Authorship:** independent. Authors never see system outputs, arm names or any retrieval result.
- **Freeze:** question set and hash before judging.

## 4. Systems

### 4.1 Eight principal naked systems (unchanged)

| System | Scientific role | Source of configuration |
|---|---|---|
| SQLite FTS5 | Established lexical reference | ARMORFORGE V01 bench |
| Canonical Phoenix QPS V2.01 | Original engine reference | frozen, unmodified |
| GEN (frozen) | Structural baseline | `FrozenProfile::Gen` |
| GEN-ACQ v02 | Acquisition and identifier advances | corrective Flight 01 |
| V3-A | Continuous accessibility, shallow depth (K_R 10) | Flight 02 |
| V3-AB | Wider evidence retention (K_R 24) | Flight 02 |
| E3b ADD-MEAN | Additive near-tie discrimination; frozen μ | Flight 04 |
| V3-ABC-RN | Adaptive evidence compression | Flight 03 |

### 4.2 Ninth measured profile: V3-0

V3-0 (tiered admission, K_R 10) is measured as the **matched accessibility control**. It is a registered, already-built arm, and it is reported as the ninth measured profile, separate from the eight principal systems.

### 4.3 Metadata-assisted block (separate, conditional)

- GEN+META and GEN-ACQ v02+META are retained **only where authentic source metadata supports their evaluation**: validity intervals and revision-group identifiers that come from the source documents themselves.
- **No validity interval is manufactured or inferred.** If the source does not supply authentic validity metadata, this block is dropped and the drop is recorded in the freeze receipt with the reason.
- **No new V3+META composition is introduced.**
- This block is never pooled with the naked systems and is excluded from every primary contrast.

### 4.4 Excluded

Scoped hybrid retrieval (no corpus-scoped endpoint is available for this comparison). Recorded as excluded, not as unobservable.

## 5. Contrasts

### 5.1 Primary and secondary (declared before freeze)

| Capability | Contrast | Role |
|---|---|---|
| Complementarity (structural depth) | **V3-AB − V3-A** on complete complementary sets, and on multipart compression | **Primary** structural-depth comparison |
| Capability frontier | V3-AB − GEN-ACQ v02 | **Secondary** frontier comparison |
| Accessibility | V3-A − V3-0 on low-overlap answerable questions | Matched accessibility contrast |
| Additive discrimination | E3b − V3-AB on the **ambiguous** category | Predeclared ambiguous-question contrast |
| Compression | V3-ABC-RN − V3-AB on evidence retention, delivered items and bytes | Compression contrast (complementary and multipart) |

### 5.2 Composite architectural comparisons (not isolated operator ablations)

- **GEN − QPS V2.01** and **GEN-ACQ v02 − QPS V2.01** are reported as **composite architectural comparisons**. Each bundles many differences (structural scoring, admission, tokenization-level machinery, identifier handling, delivery). They **cannot be attributed to any single operator**. They are reported on directional and identifier cross-notation categories as descriptive architectural differences.

### 5.3 Near-tie subset (descriptive, frozen margin)

- Defined on the **parent (V3-AB) structural scores** per query: let `s1` and `s2` be the two leading structural scores in the V3-AB candidate pool. A query belongs to the near-tie subset when `(s1 − s2) / s1 ≤ 0.05`.
- Interpretation: the margin is **relative**. This must be confirmed by the owner (§12, item C2).
- The subset is reported descriptively alongside the predeclared ambiguous-question contrast. It does not replace it.

### 5.4 Reporting

- Paired bootstrap 95% CIs over questions for every contrast.
- No pass/fail verdict and no combined score.
- Primary and secondary contrasts are declared here and are not revised after results. The composite comparisons and the near-tie subset are descriptive.
- Multiplicity: stated explicitly; claims from secondary and descriptive analyses are exploratory.

## 6. Independence and roles

| Role | Requirement |
|---|---|
| Corpus selector | Not the GEN developer, not any GEN-V3 operator author. Identity recorded. |
| Question authors | Independent of the GEN developer and operator authors. No system output access. |
| Annotator 1 and Annotator 2 | Two **separate sessions**. Each annotates every pair blind. AI annotation is acceptable with explicit provenance (model identity, session, date). |
| Adjudicator | Separate from both annotators. Adjudicates disagreements in a separate session with the disagreement list only. |
| Operator developers | No access to the corpus, questions, judgments or any fresh-material output until after freeze. |

- **Provenance** is recorded per judgment: annotator identity or AI model, session identifier, date, and whether the judgment was adjudicated.
- **Access control:** authors and annotators have no access to system outputs, arm names or run logs. Access is enforced by excluding those artifacts from their working set, and the exclusion is recorded.
- No result is described as human-adjudicated unless a human adjudicated it.

## 7. Judgments

- Exhaustive grading of every question × document pair on the S01 rubric (0–3 with relation tags).
- Required components and all judged alternative witnesses are recorded for complementary and multipart questions. **Alternative witnesses are not treated as individually required**; completeness is defined per component (§9.2).
- **Unresolved annotation cases** (disagreements that survive adjudication, or pairs the rubric cannot grade) are recorded in their own list. They are excluded from primary metrics and reported as a count with reasons. They are not forced into a grade.
- **Corpus-absent questions** are kept separate from unresolved cases. A corpus-absent question must have zero relevant documents after judging; any positive grade reclassifies it before freeze.

## 8. Delivery and measurement path

### 8.1 Timed path (performance)

- Warm per-query latency, 11 sweeps, execution order recorded.
- Carries **no** diagnostic instrumentation.

### 8.2 Separate diagnostic path (attribution)

- A **separate pass**, run outside the timed sweeps, recording the first observable exclusion boundary for every relevant document that is **not delivered**.
- **Non-interference requirement:** the diagnostic pass must produce identical candidate membership, scores, order and delivery to the timed pass for every query. This is checked by an identity test before any diagnostic result is reported. Any difference voids the diagnostic output for that system.
- Diagnostic observations are read from engine state after the run. They never modify candidate membership, scores, ordering or delivery.

### 8.3 Exclusion boundaries (ordered)

For each relevant, undelivered document, the **first** boundary observed, in this order:

1. **No posting visibility:** the document is not touched by any query group.
2. **Eligibility exclusion:** touched but not eligible under the frozen eligibility rules.
3. **Acquisition capacity exclusion:** eligible but beyond K_A.
4. **Structural-depth exclusion:** admitted but beyond K_R.
5. **Ranking or menu exclusion:** structurally scored but outside the menu, or outside top ten.
6. **Adaptive selection exclusion:** in the menu but not selected by an adaptive policy.
7. **Physical packing exclusion:** selected but not packed under the budget.

**Top-ten ranking losses and actual delivery losses are recorded separately.** A document can be lost from the top ten and still be delivered, and vice versa.

### 8.4 Reference engines

- Where a reference engine does not expose an internal boundary, the boundary is reported as **`unobservable`**. Boundaries are not inferred.
- For FTS5 and QPS V2.01, only the final ranked output is observable through the existing bench interfaces, so boundaries 1–7 are reported as `unobservable` except where the engine exposes them. This is recorded per system in the freeze receipt.

## 9. Metrics

### 9.1 Ranking and retrieval

Recall@10, nDCG@10, returned-slot precision, grade-zero count, unrelated relation-tag count and proportion (not all non-relevance), rank-1 identifier collisions, and top-ten ranking losses by boundary.

### 9.2 Complementary and multipart

- **Component-level completeness:** a component is complete when at least one of its judged witnesses is delivered.
- **Set-level completeness:** every required component is complete.
- All judged alternative witnesses are recorded, so retention can be read per witness.

### 9.3 Delivery

Delivered items, bytes and tokens where measured. Delivered-packet precision and evidence recall. Delivery losses by boundary.

### 9.4 Corpus-absent and insufficient evidence

Non-empty menus and deliveries on corpus-absent questions, reported separately and excluded from macros. A non-empty result is not evidence of answerability.

### 9.5 Resources

Warm latency from the timed path only. Index bytes, build time, whole-query and delivery allocations, and warm scratch stability.

## 10. Atlas output

The **empirical atlas** is a table over systems × categories × boundaries:

- counts of relevant undelivered documents per first-observable boundary;
- `unobservable` counts reported as their own column;
- ranking losses and delivery losses in separate tables;
- component-level completeness per system and category;
- the list of missing capabilities, defined as the categories and boundaries where no principal system achieves component completeness, each with its governing boundary.

The atlas describes where capability is missing. It does not rank systems.

## 11. Execution

- Scored once. No re-tuning on Gate 4 material.
- Re-runs only for operational failure, recorded as separate attempts.
- Freeze receipt, run receipt, identity test results and the diagnostic pass receipt are registered under fresh keys.
- Per-query data and compact diagnostic tables are included for the scientists.

## 12. Owner approvals required before any corpus construction or evaluation

- **S1 — Source access:** which source class is authorized as fresh material (Library-hosted documents, a named repository set, or other), with the authorization record.
- **S2 — Selection arrangements:** who selects the corpus (not the GEN developer), who draws the seed, and whether the selector may be an independent AI session with recorded provenance.
- **C2 — Near-tie margin:** confirm that 0.05 is a **relative** margin, `(s1 − s2)/s1 ≤ 0.05`, on the V3-AB pool.
- **C3 — Metadata block:** confirm the conditional rule in §4.3 (no manufactured validity intervals; drop if not authentic).
- **E — Execution:** a separate, explicit owner authorization naming the protocol hash, after freeze.

Items resolved by this revision, for the record: the 60-question design, approximately 200 excerpts and eight revision families (D2); V3-0 as the ninth measured profile (D5b); AI annotation acceptable with provenance (D6); the eight principal systems (D4); the primary complementarity contrast V3-AB − V3-A.

## 13. Not in this revision

- No corpus was selected, no document was read for selection, no question was written, no judgment was made.
- No system or diagnostic pass has been run on any new material.
- No coefficient, composition or scoring rule has changed.
- The original Gate 4 material, the Flight 04 numbers and the reconciliation record are unchanged.
