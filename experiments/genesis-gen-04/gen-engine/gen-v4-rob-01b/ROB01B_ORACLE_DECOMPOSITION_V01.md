# ROB-01B Oracle Decomposition v01 (audit, V3)

Evaluator-only interventions. These are diagnostics, not native capabilities. The downstream verifier is held fixed.

Interventions, for each decision where V3's output differs from the reference:
- O0: observed output (V3 at the stated budget).
- O1 span availability: V3 with all passages readable (no budget).
- O2 binding bypass: V3 reads only the reference-required passages plus the candidate (perfect localisation, no budget).
- O3 label-supplied relation: the reference judgment, substituted only if the required evidence exists in the packet. This is an upper bound on relation/polarity/modality interpretation, not a verifier output.
- O4 evidence present: whether every reference-required sentence exists in the packet.

First intervention that restores the reference judgment fixes the class:

| Class | Meaning |
|---|---|
| evidence_not_inspected_within_budget | O1 correct |
| span_or_operand_localisation | O2 correct |
| relation_polarity_modality_interpretation | O3 correct |
| underdetermined_evidence_absent_from_packet | O4 false |
| scope_temporal_or_combination | none of the above |

## Results (audit)

| Budget | Failing decisions | evidence_not_inspected_within_budget | relation_polarity_modality_interpretation | Other |
|---|---:|---:|---:|---:|
| medium | 9 | 6 (F12 A3/A4/A5 d2 and d5: four-region plans) | 3 (F8 A3/A4/A5 d0: out-of-vocabulary) | 0 |
| high | 3 | 0 | 3 (F8 A3/A4/A5 d0: out-of-vocabulary) | 0 |

## Reading

- At high budget the only V3 failures are the out-of-vocabulary F8 phrasings. The verifier cannot read "is recorded as the same as", so
  the interpretation failure is a vocabulary gap, not a polarity or scope error.
- At medium budget, the F12 decisions need four regions (cand, two mention passages, specification). The medium budget (two regions)
  truncates them. The truncation policy then withholds the commitment. These are budget failures, not logic failures.
- No failure was classified as scope, temporal or evidence-combination. The V3 conflict logic and scope logic produced no audit errors.

## Not claimed

No oracle result is presented as a verifier capability. O3 supplies the reference relation, so it measures only what would be
recovered by perfect relation interpretation.
