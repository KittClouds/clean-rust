# FF-KESTREL-00N Phase B scoring specification v1

**Status:** Frozen before any model contact. Phase C is not authorized by this document.

## Input and output

Each prediction is evaluated against one immutable English document. The model-facing value is the UTF-8 English text only. Dataset row IDs, split names, generator state, gold records, construction IDs, and validation metadata are excluded from the model call.

Predicted records follow SEMANTIC_OUTPUT_SCHEMA.json. All offsets are zero-based, half-open UTF-8 byte ranges into the exact original text bytes. Entity clusters are document-local. Arbitrary cluster numbering does not affect scoring.

## Matching policy

1. **Mentions:** exact match on (start_byte, end_byte, entity_type). Mention kind is reported as a secondary attribute.
2. **Entity identity:** compare partitions over the gold and predicted resolved mentions using pairwise coreference precision/recall/F1 and B-cubed precision/recall/F1. A false merge is a predicted same-cluster mention pair that is in different gold clusters, divided by all predicted same-cluster pairs; report numerator and denominator. Unresolved mentions are not forced into a cluster.
3. **Unresolved references:** exact mention-span match plus exact candidate-cluster set after optimal cluster alignment; report abstention precision, recall, and false-resolution rate.
4. **Directed relationships:** match record kind, predicate, ordered participant roles, polarity, modality, attribution, temporal state, and evidence span. A subject/object swap is a role-reversal error even if the unordered pair matches.
5. **Symmetric relationships:** participant order is ignored only for records explicitly marked symmetric.
6. **Reciprocal relationships:** a reciprocal record matches only when both directions are represented by the declared reciprocal relation; it is not collapsed into a one-way edge.
7. **Events:** exact event-type and role-to-entity assignment accuracy. Report role-specific accuracy and complete-event exact match.
8. **Qualifiers:** report polarity, modality, attribution source/speaker, temporal state, and temporal scope separately. Missing evidence is not scored as a negative relationship. Only explicitly annotated negation is a negative claim.
9. **Evidence:** exact evidence-span precision/recall/F1 at UTF-8 byte coordinates; quote text must equal the corresponding input bytes.

## Required metrics

Report exact span and type precision/recall/F1; coreference pairwise and B-cubed metrics; false-merge numerator/denominator; directed relationship F1; role-reversal rate; symmetric and reciprocal relation accuracy; event-role accuracy; polarity, modality, attribution, temporal-state and temporal-scope accuracy; unresolved/UNKNOWN and abstention metrics; evidence-span F1; and complete semantic-record exact accuracy.

Report each capability family and construction separately. Do not combine weak capabilities into a single headline score.

## Family and complete-record metrics

- **Counterfactual-family success:** both siblings are exactly correct for every declared target field, for the same construction pair and split.
- **Complete semantic-record accuracy:** every mention, local identity decision, unresolved reference, relationship/event/state claim, qualifier, and evidence span in one document matches the gold after optimal local cluster alignment.
- **Complete-family accuracy:** every document and every required rendering in a counterfactual family is complete-record correct.

Worlds, documents, variants, mentions, and relation records are not independent units. Any uncertainty analysis must cluster by the independent world-pair root and retain all siblings and variants together.

## Annotation completeness

This is a closed target annotation for explicitly rendered, observable semantic content. Unlabeled relationships are not negatives. A document may omit any unexpressed world fact. When the wording explicitly leaves identity or truth unsettled, label an unresolved reference or unknown claim and retain the abstention target.

## Calibration and selective prediction

For any confidence-bearing output added in Phase C, freeze confidence semantics before training. Report Brier score and expected calibration error with the binning rule fixed in advance. For abstention, report risk-versus-coverage and selective risk at fixed coverage points. Do not tune a threshold on QUAL.

## Prohibited use

This specification does not authorize model execution, head fitting, representation extraction, qualification opening, deployment, or protected evaluation.
