# Gate 4 V02 — expanded fresh-transfer protocol (DRAFT, NOT FROZEN)

**Status:** DRAFT. Nothing in this folder is frozen, measured or authorized for execution. Owner decisions D1–D3, D5b, D6 and D7 (§10) are still required before freeze.

**Chosen path:** Path B (owner, 2026-11-30). A new protocol and a newly, independently selected corpus. The original Gate 4 protocol and corpus are not superseded in place, and they are not used.

**Purpose (owner, 2026-11-30):** discover which of GEN's mathematical capabilities are portable to naturally written technical material. This is capability transfer, not a leaderboard. Results are proposed evidence.

## 1. Preservation of the original Gate 4 material

- The original material is in `gate4/`: the 183-excerpt corpus, its manifest, builder, protocol, freeze validator and preparation receipt.
- **It remains unopened.** No excerpt, question, judgment or run result from it has been read, used or scored.
- Do not run `freeze_gate4.py` against it, edit it, rebuild it, or use its text for overlap checks. Its paths may appear in exclusion rules, and its receipt may be read for hashes.
- The original protocol's §7 forbids changing arms after its hash is recorded. This draft is a new versioned protocol with a different fresh set, the remedy §7 prescribes.

## 2. What this run measures (no new machinery)

The flight measures the machines already built. No new scoring, no coefficient search, no entropy composition. The frozen configurations are:

- E3b uses the frozen value `μ = 0.259452` recorded from the S01 query strings (`results/GEN_V3_ENTROPY_MU_V01.json`). It is **not** recomputed on the fresh corpus, so the additive constant is identical across instruments.
- Every other arm is the registered configuration from its flight: GEN-ACQ v02 (Flight 01 corrective), V3-A, V3-AB, V3-ABC-RN (Flight 03), and the frozen GEN and QPS profiles.

## 3. Systems (fixed by owner, 2026-11-30)

| System | Scientific role | Metadata | Source of configuration |
|---|---|---|---|
| SQLite FTS5 | Established lexical reference | none | ARMORFORGE V01 bench |
| Canonical Phoenix QPS V2.01 | Original engine reference | none | frozen, unmodified |
| Frozen GEN | Structural baseline | none | `FrozenProfile::Gen` |
| GEN-ACQ v02 | Acquisition and identifier advances | none | corrective Flight 01 |
| V3-A | Continuous accessibility and shallow structural depth | none | Flight 02, K_R 10 |
| V3-AB | Wider evidence retention | none | Flight 02, K_R 24 |
| E3b ADD-MEAN | Additive near-tie discrimination | none | Flight 04, μ frozen |
| V3-ABC-RN | Adaptive evidence compression | none | Flight 03, relative relevance, no redundancy |

**Eight naked systems.** Scoped hybrid retrieval is excluded: the only hybrid endpoint is globally scoped and cannot be matched to the corpus (as in ARMORFORGE).

**Control added to the design (decision D5b):** V3-0 (tiered, K_R 10) is the matched comparator for the accessibility contrast C1. It is a registered, already-built arm. It is listed separately as a control, and it is not one of the eight systems.

**Metadata-assisted, reported separately:** frozen GEN+META and GEN-ACQ v02+META. These carry validity and revision metadata, so they answer a different question (naked retrieval versus retrieval with applicability information). They are never pooled with the naked systems and are excluded from the primary contrasts. Whether to add a V3+META arm is decision D7.

## 4. Corpus (independent selection)

- **Selector:** not the GEN developer and not any author of GEN-V3 operators. The selector's identity is recorded in the receipt.
- **Source class:** owner decision D1.
- **Rule and seed:** written and frozen before any document is inspected. The seed is drawn by the owner or published in advance (D3).
- **Size and balance:** owner decision D2. Minimum recommended: 200+ documents and 8+ revision families.
- **Metadata requirement:** the two metadata-assisted arms need a validity interval and a revision-group identifier for each document in the revision families. If the source cannot supply these, the metadata block is dropped and recorded as such (D7).
- **Exclusions:** S01, V02, G-E, unobservable packets, the original Gate 4 corpus, and GENESIS-GEN held-out, sealed, custody, credential and confirmatory material. Overlap is checked by content hash against hashes already in those instruments' metadata, never by reading their text.
- **Receipt:** corpus hash, per-document content hashes, selector identity, rule text hash and exclusion counts. No excerpt text.

## 5. Questions (independent authorship)

- **Authors:** not the GEN developer and not any GEN-V3 operator author. Authors write questions from the corpus without seeing any system output.
- **Categories and capability mapping:**

| Capability (owner question) | Category | Minimum count (D2) |
|---|---|---:|
| 1 Accessibility: continuous coverage on natural technical questions | answerable, low-overlap | 12 |
| 2 Correspondence: directional discrimination under unfamiliar sentence structure | directional | 8 |
| 3 Identity: whole-identifier protection under new naming conventions | identifier cross-notation | 8 |
| 4 Complementarity: independently necessary evidence | complementary | 8 |
| 5 Additive scoring: near-tie discrimination | ambiguous | 8 |
| 6 Compression: complete evidence at lower cost | complementary and multi-part | 8 |
| — | revision-sensitive | 8 |
| — | corpus-absent | 8 |

- **Observability labels** are recorded per question (`lexically_observable`, `low_overlap`, `zero_overlap`, `corpus_absent`).
- **Freeze:** the question set and its hash before judging.

## 6. Judgments (blind, exhaustive)

- Every question × document pair is graded on the S01 rubric (0–3 plus relation tags).
- Two independent annotators in separate sessions. AI annotation is allowed (D6), labelled `AI-annotated`. No annotator sees system outputs or arm names.
- Disagreements are adjudicated and logged. No result is called human-adjudicated unless a human adjudicated it.

## 7. Primary contrasts (fixed before freeze; one per capability)

Each capability has exactly one pre-specified primary contrast. Everything else is descriptive.

| Capability | Primary contrast | Measure | Question it answers |
|---|---|---|---|
| 1 Accessibility | V3-A − V3-0 | nDCG@10 and recall@10 on the low-overlap category | Does the continuous law retain its advantage at matched depth? |
| 2 Correspondence | GEN (frozen) − QPS V2.01 | rank-1 correct and role-reversal rate on the directional category | Does the M05.2 directional machinery survive unfamiliar structures? |
| 3 Identity | GEN-ACQ v02 − QPS V2.01 | rank-1 grade-0 rate on the identifier cross-notation category | Do whole-identifier protections survive new naming? |
| 4 Complementarity | V3-AB − GEN-ACQ v02 | complete complementary-set rate | Does the wider surface keep independently necessary evidence? |
| 5 Additive scoring | E3b − V3-AB | nDCG@10 on the ambiguous category | Does gentle additive coverage help on unfamiliar near-ties? |
| 6 Compression | V3-ABC-RN − V3-AB | complete-evidence retention, and delivered items and bytes | Can adaptive delivery keep complete evidence at lower cost? |

- **Reporting:** paired bootstrap 95% CIs over questions, reported per contrast. No pass/fail verdict. No combined score.
- **Multiplicity:** six contrasts are reported with CIs without correction. The report states this explicitly, and any claim from them is exploratory.
- **Near-tie definition (for capability 5):** a query-level subset where the top-two structural scores of the V3-AB pool differ by less than a pre-specified relative margin. The margin is fixed in the frozen protocol before any run. This subset is descriptive.

## 8. Metrics (fixed now)

For every system: recall@10, nDCG@10, returned-slot precision, grade-zero and unrelated-tag counts (the unrelated tag is not all non-relevance), rank-1 identifier collisions, complementary-set completeness, role-reversal rate, revision-version correctness, corpus-absent behaviour (non-empty menus and deliveries), delivered items, bytes and tokens where measured, and warm latency with 11 sweeps.

Corpus-absent questions are reported separately and excluded from recall and nDCG macros. A non-empty result is not evidence of answerability.

## 9. Execution

Scored once. No re-tuning on Gate 4 material. Re-runs are allowed only for operational failure and are recorded as separate attempts. The result package includes per-query data and compact diagnostic tables for the scientists.

## 10. Owner decisions still required before freeze

- **D1 — Source authorization:** which class counts as authorized fresh open-Library material?
- **D2 — Size and counts:** confirm the corpus minimums and the question counts in §5.
- **D3 — Selector and seed:** who selects the corpus (not the GEN developer), and who draws the seed?
- **D4 — Systems:** **resolved** by the owner's list in §3. Scoped hybrid is excluded.
- **D5 — Arms:** the eight systems are fixed. **Open part (D5b):** confirm V3-0 as the matched control for capability 1, or name a different control.
- **D6 — Annotators:** confirm independent question authors and annotators, and whether AI annotation is allowed.
- **D7 — Metadata-assisted block:** confirm GEN+META and GEN-ACQ v02+META as the metadata block, and decide whether a V3+META arm is wanted. This needs the corpus to supply validity and revision metadata.

Once D1, D2, D3, D5b, D6 and D7 are answered, the next steps are: independent corpus selection and receipt; question authoring; exhaustive judging; freeze; owner run authorization; one scored run.

## 11. Not in this draft

- No corpus was selected, no document was read for selection, no question was written and no judgment was made.
- No system has been run on any new material, and no coefficient or composition has been changed.
- The original Gate 4 protocol, corpus, manifest, builder, freeze script and receipt are unchanged.
