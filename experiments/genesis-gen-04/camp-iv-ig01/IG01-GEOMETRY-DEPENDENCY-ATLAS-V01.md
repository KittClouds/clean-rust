# IG-01 Geometry Dependency Atlas V01

## Fixed-geometry facts

Under one unchanged logical corpus view, occurrence term-frequency can be aggregated from disjoint child regions if tokenization, namespace, term identity, multiplicity and boundary rules are compatible:

`tf(t, parent) = Σ tf(t, child)`.

That arithmetic does not transfer automatically to document frequency, normalized score, eligibility, proximity or source correspondence.

## Information that can change with geometry

| Quantity / rule | Geometry dependence | Reconstruction requirement |
|---|---|---|
| Term frequency | Additive only for disjoint compatible children; token boundary and channel rules must match. | Child counts plus exact region partition and tokenizer/channel mapping. |
| Document frequency | Non-additive: parent DF counts distinct parent regions with a term, not summed child DFs. | Child-to-parent map and term membership sufficient to deduplicate parent regions. |
| Local normalization/statistics | View-specific and may change with number/size of regions and corpus statistics. | Independently recompute using the target view’s exact population and score contract. |
| Field identity | May remain invariant, but segment/source boundaries can cross a newly defined region. | Field mapping and original offsets. |
| Segment boundaries and positions | Position resets or segmentation can change; cross-boundary proximity may be valid or forbidden. | Original token coordinates plus explicit reset and adjacency rules. |
| Compound formation and derived channels | Can change when boundaries split or merge lexical units. | Original surface sequence, analyzer version and boundary policy. |
| Candidate competition | Smaller units increase the number of indexed candidates and can alter caps/menu eviction. | Full per-view candidate population and identical cap policy. |
| Source-coordinate correspondence | Must map each fine/coarse view back to source spans, potentially overlapping. | Versioned source ID, exact byte/token offsets and boundary provenance. |
| Packing eligibility/cost | Text/attachment cost and item caps apply to a different set of units. | Exact source payload binding and target budget semantics. |

## Empirical context and limits

ROB-04R reported mechanical evidence delivery of 50/78 at 256-token geometry and 62/78 at 128-token geometry under equal 1,500-token budgets; indexed windows 430→857; retained allocation per root +3.6%; depth-cap binding 19/96→41/96. This was a small exposed developmental population. It establishes a tradeoff signal with upstream regressions, not semantic sufficiency or a generally superior geometry. The corrected addendum preserves that only one of three G00 eligibility losses became fully delivered at 128 tokens; one was partial and one remained lost. A previously counted N3 item was already a G00 delivery loss, so later structural exclusion is residual migration, not a new regression. Synthetic smoke was not run in Camp III and remains a recorded procedural deviation.

GE-03C contributes structural correspondence evidence only; it does not prove semantic retrieval parity or that multiple exact geometries can share one physical representation.

## Future IG-06 prerequisites

Construct each logical view independently as a reference. Compare TF, DF, normalization, candidate sets, ordering, source mapping and delivery at each view. Only then compare shared storage/access. Keep geometry treatment distinct from lossless representation encoding. No virtual multigranular index was implemented or executed in IG-01.
