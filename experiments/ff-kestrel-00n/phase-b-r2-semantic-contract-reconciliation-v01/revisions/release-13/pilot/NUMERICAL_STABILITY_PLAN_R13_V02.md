# R13 Numerical Stability Diagnostic v2

**Run:** `FF-KESTREL-00N-R13-DEV-PILOT-20261129-06`  
**Status:** Frozen before V06 candidate training and primary scoring; the V05 engineering failure is recorded separately  
**Purpose:** Measure repeatability of the primary singleton readout and whether batch-shape changes in frozen encoder features alter extraction decisions.  
**Scope:** Developmental diagnostic only; it cannot change primary predictions, training, thresholds, or qualification status.

## Fixed sample and execution

Read only the 640 DEV English inputs and their already-frozen tokenizer index. Select 16 document IDs by ascending SHA-256 of the UTF-8 string `R13-BATCH-DRIFT-v1:` concatenated with the opaque document ID. Do not read family IDs, target labels, or renderer metadata for selection. Partition the selected IDs in that fixed order into two batches of eight.

For each K1 random, K2 pretrained, and K3 layer-mix checkpoint at seeds 101, 202, and 303:

1. Recompute each selected packet singly, unpadded, under the frozen lane encoder; compare its token states against its primary singleton feature cache.
2. Recompute the same eight packets in one right-padded batch, with `attention_mask` zero on padding and the tokenizer EOS token used only as the pad value. Compare valid token outputs against the singleton cache at every saved layer.
3. Apply the unchanged frozen checkpoint to singleton and batched states with the same decoding code and frozen thresholds. Compare canonicalized semantic outputs after removing record/mention IDs and confidence fields. Report changed documents and first differing output category. This is a batch-shape diagnostic; only singleton outputs remain primary.
4. Apply each frozen head twice to the same cached singleton states for the same 16 documents. Require exact repeat equality of serialized prediction outputs, including scores/confidences, under the deterministic runtime.

The diagnostic reports raw feature maximum/mean absolute drift, end-to-end categorical decision change counts, exact-repeat pass counts, model forward time, and peak VRAM. No gold label is read and no result is used to tune any candidate.

K0 lexical features are batch-independent by construction; report exact repeat equality over the same input sample and classify encoder batch drift as not applicable. The K0 prior has no learned scorer and is not included.

## Stop rule

Any hash mismatch, wrong sample membership, missing primary prediction lock, non-finite output, or diagnostic attempt to read DEV targets stops this diagnostic. Preserve the failed receipt. Do not alter the sample, padding method, batch size, architecture, or primary outputs after observing results.


V06 retains the same 16 input-only sample rule, batch size, comparisons, decision decoder, and no-tuning boundary. One TRAIN packet and the Phase A reference probe were forwarded during the failed V05 implementation attempt; V06 numerical outputs are interpreted under that exposure history.
