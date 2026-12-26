# NEGATIVE-RESULTS & METHODOLOGICAL CAVEATS · `MORPHOGEOMETRIA-a004`

1. **Modeled graph-penalty coupling (honest modeling caveat):** In `mg4_eval_faculty`, several faculties (`SYNAPTOGENESIS`, `CATBOX`, `TUBULINA_AXON`, `CAP`, `CROWN`, `HOLO` redundancy bonus) combine live native donor calls with explicit analytical topology cost terms (`mean_deg`, `diameter`, `n_edges`). Therefore the `G02_STAR` / `G03_TREE` / `G07_COMPLETE` winners demonstrate the Pareto response of those modeled costs alongside live donor execution — **not** emergent multi-node dynamics yet.
2. **All-Complete (`K_7`) congestion collapse:** `ALL_COMPLETE` paid `168` edges (`3.5×` `ALL_STAR`) for worse overall accuracy (`822‰`) and lowest utility (`696`).
3. **Random heterogeneous anatomy fails:** `RANDOM_HETERO` (`790‰`, `u=722`) scored **worse than every homogeneous anatomy**, proving heterogeneity only helps when matched to each faculty's mathematical needs.
