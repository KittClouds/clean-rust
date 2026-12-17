# TR01-R01-RESCUED-HYBRID-V01

**Frozen anchor + independent structural coordinate + declared observation**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

```
node  ->  semantic anchor u (unchanged embedding)
      ->  membership (hierarchy frame, node) -> local-frame coordinate
D^2 = alpha * angle(u_q, u_d)^2 + beta * (d_H / tau)^2
```

Rules enforced in code: structure that is missing or from another frame is **refused**, never treated as zero; with β = 0 the metric is exactly the semantic angle; a free-text query has **no** structural coordinate; no oracle-derived anchor is used; geometry creates no graph edge. Intent scoring is not part of the metric. The public pairwise call agrees with the bulk evaluator to 4.4e-07 edge units.

## Anchored neighbourhoods (the anchor is a corpus span, so its membership is known)

8-d spherical code at the certified τ. H0: all spans; H0-SCALE: every fifth span.

| corpus | metric | same section | same document | mean tree distance | mean angle | overlap with semantic-only | overlap with exact-tree counterpart |
|---|---|---|---|---|---|---|---|
| h0 | semantic_only | 0.0582 | 0.292 | 6.552 | 0.8869 | 1 | 0.231 |
| h0 | structure_only_hyperbolic | 0.0931 | 0.772 | 4.267 | 1.046 | 0.228 | 0.715 |
| h0 | structure_only_exact_tree | 0.0931 | 0.773 | 4.261 | 1.045 | 0.231 | 1 |
| h0 | product_hyperbolic_b0.01 | 0.0793 | 0.584 | 5.242 | 0.9102 | 0.646 | 0.827 |
| h0 | product_hyperbolic_b0.05 | 0.0927 | 0.771 | 4.34 | 0.9763 | 0.351 | 0.834 |
| h0 | product_hyperbolic_b0.2 | 0.0931 | 0.773 | 4.271 | 1.015 | 0.266 | 0.748 |
| h0 | product_exact_tree_b0.01 | 0.0886 | 0.695 | 4.735 | 0.9312 | 0.537 | 1 |
| h0 | product_exact_tree_b0.05 | 0.0931 | 0.773 | 4.278 | 0.9755 | 0.349 | 1 |
| h0 | product_exact_tree_b0.2 | 0.0931 | 0.773 | 4.261 | 0.9807 | 0.342 | 1 |
| h0 | product_shuffled_membership_b0.05 | 0.00868 | 0.0694 | 7.625 | 1.079 | 0.113 | 0.0706 |
| h0scale | semantic_only | 0.0657 | 0.231 | 7.059 | 0.8099 | 1 | 0.14 |
| h0scale | structure_only_hyperbolic | 0.161 | 0.883 | 3.867 | 1.016 | 0.14 | 0.722 |
| h0scale | structure_only_exact_tree | 0.161 | 0.884 | 3.866 | 1.019 | 0.14 | 1 |
| h0scale | product_hyperbolic_b0.01 | 0.132 | 0.626 | 5.109 | 0.85 | 0.519 | 0.824 |
| h0scale | product_hyperbolic_b0.05 | 0.16 | 0.879 | 3.963 | 0.9359 | 0.237 | 0.861 |
| h0scale | product_hyperbolic_b0.2 | 0.161 | 0.883 | 3.87 | 0.9752 | 0.176 | 0.81 |
| h0scale | product_exact_tree_b0.01 | 0.145 | 0.754 | 4.556 | 0.8763 | 0.417 | 1 |
| h0scale | product_exact_tree_b0.05 | 0.161 | 0.883 | 3.9 | 0.9389 | 0.247 | 1 |
| h0scale | product_exact_tree_b0.2 | 0.161 | 0.884 | 3.866 | 0.9492 | 0.235 | 1 |
| h0scale | product_shuffled_membership_b0.05 | 0.00347 | 0.016 | 8.087 | 1.08 | 0.033 | 0.0143 |

- Structure-only hyperbolic neighbourhoods have the same mean tree distance as exact-tree neighbourhoods. Their overlap is below 1; ties among equidistant nodes are a likely reason, not quantified.
- Shuffling membership destroys the structure, so the effect comes from placement.
- **The exact tree distance does the same job.** The coordinate is a geometric representation of the same information, not new information. With local frames a distance still walks the path to the common ancestor, so it is neither fixed-width nor cheaper than the tree.

## Counterfactuals present in the data (H0-SCALE)

| case | count | observation |
|---|---|---|
| identical content in different documents | 8 pairs | angle ≤ 0.00016, structural distance ≥ 5.09 edges |
| same section, angle > 1 rad | 2258 of 7649 pairs | structure says near, content says far |
| different documents, angle < 0.35 rad | 55 pairs | content says near, structure says far |

The two factors stay distinguishable, which is the property the original lacked.

## Dev queries with an independently acquired anchor (exploratory)

The anchor is the cosine top-1 hit; candidates are then ranked by D to the query vector and that anchor's membership. Semantic-only equals the historical cosine figures exactly.

| corpus | metric | answerable | R@10 | nDCG@10 |
|---|---|---|---|---|
| h0 | semantic_only | 20 | 0.77083 | 0.71760 |
| h0 | product_hyperbolic_b0.01 | 20 | 0.81667 | 0.72328 |
| h0 | product_hyperbolic_b0.05 | 20 | 0.66917 | 0.63297 |
| h0 | product_hyperbolic_b0.2 | 20 | 0.56333 | 0.57968 |
| h0 | product_exact_tree_b0.01 | 20 | 0.70833 | 0.67713 |
| h0 | product_exact_tree_b0.05 | 20 | 0.65000 | 0.64555 |
| h0 | product_exact_tree_b0.2 | 20 | 0.65000 | 0.64380 |
| h0 | product_shuffled_membership_b0.05 | 20 | 0.33667 | 0.41312 |
| h0scale | semantic_only | 24 | 0.58333 | 0.47760 |
| h0scale | product_hyperbolic_b0.01 | 24 | 0.62500 | 0.50496 |
| h0scale | product_hyperbolic_b0.05 | 24 | 0.58333 | 0.47495 |
| h0scale | product_hyperbolic_b0.2 | 24 | 0.56944 | 0.47022 |
| h0scale | product_exact_tree_b0.01 | 24 | 0.58333 | 0.47935 |
| h0scale | product_exact_tree_b0.05 | 24 | 0.59722 | 0.48683 |
| h0scale | product_exact_tree_b0.2 | 24 | 0.59722 | 0.48638 |
| h0scale | product_shuffled_membership_b0.05 | 24 | 0.22917 | 0.25553 |

With 20 and 24 queries and β chosen by looking, **no retrieval benefit is claimed.** Larger β hurts on H0, the small β = 0.01 row is higher on both, and shuffled membership is clearly worse.
