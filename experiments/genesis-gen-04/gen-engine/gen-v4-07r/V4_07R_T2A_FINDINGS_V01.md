# GENESIS V4-07R-T2a — Fragment accessibility isolation (findings, V01)

**Scope:** isolated implementation and developmental measurement. No canonical source modified (hash `332b364e…` before and after). No scoring change, no threshold tuning, no new index, no neural computation, no fresh evaluation, no G0-T2 access, no automatic promotion. T2b and T3 are on HOLD.

**Labels:** MEASURED (engine outputs or existing ledger), RECONSTRUCTED (offline token adjacency and span correspondence on document text), POST_HOC (observed on the exposed developmental battery after the fact).

## 0. Decision

- **Accessibility recovered: yes.** The observation route makes all six named Q29 pairs observable. It also makes two further relevant pairs observable that T1 cannot reach (Q24 / DOC-068 and Q04 / DOC-121). Eight relevant query-document pairs in total (two strong, six contextual) become observable.
- **Retrieval improvement: not established.** T2a delivers nothing that T1 does not deliver. No observed candidate enters a menu or a delivery. This is the intended outcome of the route, not a failure of it.
- **Information value: a distinction was observed, but post hoc.** On the S01 development battery, observed candidates whose query span appears in the document as a contiguous notation (for example `V2.01` for `V2-01`) were all relevant (6 of 6). Observed candidates showing only partial fragments were almost all non-relevant (2 of 191). This is one query family, found on the exposed battery. It is not evidence for a T2b operator.
- **Recommendation:** record the accessibility recovery as established. Do not authorize T2b on this evidence. A T2b proposal is set out in §8, to be specified and pre-registered separately before any evaluation on fresh material.

## 1. Arms and configuration

| Arm | Definition | Verified against |
|---|---|---|
| **T0** | `FrozenProfile::Gen` (historical frozen GEN) | Registered R23 run, `GEN`: 60 of 60 queries identical (menus and deliveries) |
| **T1** | `GenEngine::build_acq(AcqV01Config::gen_acq_v02())` (GEN-ACQ v02) | Registered R23 run, `GEN-ACQ v02`: 60 of 60 identical. S01 and R23 relevant deliveries match the V02 ledger: 99 and 236 pairs, no difference |
| **T2a** | T1 plus `with_fragment_observation(true)` | T1: menus, deliveries and group counts identical on R23 (60), S01 (40) and controls (2) |

Budgets as in the registered harness: 24 items, 32,768 bytes, 1,500 tokens, candidate limit 150, historical 32-group query capacity.

## 2. What the route does (and does not do)

**Implementation (isolated tree `gen-engine-t2a`; patch in `T2A_ENGINE_PATCH_V01.diff`):**
- After the scoring traversal of a query, the route reads the lexical posting lists of the segments of each compound span in the query. For each (document, segment) pair whose document the scoring traversal did **not** touch, it appends an observation record.
- It reads the touched-epoch stamps (`doc_stamp`, `epoch`) and never writes them. It does not touch the touched list, scores, winner groups, coverage, admission, eligibility, structural depth or delivery budgets.
- The observation record is separate. It is read back through `last_fragment_observation` and `last_fragment_stats`.
- Off by default. T0 and T1 never run it.

**Fragment-only candidates never enter scoring.** Enforced by construction (the route is read-only with respect to scoring state) and verified: no observed document appears in any T2a menu or delivery (0 of 306 observed query-document pairs across the three batteries).

## 3. Measurements, by battery

### 3.1 Parity and acceptance

| Check | Result |
|---|---|
| T0 identical to registered GEN (R23, 60 queries) | Yes (0 mismatches) |
| T1 identical to registered GEN-ACQ v02 (R23, 60 queries) | Yes (0 mismatches) |
| T2a identical to T1, menus and deliveries (R23 60, S01 40, controls 2) | Yes (0 mismatches) |
| Group count (denominator) identical, T1 vs T2a | Yes, all 102 queries |
| Historical golden digests (`gen-golden verify`) | **7,120 checked, 0 mismatches** |
| Observed documents in any menu or delivery | 0 of 306 observed query-document pairs |
| Six named Q29 pairs observable through the route | **Yes, 6 of 6** |

Golden parity checks the historical configurations (T0, T1). The T2a equality to T1 is checked by the battery, not by the golden file.

### 3.2 Newly observed candidates, by grade (query-document pairs)

| Battery | Observed pairs | Unique documents | Strong (grade ≥ 2) | Contextual (grade 1) | Grade 0 | Postings scanned (mean per query) |
|---|---:|---:|---:|---:|---:|---:|
| R23 (60 queries) | 101 | 65 | **0** | **0** | 101 | 1,231 (20.5) |
| S01 (40 queries) | 197 | 102 | **2** | **6** | 189 | 639 (16.0) |
| Controls (2 queries) | 8 | 8 | — | — | — (unjudged) | 11 (5.5) |

Already-touched pairs skipped by the route: 1,126 (R23), 412 (S01), 2 (controls). The route therefore reads postings that scoring also reads, and the duplicated reads are the cost (§3.5).

**R23 base rate:** 335 relevant of 11,999 judged pairs (2.8%). The route observed no relevant pair on R23.

**S01 base rate:** 166 relevant of 6,000 judged pairs (2.8%). The observed set has 8 relevant of 197 (4.1%). One-sided binomial p = 0.18. No significant enrichment at the level of the set.

### 3.3 The six named Q29 witnesses

| Document | Grade | Relation | T1 class (MEASURED) | T2a observed | Observed tokens | Notation in document | Span contiguous (RECONSTRUCTED) | In T2a menu or delivery |
|---|---:|---|---|---|---|---|---|---|
| DOC-001 | 1 | alias | POSTING_UNREACHABLE | **yes** | `v2`, `01` | `V2.01` | yes | no |
| DOC-016 | 1 | alias | POSTING_UNREACHABLE | **yes** | `v2`, `01` | `V2.01` | yes | no |
| DOC-021 | **2** | alias | POSTING_UNREACHABLE | **yes** | `v2`, `01` | `V2.01` | yes | no |
| DOC-022 | **2** | alias | POSTING_UNREACHABLE | **yes** | `v2`, `01` | `V2.01` | yes | no |
| DOC-026 | 1 | alias | POSTING_UNREACHABLE | **yes** | `v2`, `01` | `V2.01` | yes | no |
| DOC-031 | 1 | alias | POSTING_UNREACHABLE | **yes** | `v2`, `01` | `V2.01` | yes | no |

All six are observed through both segments of the span. None is delivered, which is consistent with observation-only and with the absence of any identity credit.

### 3.4 Other newly observable relevant pairs

| Pair | Grade | T1 class (MEASURED) | Observed span correspondence (RECONSTRUCTED) | Note |
|---|---:|---|---|---|
| Q24 / DOC-068 | 1 | POSTING_UNREACHABLE | Partial fragment: tokens `ff` and `ub` from span `FF-UB` | `FF-UB` occurs only as a prefix of `FF-UB-40`, `FF-UB-48` and similar. The compound key therefore does not match. The route observes it through the fragment tokens. |
| Q04 / DOC-121 | 1 | POSTING_UNREACHABLE | Partial fragment: token `stage` from span `late-stage` | Single-segment partial match. Not an identity match. |

### 3.5 Correspondence classes, token level (RECONSTRUCTED on document text)

| Class | S01 strong | S01 contextual | S01 grade 0 | R23 grade 0 | Controls (unjudged) |
|---|---:|---:|---:|---:|---:|
| EXACT_SURFACE (bounded) | 0 | 0 | 0 | 0 | 0 |
| NORMALIZED_SEPARATOR | 0 | 0 | 0 | 0 | 0 |
| NOTATION_CONTIGUOUS | **4** | **8** | **0** | 0 | 2 |
| PARTIAL_FRAGMENT | 0 | 3 | 212 | 105 | 7 |

The notation-contiguous group in S01 is the six Q29 documents (two token-pairs each, with two of them strong). Every observed notation-contiguous candidate in the developmental batteries is relevant. The partial-fragment group contains almost no relevant pairs.

**Correspondence classes are assigned from document text and the query span only. They never use the relevance judgments.** The grade columns are joined afterwards, for reporting.

### 3.6 Cost and memory

**Posting traversal.** The route scans 1,231 postings on R23 (20.5 per query), 639 on S01 (16.0 per query) and 11 on the controls. It does not instrument the scoring traversal, so a ratio against scoring cost is not available.

**Latency** (warm; median over 5 repeats with rotated arm order; 31 timed sweeps per repeat):

| Battery | T0 p50 | T1 p50 | T2a p50 | T1 p95 | T2a p95 | T1 p99 | T2a p99 |
|---|---:|---:|---:|---:|---:|---:|---:|
| R23 | 111.7 µs | 50.4 µs | 52.7 µs | 78.0 µs | 85.4 µs | 145.4 µs | 134.3 µs |
| S01 | 15.7 µs | 23.0 µs | 23.7 µs | 34.0 µs | 34.8 µs | 44.4 µs | 42.5 µs |
| Controls | 6.9 µs | 6.6 µs | 6.8 µs | 6.7 µs | 7.0 µs | 7.4 µs | 7.2 µs |

Overhead of T2a over T1 at p50: about +2.3 µs on R23 (+4.6%), +0.7 µs on S01 (+3%). The repeats partly overlap on S01 and are separated on R23 (T1 49.8 to 51.0 µs; T2a 51.2 to 53.6 µs). Single host; not replicated elsewhere. T0 and T1 are different engine arms, so their difference is not an overhead measurement.

**Allocation.** Steady-state allocation per sweep is identical across arms: 5,903 calls and 266,160 bytes (R23), 2,811 calls and 117,691 bytes (S01), 102 calls and 4,169 bytes (controls). The route therefore allocates nothing once warm. Its one-time buffer growth is bounded by the largest observation per query: 33 pairs (R23) and 38 pairs (S01), at 8 bytes each, under 0.5 KB.

## 4. Controls

Synthetic identifier controls (`T2A_CONTROLS_V01.json`, a separate corpus, never mixed into the developmental battery). The documents avoid the other query words, so that a match is fragment-only.

| Control | Class | T2a observation (query CQ-01) | Delivered in T1 or T2a (CQ-01) | Note |
|---|---|---|---|---|
| CTRL-01 | Exact surface `V2-01` | Not observed | Delivered (both arms) | Touched through the compound key, so not fragment-only |
| CTRL-02 | Separator variant `V2_01` | Not observed | Delivered (both arms) | Touched through the normalized identity key |
| CTRL-03 | Plausible notation `V2.01` | Observed, contiguous | Not delivered | Notation without relevance; not credited |
| CTRL-04 | Decimal `2.01` | Observed, partial (`01`) | Not delivered | Decimal not credited |
| CTRL-05 | Partial `v2` | Observed, partial | Not delivered (CQ-01) | Partial not credited |
| CTRL-06 | Partial `01` | Observed, partial | Not delivered | Partial not credited |
| CTRL-07 | Incompatible `V2.01a` | Observed, partial (`v2`) | Not delivered (CQ-01) | Incompatible release not credited |
| CTRL-08 | Adjacent `V2.02` | Observed, partial (`v2`) | Not delivered (CQ-01) | Adjacent not credited |
| CTRL-09 | Adjacent `V2-10` | Observed, partial (`v2`) | Not delivered (CQ-01) | Adjacent not credited |
| CTRL-10 | Version `v2.0.1` | Observed, partial (`v2`) | Not delivered (CQ-01) | Version number not credited |
| CTRL-11 | Ordinary, no fragment | Not observed | Not delivered | Control |

Query CQ-02 (`Which release family v2 is recorded here?`) delivers several control documents in both arms (CTRL-03, 05, 07, 08, 09, 10 and 01). That delivery is the existing lexical route on the ordinary tokens `v2`, `is`, `recorded` and `here`. It is unchanged by T2a, and it is not identity credit from the new route. It is noted here because it is the existing lexical behaviour under T1 as well.

Interpretation: no control receives identity credit from the new route. The decimal, partial, incompatible-release and adjacent-identifier controls are observed as partial fragments and never delivered by the route.

## 5. Acceptance against the owner's checks

| Check | Status |
|---|---|
| All six named Q29 pairs become observable through the new route | **Pass** (6 of 6) |
| Existing scoring and retrieval outputs unchanged | **Pass** (menus, deliveries, group counts; R23 60, S01 40, controls 2) |
| No fragment-only candidate receives identity credit | **Pass** (0 of 306 observed pairs delivered or in a menu) |
| No denominator or winner-group change | **Pass** (group counts identical; winner groups not written by the route) |
| Historical golden parity retained | **Pass** (7,120 checked, 0 mismatches) |
| No canonical source modification | **Pass** (canonical `src` hash unchanged; patch limited to the isolated tree) |
| Synthetic decimal, partial, incompatible-release and adjacent controls | **Included** (§4) |

## 6. Scientific decision

Following the owner's rule:

- **Restored observations expose a distinction unavailable to T1?** Yes, in one respect: T1 cannot see these candidates at all. Among the observed candidates, the notation-contiguous class separated relevant from non-relevant on the developmental battery. That separation was found after the fact, on one query family (six documents). It is not established as a general distinction.
- **Does it earn downstream utility?** Not yet. T2a delivers nothing extra. The distinction would have to be turned into an inspection rule and tested on material not used to find it.
- **Disposition:** accessibility recovered without retrieval improvement, plus an inspection opportunity that requires separate, pre-registered testing (§8).

Terminal disposition for T2a: **accessibility recovery established; retrieval improvement not established.**

## 7. Limits

- **Post hoc observation.** The notation-contiguous distinction was observed on the exposed battery, in one family (Q29), with six documents. It is not a validated classifier.
- **Relevance joins are offline.** Correspondence classes come from document text. Grades were joined afterwards for reporting.
- **Single host timing.** Latency and allocation are from one host with five repeats, not replicated.
- **Scoring traversal not instrumented.** The posting cost of the route is measured; its ratio to scoring cost is not.
- **Synthetic controls are generated, not drawn from any population.** They test the route's behaviour, not a rate.
- **Golden parity covers T0 and T1 only.** The T2a route's equality to T1 is checked by the battery.
- **Residual lexical behaviour.** Query CQ-02's deliveries of control documents show that the existing lexical route already gives credit to ordinary tokens such as `v2`. That is the frozen behaviour, and T2a does not change it.

## 8. Proposed T2b (separately specified; not authorized; not executed)

**Question.** Does a text-derived notation-contiguity class order fragment-observed candidates for bounded structural inspection better than the partial-fragment class?

**Arms (pre-registered).** T1 (no inspection); T2b-N (inspect notation-contiguous observed candidates first, within a fixed inspection budget); T2b-P (inspect partial-fragment observed candidates in the same budget). Admission, depth, delivery budgets and identity credit unchanged in all arms.

**Gates.** No identity credit for any observed candidate. Decimal, partial, incompatible-release and adjacent controls must not be inspected ahead of an exact or notation candidate. Measure, separately: accessibility, inspection, admission, and delivery. Report the contextual and strong witnesses individually.

**Data requirement.** A fresh, sealed evaluation population with its own notation-contiguous and partial candidates. The exposed S01 and R23 batteries may be used for the design, not for the evaluation. This proposal does not authorize any run.

**Stop rule.** If the notation class does not separate relevant from non-relevant on fresh material, record accessibility as the only result and do not pursue inspection.

## 9. Files

- `gen-engine-t2a/src/direct_runtime.rs`, `src/pipeline.rs`: observation route (isolated).
- `gen-engine/gen-v4-07r/T2A_ENGINE_PATCH_V01.diff`: diff of the isolated tree against canonical `src`.
- `gen-engine/gen-v4-07r/T2A_BATTERY_RUNNER_V01.rs`: battery runner (T0, T1, T2a; timing with rotated repeats).
- `gen-engine/gen-v4-07r/T2A_CONTROLS_V01.json`: synthetic control corpus and queries.
- `gen-engine/gen-v4-07r/raw/T2A_BATTERY_RAW_V01.json`: per-query menus, deliveries, group counts, observation records, timing.
- `gen-engine/gen-v4-07r/C_T2A_ANALYZE.py`: read-only analysis.
- `gen-engine/gen-v4-07r/T2A_ANALYSIS_V01.json`: metrics, parity, acceptance, correspondence detail.
