# CONSTELLATION · HYPOTHESIS DISPOSITIONS (`C01`–`C13`)

| ID | Hypothesis | Disposition | Key Measured Evidence |
|---|---|---|---|
| `C01` | Historical Hybrid can be factorized cleanly | **SUPPORTED** | Exact `0.0000` nDCG parity; `2.78x` faster scan (`5,264.3 -> 1,896.4 us`), `0 B` duplicated vector storage. |
| `C02` | Independent structural factors add signal beyond semantics | **SUPPORTED** | `H0-SCALE` `Hit@1` `0.4167 -> 0.6250`; `GF2` `0.000 -> 1.000`; `C10` `64.8%` unpredicted structural variance. |
| `C03` | Compact hyperbolic coords outperform simpler structural controls | **REFUTED ON TESTED SHALLOW ASTs** | MDS Euclidean `k=8` (`r=0.9591`) & exact tree LCA (`3.7 us`, `r=1.0`) outperform gradient-fit Lorentz `k=8` (`r=0.2317`). |
| `C04` | Partial factor queries prevent arbitrary-root errors | **SUPPORTED** | Root `hq=0` gives `0.000` Poincaré discrimination; top-3 lexical anchor separation yields `+9.8` nDCG@10. |
| `C05` | Individually insufficient factors cooperate feasibly | **SUPPORTED** | `GF2` `0/48` individual vs `48/48` cooperative; `H0-SCALE` `18/24` feasible (`1` irreducible). |
| `C06` | Dual witnesses diagnose representational insufficiency | **SUPPORTED** | `QS15` 3-item convex witness (`gap = 2.22e-16`), `87/87` random infeasible dominance certified (`<= m+1`). |
| `C07` | Robust margins predict perturbation stability | **SUPPORTED** | `+0.033333 -> +0.013333` under `+-0.01`; `H0-SCALE` holds `18/24` through `eps=0.02`, drops to `15/24` at `eps=0.05`. |
| `C08` | Cross-factor census separates redundancy vs complementarity | **SUPPORTED** | `CCA=0.682` vs `0.071` null yet `R^2=0.3519` retains independent utility. |
| `C09` | Bounded coupling beats additive on independent evaluation | **CONDITIONAL / REFUTED ON ADDITIVE TASKS** | Overfit natural `H0-SCALE` (`0.6189 < 0.6416`), helped only on cross-polarity `XOR`/`GF2` template agreement (`0.000 -> 0.1875 R@10`). |
| `C10` | Compact sidecars avoid semantic duplication | **SUPPORTED** | `90,720 B` (`0.59%` of semantic) vs `15.48 MB` duplicated Poincaré; `2.22e-16` block fusion parity. |
| `C11` | Selective activation improves utility under matched cost | **SUPPORTED (BOUNDARY-DEPENDENT)** | `B5` triggers extra scans on `66.7%` queries while reaching `0.6544` nDCG@10; certified pruning saves `229.5 us` p50 on expensive `acosh` scans. |
| `C12` | Cooperative geometry improves over `RRF`/single baseline | **SUPPORTED (ON MATCHED `H0-SCALE`)** | `B7` (`0.6529` nDCG@10) beats `B1` (`0.4776`) & `B0 RRF-60` (`0.5990`); ORRÆA LongMemEval not re-run (Plug offline). |
| `C13` | Survivors justify native preservation | **SUPPORTED (`DEV-ONLY`)** | Pure-Rust `constellation-kernels` (`Clippy -D warnings` clean, `3/3` release parity tests pass, `55.1 us` simplex LP). |
