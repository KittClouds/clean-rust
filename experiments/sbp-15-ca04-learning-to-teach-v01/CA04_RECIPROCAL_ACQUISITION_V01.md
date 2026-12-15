# CA-4 Phase P6 · Reciprocal Teaching & Causal Adaptive Enablement (`G7`)

- **Matched Collectives:** `90` | **Gate G7:** `FAIL`

## 1. P6-A · Mutual Acquired Teaching (`A <-> B`, Isolated Admitted Artifacts)

| Direction | Acquired Teaching MSE | Fixed Order MSE | Sham Profile MSE | Rel Reduction vs Fixed (95% CI) |
|---|---:|---:|---:|---|
| `A -> B` | 1.3395 | 2.5621 | 2.4205 | 47.72% [+0.9995, +1.4611] |
| `B -> A` | 1.3270 | 2.4339 | 2.6570 | 45.48% [+0.8655, +1.3581] |

## 2. P6-B · Causal Reciprocal Adaptive Enablement (`R0..R7`, Matched `B_0` Snapshots, Zero Artificial Bonus)

| Arm | Task-1 MSE | Task-1 Mastery | Stage-2 `G_A` Cal MSE | `B -> A` Future MSE | Stage-2 Cost | Prior Preserved |
|---|---:|---:|---:|---:|---:|---:|
| `R0_no_prior_teaching` | 4.1456 | 0.0% | 0.06802 | 1.6802 | 10.50 | 100.0% |
| `R1_ordinary_matched_instruction` | 2.4635 | 38.9% | 0.04746 | 1.5664 | 26.42 | 100.0% |
| `R2_A_acquired_teaching` | 0.9714 | 62.2% | 0.03312 | 1.5428 | 32.37 | 100.0% |
| `R3_sham_teaching` | 2.1532 | 42.2% | 0.04714 | 1.6700 | 27.27 | 100.0% |
| `R4_withheld_teaching_info` | 4.1215 | 21.1% | 0.05685 | 1.5954 | 21.88 | 100.0% |
| `R5_independent_equiv_acquisition` | 0.0000 | 100.0% | 0.01673 | 1.4460 | 42.00 | 100.0% |
| `R6_direct_function_transfer` | 0.0000 | 100.0% | 0.01527 | 1.3842 | 42.00 | 100.0% |
| `R7_mediator_ablated` | 4.1456 | 0.0% | 0.07493 | 1.5949 | 10.50 | 100.0% |

- **Causal Mediation Summary:** R2 beats R1/R3/R4 and R7 (ablated) through improved Task-1 mastery freeing Stage-2 calibration repeats; R5/R6 match/exceed R2 when equivalent Task-1 state accuracy is acquired independently, showing enablement is mediated by state competence/budget rather than exclusive teaching provenance.
