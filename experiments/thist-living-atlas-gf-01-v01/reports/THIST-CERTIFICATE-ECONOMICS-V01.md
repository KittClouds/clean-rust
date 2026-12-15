# THIST-CERTIFICATE-ECONOMICS-V01

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer, exploratory.

## 1. The break-even condition

A certified reduced-rank search costs:

- projection of the query (r·d per chart, trivial), plus
- one r-dimensional dot for every row of every opened chart, plus
- one exact 768-dimensional dot for every row whose upper bound reaches τ.

It beats an f32 scan only if the refined fraction f satisfies roughly f + r/768 + overhead < 1. It beats First Breath refined32 (2.0 ms FOX, which scans 397-byte codes and refines 32 per generation) only if f stays below about 5%.

## 2. What was measured

| FOX selection TQ | Rank 32 | Rank 96 | Rank 192 |
|---|---:|---:|---:|
| Refined fraction, global PCA (B2 cert) | 1.000 | 0.9999 | 0.976 |
| Refined fraction, 4 charts (B7) | 1.000 | 0.9998 | 0.963 |
| Refined fraction, 8 charts (B7) | 1.000 | 0.9998 | 0.950 |
| Refined fraction, shared+chart (B8 m08) | 1.000 | 0.9999 | 0.964 |
| Charts opened | 1.0 | 1.0 | 1.0 |
| p50 ms (B2 / B7 m08) | 11.5 / 12.9 | 12.3 / 14.0 | 13.5 / 15.6 |

Held-out DQ (document-as-query, the most favourable family) reached the lowest refined fraction: LIB 0.90 at r32. That is still nowhere near break-even.

## 3. Why (from the decision-margin atlas)

The bound is about 30× the true error (consistent across all 72 audited selection configs, p50 24.5–32.8). The true error is already about 5–9× the rank-10 margin. So the bound would need to be about 150× tighter before it could exclude rows near the boundary. The rows that matter are not the ones near the boundary: with a bound of 0.2–0.5 and scores spanning 0.24–0.54 (random-pair cosine p05–p95), almost every row's upper bound clears τ.

Sources of looseness:

1. **Cauchy–Schwarz on the residual term.** q⊥ᵀr is bounded by ‖q⊥‖‖r‖, but its realised value is about 30× smaller because the query's residual and the row's residual are nearly orthogonal in 768−r dimensions.
2. **Residual norms stay large.** Median ‖r‖ is 0.42 at r96 and 0.31 at r192 for FOX, matching the 30%/16% residual energy of the spectrum.
3. **Charts do not separate.** Every chart's envelope H exceeded τ, because chart radii (row spread around the centre) are as large as the score range.

## 4. Could it be rescued? (no new run: reasoning only, labelled as such)

- **Probabilistic bounds** (for example, assuming random residual directions) would recover the ≈30× factor but would no longer be certificates. That is out of scope for a *certified* atlas.
- **Rank ≥ 384** brings FOX residual energy to about 5%. The bound would still be roughly 0.07–0.1, against a 0.002 margin, while the r=384 coordinates alone cost half an f32 scan.
- **Tighter per-row information** (storing several residual projections) adds bytes per row comparable to First Breath's whole 397 B code.

## Disposition

**Certified Residual Atlas: mathematically valid but practically unfavorable** within measured scope. There were zero violations in 97.4 million audited pairs, and it is never cheaper than exact.
