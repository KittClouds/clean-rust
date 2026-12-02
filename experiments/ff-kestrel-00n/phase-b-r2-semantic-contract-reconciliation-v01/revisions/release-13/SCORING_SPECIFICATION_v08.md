# FF-KESTREL-00N Scoring Specification v8

**Status:** Prospective successor after R12 adjudication; not retroactive to R12. Freeze this file by SHA-256 before later generation, annotation, or scoring.  
**Schema:** `ff-kestrel-00n.semantic-output.v6`; Annotation Policy v10  
**Unit:** One raw-English document; aggregate resampling unit is the counterfactual root.

## Alignment and evidence

The scorer receives raw English, the public schema, and a prediction. It does not receive generator metadata. Gold and prediction are joined only by opaque document ID. Mention spans use exact half-open UTF-8 byte offsets. A span is correct only when start, end, exact source slice, and entity type agree. Overlapping spans are allowed only for genuinely nested referential mentions. Report exact-span/type precision, recall, and F1; also report boundary-only and type-only diagnostics separately.

Entity identity is evaluated as a partition over aligned resolved mentions, invariant to local cluster names. Report B-cubed precision/recall/F1 and pairwise coreference F1. A false merge is a predicted same-cluster pair whose gold mentions belong to distinct entities; report its count and rate over predicted same-cluster pairs. Score singleton clusters and unresolved mentions; an unresolved mention is correct only when it is left unlinked and its candidate set/reason satisfies the gold policy. Do not score cluster IDs as semantic labels.

Semantic records align by record kind, predicate, role-to-entity assignment, directionality, polarity, modality, attribution kind and attribution-entity partition, temporal state, and temporal scope. For event records, `event_id` is ignored as a label. Participant-role accuracy is reported separately. If a record contains an unresolved participant or attribution entity, score the unresolved status and candidate set rather than forcing a guessed identity. A missing record is not a confirmed negative unless the document's accepted annotation is complete within the declared ontology. `attribution_entity_cluster_id` may refer to a human/organization speaker or an explicitly named source document; scoring is invariant to local cluster IDs and does not impose a person-only type constraint.

Each record's evidence alternatives are sets of source spans. A predicted evidence set is acceptable only when its exact set of half-open byte intervals equals one accepted gold alternative; every cited span must also decode to the corresponding source substring. Report evidence-set recall and unsupported-record rate separately from semantic correctness.

### Terminal full-stop equivalence

Validate every predicted and gold evidence span against the source using its exact byte coordinates and exact decoded text. For evidence-set matching only, treat a single terminal ASCII full stop (`.`) as optional when the compared spans are otherwise identical contiguous declarative text: remove that final byte from the endpoint and text on the side that includes it, then compare the resulting exact intervals and text. Do not normalize commas, colons, semicolons, question marks, exclamation marks, quotation marks, internal punctuation, whitespace, or any other boundary difference. Report raw exact-interval evidence matching and full-stop-normalized evidence matching separately. This equivalence does not relax UTF-8 boundary or source-substring validation.

## Required capability metrics

Report, per B1–B8 family and construction panel:

1. Exact entity mention span/type precision, recall, F1, and nested-mention scores.
2. Coreference partition scores, singleton accuracy, unresolved-reference accuracy, and false-merge count/rate.
3. Relationship precision/recall/F1, split by directed, symmetric, and reciprocal predicates; role-reversal error rate is the fraction of gold directed records whose predicted participant roles are reversed.
4. Event detection F1, event participant-role accuracy, and unresolved-participant handling.
5. Polarity, modality, attribution kind/entity, and temporal-state accuracy, each scored independently on aligned records. Report attribution-kind accuracy separately from attribution-entity resolution and candidate-set accuracy.
6. UNKNOWN and abstention precision/recall; report coverage and selective risk at each declared confidence/abstention operating point. Prediction confidence is an optional `[0,1]` field on a mention or semantic record and is never part of gold. No threshold may be chosen on qualification labels.
7. Strict counterfactual-root success: every sibling/rendering in the root receives a fully correct semantic record under the accepted annotation policy.
8. Complete semantic-record accuracy: all supported records, participants, qualifiers, identity links, and at least one acceptable evidence set are correct for the document.

Compute macro averages over roots after document-level scoring, preserving sibling and construction dependence. Show raw denominators and quarantined/ambiguous counts. Never hide a weak capability inside a single composite score. For any confidence intervals, resample whole roots, keeping counterfactual siblings and renderings together.

## Dataset and validation reporting

Distinguish independent counterfactual roots, latent graph/semantic states, and rendered documents. Report blind-review coverage at each level. Discrepancy counts are classified before scoring as generator defect, renderer defect, validator error, policy ambiguity, schema limitation, scoring/alignment defect, or genuine linguistic ambiguity. Quarantined examples are excluded from accepted-gold metrics and reported with reasons. Agent review is reported as independent agent validation, not human adjudication.

## Prohibited interpretations

Structural integrity checks are not semantic validation. Agreement with generated labels is not evidence that the English expresses those labels. A high aggregate score does not establish support for every capability. UNKNOWN or absent evidence is not false. Hidden generator truth is never an observable target. Dataset seeds alone do not establish construction independence.


## Release-v3 adjudication rules

- For predicates whose directionality is `symmetric`, align the two participant entities as an unordered pair. Swapping participant positions is not a role error. Directed predicates retain ordered role assignments; reciprocal communication remains a separate relation kind.
- Appositive mentions are aligned independently under Annotation Policy v10. Coreference is scored over the resulting mention partition; local cluster IDs are arbitrary.
- A temporal scope consisting of an explicit order cue is normalized to `earlier` or `later`. A longer cue phrase that carries the same order is accepted as an equivalent scope; literal string inequality alone is not a semantic discrepancy.
- Evidence alternatives are reviewed for semantic sufficiency, not only exact equality to the generated span set. Any accepted alternative must contain source-grounded byte spans that support the predicate, roles, and applicable qualifier.
- A named source document is an object mention when referential and may be the attribution entity when the reporting clause explicitly identifies it as source. Reporting verbs do not create an additional semantic event unless a predicate for that event is explicitly in scope. Proposition-only anaphora is outside entity mention scoring.
- Tense is scored as the time of the expressed claim/event. Simple past/perfect is past, unqualified present-state is current, and explicit prospective language is future. A present-tense event under possibility/uncertainty is not labeled future without a prospective cue; use unknown when time is not recoverable from the text. These labels do not imply that a past state is false now or that a current statement matches hidden truth.

The independent semantic validator's annotations are comparison evidence, not a replacement gold set. Disagreements are adjudicated against the observable English and Policy v10, with generator defects, validator errors, policy ambiguities, schema limits, alignment defects, and genuine ambiguity retained separately.

## Release-06 scoring clarifications

- Exact prediction evidence sets are compared against the accepted alternatives in gold. Gold must contain at least one minimal sufficient set per record. A superseded claim's accepted evidence must include the prior proposition and its explicit correction/replacement cue.
- Temporal-scope strings are normalized to `earlier` or `later` when they express the same explicit ordering. A present/current/latest claim that explicitly replaces a prior/earlier claim has scope `later`; this is scored separately from `temporal_state`.
- For attribution-entity scoring, apply Policy v10's reporting-source precedence: the grammatical reporting/correction subject is the attributed entity; a human mentioned only as the origin of a document does not replace the document subject.
- For explicitly cued aliases, the alias and named referent are the same identity cluster. Repeated occurrences are distinct mention spans; duplicate span reuse is an invalid annotation, not a second mention.
- For multiple relations in coordinated or nested text, score each relation against its own minimal evidence alternative, allowing an antecedent span plus predicate span where needed for an anaphor.



## Release-09 construction and evidence rules

- An integrated role-plus-name NP covered by Policy v10 is one full-span `proper_name` mention. A reduced `role named NAME` construction is quarantined; it is not assigned a forced mention kind.
- Include source-identifying modifiers in a complete source-document mention while separately annotating nested referential person mentions.
- Evidence for an assigned lexical ordering qualifier must include the cue that supports it. A superseded claim uses the earlier proposition and minimal explicit replacement cue; do not include an unrelated current-value proposition.


## R12 adjudication clarifications for prospective use

- An unresolved participant explicitly left unidentified by the document is a supported partial record, not a quarantine reason by itself. Quarantine only when competing readings cannot be represented without inventing certainty.
- Entity type follows the referent's kind, while semantic role follows the predicate. An artifact container used as a location remains an object; role location does not change its entity type.
- Evidence alternatives are accepted only after English-first semantic review. Include distinct minimal sufficient boundary variants in the gold alternatives when they support the same record. Terminal ASCII full-stop normalization remains the only automatic boundary normalization.
- This v8 specification is prospective. The R12 panel and its raw comparison remain bound to Policy v9, Schema v5, and Scoring v7.
