# ROB-00A · D5 Information Deficit Atlas (V01)

Ranked map of deficits. Evidence labels: **C** = measured on a calibrated cell; **U** = measured on an uncalibrated cell (conclusion withheld by the frozen rule); **D** = design or measurement limitation, not an engine property; **X** = not measurable with the current surface.

| Rank | Deficit | Evidence | Where it shows | Numbers | Consequence |
|---|---|---|---|---|---|
| 1 | **Query-side fragmentation of meaning-preserving variants.** Observation classes split query variants that have the same gold label. | C (V0), U (V1) | P2 family 6 | 24/24 meaning-preserving pairs split at V0, V0N (no query count), V1 and V1N. | Surface wording changes the observation. Whether this harms retrieval is not established (see rank 6). |
| 2 | **Lexical-only collapse of counterfactual pairs at V0.** Pairs with identical bags of words (role reversal, negation, modality, scope) share observation classes with different gold labels. | C | P2 V0 (calibrated cell) | Conflicting-collision mass 0.333 overall; polarity_scope 0.438, modality_time 0.500, directionality 0.375, bound_conjunction 0.313, query_perturbation 0.125, identity 0.000. | V0 cannot separate these pairs. |
| 3 | **Relevant items are individually unique on the natural corpus.** Out-of-sample prediction from observation classes gives no gain over the base rate. | C (V1) | S01 | 136 of 166 relevant pairs are singletons at V1. LOO gain over majority = 0.000 at V1 (−0.0002 at V4 as realised). | Observations do not generalise label information across items in S01. The in-sample ceiling (0.995) is an artefact of singleton classes and must not be cited as a classification ceiling. |
| 4 | **Conflicts on the natural corpus concentrate on alias, scope and support tags.** | C (V1) | S01 | At V1: alias 9 of 23 relevant pairs in a conflicting class; scope_difference 3 of 10; support 18 of 118; contradiction 0 of 4; equivalence 0 of 11. | The collisions are not uniformly distributed across relation kinds. Contradictions and equivalences are not in conflicting classes. Sample is too small for relation-level rates. |
| 5 | **Positional and source-backed observations are not exported.** V2, V3 and V4 (identity, scope, headings) cannot be measured. | X | all | Availability: coverage 0.469, score 0.147, inventory_rank 0.194 on S01. V2/V3/V5 absent. | H2, H3 (as pre-registered) and H4 cannot be tested. The largest unmeasured deficit is probably here, but the data do not show it. |
| 6 | **Retrieval loss of relevant pairs on the natural corpus.** | C | S01 | First failing boundary, relevant pairs: delivered 130 (78%), touched_not_scored 21 (13%), not_accessible_lexically 15 (9%). | Most relevant pairs reach delivery. Loss is split between lexical access and scoring. No selected-then-lost-at-packing case. |
| 7 | **Controlled instrument is too easy at V1.** Lexical and order-sensitive scores separate every templated class (LOO 0.999). | C (V0), U (V1, V4) | P2 | 101 classes at V1, conflicting mass 0, one relevant singleton. All 312 relevant pairs delivered. | P2 cannot discriminate V1 claims. A harder controlled instrument is needed before any V1 separation is credited. |
| 8 | **Label reliability cannot be assessed.** One judgment per pair; no inter-annotator overlap. | X | S01 | 0 duplicated pairs; provenance counts: annotator_1 2,400; annotator_2 2,400; consensus 1,182; adjudicated_overlap 18. | Gold labels carry unknown error. Every relation-level rate inherits that error. |
| 9 | **Source sufficiency (V5) is absent.** Underdetermined pairs cannot be separated from mechanism failures. | X | all | No oracle. | H4 is unmeasured. Some apparent failures may be information limits; the census cannot say which. |

## Calibration status per census cell (from `raw/controls_p2.json`, `raw/controls_s01.json`)

| Cell | C-ID | C-SHORT (injected) | C-DEST | Label checks | Status |
|---|---|---|---|---|---|
| P2 · V0 | pass | detected | detected | pass (ROLE 24/24, NEG 24/24, NS 24/24, CONJ 8/8) | calibrated |
| P2 · V1 | pass | not detected (ceiling already 1.0, cannot rise) | detected | as above | **uncalibrated** |
| P2 · V4 | pass | not detected (as V1) | detected | as above | **uncalibrated** |
| S01 · V0 | pass | not detected (LOO −0.0002 vs 0.0: one item) | detected | n/a | **uncalibrated under the strict rule** |
| S01 · V1 | pass | detected | detected | n/a | calibrated |
| S01 · V4 (as realised) | pass | not detected (one-item margin, as V0) | detected | n/a | **uncalibrated under the strict rule** |
| Any · V5 claims | n/a | n/a | n/a | C-PREM not implementable | **uncalibrated** |

The engine-level perturbation (appending a unique token to each passage) left every observation unchanged, so it could not produce the accidental separation the control needs. The analysis-level injection (a unique value in every key) is used instead, and it is the basis of the C-SHORT results above.
