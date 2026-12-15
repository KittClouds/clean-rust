# ROB-01B Reference Judgment Ledger v01 (evaluator-only)

Labels: `inputs/rob01b_labels_EVALUATOR_ONLY.json`, sha256 `661ca0f27612b49b28a0856e796e9050f9992a4f03a930f8d1e1a96cf3bb69f8`.
Review: `ai_only`. The labels were written by the same agent team that wrote the instrument, from the stratum rules. No human
review was performed and none is claimed. They are construction truth, not independently verified judgments.

Verifiers never read this file. Post-run joins only.

## Identity judgment counts (both partitions)

| Identity | Development (149) | Audit (151) |
|---|---:|---:|
| SAME | 36 | 33 |
| NOT_SAME | 31 | 32 |
| CONFLICT | 4 | 2 |
| UNRESOLVED | 78 | 84 |

## Relation labels

Relation labels (audit): family 9, succession 3, fork 3, implements 3, derived 3, version 3, none 127. The 21 non-version relation
labels are the relation-only decisions. V2 and V3 returned the labelled relation for 21 of 21. V1 has no relation extraction (0 of 21).

## Relevance (audit)

strong 48, contextual 85, irrelevant 6, unjudged 12 (development: strong 48, contextual 83, irrelevant 6, unjudged 12). Relevance is recorded
per decision and is never used by a verifier or as an input to any identity judgment.

## Construction-truth caveats

- Hidden-premise twins (F12) are labelled UNRESOLVED by construction, not because their identity is unknowable.
- Transitive relations are not closed: the F12 pair (A,B) is UNRESOLVED even though A≡C and C≡B are both stated.
- Out-of-vocabulary audit phrasings keep their truth label. The verifier's failure to read them is recorded as a finding,
  not as a label error.
