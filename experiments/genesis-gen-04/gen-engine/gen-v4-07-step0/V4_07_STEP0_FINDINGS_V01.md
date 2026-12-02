# GENESIS V4-07 — Channel-scoped discovery, Step 0 (findings, V01)

> **Qualified by `V4_07_STEP0_ADDENDUM_V01.md`.** Three statements are narrowed (zero overlap does not prove unavailable information; the index size is an estimate; the R23 denominator is 59 answered questions and 101 strong pairs, with Q43's four pairs outside it) and one label is corrected (frozen lexical reach is reconstructed, not measured). Read the addendum with this file.

**Authority:** read-only design audit. No retrieval executed, no index built, no channel implemented, no scoring or threshold changed, no canonical source modified, no neural computation, no fresh evaluation access, no G0-T2 access. Labels: VERIFIED (recomputed from frozen records here), MEASURED (computed here on existing data), INFERRED, UNOBSERVABLE, NOT_TESTED.

**Recommendation (headline):** Do not implement the discovery channel. The remaining deterministic discovery frontier for GEN is negligible for strong relevance and depends on observations that are not available for the frozen engine. Details in §7.

---

## 1. Research inheritance

**Library identifiers.** The four `art_` identifiers named in the directive do not resolve in the Library (`graph_get_node` and `graph_search_nodes` both return nothing). The same limitation is recorded in the GEN-P1-DIAG-00 V02 source manifest. The sources were therefore resolved by filename and their local SHA-256 values are used.

| Named source | Resolved to | Status |
|---|---|---|
| NEON-S02-A (`art_bd43876256e4a906`) | `experiments/neon-standalone/NEON-S02-A-CLOSEOUT-REPORT.md` | Resolved by filename |
| NEON-S02-A-F01 and S02-B (`art_3465cef888d6a3da`) | `experiments/neon-standalone/NEON-S02-A-F01-AND-S02-B-CLOSEOUT-REPORT.md` | Resolved by filename |
| GEN Stage A V02 residual ledger (`art_1b724219441be7b4`) | `experiments/genesis-gen-04/gen-engine/gen-p1-diag-00/GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json` (+ V02 findings) | Resolved by filename |
| GEN-P1-DIAG-00B candidate observations | `gen-p1-diag-00b/GEN_P1_DIAG_00B_OBSERVATION_LEDGER_V01.json` and findings | Resolved (52,508 rows) |
| V4-04C-01 observation-boundary closeout | `gen-c-atomic/C_ARMS_CLOSEOUT_ADDENDUM_V01.md` | Resolved (registered) |

**NEON transfer.** NEON's measured gains are not assumed to transfer. NEON's frame differs in two ways that matter here:
- Its corpus is a sealed 150-document by 40-query set with 166 non-zero qrel pairs, of which **45 (27%) were posting-unreachable** (NEON S02-A closeout). In the GEN frozen engine on the same S01 qrels, the untouched relevant count is **8 of 166 (5%)** (V02 aggregate, §2.1).
- NEON's strong gain came from relevant pairs its lexical route could not reach. GEN's frozen strong residual is almost entirely reachable (§2.2).

---

## 2. Residual accessibility ledger

Recovered exactly where observations permit. Pair identity mapping was verified before use: S01 `DOC-(ext_id+1)` (11,264/11,264 rows grade-consistent); R23 `G4V2-DOC-(ext_id+1)` (41,240/41,244; the four rows that did not match belong to `Q22 / G4V2-DOC-057`, which has no qrel row; ledger grade 0, not relevant).

Classes: DELIVERED; QUERY_NOT_RUN (no rows for the query under the historical engine); POSTING_UNREACHABLE (not touched by the arm's postings); TOUCHED_INELIGIBLE (touched, fails Tier-1 or Tier-2 eligibility); ELIGIBLE_NOT_ADMITTED (eligible, excluded by admission capacity); OTHER_UNDELIVERED. Strong = grade ≥ 2; contextual = grade 1.

### 2.1 S01 development population (150-document corpus, 40 queries)

| Arm | Strong (78) | | | | Contextual (88) | | | |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| | delivered | eligible, not admitted | touched, ineligible | **posting-unreachable** | delivered | eligible, not admitted | touched, ineligible | **posting-unreachable** |
| GEN-ACQ v02 | 63 | 9 | 3 | **3** | 36 | 27 | 13 | **12** |

These counts are ledger-exact (VERIFIED for GEN-ACQ v02; V3-0, V3-A and V3-AB are in the script output).

**Frozen GEN (not in the ledger).** The frozen engine's touched set is not exported. The V02 aggregate says it leaves **8** relevant pairs untouched. A lexical-overlap reconstruction (query tokens against title plus text, using the frozen tokenizer's token definition) gives **exactly 8 pairs with zero lexical overlap**. The count matches the aggregate, but the identities are reconstructed and not verified individually against the engine:

| Pair | Grade | Relation tag |
|---|---:|---|
| Q34 / DOC-059 | **2** | support |
| Q11 / DOC-044 | 1 | support |
| Q19 / DOC-040 | 1 | scope_difference |
| Q19 / DOC-143 | 1 | support |
| Q22 / DOC-119 | 1 | scope_difference |
| Q31 / DOC-064 | 1 | support |
| Q37 / DOC-050 | 1 | support |
| Q39 / DOC-006 | 1 | support |

**The GEN-ACQ v02 posting gap is an arm effect.** GEN-ACQ v02 uses whole-identifier transport with fragment credit disabled. Its 15 untouched pairs include **six Q29 alias pairs** (DOC-001, 016, 021, 022, 026, 031). The frozen engine reaches all six through the lexical tokens `v2` and `01` (MEASURED: shared tokens `['01','v2']` in each). This is a posting regression introduced by the v02 arm, not a frontier. Two of the six are strong (DOC-021 and DOC-022).

### 2.2 R23 engine population (60 answered questions, 101 strong pairs)

Frozen GEN (exact, from the V02 residual ledger):

| Strong pairs (101) | Count | Class |
|---|---:|---|
| Delivered | 92 | — |
| S1 coverage floor | 7 | Visible, below admission floor (admission stage) |
| S2 menu not selected | 2 | Visible, admitted, not on the menu (selection stage) |
| **Posting-unreachable** | **0** | Visibility oracle: 101/101 strong pairs touched (VERIFIED) |

GEN-ACQ v02 (ledger-exact): strong delivered 92; eligible but not admitted 6 (cap); touched but ineligible 3 (2 df gate, 1 quality gate); **QUERY_NOT_RUN 4** (Q43, refused by historical capacity); posting-unreachable **0**. Contextual (230 pairs): delivered 144; eligible but not admitted 66; touched but ineligible 19; other 1; posting-unreachable **0**.

**Q43 has been resolved since the historical capacity.** V4-01A ran Q43 at 128-group capacity. V3-A and V3-AB deliver **4 of 4** strong witnesses (DOC-033 to 036). Frozen GEN and GEN-ACQ v02 were not re-run for Q43 at V4 capacity, so their status for those pairs is UNOBSERVABLE.

### 2.3 Frontier by category

| Category | Strong R23 | Strong S01 | Contextual S01 | Notes |
|---|---:|---:|---:|---|
| Posting-unreachable (frozen engine) | **0** | **1** | 7 | S01 pairs have zero lexical overlap |
| Posting-unreachable (GEN-ACQ v02 only) | 0 | 3 | 12 | Includes the six Q29 alias pairs |
| Posting-visible but ineligible | 3 (ACQ) | 3 (ACQ) | 13 (ACQ) | Gate failures, not discovery |
| Eligible but excluded by capacity | 6 (ACQ), 7 (frozen, coverage floor) | 9 (ACQ) | 27 (ACQ) | Admission-stage |
| Structural-depth eviction | UNOBSERVABLE for S01; R23 V3 arms: 4 (V3-A), 2 (V3-AB) | — | — | V02 B4 class |
| Delivered | 92 | 63 | 36 | — |
| Capacity-refused (historical) | 4 (Q43) | 0 | 0 | Now delivered by V3 arms at 128 capacity |
| Distinguishing information unavailable (zero lexical overlap) | — | 1 (Q34/059) | 7 (of 7 frozen unreachable) | §2.4 |

**Attribution rule applied.** The nine frozen R23 strong losses are all visible. Their causes are the admission floor (7) and menu selection (2). None is a discovery failure, and none is attributed to discovery here.

### 2.4 Distinguishing information

For the eight pairs with zero lexical overlap, the relation is semantic (six `support`, two `scope_difference`). Character 3-gram overlap is non-zero for all eight (14 to 32 shared trigrams, MEASURED), but shared trigrams are dominated by common English substrings. That is generic overlap, not evidence of relevance. A character channel can therefore reach these pairs only by chance, and it would admit them with no discriminating signal. The distinguishing information is effectively unavailable to any surface channel.

---

## 3. Source compatibility audit

| Dimension | GEN (verified in source) | NEON character route (verified in script) | Assessment |
|---|---|---|---|
| Tokenization | `tokenize_qps_exact`: lowercase; any non-alphanumeric except `_` splits (so `-` and `.` both split) | `char_wb_ngrams`: lowercase; whitespace split; padded words; 3-, 4-, 5-grams within words | NEON adds sub-token (prefix and fragment) overlap. GEN is token-level. |
| Compound identifiers | `scan_compound_spans` over `_` and `-` only, 2 to 6 segments; surface key `cs:`; separator-normalized identity key `cx:` | Separators kept inside grams; no normalization | GEN's `cx:` normalization is real and narrow (`_` and `-` only). NEON has none. |
| Alias transport | `extract_compound_canonical_aliases`: splits on `_`, `-`, camelCase and on `.` as a delimiter; signature `id:parts` (≥2 parts) | None | `.` is a delimiter but not a bridge: `V2.01` yields no alias. `V2-01` yields `id:v2\|01`. The Q29 mismatch is therefore a bridging gap. |
| Admission | Coverage floor `c = 0.20`, exponent `p = 2`; Tier-1 and Tier-2 gates (df, quality); Tier-2 slot cap | Revised admission (StrictRevB) and `OrigCov` (≥ 20% verbatim query tokens) | `OrigCov` is lexical by construction. NEON's own closeout records it as structurally incompatible with non-lexical channels. GEN's coverage floor has the same property. A new channel needs its own admission rule. |
| Score fusion | Not present | Cross-channel calibration in S02-B | Excluded from the initial experiment, as directed. |

**Information genuinely additional to GEN.** Sub-token and boundary-crossing overlap, which GEN's token-level tokenizer does not expose. Measured reach on the eight S01 pairs is generic (§2.4).

**Existing equivalent capabilities.** Inflection stemming for words of five or more characters (`stem_ascii_inflection`), morphological stems (`morph_canonical_stem`), compound identity (`cx:`), and camelCase alias splitting. Many of NEON's apparent gains on identifiers are already covered within GEN's compound route, except for `.` bridging.

**Identity-protection requirements.** Separator normalization can collapse distinct identifiers. `1.2` and `1-2` may be different versions, and `V2.01` and `V2-01` may be different releases. Any bridge must pass a negative-control suite before it is admitted (§5). NEON's zero-violation result on identifiers depended on the admission guard, not on the channel.

**Index construction and memory.** Measured on the S01 corpus (60 KB of text, 150 documents): vocabulary 33,921 grams; 108,035 postings; 720 unique grams per document on average. A sparse index is about **1.1 MB** (a 19-times expansion of the text). The packet corpus (472 passages, 1.06 MB text) gives 72,987 postings, about 0.6 MB sparse. NEON's composition script builds a dense document by vocabulary matrix, which is about 20 MB for S01. That form is not acceptable for GEN.

**Candidate union and scratch seams.** GEN's accumulator is indexed by document and by query group (`MAX_GROUPS`, `touched`, `doc_stamp`, `winners_*`). A character channel does not map onto GEN's concept groups, which are per query token. It needs a new group kind at `build_*_groups`, and each candidate must carry its channel of origin before deduplication. The union must not be a dense vector per query.

**Query-time computation.** Each character gram in a query touches its postings. On S01 the mean postings length per gram is about 3.2 documents, so a 30-gram query touches on the order of 10² accumulator updates. NEON reported a median of 0.50 ms per query on its own corpus. That is an upper-order estimate, not a GEN measurement.

---

## 4. Projected resource contract (for a future authorization; not executed)

- **Index.** Sparse only. Build from the frozen corpus. Estimated size 15 to 20 times corpus text. No dense matrix.
- **Query-time.** Sparse accumulator bounded by postings touched. Target: a fraction of a millisecond per query on GEN's packet scale (to be measured, not assumed).
- **Memory.** Index resident; per-query scratch bounded by candidates. Scratch growth must be counted as in the existing telemetry.
- **Provenance.** Each candidate keeps its channel tag (lexical, character, or both) before deduplication, so channel-only and shared sets can be reported.
- **No fusion.** Channel candidates enter by fixed rules, not by a combined score.

---

## 5. Proposed experimental isolation (prepared, not executed)

| Arm | Alternative discovery | Revised admission |
|---|---|---|
| A0 | Off | Off (frozen GEN) |
| A1 | Off | On (channel-independent admission revision, separately specified) |
| A2 | On (sparse character channel, provenance kept) | Off (frozen admission applied to channel candidates) |
| A3 | On | On |

**Incompatibilities, documented.** The frozen coverage floor is lexical. For A2 and A3, channel candidates have no coverage evidence, so the frozen floor either rejects all of them or admits all of them. A channel-scoped admission rule is therefore required for A3, and it must be pre-registered before the run. This is the same incompatibility NEON found for `OrigCov`.

**Matched-inventory versus additive comparisons.** Matched-total: hold the candidate inventory size fixed and allocate it between lexical and character channels. This tests information without extra capacity. Additive: lexical inventory plus a fixed channel budget. This tests reach but mixes in capacity. Both must be reported.

**Provenance before deduplication.** Every candidate is recorded with its channel of origin before the union. Shared candidates are counted once, and their origins are kept.

**Negative controls (required before any positive claim).**
1. Incorrect compound identifiers (for example `V2-02` for `V2-01`): expected zero admissions of strong witnesses.
2. Adjacent identifier substitutions (for example `5954cb86` changed by one character): expected zero admissions.
3. Wrong-sense surface matches (homonyms): expected no delivery change.
4. Ordinary lexical queries: expected unchanged delivery.
5. Previously successful strong witnesses: must not be displaced (regression).
6. **Beta attachment identity-collision instrument.** The 24 beta records are identical in content and tie on score (MEASURED: one distinct score per query). Any binding to the query's node would have to come from a runtime-visible relation. None exists (see the closeout addendum). Recovery credit must be zero unless the channel supplies such a relation. Fixture ID order and gold pairing earn no credit.

---

## 6. Scientific boundary

- New candidate accessibility is not the same as improved ranking or delivery. The NEON results show that reach and delivery can diverge.
- Nothing in this step licenses a neural computation, retrieval execution, operator implementation, threshold fitting, canonical change, fresh evaluation, or G0-T2 access.

---

## 7. Recommendation

**Do not implement the channel.** The evidence:

1. **Strong frontier.** Posting-unreachable strong pairs: **0** on R23 (101/101 touched) and **1** on S01 (Q34/DOC-059, reconstructed). Discovery cannot address the nine frozen R23 strong losses, which are all visible.
2. **Contextual frontier.** Seven S01 contextual pairs are unreachable under the frozen engine, all with zero lexical overlap and only generic character overlap. The R23 contextual frontier was not measured for the frozen engine.
3. **Transfer.** NEON's unreachable share (27% of its pairs) is far from GEN's frozen share (5% of S01 pairs, 0% of R23 strong). NEON's gains do not transfer to GEN's frontier.
4. **Cost.** A sparse channel needs a new group kind, provenance tracking, a channel-scoped admission rule, and a 15 to 20 times index. The return is one strong pair on the development set.

**Two items that do merit separate work (neither is discovery):**
- **GEN-ACQ v02 alias regression.** Whole-identifier transport made two strong and four contextual Q29 alias pairs unreachable that the frozen engine reaches. A separator-aware identity review, with identity-protection controls, is the right next question. It is an arm defect, not a frontier.
- **R23 coverage-floor losses.** Seven strong pairs are visible and below the admission floor. This is an admission question, the largest recoverable block, and it needs its own authorization.

---

## 8. Limits

- The frozen posting set is reconstructed from lexical overlap and validated by count only (8). Identities were not checked one by one against the engine.
- Q43 at V4 capacity was checked only for V3-A and V3-AB. Frozen GEN and GEN-ACQ v02 were not re-run for it.
- The S01 corpus is exposed development material. R23 is an exposed, AI-annotated population. Neither is held-out.
- Character-route overlap uses NEON's `char_wb` definition as implemented in the composition script. That is not a verified copy of NEON's production path.
- The residual ledger reconciles to the V02 aggregates in every class checked, including the ACQ ineligibility split (6 cap, 2 df gate, 1 quality gate).

## 9. Files

- `gen-v4-07-step0/V4_07_RESIDUAL_LEDGER.py` (read-only join script)
- `gen-v4-07-step0/V4_07_RESIDUAL_LEDGER_V01.json` (pair-level classes for S01 and R23, all four arms, plus GEN frozen R23 strong)
- `gen-v4-07-step0/V4_07_STEP0_FINDINGS_V01.md` (this file)
