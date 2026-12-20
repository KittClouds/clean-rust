# ES-00G Coupling geometry atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** m ∈ {2, 3, 4, 5, 6, 8} binary components coupled through the prior (pairwise MRF, ψ = 3 on equal neighbours), i.e. *evidence*
coupling. Geometries: independent, disjoint pairs, chain, star, cycle, dense. Shared budget B = 2. The exact reference is the explicit joint
recursion. The factored planner runs on true marginals and is evaluated exactly under the joint model. Objective coupling is covered by C1×C2
in ES-00F.

**Cost.** Exact cost is set by m (Spearman ρ = 0.97 between log exact time and m; edges 0.64, max degree 0.41, treewidth 0.23). The
explicit joint recursion enumerates 2^m worlds regardless of geometry. The factored planner is 1–38× cheaper, and the advantage grows with m.

**Adequacy.** Geometry decides whether factored planning loses value, but not monotonically. Regret is 0 for independent, star and dense graphs.
It is 0.40 for pairs (m ≥ 4), 0.61 for the chain at m = 8, and 0.28 for the cycle at m = 8. The factored believed value is systematically
mis-estimated whenever there are edges (up to −2.4 for dense m = 8), even when the chosen policy is optimal. A sparse graph (chain) gave the
largest regret, and the densest graph gave none.

**Reading.** For this exact mechanism, interaction structure predicts approximation adequacy, not exact cost. Raw component count predicts
cost. Treewidth-exploiting exact inference is not an admitted mechanism and was not built.

---

## Coupling geometry (binary components, B = 2)

| kind | m | edges | max_degree | density | treewidth | exact_s | exact_memo | factored_s | factored_regret_f | factored_misestimate_f | factored_policy_eval_s |
|---|---|---|---|---|---|---|---|---|---|---|---|
| independent | 2 | 0 | 0 | 0.000 | 0 | 0.002 | 33 | 0.002 | 0.000 | 0.000 | 0.003 |
| independent | 3 | 0 | 0 | 0.000 | 0 | 0.010 | 73 | 0.005 | 0.000 | 0.000 | 0.010 |
| independent | 4 | 0 | 0 | 0.000 | 0 | 0.034 | 129 | 0.010 | 0.000 | 0.000 | 0.016 |
| independent | 5 | 0 | 0 | 0.000 | 0 | 0.112 | 201 | 0.018 | 0.000 | 0.000 | 0.032 |
| independent | 6 | 0 | 0 | 0.000 | 0 | 0.335 | 289 | 0.030 | 0.000 | 0.000 | 0.056 |
| independent | 8 | 0 | 0 | 0.000 | 0 | 2.763 | 513 | 0.082 | 0.000 | 0.000 | 0.182 |
| pairs | 2 | 1 | 1 | 1.000 | 1 | 0.002 | 33 | 0.002 | 0.000 | 0.000 | 0.003 |
| pairs | 3 | 1 | 1 | 0.333 | 1 | 0.010 | 73 | 0.005 | 0.200 | -0.200 | 0.010 |
| pairs | 4 | 2 | 1 | 0.333 | 1 | 0.034 | 129 | 0.010 | 0.400 | -0.400 | 0.017 |
| pairs | 5 | 2 | 1 | 0.200 | 1 | 0.113 | 201 | 0.018 | 0.400 | -0.400 | 0.032 |
| pairs | 6 | 3 | 1 | 0.200 | 1 | 0.331 | 289 | 0.030 | 0.400 | -0.400 | 0.056 |
| pairs | 8 | 4 | 1 | 0.143 | 1 | 2.669 | 513 | 0.071 | 0.400 | -0.400 | 0.179 |
| chain | 2 | 1 | 1 | 1.000 | 1 | 0.002 | 33 | 0.002 | 0.000 | 0.000 | 0.003 |
| chain | 3 | 2 | 2 | 0.667 | 1 | 0.010 | 73 | 0.005 | 0.000 | -0.200 | 0.011 |
| chain | 4 | 3 | 2 | 0.500 | 1 | 0.036 | 129 | 0.010 | 0.100 | -0.400 | 0.017 |
| chain | 5 | 4 | 2 | 0.400 | 1 | 0.110 | 201 | 0.019 | 0.250 | -0.600 | 0.031 |
| chain | 6 | 5 | 2 | 0.333 | 1 | 0.336 | 289 | 0.030 | 0.425 | -0.800 | 0.055 |
| chain | 8 | 7 | 2 | 0.250 | 1 | 2.705 | 513 | 0.072 | 0.606 | -1.000 | 0.160 |
| star | 2 | 1 | 1 | 1.000 | 1 | 0.002 | 33 | 0.002 | 0.000 | 0.000 | 0.003 |
| star | 3 | 2 | 2 | 0.667 | 1 | 0.009 | 73 | 0.005 | 0.000 | -0.200 | 0.010 |
| star | 4 | 3 | 3 | 0.500 | 1 | 0.034 | 129 | 0.010 | 0.000 | -0.400 | 0.017 |
| star | 5 | 4 | 4 | 0.400 | 1 | 0.139 | 201 | 0.029 | 0.000 | -0.600 | 0.034 |
| star | 6 | 5 | 5 | 0.333 | 1 | 0.335 | 289 | 0.033 | 0.000 | -0.800 | 0.060 |
| star | 8 | 7 | 7 | 0.250 | 1 | 2.768 | 513 | 0.075 | 0.000 | -1.200 | 0.167 |
| cycle | 2 | 1 | 1 | 1.000 | 1 | 0.002 | 33 | 0.002 | 0.000 | 0.000 | 0.003 |
| cycle | 3 | 3 | 2 | 1.000 | 2 | 0.009 | 73 | 0.004 | 0.000 | -0.267 | 0.009 |
| cycle | 4 | 4 | 2 | 0.667 | 2 | 0.038 | 129 | 0.010 | 0.000 | -0.471 | 0.017 |
| cycle | 5 | 5 | 2 | 0.500 | 2 | 0.109 | 201 | 0.018 | 0.073 | -0.655 | 0.032 |
| cycle | 6 | 6 | 2 | 0.400 | 2 | 0.343 | 289 | 0.030 | 0.172 | -0.837 | 0.056 |
| cycle | 8 | 8 | 2 | 0.286 | 2 | 2.722 | 513 | 0.076 | 0.280 | -1.021 | 0.161 |
| dense | 2 | 1 | 1 | 1.000 | 1 | 0.002 | 33 | 0.002 | 0.000 | 0.000 | 0.003 |
| dense | 3 | 3 | 2 | 1.000 | 2 | 0.010 | 73 | 0.005 | 0.000 | -0.267 | 0.010 |
| dense | 4 | 6 | 3 | 1.000 | 3 | 0.036 | 129 | 0.011 | 0.000 | -0.667 | 0.021 |
| dense | 5 | 10 | 4 | 1.000 | 4 | 0.118 | 201 | 0.021 | 0.000 | -1.127 | 0.035 |
| dense | 6 | 15 | 5 | 1.000 | 5 | 0.352 | 289 | 0.031 | 0.000 | -1.570 | 0.057 |
| dense | 8 | 28 | 7 | 1.000 | 7 | 2.932 | 513 | 0.077 | 0.000 | -2.396 | 0.160 |

Spearman rank correlation of log exact time with candidate predictors: {"m": 0.9693693693693693, "edges": 0.6416988416988417, "treewidth": 0.2285714285714286, "max_degree": 0.40617760617760623}

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| G:independent | 8 | — | complete | — |
| G:pairs | 8 | — | complete | — |
| G:chain | 8 | — | complete | — |
| G:star | 8 | — | complete | — |
| G:cycle | 8 | — | complete | — |
| G:dense | 8 | — | complete | — |
