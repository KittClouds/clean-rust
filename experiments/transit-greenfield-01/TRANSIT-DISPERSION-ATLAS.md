# TRANSIT · GREENFIELD I · T01 Spherical Dispersion & Local Subspace Atlas

All real embedding populations occupy narrow positive cones (`R = 0.5547..0.8689`) on the unit hypersphere, yet centered representations remain diffuse (`centered_eff_rank = 82.4..103.1` on `h0_scale`, `k=8` captures `21.2%..23.5%` of centered variance). Only structured role or artifact slices shrink to moderate rank (`16.7..21.7`).

## 1. Full Dispersion Census

| Population / Slice | N | Resultant R | Chord sigma | Unc EffRank | Ctr EffRank | Top-8 Var | Ortho95 (k=8) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| h0_scale_gemma_768/all | 5040 | 0.6404 | 0.8481 | 5.7 | 95.5 | 0.222 | 0.788 |
| h0_scale_gemma_768/cat:kammi_library_spec | 113 | 0.6850 | 0.7938 | 4.3 | 36.7 | 0.376 | 0.703 |
| h0_scale_gemma_768/cat:lib_narrative_md_txt | 4499 | 0.6415 | 0.8467 | 5.6 | 94.4 | 0.222 | 0.789 |
| h0_scale_gemma_768/cat:lib_structured_summary | 150 | 0.7850 | 0.6558 | 2.6 | 31.0 | 0.412 | 0.610 |
| h0_scale_gemma_768/cat:open_research | 253 | 0.6530 | 0.8330 | 5.2 | 52.5 | 0.310 | 0.736 |
| h0_scale_gemma_768/len:short_lt350 | 951 | 0.5799 | 0.9167 | 8.4 | 99.7 | 0.207 | 0.811 |
| h0_scale_gemma_768/len:med_350_850 | 2601 | 0.6493 | 0.8375 | 5.4 | 89.4 | 0.226 | 0.766 |
| h0_scale_gemma_768/len:long_gt850 | 1488 | 0.6835 | 0.7956 | 4.4 | 76.5 | 0.254 | 0.745 |
| h0_scale_jina_768/all | 5040 | 0.5547 | 0.9437 | 9.7 | 103.1 | 0.212 | 0.831 |
| h0_scale_jina_768/cat:kammi_library_spec | 113 | 0.6464 | 0.8410 | 5.3 | 35.1 | 0.390 | 0.698 |
| h0_scale_jina_768/cat:lib_narrative_md_txt | 4499 | 0.5528 | 0.9457 | 9.9 | 104.3 | 0.211 | 0.830 |
| h0_scale_jina_768/cat:lib_structured_summary | 150 | 0.6654 | 0.8180 | 4.7 | 36.8 | 0.367 | 0.739 |
| h0_scale_jina_768/cat:open_research | 253 | 0.6028 | 0.8913 | 7.0 | 49.8 | 0.315 | 0.764 |
| h0_scale_jina_768/len:short_lt350 | 951 | 0.5445 | 0.9545 | 10.4 | 98.6 | 0.210 | 0.838 |
| h0_scale_jina_768/len:med_350_850 | 2601 | 0.5607 | 0.9373 | 9.4 | 96.9 | 0.219 | 0.816 |
| h0_scale_jina_768/len:long_gt850 | 1488 | 0.5680 | 0.9295 | 8.9 | 93.4 | 0.225 | 0.817 |
| h0_scale_bge_384/all | 5040 | 0.8145 | 0.6091 | 2.3 | 82.4 | 0.235 | 0.611 |
| h0_scale_bge_384/cat:kammi_library_spec | 113 | 0.8217 | 0.5972 | 2.2 | 38.0 | 0.365 | 0.548 |
| h0_scale_bge_384/cat:lib_narrative_md_txt | 4499 | 0.8155 | 0.6074 | 2.2 | 82.6 | 0.235 | 0.611 |
| h0_scale_bge_384/cat:lib_structured_summary | 150 | 0.8689 | 0.5120 | 1.7 | 33.7 | 0.396 | 0.508 |
| h0_scale_bge_384/cat:open_research | 253 | 0.8145 | 0.6091 | 2.2 | 53.6 | 0.297 | 0.583 |
| h0_scale_bge_384/len:short_lt350 | 951 | 0.7739 | 0.6725 | 2.8 | 87.5 | 0.222 | 0.642 |
| h0_scale_bge_384/len:med_350_850 | 2601 | 0.8213 | 0.5978 | 2.2 | 78.0 | 0.242 | 0.579 |
| h0_scale_bge_384/len:long_gt850 | 1488 | 0.8344 | 0.5755 | 2.1 | 65.8 | 0.266 | 0.554 |
| observatory_gemma/all | 540 | 0.5826 | 0.9136 | 7.9 | 43.6 | 0.325 | 0.764 |
| observatory_gemma/role:corr | 60 | 0.7149 | 0.7551 | 3.6 | 19.9 | 0.510 | 0.578 |
| observatory_gemma/role:early | 60 | 0.7020 | 0.7720 | 3.9 | 19.7 | 0.512 | 0.607 |
| observatory_gemma/role:hyp | 60 | 0.6843 | 0.7946 | 4.3 | 21.0 | 0.493 | 0.625 |
| observatory_gemma/role:impl | 60 | 0.6633 | 0.8206 | 4.8 | 20.1 | 0.518 | 0.636 |
| observatory_gemma/role:late | 60 | 0.6895 | 0.7880 | 4.2 | 19.9 | 0.522 | 0.614 |
| observatory_gemma/role:ref | 60 | 0.6941 | 0.7822 | 4.1 | 20.6 | 0.503 | 0.603 |
| observatory_gemma/role:root_concept | 60 | 0.6967 | 0.7788 | 4.0 | 16.7 | 0.554 | 0.586 |
| observatory_gemma/role:spec | 60 | 0.6594 | 0.8253 | 4.9 | 21.7 | 0.481 | 0.644 |
| observatory_gemma/role:sup | 60 | 0.6644 | 0.8192 | 4.7 | 21.3 | 0.493 | 0.651 |
| observatory_jina/all | 540 | 0.6402 | 0.8482 | 5.5 | 32.5 | 0.395 | 0.709 |
| observatory_jina/role:corr | 60 | 0.7275 | 0.7382 | 3.4 | 18.0 | 0.535 | 0.572 |
| observatory_jina/role:early | 60 | 0.6639 | 0.8199 | 4.7 | 18.7 | 0.531 | 0.664 |
| observatory_jina/role:hyp | 60 | 0.7015 | 0.7726 | 3.8 | 17.1 | 0.571 | 0.575 |
| observatory_jina/role:impl | 60 | 0.6634 | 0.8205 | 4.6 | 15.9 | 0.593 | 0.580 |
| observatory_jina/role:late | 60 | 0.6698 | 0.8127 | 4.5 | 17.5 | 0.560 | 0.612 |
| observatory_jina/role:ref | 60 | 0.6981 | 0.7770 | 3.9 | 17.4 | 0.554 | 0.583 |
| observatory_jina/role:root_concept | 60 | 0.6932 | 0.7833 | 4.0 | 19.1 | 0.530 | 0.608 |
| observatory_jina/role:spec | 60 | 0.6771 | 0.8036 | 4.3 | 18.2 | 0.545 | 0.609 |
| observatory_jina/role:sup | 60 | 0.6941 | 0.7822 | 4.0 | 19.4 | 0.530 | 0.615 |
| factorial_gemma/all | 1320 | 0.5643 | 0.9335 | 8.9 | 45.9 | 0.335 | 0.802 |
| factorial_jina/all | 1320 | 0.6086 | 0.8848 | 6.6 | 34.5 | 0.406 | 0.760 |
| kammi_graph_gemma/all | 304 | 0.6327 | 0.8571 | 5.8 | 36.5 | 0.381 | 0.747 |
| kammi_graph_jina/all | 304 | 0.6076 | 0.8859 | 6.7 | 41.3 | 0.355 | 0.786 |
| kammi_graph_gemma/kind:artifact | 112 | 0.6761 | 0.8048 | 4.4 | 19.2 | 0.522 | 0.710 |
| kammi_graph_jina/kind:artifact | 112 | 0.6504 | 0.8362 | 5.0 | 21.2 | 0.485 | 0.732 |
| kammi_graph_gemma/kind:experiment | 159 | 0.6698 | 0.8126 | 4.7 | 31.9 | 0.404 | 0.704 |
| kammi_graph_jina/kind:experiment | 159 | 0.6349 | 0.8545 | 5.7 | 33.5 | 0.391 | 0.732 |
| kammi_graph_gemma/kind:receipt | 27 | 0.7240 | 0.7430 | 3.3 | 13.0 | 0.660 | 0.496 |
| kammi_graph_jina/kind:receipt | 27 | 0.6818 | 0.7978 | 4.0 | 13.6 | 0.646 | 0.598 |

## 2. Warped Heading-Level Depth Probe (`h0_scale`)

The Pass I warped-product conjecture (`f(h) = e^{-bh}` vs `1 + bh`) predicts monotone radial scaling with heading depth `h in {1,2,3,4}`. Real AST depths **do not obey monotone warped shrinkage**:

- **Gemma 768D `R` by level:** `{'1': {'n': 815, 'R': 0.6487957032772482, 'sigma': 0.8380982003593037}, '2': {'n': 3045, 'R': 0.6442895592347563, 'sigma': 0.8434576939778826}, '3': {'n': 1127, 'R': 0.6426263694764052, 'sigma': 0.845427265379577}, '4': {'n': 53, 'R': 0.6853683204460406, 'sigma': 0.7932612174485267}}`
- **Jina 768D `R` by level:** `{'1': {'n': 815, 'R': 0.5832345186013097, 'sigma': 0.9129791688737375}, '2': {'n': 3045, 'R': 0.5594603400388506, 'sigma': 0.9386582551292557}, '3': {'n': 1127, 'R': 0.5375710076509745, 'sigma': 0.9616953700096778}, '4': {'n': 53, 'R': 0.5995225671648209, 'sigma': 0.894960817952584}}`
- **BGE 384D `R` by level:** `{'1': {'n': 815, 'R': 0.8125923009034515, 'sigma': 0.6122216903974386}, '2': {'n': 3045, 'R': 0.8170932508468131, 'sigma': 0.6048251799539879}, '3': {'n': 1127, 'R': 0.8153334072033633, 'sigma': 0.6077278877863622}, '4': {'n': 53, 'R': 0.8403006635638913, 'sigma': 0.5651536719089927}}`
- **Within-document mean cosines:** peer heading pairs (`1-1: 0.6485`, `3-3: 0.5716`, `4-4: 0.6279` on Gemma) cluster more tightly than parent-child cross pairs (`1-2: 0.4966`, `1-3: 0.4893`).
