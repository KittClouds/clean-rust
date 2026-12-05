# R8 English-First Adjudication Addendum v02

**Release:** `FF-KESTREL-00N-PB-R2-TEACHING-20261129-08`  
**Status:** R8 discrepancy classification complete; R8 is superseded for training use pending the versioned B3 renderer repair.  
**Review scope:** 64 counterfactual roots, 128 latent states, 256 rendered DEV documents across all eight families.

## Result

The blind reviewer committed annotations before any target comparison. The reviewer annotated 1,448 mentions, 480 semantic records, and 32 unresolved references. Structural validation passed. This is independent agent annotation, not human gold adjudication.

Raw comparison found 136/256 documents with one or more field differences and 120/256 with no raw differences. Field counts cascade and are not independent errors. English-first adjudication now classifies every raw-difference document; the final ledger records zero unclassified difference documents.

| Class | Documents | Disposition |
|---|---:|---|
| Validator error | 120 | Cross-sentence support omitted; one separate nested B1 relation omitted; B6 event directionality mislabeled; B7 superseded evidence nonminimal; B3 `Later,` cue omitted; B7 source-document NP truncated before its identifying modifier. |
| Annotation-policy ambiguity | 32 | B3 `role named NAME` phrase has no frozen mention-kind rule. The generated target is not accepted merely because it came from the generator; this surface is removed in R9. |
| Scoring/alignment defect | 16 | Optional terminal full-stop difference already covered by scoring v6. |

Counts are nonexclusive: the B3 ambiguity and evidence omission occur in the same 32 documents. No R8 discrepancy was adjudicated as a confirmed new schema limitation, genuine linguistic ambiguity, or additional generator defect. The R7-confirmed B7 renderer-target defect remains repaired in R8.

## R9 repair required

R8 B3 used `role named NAME` while assigning `proper_name` to the complete role NP. Policy v7 explicitly covers integrated forms such as `the pilot Rowan`, but does not classify the reduced naming construction. The reviewer chose `nominal` for the same span. Rather than make the data depend on an unstated convention, R9 replaces this wording with the explicit integrated role+name construction and preserves the semantic roles and counterfactual labels. R8 remains immutable and is not a training release.

The R8 B3 event evidence discrepancy is a reviewer omission: `Later,` provides the `later` temporal-scope cue and is required by policy v7. R8 B7 full-source-NP spans are supported by the complete-NP rule; the person in the `from` phrase remains a separate nested person mention, and the document subject remains the attributed source. The superseded-claim evidence differences match the already classified minimum-evidence validator error.

Minimal synthetic witnesses are in [R8_DISCREPANCY_MINIMAL_WITNESSES_V02.md](R8_DISCREPANCY_MINIMAL_WITNESSES_V02.md). The complete classification ledger is `validation/adjudication-local/R8_ENGLISH_FIRST_ADJUDICATION_LEDGER_V02.jsonl`; its aggregate receipt is `validation/adjudication-local/R8_ENGLISH_FIRST_ADJUDICATION_SUMMARY_V02.json`.

## Limits and boundary

This panel provides construction-family semantic validation, not itemwise human adjudication of all 3,840 corpus documents. The independent review is 256/3,840 rendered documents (6.67%) and 64/960 independent roots (6.67%); the 256 rows are not independent units. TRAIN has not received separate blind annotation. Construction-level audits and a fresh review panel do not erase that coverage limitation. Report it explicitly at release review; do not claim exhaustive human gold adjudication.

No model forward execution, feature extraction, head training, QUAL generation, protected access, or Phase C activity occurred. Qualification custody remains unavailable under the existing central-board blocker.
