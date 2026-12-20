# IA03 Native Pipeline Reintegration Report

**Status:** developmental and repeated DEV exposure; no qualification claim.  
The nine committed runs contain native full-pipeline predictions scored with the unchanged R13 v04 scorer. No gold-upstream inputs were used. P0's three predictions exactly reproduce the historical IA01 locks. All scored documents were structurally valid, but semantic completeness remained weak.

| Candidate | Exact typed span F1 | Existence AP | Gold-boundary type accuracy | Top-10 candidate coverage | Local boundary rank 1 | Coreference B³ F1 | Directed relation F1 | Event F1 | Complete-record F1 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| P0 incumbent | 0.5650 (0.5508–0.5752) | 0.6313 (0.6038–0.6683) | 0.9421 (0.9409–0.9436) | 0.7570 (0.7329–0.7862) | 0.9288 (0.9251–0.9315) | 0.8624 (0.8509–0.8762) | 0.0349 (0.0203–0.0518) | 0.0200 (0.0115–0.0294) | 0.0040 (0.0033–0.0049) |
| P1 weighted marginal | 0.5618 (0.5470–0.5899) | 0.6225 (0.5966–0.6641) | 0.9400 (0.9395–0.9403) | 0.7478 (0.7334–0.7735) | 0.9228 (0.9166–0.9285) | 0.8573 (0.8429–0.8697) | 0.0207 (0.0137–0.0257) | 0.0136 (0.0030–0.0240) | 0.0028 (0.0009–0.0063) |
| P2 factorized | 0.5643 (0.5341–0.6057) | 0.6566 (0.6358–0.6869) | 0.9477 (0.9459–0.9500) | 0.7646 (0.7406–0.7936) | 0.9351 (0.9265–0.9412) | 0.8688 (0.8498–0.9065) | 0.0512 (0.0345–0.0756) | 0.0066 (0.0000–0.0142) | 0.0024 (0.0000–0.0037) |

## Preservation, errors and limits

- P0 exact full-document records: 3/1,920 repeated seed-document evaluations; strict four-document counterfactual roots: 0/160 per seed.
- P1 exact full-document records: 3/1,920; strict roots: 0/160 per seed.
- P2 exact full-document records: 3/1,920; strict roots: 0/160 per seed.
- False merges averaged approximately 68.7 per P0 run, 128 per P1 run, and 24 per P2 run. This is a major downstream identity-risk difference even though P2 does not improve complete records.
- The perception change does not isolate a causal downstream regression: P1/P2 also alter which mention candidates survive, so relation/event candidate availability and decoder distributions change together.
- Gold-upstream scoring remains paused. Therefore this report cannot separate upstream mention loss from downstream relation/event decoding limits.
- DEV was opened after all prediction hashes were committed and remains developmental. No threshold or architecture was selected on DEV.

## Interpretation

The factorized P2 head is useful where lower false-merge burden and stronger existence ranking matter, while P0 remains the continuity baseline. None currently qualifies as a callable semantic extractor: relation/event recovery, complete-record exactness and strict counterfactual completion are insufficient. The next bounded development route is IA04 Route A, a local boundary verifier over P2's cached span representation and label-blind competing-boundary score features. This is motivated by high local ranking with incomplete global shortlist coverage; it is not evidence that ranking alone causes the misses.
