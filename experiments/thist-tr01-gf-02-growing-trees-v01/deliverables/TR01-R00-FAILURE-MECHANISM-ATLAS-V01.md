# TR01-R00-FAILURE-MECHANISM-ATLAS-V01

**What was wrong with the original hybrid, mechanism by mechanism**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

All arms below are **DEV measurements on tiny query sets** (20 and 24 answerable). Arms named `cf_` / `a3_` are counterfactuals, not history.

| arm | H0 R@10 | H0 nDCG | SCALE R@10 | SCALE nDCG |
|---|---|---|---|---|
| geom_sphere_cosine | 0.77083 | 0.71760 | 0.58333 | 0.47760 |
| geom_hybrid_interior | 0.76667 | 0.72976 | 0.61111 | 0.52557 |
| geom_cos_plus_depth_ctrl | 0.70417 | 0.65192 | 0.62500 | 0.55366 |
| a3_hybrid_constant_radius_h_q | 0.77083 | 0.71760 | 0.58333 | 0.47760 |
| a3_poincare_only_constant_radius | 0.77083 | 0.71760 | 0.58333 | 0.47760 |
| cf_hybrid_depth_permuted | 0.75833 | 0.72475 | 0.50000 | 0.46682 |
| cf_hybrid_no_origin_points | 0.76667 | 0.73771 | 0.59722 | 0.51902 |
| cf_hybrid_matched_depth_map | 0.76667 | 0.66097 | 0.58333 | 0.48979 |
| cf_hybrid_source_default_weights | 0.69583 | 0.64482 | 0.61111 | 0.53530 |
| geom_poincare_c100 | 0.25083 | 0.25788 | 0.14583 | 0.16498 |

## R00-A · The hierarchy coordinate reuses the semantic direction

`p = r(h)·u`, so the distance to a query is a function of the document radius and the same cosine `s` the semantic term already uses. With one radius for all documents the ranking returns to cosine:

| corpus | constant-radius arm | identical ordered top-24 vs cosine | identical top-10 set |
|---|---|---|---|
| h0 | a3_hybrid_constant_radius_h1 | 20/20 | 20/20 |
| h0 | a3_hybrid_constant_radius_h_q | 20/20 | 20/20 |
| h0 | a3_poincare_only_constant_radius | 20/20 | 20/20 |
| h0scale | a3_hybrid_constant_radius_h1 | 28/28 | 28/28 |
| h0scale | a3_hybrid_constant_radius_h_q | 28/28 | 28/28 |
| h0scale | a3_poincare_only_constant_radius | 28/28 | 28/28 |

Every departure of the historical hybrid from cosine therefore came from per-document radius: a re-weighting by heading level and byte offset. No branch, parent or sibling information enters the coordinate, so two spans with equal direction and depth in different branches are the same point (distance 0).

The coordinate also follows the heading tree less closely than plain cosine does. Rank correlation with tree distance over sampled span pairs:

| corpus | historical coordinate distance | plain cosine distance | radius gap | pairs |
|---|---|---|---|---|
| H0 | 0.213 | 0.389 | 0.0699 | 10898 |
| H0-SCALE | 0.351 | 0.407 | 0.192 | 1746 |

**Why it still moved the metrics (H0-SCALE):** the radius acts as a prior against deep headings, and this query set has almost no relevant spans there.

| span depth | spans | relevant cells | share of cosine top-10 | share of hybrid top-10 | share of Poincaré-only top-10 |
|---|---|---|---|---|---|
| depth_0_origin | 444 | 12 | 0.204 | 0.207 | 0 |
| depth_(0,1) | 371 | 8 | 0.0464 | 0.107 | 0.975 |
| depth_[1,2) | 3045 | 38 | 0.611 | 0.657 | 0.025 |
| depth_>=2 | 1180 | 1 | 0.139 | 0.0286 | 0 |

One deterministic permutation of depths across documents lowers H0-SCALE results and barely changes H0 (table above). Poincaré-only is poor because radius matching dominates angle at these small radii.

## R00-A2 · Origin collapse

Depth 0 gives radius 0: **444 of 5040** H0-SCALE spans (54 of 507 in H0) sit on the origin. Their hierarchy term is the constant 0.4055 for every query and carries none of their direction; two orthogonal documents there are at distance 0. Removing origin points changes the DEV metrics only slightly, so this is a representational defect, not the cause of the score gap.

## R00-B · Coordinate operators rewrite the semantic channel

Applied to every H0-SCALE point (cosine between the operator's `semantic_direction` and the original embedding):

| operator | mean cos | min cos | min cos off origin | max |Δ hybrid distance| |
|---|---|---|---|---|
| derive_child_point_pull_0.25 | 0.9636 | 0.9547 | 0.9548 | 0.0424 |
| derive_child_point_pull_0.50 | 0.8245 | 0.7634 | 0.7641 | 0.102 |
| from_poincare_interior | 0.9044 | -0.1445 | 1 | 0.424 |
| hybrid_exp_map_norm_0.1 | 0.8701 | 0.1654 | 0.7066 | 0.237 |
| hybrid_mobius_translate_norm_0.1 | 0.8732 | 0.1654 | 0.7072 | 0.238 |
| identity_reconstruction_control | 1 | 1 | 1 | 0 |
| project_interior | 0.9044 | -0.1445 | 1 | 0.424 |

`project_interior` and `from_poincare_interior` are harmless away from the origin and replace the semantic direction with the fixed axis e1 for origin points. `derive_child_point`, Möbius translation and the exponential map change the semantic channel by construction. Preserved as found; not repaired.

## R00-C · Numerical behaviour (f32)

| radius | angle | true distance (same f32 points) | hybrid kernel | ANN kernel |
|---|---|---|---|---|
| 0.30000001 | 0.001 | 0.00065934 | 0.00069053 | 0.00069053 |
| 0.30000001 | 1e-05 | 6.5934e-06 | 0 | 0 |
| 0.99989998 | 0.001 | 4.6247 | 4.6246 | 1.7626 |
| 0.99999899 | 0.001 | 13.812 | 10.597 | 1.7627 |
| 0.99999988 | 0.001 | 18.285 | 10.597 | 1.7627 |

- The ANN kernel clamps the **product** of the two boundary factors at 1e-6, so near the boundary it returns about 1.76 for distances of 4.6 to 18.3. The hybrid kernel clamps each factor and fails later.
- Near-coincident points lose precision to `1 + tiny` rounding (angle 1e-5 returns 0).
- A dimension mismatch is silently truncated (2-d against 3-d gives 0).
- Non-finite and zero embeddings are accepted and mapped to e1.
- Radius cap 12 maps to r = 0.99998772 and recovers h = 12.000797.

None of these touched the historical run: its largest radius was 0.3451, and FP64 ranks equal the original ranks.

## R00-D · `product_manifold.rs`

| coordinate | actual source |
|---|---|
| semantic anchor | the embedding (real) |
| lane depths | supplied by the caller |
| lane branch / direction vectors | compile-time constants per lane |
| Lorentz direction | first 4 embedding components + 0.07 × FNV hash of the node id |
| fiber phases, chart, cell | FNV hash of the node id |

Probe on 507 H0 spans: renaming every node id keeps only **16%–22%** of top-10 neighbours; identical content and structure under two ids are 0.0143 apart; the largest difference between `Before` and `After` distances is 0, and between `Ancestors` and `Descendants` 0. A depth-0 point is refused (`invalid config field radius_scale: 0`). This is a probe configuration, not a historical run.

## Behaviour worth keeping

- The semantic anchor is stored unchanged and exact cosine stays available.
- The stable radial/angular form reproduces the kernels and is safer numerically.
- A light structural prior can help a query set; it should be declared as a prior, not called geometry.

## Unresolved

- Exact source bytes of the historical binary are unproven (behaviour matches).
- Artifact IDs were not mapped to files.
- Whether the radial-map mismatch was intended is unknown; matching the maps lowers DEV nDCG on both corpora, so it was left as found.
