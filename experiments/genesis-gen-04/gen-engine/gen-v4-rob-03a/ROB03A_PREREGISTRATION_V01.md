# ROB-03A Preregistration v01

Status and disclosure. This document records the hypotheses, the instrument and the analysis rules. Three parts were fixed before the native run that produced the reported results, and one was not:

- Fixed before the run: hypotheses H1–H8, the transformation families and their classes (E0, E1, D, U), the relevance rule (natural: strong = grade 2 or 3, context = grade 1; controlled: by construction), the seeded natural audit draw (seed 20261205), and the instrument `instrument/rob03a_worlds_v02.json` and `instrument/rob03a_ledger_v02.json`, whose SHA-256 values are in `receipts/ROB03A_V02_ARTIFACT_SHA256.json`.
- Superseded before the reported run: instrument v01 (`superseded_v01/`). Its transformation T03a appended a non-punctuation token ("ok"), which is an instrument defect found at the integrity stage. v02 corrects it and adds a title-case control (T02b) and the width-boundary world. The v01 raw outputs are kept.
- Not fixed before the run, and reported as post-hoc: the dilution predictor (literal-only, exact on controlled roots; natural residuals attributed to stem credit that the predictor does not model); the discrimination measure (menu rank of new-need against old-need witnesses, added after the delivered-set measure was found to be non-discriminating); the family-robustness definition over E-class formulations; and the attribution of all-caps effects to token protection, which was confirmed by reading `scan_token_spans` after the uppercase deviation appeared. These are labelled exploratory in the findings.

## 1. Scope

ROB-03A investigates how the native W1-H parent responds to meaning-preserving and meaning-changing perturbations of an information need. It does not modify the engine, does not reopen identity or relationship extraction, does not authorize widening beyond 32 query groups, and does not execute ROB-03C.

## 2. Hypotheses (operational)

| ID | Operational statement | Test in this flight |
|---|---|---|
| H1 | Identical effective prepared state gives identical native behaviour. | Observation on/off and fresh/shared parity; E0 families against originals. |
| H2 | Meaning-preserving transformations (E1) produce distinct utility profiles. | Per-family delta of strong delivered against the original, by root kind. |
| H3 | Added unmatched groups dilute coverage without removing original evidence. | OOV additions (T07a, T07b) against the coverage prediction; in-vocabulary additions (T08a, T08b). |
| H4 | Structural-depth and eligibility boundaries convert small score changes into discrete losses. | Boundary classification of every strong witness lost between original and transformed query. |
| H5 | Perturbations amplify computational work without changing delivered evidence. | Touched, eligible, scored and delivered ratios against the original. |
| H6 | Some changes require discrimination rather than invariance. | D-class qualifier substitution and constraint addition; menu rank of new-need witnesses against old-need witnesses. |
| H7 | Failures localize to specific responsibilities. | Boundary ledger; family breadth across roots. |
| H8 | Diagnostic observation preserves native behaviour exactly. | Observation-off/on parity on every query. |

## 3. Instrument

- Controlled roots (12: six development, six audit). Each is a synthetic corpus of 51 passages: three strong witnesses for the main need, two for a qualifier-substituted need, one for a constrained need, five contextual distractors and forty background passages. Relevance is fixed by construction. Each root has four base queries (two originals, two D-class variants).
- Natural roots (8). Six audit roots drawn by seed 20261205 from the sixteen Fresh ROB-02B audit roots, and the two ROB-02B pilots D1 (rfc2000-const-generics) and D2 (arxiv-2409.15472v1). The corpus of each natural root is the full B1 document, not a bounded corpus of six to twelve passages. Queries are the ROB-02B frozen curator-derived queries (two per need). Relevance comes from the B1 grades (single-reviewer AI).
- Boundary world (one): query widths of 0, 1, 31, 32 and 33 raw tokens, a duplicated-token width of 32, an OOV width of 33 and a valid query after refusals.
- Transformation families, with frozen classes: T01a whitespace (E0); T02a all-caps (E0); T02b initial-capital title case (E0); T03a separator commas (E0); T03b hyphen join of the first two tokens (U); T04a clause reorder (E1); T06a repetition of the full query (E1); T07a one OOV addition (E1); T07b three OOV additions (E1); T08a common in-vocabulary irrelevant addition (E1); T08b rare in-vocabulary irrelevant addition (E1); T09a adjacent-letter typo (E1). D-class: T10 qualifier substitution and T11 added constraint, controlled roots only.
- Relevance: strong = grade 2 or 3 for natural roots and the stated set for controlled roots; context = grade 1 (natural) or the distractor set (controlled); other passages irrelevant.

## 4. Deviations from the directive's planning targets

- Development natural roots: two, not six. The other development roots carry no information needs in ROB-02B, and writing new needs would be curator authorship outside this flight.
- Natural audit roots: six of sixteen, by a seeded draw, to keep the run within the bounded plan.
- Transformation T05 (equivalent wording) is not implemented. It requires a paraphrase that is not automated here.
- T10 and T11 are controlled-only.
- Natural corpora are full documents rather than six to twelve passages. Natural relevance is therefore dense (for example, 334 strong passages in one root's first need), which affects delivery composition.
- Latency and posting-visit counts are not measured (see the contract, section 4).

## 5. Analysis rules

- Strong delivered is the count of delivered passages with strong relevance. Context delivered is reported separately.
- Delta is the transformed count minus the original count, within the same root and need.
- Family robustness for an origin query uses its original and its E-class formulations: U_min, U_mean and D_max = U(q0) − U_min.
- The root is the independent unit. Families within one root are correlated. Results are reported by root kind, not as independent counts.
- No population-level qualification claim is made.
