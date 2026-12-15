# I-A01 — Mention Decision: Structured Hard-Negative Sampling

**Status:** Prospective developmental comparison; split and TRAIN pack prepared; no model contact yet.  
**Campaign:** `kestrel-phase-i-perception-slope-v01`  
**Lane:** I-A (entity existence discrimination) + I-B (sampling/curriculum).  
**Parent evidence:** FF-KESTREL-00N Phase 0, accepted R13 scorer v04.  
**Authorization boundary:** TRAIN/DEV only; frozen encoder; no QUAL or protected contact.

## Question and rationale

Can the existing K2 span feature surface make better exact mention/type decisions if a fixed portion of its 128 sampled non-entity candidates is drawn from partial-overlap spans, rather than drawing all negatives uniformly? The treatment is motivated by the Phase 0 mention-decision audit: on 16 roots/64 DEV documents, 180/360 gold mentions were selected; the missed-gold margin median was -3.0 versus -17.5 for 48,964 non-gold candidates. Lowering the global decision boundary from 0 to -1 recovered 23 gold mentions but also admitted 54 additional negatives. This supports testing candidate teaching, not deploying a new threshold.

## Matched arms

1. **Uniform control:** exact R13 v06 K2 training implementation and frozen final-layer features; retain all positive spans and sample 128 non-gold spans by the existing stable SHA-256 rank.
2. **Overlap curriculum:** retain all positive spans and sample exactly 128 non-gold spans: up to 64 candidates whose token intervals overlap at least one gold mention but are not identical, selected by the existing stable SHA-256 rank; fill the remaining quota from non-overlapping negatives by that same rank. If the overlap pool has fewer than 64 candidates, fill the deficit from the non-overlap pool. No model-score mining or DEV labels are used.

The negative count and mention loss remain unchanged. Every other head, objective, negative sampler, optimizer, learning rate, batch size, training component, seed, and update count is identical between arms. Both arms use the same connected-component-disjoint TRAIN fit split and three paired seeds (101, 202, 303), 600 updates per seed. Total budget is six 600-update fits (six baseline-fit equivalents). Encoder parameters and feature representations remain frozen.

## Data boundary

The V04 partitioner reads TRAIN/DEV input text and source-map metadata only. It keeps every connected `source_roots` component and exact duplicate-text group together; the connected component, not the number of root IDs within a composite document, is the assignment unit. V04 has 706 components: 494 fit, 106 calibration, and 106 validation. B1 has only six components total (four fit, one calibration, one validation), covering 18 documents; B1-specific results are descriptive and do not support a stable family-level generalization claim. B2–B8 each have 100 components (70/15/15). TRAIN fit targets alone enter the optimizer. TRAIN calibration and validation targets are evaluated only after checkpoint commitment. Historical DEV targets are not read by the training process; they are opened only after both arms' checkpoints and TRAIN-side predictions are hash-locked. DEV results are developmental exposure, not independent qualification.

The R13 source catalog records a small B1 unique-text population and repeated B6 realizations. IA01 will report component and document counts by family. If B1 remains supported by only a few connected components, B1-specific results are descriptive and cannot support a family-level generalization claim.

## Measurements

Report exact span-and-type precision/recall/F1 at the frozen categorical argmax, by B1–B8 and seed; nested-mention F1; candidate-level calibration and margin distributions; false positive structures; complete predicted-extraction metrics under the accepted v04 scorer; per-field extraction measures; training time, peak VRAM/RAM, and inference latency. Compare the 3-seed distributions, not only pooled predictions. For the paired DEV effect, use 5,000 cluster-bootstrap draws of counterfactual roots (seed `20261202`), retaining each sampled root's four variants and averaging the paired arm difference across the three matching model seeds. Gold-upstream scores, if later run, stay diagnostic and separate; they are not in this first experiment.

## Interpretation and stop conditions

This is an iterative developmental comparison, not qualification. Preserve any improvement and any regression as separate candidates. Do not use a threshold chosen on DEV. Do not claim causal improvement if the matched root partition, source hashes, cache identity, seed pairing, 600-update budget, or prediction-lock checks fail. Stop before fitting if the frozen feature cache does not match its receipt, the reference contract differs, the working feature shape or score implementation fails parity, or GPU execution cannot be serialized safely. No backbone adaptation, production integration, protected evaluation, or automatic next phase follows from this result.
