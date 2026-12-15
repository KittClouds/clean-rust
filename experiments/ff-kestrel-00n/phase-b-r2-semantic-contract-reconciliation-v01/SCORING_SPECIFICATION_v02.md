# FF-KESTREL-00N Scoring Specification v2

**Status:** R2 prospective scoring contract; bind this file by SHA-256 before fresh blind review.  
**Schema:** `ff-kestrel-00n.semantic-output.v2`  
**Unit:** One raw-English document; aggregate resampling unit is the counterfactual root.

## Alignment and evidence

The scorer receives raw English, the public schema, and a prediction. It does not receive generator metadata. Gold and prediction are joined only by opaque document ID. Mention spans use exact half-open UTF-8 byte offsets. A span is correct only when start, end, exact source slice, and entity type agree. Overlapping spans are allowed only for genuinely nested referential mentions. Report exact-span/type precision, recall, and F1; also report boundary-only and type-only diagnostics separately.

Entity identity is evaluated as a partition over aligned resolved mentions, invariant to local cluster names. Report B-cubed precision/recall/F1 and pairwise coreference F1. A false merge is a predicted same-cluster pair whose gold mentions belong to distinct entities; report its count and rate over predicted same-cluster pairs. Score singleton clusters and unresolved mentions; an unresolved mention is correct only when it is left unlinked and its candidate set/reason satisfies the gold policy. Do not score cluster IDs as semantic labels.

Semantic records align by record kind, predicate, role-to-entity assignment, directionality, polarity, modality, attribution, temporal state, and temporal scope. For event records, `event_id` is ignored as a label. Participant-role accuracy is reported separately. If a record contains an unresolved participant, score the unresolved status and candidate set rather than forcing a guessed identity. A missing record is not a confirmed negative unless the document's accepted annotation is complete within the declared ontology.

Each record's evidence alternatives are sets of source spans. A predicted evidence set is acceptable only when its exact set of half-open byte intervals equals one accepted gold alternative; every cited span must also decode to the corresponding source substring. Report evidence-set recall and unsupported-record rate separately from semantic correctness.

## Required capability metrics

Report, per B1–B8 family and construction panel:

1. Exact entity mention span/type precision, recall, F1, and nested-mention scores.
2. Coreference partition scores, singleton accuracy, unresolved-reference accuracy, and false-merge count/rate.
3. Relationship precision/recall/F1, split by directed, symmetric, and reciprocal predicates; role-reversal error rate is the fraction of gold directed records whose predicted participant roles are reversed.
4. Event detection F1, event participant-role accuracy, and unresolved-participant handling.
5. Polarity, modality, attribution source/speaker, and temporal-state accuracy, each scored independently on aligned records.
6. UNKNOWN and abstention precision/recall; report coverage and selective risk at each declared confidence/abstention operating point. Prediction confidence is an optional `[0,1]` field on a mention or semantic record and is never part of gold. No threshold may be chosen on qualification labels.
7. Strict counterfactual-root success: every sibling/rendering in the root receives a fully correct semantic record under the accepted annotation policy.
8. Complete semantic-record accuracy: all supported records, participants, qualifiers, identity links, and at least one acceptable evidence set are correct for the document.

Compute macro averages over roots after document-level scoring, preserving sibling and construction dependence. Show raw denominators and quarantined/ambiguous counts. Never hide a weak capability inside a single composite score. For any confidence intervals, resample whole roots, keeping counterfactual siblings and renderings together.

## Dataset and validation reporting

Distinguish independent counterfactual roots, latent graph/semantic states, and rendered documents. Report blind-review coverage at each level. Discrepancy counts are classified before scoring as generator defect, renderer defect, validator error, policy ambiguity, schema limitation, scoring/alignment defect, or genuine linguistic ambiguity. Quarantined examples are excluded from accepted-gold metrics and reported with reasons. Agent review is reported as independent agent validation, not human adjudication.

## Prohibited interpretations

Structural integrity checks are not semantic validation. Agreement with generated labels is not evidence that the English expresses those labels. A high aggregate score does not establish support for every capability. UNKNOWN or absent evidence is not false. Hidden generator truth is never an observable target. Dataset seeds alone do not establish construction independence.
