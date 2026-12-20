# ROB-01A Observation Contract v01

Status: executed. Audit split observed after the pre-registration was frozen (see `ROB01A_PREREGISTRATION_V01.md` §12 for development-only amendments A1–A7).
Scope: scoped-identifier accessibility on a synthetic controlled instrument. No natural-source data, no identity credit, no native scoring change.

## 1. Question the contract answers

Can text-observable fragments of an identifier reach passages that the native W1-H / V3-AB route does not touch, and at what work cost? Candidate accessibility is not semantic identity. Nothing an observer emits is credited as "same" to any target, and no observed candidate enters native scoring.

## 2. Native profile under observation

- Engine: `gen-engine-rob-01a` (copy of `gen-engine-scale-w1`; canonical W1 untouched).
- Profile: `V3Config::v3_ab()`, `CandidatePoolPolicy::ExactLimit(150)`, menu depth 24, delivery budget 24 items / 32,768 bytes / 1,500 tokens.
- Native outputs compared with observation on and off: touched, scored, menu, delivered.

## 3. Observation classes (text only, per field)

Classes are computed from the passage text of each field separately (title and body are never joined, amendment A4). Strict boundaries: `LEFT_STRICT = (?<![A-Za-z0-9])(?<![A-Za-z0-9][-_./])`, `RIGHT_STRICT = (?![A-Za-z0-9])(?![-_./][A-Za-z0-9])` (amendment A5).

| Class | Meaning | Identity effect |
|---|---|---|
| EXACT | whole target span present under strict boundaries | none credited (surface only) |
| NOTATION | same token sequence with separator variation | none credited |
| COALESCED | components joined without separator | none credited |
| COMPACT_COLLISION | compact form equals target but component boundaries differ | distinct by construction |
| REVERSED | components present in reversed order | related, non-equivalent |
| PARTIAL | some but not all components, or prefix/suffix extension | none credited |
| NONE | no fragment reached | none |

Segment matches are token level. Cross-field and cross-segment occurrences are not fabricated into contiguous spans (defects 8).

## 4. Arms and controls

- **F** (fragment union): all postings reached by any segment token of the query's compound spans, inspected up to the cap.
- **I** (ordered intersection): candidates ranked by chain consistency (same field, consecutive positions); segment index not required (A3).
- **S** (scope-aware): I with scope reordering on queries that name a scope (qS). Tested; see §7.
- **C_PARTIAL**: partial-match candidates first.
- **C_WRONG**: deliberately wrong discriminator (control; must yield no relevant inspection).
- **C_ORDER**: hash order, `sha256(SEED|qid|pid)`, a random-order control.
- **O** (reference, uncapped): every untouched passage reachable by a segment token. Reported separately from budgeted results.

## 5. Budget accounting

Caps are charged in `posting_units = posting visits + membership probes + positional probes` (amendment A6). Caps apply to posting units, candidates inspected and source bytes. Three tiers: low, medium, high. Reduced candidate count alone is not a latency claim.

## 6. A0 audit: what the engine stores, consumes and exports

This is the information audit required before observation.

**Query preparation.** Query text is passed to `acquire_score` unchanged. Compound spans are extracted from the query text by `acq_v01::scan_compound_spans`; segments split on `-` and `_` only. A dot does not split a compound span.

**Dictionary.** `lit_dict` maps a token to a token id `tid`. Dictionary keys are the engine's tokenised forms. Tokenisation splits on `.`, so `ZGT.203` yields adjacent positions 8 and 9 with new segment indices 1 and 2.

**Postings.** `lit_postings[tid]` holds `DensePosting{doc, impact}`. Document frequency is the posting length. Stored: doc id and impact. Not stored in postings: raw spans, separators, namespace.

**Positional occurrence.** `pos_store::PosLayout::occ(ns, doc, tid, buf)` returns `DensePos{field, pos, seg}`. Namespace `ns` is set to 0 for all passages. The positional layer stores field, token position and segment index only.

**Field and segment boundaries.** Title and body are separate fields. Segment index increments at `.` and at `-`/`_` boundaries as the engine tokenises them. Observation reads fields separately.

**Raw spans.** The engine does not retain raw span text. Classes are computed by the observer from the source text of each passage (text-only observation). The fragment route (T2a-style) reads `lit_postings` and `doc_stamp`/`epoch` only and writes only `obs_*` scratch buffers.

**Namespace and revision metadata.** Validity fields are `None`, `revision_group` is `None` and `is_stale_revision` is `false` in this instrument. Namespace is not part of the lexical surface, so namespace collisions are observed as surface matches (see defect 6 limitation).

**Stored vs consumed vs exported.**
- Stored in the index: dictionary, postings, positional layout. Unchanged by observation.
- Consumed by the F route: `lit_postings`, `doc_stamp`/`epoch`, and the positional occurrences for chain checks.
- Exported to analysis JSON (local, not uploaded): token dictionary and occurrences per world, query compound spans with segment token ids, native outputs, fragment pairs, postings scanned and already-touched counts. The exported worlds are synthetic.

**Cost.** Posting units, membership and positional probes, dictionary lookups, temporary records peak and duplicates suppressed are recorded per query per arm per budget.

## 7. Observation-route boundary (H5)

- The observation route writes only `obs_on`, `obs_pairs`, `obs_tids`, `obs_scanned`, `obs_already_touched` in `DenseScratch`.
- Parity: native touched, scored, menu and delivered are identical with observation on and off on all 200 queries (dev 100, audit 100; 0 mismatches). See `receipts/ROB01A-OBSERVATION-PARITY.json`.
- Engine F route equals the Python union on 100 audit queries (cross-check).

## 8. Known limits of this contract

- Single-token alias passages (F6 `Kestrel`) have no compound span, so no fragment arm can reach them by design.
- Family-level queries (qB) have no compound span.
- Denial is not exercised by an identifier span in F6.
- Negation is not modelled by the text classifier.
- Namespace substitution produces surface matches; identity is never credited.
