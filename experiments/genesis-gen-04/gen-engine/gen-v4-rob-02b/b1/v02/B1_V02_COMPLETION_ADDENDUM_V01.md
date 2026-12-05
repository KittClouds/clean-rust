# ROB-02B B1 V02 completion addendum v01

Status: written after the V02 annotation, evidence and judgment steps and frozen before registration. It is a completion addendum to the frozen B1 V01 instrument. V01 files, judgments, calibration and freeze receipts are not modified. No native retrieval, no B2 implementation and no B3 execution took place.

Accepted by the owner (2026-12-03): the negative coverage finding below is accepted as the outcome. The contract is not expanded.

## 1. Supported population

- Needs classified against ROB-02A relation contract v01 (36 needs, `CONTRACT_COVERAGE_V02.json`): E 1, P 5, U 30.
- Supported (E): rfc3986-N2, "Which characters are reserved as delimiters in a URI, and which are unreserved?", in one root (rfc3986).
- Partial (P): 5 needs, not expressible in full. Preserved, not annotated beyond the selected roots.
- Unsupported (U): 30 needs, preserved as unsupported.
- Supported population: 1 need in 1 root. The contract supports too few roots for a shared-corpus population. This negative coverage finding is preserved, not expanded.

## 2. Development roots and selection

- Development selection (seed 20261204, one root per territory): arxiv-2203.02155, arxiv-2204.05862, arxiv-2212.08073 (scientific method); rfc4122, rfc9562 (IETF specification); rfc1023-rebalancing-coherence (issue-tracker proposal); pypa-versioning-discussion (versioning specification).
- Annotation sample: a seeded 10% sample of the selected development roots, chosen without reference to relevance. Selection is in `ANNOTATION_SAMPLE_V02.json`.
- 16 other development roots and the P roots are banked, not annotated, with no needs or grades assigned in V02.

## 3. Query-formulation fidelity

- Formal queries used by the frozen operator: `member_of(?X, reserved)` and `member_of(?X, unreserved)`.
- Reviewer: coordinator (AI). Equivalence is at category level only. The need asks which characters are reserved or unreserved. The formal queries can bind category names (for example `gen-delims`, `ALPHA`) but not individual characters.
- Fidelity verdict: partial. The queries are not equivalent to the need at character level. This is a recorded limit, not corrected.

## 4. Typed observation coverage

- Annotated passages: 837 (rfc3986 full 355; pilots D1 57 and D2 143; development sample 282).
- Coverage categories (blind AI annotators, single annotator per batch): observed 448, no_relation_asserted 389. Not annotated is recorded separately (see below).
- Observations: 756. Grounding failures: 0 (every grounding is an exact substring of its passage and at most 40 words).
- Not annotated: 2,549 passages of the four selected development roots outside the sample. Not counted as no-relation.
- Known annotation gap: the three character-set definition passages of rfc3986 (P0051, P0052, P0057) were recorded as no_relation_asserted with zero observations. The character-level membership they state is not in the typed observations. Their status is preserved, not corrected.

## 5. Grounded evidence-obligation coverage (rfc3986-N2)

Evaluated with the frozen ROB-02A operator (gamma, evaluate; not modified) over the 221 rfc3986 witnesses that carry a grounded span:

- `member_of(?X, reserved)`: SUPPORT 2 (category members `gen-delims`, `sub-delims`). All other witnesses BINDING_MISMATCH (entity absent).
- `member_of(?X, unreserved)`: SUPPORT 3 (`ALPHA`, `DIGIT`, `uppercase and lowercase letters`). All other witnesses BINDING_MISMATCH (217 entity absent, 1 reversed).
- No character-level binding is supported. The evidence obligation for the individual reserved and unreserved characters is not covered.

## 6. Shared-corpus judgment coverage

- Lexical candidate pool (rule fixed before judging): passages containing `reserved`, `unreserved`, `delimiter(s)`, `gen-delims` or `sub-delims`, across all 46 documents. Pool size 81 of 14,788 passages (0.55%). Lexical, not native retrieval.
- Assessor: single blind AI assessor, given the two natural-language queries and the intended need, with opaque judge ids. Judgments are supplementary, recorded separately from the typed observations.
- Grades: 0 = 32, 1 = 43, 2 = 6. Grade 2 passages: rfc3986-P0056, rfc3986-P0057, rfc3986-P0058, rfc3986-P0297 (all in the supported root); pep0508-P0193 and python-dependency-specifiers-P0271 (not annotated; outside the supported root).
- Disagreement preserved: rfc3986-P0057 is graded 2 by the assessor and recorded no_relation_asserted by the annotator.
- Unjudged population: 14,707 passages outside the pool. Reported as unjudged, not as non-relevant.

## 7. Remaining uncertainty

- Single AI annotator and single AI assessor, same model family. Labels are exploratory and are not human-adjudicated or independently verified.
- Typed observation recall fails on definition-style passages (see section 4). The character-level answer depends on that recall.
- The pool is lexical; passages without those terms are not judged, so recall of the shared-corpus judgments is unknown.
- The owner accepted the negative finding. No re-annotation under a V03 schema was performed.

## 8. Unsupported and unannotated territories

- 30 U needs and 5 P needs: unsupported or partial under the ROB-02A vocabulary; preserved, not expanded.
- 16 development roots and the 4 P roots: banked, not annotated.
- Predicates outside the eight-predicate vocabulary: recorded as unsupported observations, never mapped to a listed predicate.
- Audit roots: V02 did not touch the V01 audit grades or the acquisition reserve.

## 9. Artifact list

Registered artifacts are metadata only: schema, selection and sample identifiers, coverage counts, the lexical pool identifiers, the evidence-code script and this addendum. Excluded from registration: annotator inputs and outputs, typed observation files, the evidence bundle, assessor input and judgments, and the private id mapping, because they hold source-quoted groundings, mention surfaces or judgment reasons.
