# IA05 source and interface map

**Status:** Source-grounded; inference-only. Source anchors were inspected against the release-13 and IA03/IA04 implementations named in `IA05-EXECUTION-CONTRACT-V01.json`.

## Execution flow

| Responsibility | Source location | Mechanism and important dependency |
|---|---|---|
| Frozen span representation | `release-13/pilot/r13_model.py:13-16,42-46` | Concatenates start-token state, end-token state, and mean interior state (768 × 3); shared 256D projection feeds mention heads. The tensor is derived from the cached encoder state and token boundaries. |
| Candidate span inventory | `release-13/pilot/predict_r13.py:26-34,43-46`; IA04 `run_ia04_inference_v03.py:126-158` | Enumerates every valid token span up to the configured 32-token mention width. IA04 calculates within-same-start/end competitor deltas and invokes its verifier. No gold span is supplied in native inference. |
| Existence and type | `release-13/pilot/predict_r13.py:46-59`; IA04 `run_ia04_inference_v03.py:134-178,193-223` | R13 multiclass uses argmax against NONE. P2 uses binary existence threshold at logit 0 plus conditional type argmax. IA04 uses verifier score ≥ 0 for admission and conditional type argmax. Mention-kind and identity-status logits are separate heads. |
| Candidate ordering and cap | `release-13/pilot/predict_r13.py:60-70`; IA04 `run_ia04_inference_v03.py:180-192,227-237` | Exact byte-interval duplicates keep the highest margin. Candidates sort by decreasing margin with start/end tie-breaks, are truncated at `candidate_entity_cap_end_to_end`, then re-sort by text position. This cap can hide a correct mention from every later component. |
| Entity partition | `release-13/pilot/predict_r13.py:72-110` | Pair logits classify different/same/plausible-antecedent. Only resolved/resolved pairs predicted `same` are unioned. Union representatives are deterministic; cluster IDs depend on first span. Unresolved mentions remain singleton nodes and get candidate clusters from class-2 pair decisions. |
| Exported mentions, clusters, unresolved refs | `release-13/pilot/predict_r13.py:112-129` | Mention IDs and cluster IDs are generated from output order. Mention confidence and identity status are exported. Unresolved output exports the model-derived candidate cluster set and fixed explanatory text. Exported mention confidence is not consumed by downstream record decoding. |
| Relation tuple inventory | `release-13/pilot/pilot_tasks.py:135-136`; decoder `predict_r13.py:157-181` | Enumerates combinations of 1–4 nodes in node-order; tuples are not enumerated in every permutation. The tuple projection receives role-free ordered slots plus document-mean projection. This is a material candidate-addressing and ordering constraint. |
| Predicate acquisition and multiplicity | `release-13/pilot/r13_model.py:18-24`; `predict_r13.py:157-181` | Predicate sigmoid scores are admitted at ≥ 0.5; each admitted tuple/predicate predicts one or two records. Expanded records are sorted by predicate score and capped. A missing tuple, missed predicate, or count/cap decision prevents downstream role and field heads from running on the absent record. |
| Role assignment | `release-13/pilot/r13_model.py:25-27,61-67`; `predict_r13.py:183-188` | The record condition combines tuple representation, predicate embedding and record slot; each tuple member is independently assigned a role conditioned on its tuple-position slot. Multiple members may receive the same role; no explicit global one-to-one constraint is imposed in this decoder. |
| Record kind and directionality | `release-13/pilot/r13_model.py:27-28`; `predict_r13.py:202-230` | Both are argmax heads over the record condition, distinct from the predicate score and participant-role outputs. |
| Polarity, modality, temporal fields | `release-13/pilot/r13_model.py:29-32`; `predict_r13.py:202-230` | Polarity, modality, temporal state and temporal scope are independent argmax heads. Field outputs are generated only after candidate tuple/predicate/multiplicity admission. |
| Attribution | `release-13/pilot/r13_model.py:33-37,69-72`; `predict_r13.py:189-201,219-230` | Source kind and attribution resolution are predicted separately. If resolved, a pointer query competes over node representations plus learned NONE and UNRESOLVED vectors; pointer scores are scaled by 1/16. For an unresolved selected node, its candidate clusters are propagated. |
| Evidence candidates and selection | `release-13/pilot/predict_r13.py:29-34,202-217`; `r13_model.py:38-39,74-76` | Enumerates spans up to configured evidence width plus a trim-left alternative for leading whitespace. Per record, predicts count 1/2, scores candidates in chunks of 512, sorts by score, emits top count and deduplicates exact byte intervals. Evidence is not conditioned on gold alternative sets at inference. |
| Final record assembly and confidence | `release-13/pilot/predict_r13.py:219-230,285-289` | Roles map to tuple nodes to create participants; unresolved participant candidate sets are carried forward. Record/event IDs are assigned by emitted order. `confidence` is the predicate score only, not a joint probability or calibrated complete-record confidence. |
| Scorer and structural validation | `release-13/phase0-capability-anatomy/score_r13_v04_phase0.py:15-56,109-136,212-328` | Entity identity is compared by mention-set signatures, invariant to local cluster numbering. Records are matched one-to-one as multisets with accepted evidence alternatives; unmatched predictions count as false positives. Structural validity checks references and exact UTF-8 span boundaries. |

## Hidden dependencies and nondependencies

- Candidate caps and deterministic tie order are part of the computational behavior, not cosmetic metadata.
- Coreference cluster identifiers are deterministic and order-derived, but scorer identity comparison reconstructs mention-set signatures rather than comparing raw IDs.
- Mention confidence is exported for analysis but is not consumed by the R13 tuple or record heads.
- Predicate score is consumed for admission, sort order and the output record confidence field; the latter therefore overstates certainty about all other fields.
- Role decisions depend on tuple slot order and learned role-slot embeddings. The interface does not enforce distinct roles.
- The record decoder is document-local and stateless across documents; it receives frozen states and selected nodes, with no discourse state carried between documents.
- Gold-upstream routes are diagnostic only. D1–D6 scores cannot be treated as native capability or independent causal effects unless their intervention inputs and retained computations are separately documented.

## Source map limitations

This is a source-level dependency map, not a proof that every neural head uses only the listed fields. IA05 will test consumption by controlled substitutions and common-input parity. Cached encoder states are treated as immutable; no new encoder forward or parameter update is permitted.
