# IA02 Development Report — Anatomy of Discrimination

**Status:** Completed developmental analysis; no model fitting or encoder forwards.  
**Scope:** Historical IA01 locks plus one saved Phase 0 K2 score grid.  
**Qualification:** None; DEV results are developmental and the Phase 0 panel is small.

## Evidence and replay

The analysis is frozen by `IA02_ANALYSIS_CONTRACT_V01.json` (SHA-256 `0da315a22bc076ed3b3a9ffad1502ed35b0321386c970e177e871c99484d88c6`). The v03 receipt verifies the IA01 metrics artifact and all six prediction files against their committed hashes; all six recomputed exact typed-span confusion matrices match the locked scorer. The saved Phase 0 decoder was reproduced exactly on 64/64 documents. No new encoder forward, head fit, or DEV threshold selection occurred.

## IA01 error anatomy

The reused DEV panel has 640 documents and 160 source roots, 80 documents in each B1–B8 family. B6 has 75 distinct text hashes; B1's TRAIN fit support is especially small (12 fit documents across 6 connected components). These limits constrain family-level interpretation.

Across three paired seeds, uniform sampling averaged exact-boundary F1 **0.5733** and exact typed-span F1 **0.5650** (precision **0.7345**, recall **0.4594**). The overlap-named curriculum averaged exact-boundary F1 **0.5628** and exact typed-span F1 **0.5531** (precision **0.7161**, recall **0.4506**). The paired exact-typed change was −0.0119, with the previously registered root-cluster 95% interval [−0.0175, −0.0067]. Conditional type accuracy at an exactly recovered boundary was high (uniform 0.9854 mean; overlap 0.9827 mean), but is conditional on boundary recovery and does not describe all gold mentions. Only 36–43 of 160 nested gold mentions per seed were recovered with exact type (22.5–26.9%).

The most consequential missing component is attribution for generated-but-unemitted gold spans: about 1,700 such misses per run cannot be separated into existence rejection, ranking, deduplication, or other postprocessing because IA01 retained final predictions rather than per-candidate scores. Truncation, expansion, and partial-overlap tags can co-occur, so they are not a mutually exclusive partition. Candidate enumeration itself covered all audited gold spans in the DEV index; the analysis found no candidate-generation omissions there and the entity cap activated in zero documents.

Family means across the three seeds show the strongest typed-span weakness in B4 (uniform 0.171, overlap 0.137), with lower performance also in B1, B7, and B8. B1 is underpowered by its small training component count; these descriptive means are not independent qualification estimates.

## Candidate-ranking atlas and existence scores

On the separate saved Phase 0 K2 seed-101 panel (64 documents, 16 roots, 360 gold mentions, 48,964 non-gold spans), the stored inventory enumerated all 360 gold spans. At exact gold boundaries, the positive-type argmax was correct for 337/360 (93.6%). The native decoder replay matched 64/64 locked outputs.

The frozen max-positive-minus-NONE score had average precision 0.680; log-sum-exp positive evidence had AP 0.675. Gold spans ranked first in 340/360 (94.4%) local boundary neighborhoods (start and end each within one token), with median and 90th-percentile local rank both 1. Across the full document menu, max-margin ranked 62/360 (17.2%) first, 156/360 in the top 3, 204/360 in the top 5, and 275/360 in the top 10. At a diagnostic budget of one non-gold admission per document (64 total), it recovered 190/360 gold spans; at four per document (256 total), 251/360. These are score-based diagnostic operating points, not deployable calibration. The gap between local and full-menu ranks supports investigating existence discrimination and candidate competition before concluding that the boundary features themselves are uniformly weak.

## What the sampler actually taught

The exposure reconstruction contract is `IA02_EXPOSURE_RECONSTRUCTION_CONTRACT_V01.json` (SHA-256 `c7fd4024eea226d45d857d7041e8838388c291d418d72ada81a402caff47a323`). It replays the committed sampler, fit pack, order, and receipts; it does not reconstruct losses or gradients. Each fit run presented 1,957 documents 4,800 times and approximately 610,000 negative spans. Uniform selected 580,446–580,984 any-overlap negatives (about 95.2%); the overlap arm selected 478,290–479,230 (about 78.4–78.6%) and filled much of the quota with disjoint negatives. The implemented “hard” class means any interval overlap, including contained, containing, and crossing spans. Thus this tested recipe capped overlap exposure relative to uniform; it did not increase it. The average negative-set Jaccard between arms was about 0.737, and 1,771–1,789 of 1,957 documents changed negative sets by seed. This supports a precise exposure description but does not establish that exposure change caused the accuracy decline.

## Development disposition

Retain the uniform-trained K2 observer as the incumbent and retire the exact tested overlap-sampling recipe as an aggregate improvement candidate under these conditions. The evidence points to two distinct IA03 opportunities: make existence a separately weighted decision while preserving conditional typing, and compare a genuinely factorized existence/type readout at matched parameter count. A boundary verifier is not yet selected: the Phase 0 local-ranking signal is promising, but the IA01 final-output locks do not provide per-candidate ranks needed to diagnose its full-population value. IA03 should therefore first test the existence/type factorization with unchanged candidate inventory, sampler, frozen feature cache, downstream heads, and fixed baseline budget.

All metrics remain developmental. There was no fresh independent validation, human gold adjudication, threshold fitting, protected-data contact, or operational promotion.
