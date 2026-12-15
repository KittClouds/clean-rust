# IA04 Route Selection

**Route selected:** A — local boundary verification/reranking.  
**Status:** frozen developmental intervention; no independent qualification claim.  
**Decision basis:** IA02 candidate-ranking atlas and the completed IA03 native DEV comparison.

## Evidence prompting the route

- IA02 enumerated all 360 gold mentions in its 64-document anatomy panel. Gold candidate enumeration coverage was 360/360. Conditional type accuracy at the exact gold boundary was 337/360 (93.61%). The correct typed candidate ranked first within its declared local boundary neighborhood for 340/360 (94.44%), while top-10 full-menu coverage was 272/360 (75.56%) for the primary `S_LSE` score and 295/360 (81.94%) for the correct-type margin.
- IA03 reproduced the broad gap on 640-document DEV: local-boundary rank-1 averaged 0.9228–0.9351 and top-10 coverage 0.7478–0.7646 across P0/P1/P2, but exact typed-span F1 remained about 0.56. The factorized P2 head modestly improved existence AP and local rank, without improving mean exact typed-span F1 over P0.
- This supports testing an additional candidate-level verifier. It does not establish that boundary ranking is the sole cause of misses; the global admission rule, candidate competition, and downstream pipeline may also contribute.

## Alternatives not selected

- Route B is not first because exact-gold-boundary type accuracy and local candidate ranking are comparatively strong; this does not prove all frozen representations are adequate.
- Route C remains a major system limitation, but IA03 did not isolate a downstream-only regression from changes in which mentions were admitted. Relation, event, and complete-record results remain poor and gold-upstream diagnostics are paused.
- No new encoder features are authorized in this route. Reuse the verified final-layer cache only.

## Bounded next comparison

Train a small boundary verifier on the already cached P2 span representation and its own label-blind score contrasts against same-start and same-end alternatives. Keep the matched P2 model, candidate-generation rule, downstream heads, and native decoder fixed. Compare each verifier seed only to its same-seed P2 parent. Use a fixed zero-logit admission rule, no DEV threshold search, and 600 optimizer updates per seed. This intervention is selected for diagnosis and development, not promotion.
