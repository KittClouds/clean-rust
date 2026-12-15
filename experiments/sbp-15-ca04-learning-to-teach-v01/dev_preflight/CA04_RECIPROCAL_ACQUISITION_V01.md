# CA-4 Phase P6 · Reciprocal Teaching & Causal Adaptive Enablement (`G7`)

- **Matched Collectives:** `18` | **Gate G7:** `PASS`

## 1. P6-A · Mutual Acquired Teaching (`A <-> B`, Isolated Admitted Artifacts)

| Direction | Acquired Teaching MSE | Fixed Order MSE | Sham Profile MSE | Rel Reduction vs Fixed (95% CI) |
|---|---:|---:|---:|---|
| `A -> B` | 1.2138 | 2.1857 | 2.3690 | 44.47% [+0.5646, +1.4806] |
| `B -> A` | 1.3618 | 2.3251 | 2.4294 | 41.43% [+0.5464, +1.4258] |

## 2. P6-B · Causal Reciprocal Adaptive Enablement (`R0..R7`, Matched `B_0` Snapshots, Zero Artificial Bonus)

| Arm | Task-1 MSE | Task-1 Mastery | Stage-2 `G_A` Cal MSE | `B -> A` Future MSE | Stage-2 Cost | Prior Preserved |
|---|---:|---:|---:|---:|---:|---:|
| `R0_no_prior_teaching` | 3.1358 | 0.0% | 0.06536 | 1.6532 | 10.50 | 100.0% |
| `R1_ordinary_matched_instruction` | 1.6606 | 55.6% | 0.03927 | 1.5021 | 30.67 | 100.0% |
| `R2_A_acquired_teaching` | 0.6304 | 83.3% | 0.03230 | 1.5731 | 37.75 | 100.0% |
| `R3_sham_teaching` | 2.0484 | 38.9% | 0.04849 | 1.7720 | 26.42 | 100.0% |
| `R4_withheld_teaching_info` | 3.7148 | 22.2% | 0.05890 | 1.5869 | 22.17 | 100.0% |
| `R5_independent_equiv_acquisition` | 0.0000 | 100.0% | 0.01484 | 1.4402 | 42.00 | 100.0% |
| `R6_direct_function_transfer` | 0.0000 | 100.0% | 0.01761 | 1.3381 | 42.00 | 100.0% |
| `R7_mediator_ablated` | 3.1358 | 0.0% | 0.06659 | 1.7371 | 10.50 | 100.0% |

- **Causal Mediation Summary:** R2 beats R1/R3/R4 and R7 (ablated) through improved Task-1 mastery freeing Stage-2 calibration repeats; R5/R6 match/exceed R2 when equivalent Task-1 state accuracy is acquired independently, showing enablement is mediated by state competence/budget rather than exclusive teaching provenance.
