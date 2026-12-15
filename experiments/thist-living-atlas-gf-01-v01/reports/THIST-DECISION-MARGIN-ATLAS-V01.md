# THIST-DECISION-MARGIN-ATLAS-V01 (T01-C: decision anatomy)

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer, exploratory.

Source: `results/T01-ANATOMY-V01.json` (`decision_*` blocks), plus `results/T01-RESIDUAL-ERROR-HELDOUT-V01.json`. Exact f64 scores, all queries of each family.

## 1. How close are the decisions?

| | FOX TQ | LIB TQ | NB TQ |
|---|---:|---:|---:|
| Top-1 margin s₁−s₂, p10 / p50 / p90 | 0.0040 / 0.0231 / 0.0879 | 0.0245 / 0.149 / 0.258 | 0.060 / 0.170 / 0.263 |
| Rank-10 margin s₁₀−s₁₁, p10 / p50 / p90 | 0.00029 / 0.00195 / 0.0068 | 0.00025 / 0.00231 / 0.0089 | 0.00053 / 0.00326 / 0.0114 |
| Queries with rank-10 margin < 1e-3 | 31.6% | 29.8% | 18.8% |
| Queries with rank-10 margin < 1e-4 | 3.3% | 5.0% | 2.5% |
| Score of top-1 / rank-10 (p50) | 0.427 / 0.330 | 0.576 / 0.337 | 0.707 / 0.411 |

**The top-10 boundary is extremely flat.** The median gap between the 10th and 11th result is 0.002 in cosine, and almost a third of FOX queries have a gap below 0.001. Top-1 decisions on LIB/NB are well separated. FOX's are not.

## 2. Margin vs score error, the central quantitative finding

| FOX, held-out TQ | r=32 | r=96 | r=192 |
|---|---:|---:|---:|
| Global PCA true \|s−ŝ\| p50 | 0.0171 | 0.0108 | 0.0065 |
| Global PCA true \|s−ŝ\| RMS | 0.0273 | 0.0173 | 0.0105 |
| Optimal query-aware linear RMS (joint spectrum) | 0.0221 | 0.0114 | 0.0055 |
| Certificate bound p50 | 0.519 | 0.339 | 0.205 |
| Rank-10 margin p50 | 0.00195 | 0.00195 | 0.00195 |

**Ratios at r=96: the true error is about 6–9× the rank-10 margin, and the certificate bound is about 30× the true error (≈170× the margin).** A reduced-rank approximation therefore cannot preserve top-10 sets on this population, and a residual certificate cannot exclude rows. This one table explains the whole baseline frontier.

## 3. Where the boundary lives

Energy of the boundary contrast x₁₀ − x₁₁ outside the top-r document PCA subspace (FOX TQ, median fraction): r=8 0.843, r=32 0.624, r=96 0.370, r=192 0.207, r=384 0.071. The fraction of queries whose margin is lost by projection (|lost| > margin) is 0.948 at r=32, 0.938 at r=96 and 0.880 at r=192.

LIB and NB behave the same way: 0.688 and 0.686 at r=192. **The direction that separates rank 10 from rank 11 sits mostly outside the principal subspace, and the projected score loses the decision in most queries even at r=192.**

## 4. Known-item proxy under exact search (an upper bound for every compressed arm)

| | hit@1 | hit@10 | hit@100 | MRR@10 |
|---|---:|---:|---:|---:|
| FOX TQ | 0.360 | 0.733 | 0.932 | 0.483 |
| FOX TD | 0.238 | 0.558 | 0.831 | 0.332 |
| LIB TQ | 0.901 | 0.983 | 0.992 | 0.929 |
| LIB TD | 0.793 | 0.884 | 0.975 | 0.824 |
| NB TQ | 0.967 | 0.996 | 0.998 | 0.979 |
| NB TD | 0.959 | 0.998 | 1.000 | 0.974 |

The production query role beats the document role on FOX (hit@10 0.733 vs 0.558) and LIB (0.983 vs 0.884); NB is tied. That supports keeping the `EmbedQuery` path, a small result outside this GO's main question. On FOX, "known item" means any passage of the titled chapter, so every passage of that chapter counts as a hit (usually several). This proxy is exploratory and is not human relevance.

## 5. Implications

- Any approximate geometry must be judged on whether it preserves **decisions at margins around 1e-3**, not on reconstruction energy.
- Certificates built from row-norm residual bounds are 2 orders of magnitude too loose at these margins. Certifying with them needs either much tighter per-row residual information (rank ≥ 384) or a different bounding principle.
