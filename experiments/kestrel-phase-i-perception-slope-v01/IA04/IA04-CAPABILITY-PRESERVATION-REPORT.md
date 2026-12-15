# IA04 Capability Preservation Report

**Disposition:** V1 is retained as a developmental candidate; no promotion.  
**Evaluation:** Same 640-document DEV population already inspected in IA03, with three matched seeds. These are repeated developmental observations, not independent qualification.

## Seed-matched native pipeline comparison

| Metric | P2 mean (seed range) | IA04 V1 mean (seed range) | Paired seed changes |
|---|---:|---:|---:|
| Exact typed mention F1 | 0.5643 (0.5341–0.6057) | 0.6053 (0.5970–0.6143) | +0.0087, +0.0439, +0.0704 |
| Coreference B³ F1 | 0.8688 | 0.8995 | +0.0032, +0.0416, +0.0538 |
| Coreference pairwise F1 | 0.8692 | 0.8623 | +0.0250, −0.0067, −0.0390 |
| Directed relation F1 | 0.0512 | 0.0843 | +0.0489, +0.0393, +0.0109 |
| Event F1 | 0.0066 | 0.0183 | +0.0079, +0.0046, +0.0228 |
| Complete-record F1 | 0.0024 | 0.0057 | +0.0025, +0.0029, +0.0045 |

Symmetric and reciprocal relation F1 remained zero in all three seeds. IA04 yielded 8 exact documents across 1,920 repeated seed-document evaluations (0, 6, 2 by seed), but **0/160 strict four-variant counterfactual roots** for every seed. P2 had 3 exact documents and also 0/160 strict roots. Complete-record extraction therefore remains far from reliable despite the paired improvement.

False-merge counts were 19, 24, and 16 for IA04 versus 38, 26, and 8 for P2. The mean fell slightly (19.7 versus 24.0), but seed 303 worsened; treat this as a mixed preservation result rather than a uniform coreference gain.

## Candidate-selection results

Under the same candidate-level definitions and matched all-span inventories, IA04 improved existence AP for every seed: P2 0.687/0.647/0.636 versus IA04 0.741/0.706/0.707. Top-10 gold boundary coverage rose from 0.794/0.760/0.741 to 0.834/0.807/0.791. The stricter same-start-or-same-end local rank-1 measure rose from 0.747/0.729/0.711 to 0.761/0.752/0.736. The zero-threshold typed-candidate F1 also rose from 0.624/0.571/0.554 to 0.635/0.616/0.626.

This shows the learned verifier improved candidate ranking/admission under the frozen local score interface. The metrics precede deduplication, the native 20-mention cap and downstream decoding; they do not establish a qualified end-to-end extractor.

## Per-family native outcomes

| Family | Mention F1 | Coreference B³ F1 | Directed relation F1 | Event F1 | Complete-record F1 |
|---|---:|---:|---:|---:|---:|
| B1 | 0.434 | 0.927 | 0.000 | 0.000 | 0.000 |
| B2 | 0.595 | 0.963 | 0.006 | 0.000 | 0.000 |
| B3 | 0.786 | 0.960 | 0.000 | 0.018 | 0.008 |
| B4 | 0.371 | 0.454 | 0.016 | 0.000 | 0.016 |
| B5 | 0.535 | 0.979 | 0.000 | 0.000 | 0.000 |
| B6 | 0.660 | 0.963 | 0.000 | 0.090 | 0.044 |
| B7 | 0.568 | 0.976 | 0.000 | 0.000 | 0.012 |
| B8 | 0.630 | 0.975 | 0.233 | 0.000 | 0.000 |

Relation gains are concentrated in B8 (mean directed F1 0.233, versus P2 0.152); most other families remain at or near zero. Event F1 is concentrated in B6 (0.090) with smaller B3 recovery (0.018). These are descriptive repeated-family results, not independent family generalization estimates.

Unresolved-mention F1 was about 0.77 in each seed, but exact unresolved candidate-set accuracy was only 4/50, 0/51, and 3/51. Unresolved participant recovery was 0/40, 0/40, and 1/40. Conditional record-attribute accuracies are based on sparse emitted records (roughly 96–102 cases per seed); attribution-entity accuracy was 22/102, 16/96, and 11/96, and polarity was 72/102, 67/96, and 66/96. High conditional scores for some fields must not be mistaken for broad semantic extraction.

All prediction documents were structurally valid. No oracle fallback, gold-upstream input, new encoder forward, or backbone update was used. Full seed results, family metrics, hashes and receipts are in `IA04-RESULTS-AND-COMPARISON-V01.json`.
