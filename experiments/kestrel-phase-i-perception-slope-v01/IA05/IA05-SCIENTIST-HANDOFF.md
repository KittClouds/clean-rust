# KESTREL IA05 Scientist Handoff

**Expedition:** IA05-SEMANTIC-COMPUTATIONAL-ANATOMY-V01  
**Date:** 2026-12-03  
**Status:** Developmental closeout; no qualification or promotion

## Finding

IA05 materially localizes losses between the perception subsystem and complete semantic records. Native mention perception and coreference are substantially stronger than records, while the current downstream machinery can use relational information once entity identity and candidate anchors are supplied. The strongest tested full-population intervention was gold entity partitioning; the strongest small-subset evidence intervention was gold evidence on top of gold anchors and roles. Neither constitutes native capability.

## Native results

The full DEV set is 640 documents / 160 roots / eight families / 3,620 distinct mentions / 1,200 gold records per seed. The same panel was repeated for seeds 101, 202, and 303.

| System | Seed | Mention F1 | Coref B³ | Directed | Event | Complete-record F1 | Exact docs |
|---|---:|---:|---:|---:|---:|---:|---:|
| P2 | 101 | 0.606 | 0.907 | 0.034 | 0.005 | 0.0034 | 0/640 |
| P2 | 202 | 0.553 | 0.850 | 0.043 | 0.014 | 0.0037 | 3/640 |
| P2 | 303 | 0.534 | 0.850 | 0.076 | 0.000 | 0.0000 | 0/640 |
| IA04 V2 | 101 | 0.614 | 0.903 | 0.083 | 0.013 | 0.0059 | 0/640 |
| IA04 V2 | 202 | 0.597 | 0.891 | 0.083 | 0.019 | 0.0066 | 6/640 |
| IA04 V2 | 303 | 0.604 | 0.904 | 0.087 | 0.023 | 0.0045 | 2/640 |

Both systems had zero symmetric or reciprocal relation recovery. IA04's mention-boundary improvement did not produce complete roots; exact roots were 0/160 for every seed. The record-confidence head is not calibrated for full-record correctness: record Brier scores were 0.74–0.80 and ECE 0.84–0.88.

## Where the computation breaks

Source inspection traces deterministic span construction, admission and caps; pairwise identity decisions and union-find; ordered node-combination candidates; predicate thresholding and record caps; independent per-slot role argmax; independent record-field heads; attribution pointer; top-count evidence ranking; and final assembly. Mention confidence and entity-type output are not consumed in the current record decoder. Tuple role slots depend on node order, and no global constraint requires distinct participant roles.

Native reproduction matched all six locked P2/IA04 predictions exactly on the 64-document, 16-root continuity subset. Scorer controls passed: all-gold inputs yielded exact documents 64/64, identity renaming and no-op controls were invariant, and deliberate merge/split/role/evidence perturbations changed the expected metrics.

On all 640 DEV documents, gold boundaries (D1) produced perfect boundaries but left learned type accuracy at 94.6–95.0%; gold types (D2) did not change semantic-record payloads on any of the 1,920 D1/D2 document-seed pairs. D1/D2 complete-record F1 remained 0.039–0.065, with up to 4,323 false emissions. Gold resolved identity (D3/D3U) raised directed F1 to 0.638–0.709, event F1 to 0.697–0.761, and record F1 to 0.082–0.180, yet still emitted 821–966 false records per seed and reached only 21–59 exact documents of 640. Correct identity/addressing is the primary broad developmental lever; it is not sufficient by itself.

The common-input comparison then held upstream inputs fixed: P2 and IA04 V2 had bit-identical shared parent tensors and exact mention representations, entity-node representations/order, downstream module-output traces, and assembled records on 64/64 documents. This localizes their native differences to the mention-selection interface on this panel, not their downstream record machinery.

On the smaller continuity panel, D4 supplied unordered record anchors for 116/120 gold records; 43 anchors were below the native predicate threshold and four unresolved cases were unmappable. D5 gold roles made role accuracy 256/256, but complete-record F1 was 0.140 with 119 false emissions. D6 variants inherited D4+D5, so their record changes cannot be attributed to the single field alone. Gold evidence on that cumulative base yielded 55 correct records, 82 false emissions, 65 misses, and 15/64 exact documents.

The conditional evidence-ranking probe enumerated 184,769 candidates and contained an accepted alternative for all 116/116 anchorable records. The native top-count set was acceptable for only 41/116; an accepted alternative was in the top-1 for 42/116 and top-10 for 93/116. This indicates ranking/association difficulty under supplied anchors, not missing evidence candidates in that probe.

## Mechanisms, negatives, and architecture alternatives

- **Recovered:** IA04 V2's boundary verifier improved the retained perception candidate relative to P2 in its prior three-seed development comparison; native IA05 confirms exact parity and better mention F1 on two/three seeds, with higher relation/event F1 but still tiny complete-record recovery.
- **Identity lever:** Gold partitioning caused the largest full-DEV oracle change. This is a diagnostic upper bound, not evidence the native system can acquire the partition.
- **Type non-consumption:** Gold types did not change the existing record output. If type should condition predicates in future, that would be a new computational mechanism, not a threshold repair.
- **Evidence opportunity:** Candidate coverage is strong when record anchors are supplied; learned rank/association is weak. Keep this separate from native record selection.
- **Negative:** Symmetric/reciprocal native relations stayed at zero; strict counterfactual-root completeness stayed near zero; full gold upstream still did not remove false emissions.
- **Assembly:** Complete valid inputs assembled correctly on the instrument control. No deterministic assembly defect was found.

## Route and qualification

Prioritize a focused identity/addressing comparison on root-disjoint TRAIN-side validation/calibration, holding mention candidates and downstream record weights fixed. Stratify by family and same-type competition; preserve merge/split and unresolved controls; score downstream records and false emissions. Do not train on DEV targets. Follow with a small evidence ranker only after record anchors and instance association are stabilized. The current data do not justify a new encoder forward, backbone change, or using the remaining 500 updates without a new scoped decision.

The proposed versioned candidate interface is in `IA05-SEMANTIC-PERCEPTION-CANDIDATE-INTERFACE-V01.json`; it keeps occurrence IDs and UTF-8 offsets distinct from entity identities, separates raw existence and conditional-type scores, records admission policy, and retains competing boundary/link hypotheses. Scores are explicitly not probabilities unless calibrated.

All results are developmental on previously inspected DEV. QUAL/protected evaluation, training, new encoder forwards, promotion, and production are out of scope. A proposed metadata-only evidence registration is being completed through the authorized Worker route under run key `research:run:kestrel-phase-i-perception-slope-v01:ia05-semantic-computational-anatomy-closeout-20261203:a001`; registration does not verify, promote, or authorize these results.
