# ROB-01A · Pre-registration (V01): scoped identifier accessibility

**Status:** frozen before any audit-split observation was produced. Development split used only to debug observer code. Scientific authority: owner directive "OWNER:GO — GENESIS ROB-01A" (this session). Primary planning reference (Scientist Notebook `note_ff4b0c4045c4484d`) was not accessible and is not relied on.

**Central principle.** Candidate accessibility does not establish semantic identity. No observed candidate receives identity credit, enters native scoring, or changes any menu or delivery.

## 1. Parent and isolation

- Frozen experimental parent: W1-H (`gen-engine-scale-w1` source, default features), native profile V3-AB (`V3Config::v3_ab()`, K_A = ExactLimit 150, K_R = 24, Original delivery, budgets 24 items / 32,768 bytes / 1,500 tokens), as used by ROB-00B and ROB-00C.
- Isolated tree: `gen-engine-rob-01a`. Canonical source unchanged. ROB-00C depth-ordering experiments are not reopened.
- The observation route (F) is the T2a-style posting-union observer, ported read-only into the isolated tree. It reads `lit_postings`, `doc_stamp` and `epoch`, and writes only observation buffers (`obs_*`).
- Observers I, S, O and the controls operate on a read-only export of the lexical namespace (dictionary, posting entries and positional occurrences `(field, pos, seg)`), produced by the same W1 build. They run offline on that export and never write to the engine. This is a declared deviation from "inside the retrieval path": positional observation is read-only and post hoc, and no observer is wired into acquisition.

## 2. Population

- Fresh controlled instrument: 48 worlds, six identifier families, eight worlds per family (`instruments/rob01a_generate.py`, seed 20261203). Dev 24 worlds (4 per family). Audit 24 worlds (4 per family).
- Six crowding worlds: 32, 128 and 512 passages (one each in dev and audit for three families).
- 1,778 passages, 200 queries, 2–5 queries per world (qA exact or alias; qB family-level scoped to billing; qC comparison; qD no-target; qS scoped, F3 only).
- Natural-source panel: **not constructed in this flight.** No reliable reference judgments were built for public technical material within this run. Conclusions are restricted to the controlled instrument (directive §6).
- Labels are held in `inputs/rob01a_labels_EVALUATOR_ONLY.json` and are never read by any runtime observer or the engine. Labels are read only in post-run analysis.
- The fresh instrument is developmental, open research material. It is not a protected evaluation population. Its worlds are not validation of any earlier S01 result.

## 3. Evaluator-only judgments (three separate labels)

- **Identifier correspondence** per query target: same / distinct / related_non_equivalent / unresolved.
- **Retrieval relevance** per query: strong (2), contextual (1), irrelevant (0), unjudged (−1, excluded from all denominators).
- **Source sufficiency** per passage: sufficient / insufficient / conflicting / unresolved.

Construction labels are assigned by the generator from hidden entity assignments. They are not inferred from any observation.

## 4. Native observation (N) and parity

- N: native V3-AB acquisition. Recorded per query: touched set, scored set, menu, delivered, eligible count.
- Parity gate: N with the observation route enabled equals N with it disabled, for touched, scored, menu and delivered (exported per query; `obs_parity_equal`).

## 5. Observation arms

Let `span` be a compound span of the query and `segs` its segments in order (`scan_compound_spans` / `for_each_compound_segment`, the native preparation). Let `R` be relevant pids (grade ≥ 1), `T` the native touched pids, `M = R − T` the inaccessible relevant pids.

**Correspondence classes (text-only, computed from raw passage text and the query span, never from labels):**

| Class | Rule |
|---|---|
| EXACT | the span string occurs bounded by non-alphanumeric characters (case-sensitive) |
| NOTATION | all segments occur in order, bounded, separated by exactly one of `- _ . /` with no other characters between, case-insensitive |
| COALESCED | the span's compact key occurs as one bounded alphanumeric run with no separator |
| COMPACT_COLLISION | a bounded run whose compact key equals the span's compact key but whose component boundaries differ |
| PARTIAL | some but not all segments occur bounded |
| REVERSED | all segments occur bounded but in reversed order |
| NONE | none of the above |

Classes are observations, not identities. No class grants identity credit. A NOTATION class does not imply `same`.

**Arms:**

- **F — fragment union (read-only, T2a-style).** Candidate set = untouched documents with a posting entry for any segment token. Inspection order = document id ascending. Measures discovery of the union, not positional structure.
- **I — bounded component intersection.** Candidate set = untouched documents containing every segment token with positional chain: segment k at position `p+k` in the same field and the same segment index `seg` (ordered, same field). Discovery starts from the segment with the shortest posting list (rarest). Inspection order = number of segments matched (desc), then document id ascending.
- **S — scoped inspection.** I with namespace priority. If the query has a scope (qS), documents whose namespace equals the scope are inspected first. Scope observations only reorder; they never remove candidates, so family-level and comparison evidence stays available. Unscoped queries: S reports **unavailable** and equals I. Missing scope stays unresolved.
- **O — offline opportunity reference (uncapped, reference only).** Exhaustive classification of every untouched passage containing any segment token. Not a runtime mechanism and not a matched-cost comparator.

**Controls (must not outperform at matched budget):**

- **C_PARTIAL** — matched-budget partial-fragment control: candidates ordered by fewest matched segments first, then document id.
- **C_WRONG** — wrong-order control: I candidate set with the positional chain required in reversed order.
- **C_ORDER** — label-independent candidate-order control: documents ordered by `sha256(seed | qid | pid)`. Seed fixed in this document.

## 6. Matched work budgets (frozen)

| Tier | Posting entries visited | Unique documents inspected | Source bytes inspected |
|---|---:|---:|---:|
| Low | 256 | 8 | 4 KiB (4,096) |
| Medium | 1,024 | 32 | 16 KiB (16,384) |
| High | 4,096 | 128 | 64 KiB (65,536) |

**Work accounting (every unit counted, no free work):**

- `dict_lookups`: one per compound segment token lookup per query.
- `posting_visits`: every posting entry read. F reads the full list of each segment token. I reads the full rarest list, and reads other lists only through membership probes (below).
- `membership_probes`: one per (candidate, other segment token) check in I, S, C_WRONG and C_ORDER.
- `positional_probes`: one per (document, token) occurrence list read; `occurrences_examined` counts the entries read.
- `candidates_discovered`: unique untouched documents in the candidate set.
- `candidates_inspected`: unique untouched documents whose passage was read.
- `source_bytes_read`: the **full passage length** (UTF-8 bytes) for each inspected document. Span checks require passage text, so the whole passage is charged.
- `duplicates_suppressed`: repeated (document, token) or repeated document entries removed.
- `temp_records_peak`: largest number of candidate records held at one time.
- `budget_exhausted`: true if any cap is reached, with the cap named.

Caps are enforced across F, I, S and the controls. An arm stops inspecting when a cap is reached, and the stop is recorded. Reduced candidate count alone is not a latency claim.

## 7. Primary measurements

- **Marginal accessibility recall (MAR)** = newly inspected relevant pids / |M|. Undefined when |M| = 0 (reported NA).
- **Marginal inspection precision (MIP)** = newly inspected relevant pids / newly inspected untouched pids. Undefined when no untouched document is inspected (reported NA).
- Reported separately: strong and contextual; per family; aggregate; worst family; relevant discovered but not inspected; remaining inaccessible; NOTATION/COALESCED/COLLISION class counts against labels; false correspondence (a class emitted for a passage whose identity is not `same`, counted per class); unresolved correspondence (identity `unresolved`); scope effects on qS; work and memory costs; native parity.
- Frontier: resource-quality Pareto frontier over (inspected relevant, posting visits, source bytes, temp records). No weighted composite.
- Uncapped O is reported separately from budgeted results.

## 8. Mandatory defect instruments

1. Existing exact accessibility preserved (exact-surface passages are touched natively).
2. Decimal resemblance receives no identity credit.
3. Compact-key collisions keep different component boundaries (class COMPACT_COLLISION, not NOTATION).
4. Prefix and suffix distinctions retained (class PARTIAL).
5. Adjacent versions remain distinguishable where the source differs.
6. Namespace substitution never produces `same` (no arm emits identity; scope only reorders).
7. Reversed components are classed REVERSED, not ordered correspondence.
8. Cross-field or cross-segment occurrences are not fabricated into contiguous spans.
9. Denied alias declarations never become positive evidence (no alias table exists in any arm).
10. Per-item classes survive arbitrary document-ID substitution (recomputed under a seeded permutation of doc ids).
11. Hidden-premise twins: identical observable text yields identical classes; identity `unresolved`.
12. Common-fragment flooding respects the posting cap.
13. Duplicate occurrences do not inflate unique counts.
14. No experimental route writes native scoring state (observation-on/off parity).

Mandatory integrity requirements are separated from planted limitations (for example alias passages with no shared fragments, which the mechanism is expected not to reach). A failed control withholds the scientific conclusion for its instrument. Controls are not redefined after results are seen.

## 9. Decision rules (descriptive, pre-registered)

1. **F, I, S advance** as candidate observation routes only if at matched budget they increase MAR over F with positive MIP and pass defects 1–14 without a credited error.
2. **S advances** over I only if scope reordering increases inspected relevant on qS queries at matched budget.
3. **Mechanism closed** if no arm at any budget inspects a relevant pid in M beyond C_ORDER and C_PARTIAL, with 0 controls failing.
4. **Natural-source transfer** is not claimed (panel not constructed).
5. Null and negative outcomes are reported as results.

No minimum improvement is required.

## 10. Not in scope

No identity credit, alias merging, or new native scoring participation. No query-group expansion, denominator change, or permanent compact-key or character n-gram index. No parser or knowledge graph. No neural inference or learned entity linking. ROB-01B and ROB-01C are not executed. No capacity-128 integration, index optimisation or latency qualification. No protected evaluation access. No canonical modification, promotion or deployment.

## 11. Files

- Generator: `instruments/rob01a_generate.py` (seed 20261203)
- Runtime inputs: `inputs/rob01a_worlds.json` (no labels)
- Evaluator-only labels: `inputs/rob01a_labels_EVALUATOR_ONLY.json`
- Instrument manifest: `receipts/ROB01A-INSTRUMENT-MANIFEST.json`
- Native export binary: `gen-engine-rob-01a/src/bin/rob01a_export.rs`

## 12. Amendments made during development (before any audit observation)

All amendments below were made while debugging on the **development split only**, before the audit split was exported or observed. Each is recorded here with its reason. No audit result existed when they were made.

| ID | Amendment | Reason found on development | Effect |
|---|---|---|---|
| A1 | Queries reworded to avoid ordinary words that occur in every passage (the word "status" in the first draft). | First draft: every passage was natively touched, so no untouched population existed. A construction defect, not an observation. | Generator regenerated. Passage texts unchanged. |
| A2 | Three comparison-entity labels corrected: F2 prefix passage `AB-120` (Y→Z), F4 incompatible-letter release `-2.Na` (Y→L), F6 denied-alias passage (Y→D). | Relevance labels counted passages that the comparison query does not name. Found by listing relevant pairs that the union found but intersection did not. | Labels corrected. Construction labels are evaluator-only and regenerated. |
| A3 | Positional chain requires the same field and consecutive positions. It does **not** require the same segment index. | The engine opens a new segment index at a `.` boundary: "ZGT.203" yields positions 8 and 9 with segment indices 1 and 2. Requiring equal segment indices rejected every dot-notation witness. | Segment compatibility is recorded by inspection, not enforced by discovery. |
| A4 | Correspondence classes computed per field (title and body separately), never on joined text. | A cross-field pair (title `ZGT`, body `203-ZGT`) was classed PARTIAL instead of REVERSED. | Cross-field pairs cannot form contiguous or ordered spans. |
| A5 | Whole-span boundaries refuse continuation by a separator followed by an alphanumeric (`(?![-_./][A-Za-z0-9])`). Segment matches stay token-level. | `NWT-398` matched inside `NWT-398-BX` and was classed EXACT. | Prefix extensions classed PARTIAL, as the mechanism is intended. |
| A6 | Posting cap charges posting entries read **plus** membership probes **plus** positional probes (`posting_units`). | "Posting entries visited" alone did not charge the probes that intersection performs. Charging them is the conservative reading. | Caps apply to `posting_units`. Probe counts are also reported separately. |
| A7 | Identity-related defect checks use the target span (first compound span) only. F6 comparison queries are excluded from identity checks because their only compound span is the comparator. | Multi-span queries classed a comparator's exact surface as a false correspondence against the target's labels. | Comparison spans are judged on surface only; limitation reported. |

Frozen identities (SHA-256, recorded in `receipts/ROB01A-FREEZE-RECORD.json` at the time of the audit run): generator, observer, analysis, defect script, native export binary source, runtime worlds (audit), labels (audit portion), prerequisites.

Known limitations that the audit cannot remove: the single-token alias passages (F6 `Kestrel`) have no compound span, so no fragment arm can reach them by design; family-level queries (qB) have no compound span; denial is not exercised by any identifier span in F6; negation is not modelled by the text classifier.
