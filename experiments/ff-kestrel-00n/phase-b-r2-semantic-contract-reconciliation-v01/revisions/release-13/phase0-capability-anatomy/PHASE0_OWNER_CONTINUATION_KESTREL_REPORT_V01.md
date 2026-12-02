# KESTREL Phase 0 continuation: scorer acceptance, singleton reporting, negative controls, mention-decision audit (V01)

Status: developmental discovery, AI-only, single operator. DEV only. No training, no threshold deployed, no protected or QUAL access, no production integration.

## 1. Scorer v04 accepted as the corrected developmental measurement (owner decision)

- v04 (`score_r13_v04_phase0.py`) is the accepted developmental scorer. v03 and every original lock and receipt are preserved unchanged.
- Singleton reporting now has two separate numbers (`scorer_v04_singleton_and_controls_phase0.py`, receipt `SCORER_V04_SINGLETON_AND_NEGATIVE_CONTROLS_PHASE0_R13_V01.json`):
  - **Conditional singleton correctness** = correct / gold singletons whose span is matched and resolved in both gold and prediction.
  - **Overall singleton recovery** = correct / all gold singletons (unmatched counted as misses).

| Lock | Conditional | Overall recovery (of 1,420) |
|---|---|---|
| K2 seed 101 | 697 / 736 = 0.947 | 697 = 0.491 |
| K2 seed 202 | 732 / 766 = 0.956 | 732 = 0.515 |
| K2 seed 303 | 681 / 762 = 0.894 | 681 = 0.480 |
| K3 seed 101 | 636 / 755 = 0.842 | 636 = 0.448 |
| K3 seed 202 | 691 / 843 = 0.820 | 691 = 0.487 |
| K3 seed 303 | 683 / 798 = 0.856 | 683 = 0.481 |
| K1 (random, all seeds) | 1.0 on 30, 1, 25 | 0.021, 0.001, 0.018 |
| K0_LEX seed 202 / 303 | 0.569 / 0.683 | 0.029 / 0.029 |

K1's conditional value of 1.0 comes from a tiny matched set and reflects the matched-only denominator, not recovery. Report overall recovery as the headline singleton figure.

### Negative controls (routine, run on DEV gold; scorer behaviour only)

| Control | Applicable docs | Expected | Result |
|---|---|---|---|
| Oracle (gold as prediction) | 640 | perfect | 640 complete, all metrics 1.0 |
| Identity-only rename (consistent across the whole document) | 640 | identical to oracle | **identical** |
| Incorrect merge (cluster B folded into cluster A) | 640 | false merges up, partition exactness down | false merges 2,060; complete documents 0; **as expected** |
| Incorrect split (last mention moved to a new cluster) | 480 | coref recall down, no false merges | coref recall 0.545; false merges 0; **as expected** |
| Unmatched extra mention (non-gold span added) | 640 | boundary precision down, recall unchanged | boundary precision 0.850; recall unchanged; **as expected** |

All four controls behave as expected. The first control caught a bug in my own rename helper (it renamed mentions but not record participants); the helper is fixed and the result above uses the fixed version.

## 2. K2 seed-101 mention-decision audit (owner directive)

Same 16-root, 64-document subset, cached features, no training, no threshold deployed.

- **Parity:** the kept mention list equals `predict_r13.predict_mentions` and the locked native K2 seed-101 mentions for every document (128 checks, 0 failures). Entity cap activated in 0 documents.
- **Instrumentation:** all 48,964 non-gold candidate spans and all 360 gold spans were recorded with their 13-class logits (`candidate_span_logits.npz`, hash in the receipt), argmax class, margin over the non-entity class, and best entity class.

### Gold mention outcomes (360 gold mentions)

| Status | Count |
|---|---|
| Recovered (correct type, kept) | 180 |
| Missed by the non-entity decision | 180 |
| Type-confused, suppressed by dedup or cap, empty, or not enumerated | 0 |

Missed gold spans: 157 of 180 have a correct-type best entity class, so they are one decision away from recovery. The margin distribution explains why:

- Gold best-entity margin: median 0.01, 10th percentile −5.4, 90th percentile 4.6.
- Missed gold margin: median −3.0, 90th percentile −0.7.
- Non-gold candidates: median −17.5 (48,964 spans).

Downstream suppression does not affect gold in this subset. Dedup and cap remove no gold mention. The kept mentions are the non-entity decision's output plus identity, and identity only affects clustering.

By family, the missed-to-recovered split is: B5 44 missed / 20 recovered; B1 21 / 11; B2 27 / 25; B3 23 / 37; B4 15 / 1; B6 6 / 18; B7 24 / 24; B8 20 / 44.

### Threshold analysis (analysis only, not deployed)

Predict an entity when the best-entity margin exceeds τ, keeping the gold type.

| τ | Gold recovered (of 360) | Non-gold candidates passing (of 48,964) |
|---|---|---|
| −2.0 | 232 | 183 |
| −1.0 | 203 | 99 |
| −0.5 | 190 | 72 |
| 0.0 (current argmax) | 180 | 45 |
| 0.5 | 165 | 39 |
| 1.0 | 147 | 27 |
| 2.0 | 122 | 15 |

Lowering the threshold recovers gold, but each step also admits many more non-gold candidates. From τ = 0 to −1.0, gold recovered rises by 23 and non-gold candidates rise by 54, so the trade-off is poor. The non-entity boundary is not a free lever. Any threshold change needs a frozen rule and a separate pre-registered evaluation, which this phase does not authorise.

### What this says about the mention bottleneck

- Candidate exposure is complete, so the 180 misses are decision losses, not missing candidates.
- The misses are concentrated near the boundary (median −3.0, but a long tail near zero), and non-gold candidates are overwhelmingly far below it.
- The decision separates gold from non-gold poorly near the boundary, so a threshold cannot repair the mention stage without admitting many false mentions.

## 3. Limits

- One checkpoint (K2 seed 101), 16 roots, 360 gold mentions.
- The non-gold controls include overlapping partial spans, which are the hard negatives. They are not a random sample of the document.
- The threshold table is measurement, not a recommendation.

## 4. Receipts

- `receipts/SCORER_V04_SINGLETON_AND_NEGATIVE_CONTROLS_PHASE0_R13_V01.json`
- `receipts/K2_SEED101_MENTION_DECISION_AUDIT_PHASE0_R13_V01.json`
- `diagnostics/K2_PRETRAINED_seed101_mention_audit/` (logits, gold rows, control rows, hashes in the receipt)
