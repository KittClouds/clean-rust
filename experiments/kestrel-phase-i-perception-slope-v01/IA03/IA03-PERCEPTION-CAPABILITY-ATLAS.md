# IA03 Perception Capability Atlas

**Status:** developmental DEV measurement; not qualification.  
**Population:** 640 documents, 160 roots, 8 families, repeated for three seeds per candidate.  
**Training:** frozen cached final-layer features; no encoder forward and no backbone update.  
**Gold-upstream diagnostics:** not run; native end-to-end predictions are reported below.

## Candidate comparison

Values are mean (minimum–maximum) across the three trained seeds. Candidate metrics and downstream metrics are kept separate.

| Candidate | Exact typed span F1 | Existence AP | Gold-boundary type accuracy | Top-10 candidate coverage | Local boundary rank 1 | Coreference B³ F1 | Directed relation F1 | Event F1 | Complete-record F1 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| P0 incumbent | 0.5650 (0.5508–0.5752) | 0.6313 (0.6038–0.6683) | 0.9421 (0.9409–0.9436) | 0.7570 (0.7329–0.7862) | 0.9288 (0.9251–0.9315) | 0.8624 (0.8509–0.8762) | 0.0349 (0.0203–0.0518) | 0.0200 (0.0115–0.0294) | 0.0040 (0.0033–0.0049) |
| P1 weighted marginal | 0.5618 (0.5470–0.5899) | 0.6225 (0.5966–0.6641) | 0.9400 (0.9395–0.9403) | 0.7478 (0.7334–0.7735) | 0.9228 (0.9166–0.9285) | 0.8573 (0.8429–0.8697) | 0.0207 (0.0137–0.0257) | 0.0136 (0.0030–0.0240) | 0.0028 (0.0009–0.0063) |
| P2 factorized | 0.5643 (0.5341–0.6057) | 0.6566 (0.6358–0.6869) | 0.9477 (0.9459–0.9500) | 0.7646 (0.7406–0.7936) | 0.9351 (0.9265–0.9412) | 0.8688 (0.8498–0.9065) | 0.0512 (0.0345–0.0756) | 0.0066 (0.0000–0.0142) | 0.0024 (0.0000–0.0037) |

## Per-family view

Family cells are seed means over the same 80 DEV documents per family. Seed repetitions do not increase the independent family count.

| Family | P0 mention F1 | P1 mention F1 | P2 mention F1 | P0 directed F1 | P1 directed F1 | P2 directed F1 |
|---|---:|---:|---:|---:|---:|---:|
| B1 | 0.413 | 0.427 | 0.416 | 0.000 | 0.003 | 0.002 |
| B2 | 0.552 | 0.556 | 0.566 | 0.012 | 0.003 | 0.000 |
| B3 | 0.746 | 0.743 | 0.752 | 0.000 | 0.000 | 0.000 |
| B4 | 0.171 | 0.182 | 0.212 | 0.008 | 0.000 | 0.016 |
| B5 | 0.505 | 0.497 | 0.479 | 0.000 | 0.000 | 0.000 |
| B6 | 0.663 | 0.644 | 0.623 | 0.000 | 0.000 | 0.000 |
| B7 | 0.508 | 0.534 | 0.525 | 0.000 | 0.000 | 0.000 |
| B8 | 0.606 | 0.577 | 0.586 | 0.090 | 0.064 | 0.152 |

## Capability and failure interpretation

- **Mention discovery and typing:** exact typed-span F1 stayed near 0.56 for all three candidates. P1 did not improve the incumbent mean. P2 raised mean existence AP to 0.6566 from 0.6313 and local boundary rank 1 to 0.9351 from 0.9288, while its exact typed-span F1 was 0.5643 versus P0 0.5650 and varied substantially by seed (0.5341–0.6057). This is a useful ranking signal, not a reliable overall extraction gain.
- **Candidate availability:** P2 top-10 gold coverage was 0.7646 (0.7406–0.7936). About one quarter of exact gold mentions were outside this shortlist on average. Nested-mention recall remained about 0.10–0.18.
- **Coreference:** B³ was high in aggregate (0.85–0.91 across candidates and seeds), but pairwise results and false-merge burden varied. It does not rescue complete-record extraction.
- **Relations and events:** directed relation F1 remained very low (P2 mean 0.0512, with several families at zero); symmetric and reciprocal relation F1 were zero in all scored runs. Event F1 was at most 0.0294 for P0 and 0.0142 for P2. Sparse conditional event-role or attribute accuracies have small denominators and are not general extraction evidence.
- **Polarity/modality, attribution and temporal state:** per-record conditional scores are descriptive only (for example, P2 polarity 138/200 and attribution-entity 28/200); the record population itself is sparse and badly selected. Unresolved-participant recall was zero across candidates.
- **Complete records:** complete-record F1 was below 0.0064 in every seed. Exact complete-document totals were P0 3/1,920, P1 3/1,920 and P2 3/1,920 repeated document-seed evaluations; no four-document counterfactual root was complete for any seed. These repeated rows are not independent trials.
- **Stability and cost:** each candidate used 1,609,082 trainable parameters. Cold native scoring of 640 documents took a median approximately 5.6 minutes per run (range 4.95–6.52 minutes) and peaked near 58 MB CUDA allocation. Host private-memory peaks were not instrumented as a formal metric. Three-seed intervals are descriptive, not population confidence intervals.

## Disposition

P0 remains the stable historical reference. P2 is retained as a Pareto alternative for existence ranking and local-boundary discrimination, not promoted as the overall winner. P1 is retained as a negative/contrastive architecture. No matched random-weight or from-scratch attribution comparison was run; no pretrained-substrate advantage is established. No layer-mixing P3 was run. The scoring artifacts and prediction locks are bound in `IA03-AGGREGATE-METRICS.json` and `IA03-CHECKPOINT-MANIFEST.json`.
