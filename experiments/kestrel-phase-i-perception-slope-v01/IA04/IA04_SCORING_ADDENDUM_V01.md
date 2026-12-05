# IA04 Scoring Addendum V01

**Status:** frozen before IA04 DEV inference.  
**Parent contract:** `IA04_BOUNDARY_VERIFIER_CONTRACT_V02.json`.  
**Use:** developmental repeated measurement on the already inspected IA03 DEV population.

## Candidate score vector

Each all-span row contains, in order, the verifier logit, frozen P2 existence logit, and seven frozen P2 conditional-type logits. The verifier action threshold is fixed at zero. The predicted type is the frozen P2 conditional argmax. No label, family ID, source map, or graph-derived feature is used during inference.

## Candidate-level metrics

- A candidate is existence-positive when its whitespace-trimmed UTF-8 byte boundaries exactly match any gold mention boundary. It is exact-typed-positive when the same candidate also has the gold entity type.
- Micro existence average precision ranks every candidate from all 640 documents by verifier logit, descending, with stable original candidate order for ties.
- Threshold-zero candidate precision, recall, and F1 use verifier logit `>= 0` and the frozen conditional-type argmax. These scores precede deduplication, the 20-mention cap, and the native decoder.
- Top-1 and top-10 candidate coverage are per-document: a gold boundary is covered when any exact-boundary candidate appears among that document's top K candidates by verifier logit. Denominator is all gold mentions.
- Local boundary rank 1 passes when the gold candidate outranks every other candidate sharing its start **or** its end. Ties use ascending start, then ascending end.
- Conditional type accuracy is measured only at exact gold boundaries that were enumerated.

## Native pipeline metrics

The unchanged R13 v04 scorer measures end-to-end document predictions, per-family metrics and strict four-variant counterfactual-root exactness. Predictions for all three seeds must be committed and hash-verified before any DEV targets are read by either scorer.

## Interpretation boundary

All IA04 DEV results are repeated developmental observations because the same DEV set was inspected in IA03. They cannot be called independent qualification, and they do not authorize promotion. No score threshold is tuned after observing DEV.
