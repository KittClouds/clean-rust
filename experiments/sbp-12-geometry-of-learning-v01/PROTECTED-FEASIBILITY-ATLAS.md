# PROTECTED FEASIBILITY ATLAS (`Stage A5–A7`)

## Nullspace Feasibility & Metric-Aware KKT (`A5`)
| Case | Expected Feasible | Measured Feasible | Range Residual | H-Cost (H-min) | H-Cost (Euclid) | KKT Stationarity Err | Pass |
|---|:---:|:---:|---:|---:|---:|---:|:---:|
| full_rank_compatible | True | True | 4.97e-16 | 6.142485 | 13.909923 | 8.88e-16 | True |
| rank_def_compatible | True | True | 4.97e-16 | 2.482848 | 5.795153 | 8.88e-16 | True |
| rank_def_incompatible | False | False | 4.47e-01 | 0.000000 | 0.000000 | 0.00e+00 | True |
| zero_sensitivity_A0 | False | False | 1.00e+00 | 0.000000 | 0.000000 | 0.00e+00 | True |

## Unit Target Residual Sweep Under Norm Cap `10.0` (`A6`)
| r | Required Norm (`1/r`) | Feasible (`<= 10`) | Pass |
|---:|---:|:---:|:---:|
| 1.00 | 1.0 | True | True |
| 0.30 | 3.333333333 | True | True |
| 0.10 | 10.0 | True | True |
| 0.03 | 33.333333333 | False | True |
| 0.00 | None | False | True |

## Robust Uncertainty Ball, Nonlinear Leak & Delayed Residual (`A7`)
- Ball `eta=0.0`: formula worst `3.07435939` vs adversarial `3.07435939` (err `0.00e+00`). Misspecified ball (`0.08 > 0.05`) violates bound = `True`.
- Ball `eta=0.01`: formula worst `3.10099437` vs adversarial `3.10099437` (err `0.00e+00`). Misspecified ball (`0.08 > 0.05`) violates bound = `True`.
- Ball `eta=0.05`: formula worst `3.20753427` vs adversarial `3.20753427` (err `0.00e+00`). Misspecified ball (`0.08 > 0.05`) violates bound = `True`.
- `f(theta)=theta^2` at `theta=0`: `J(0)=0`, step `0.01` -> actual leak `0.000100` == Lipschitz bound `0.000100`.
- `f(theta)=theta^2` at `theta=0`: `J(0)=0`, step `0.1` -> actual leak `0.010000` == Lipschitz bound `0.010000`.
- `f(theta)=theta^2` at `theta=0`: `J(0)=0`, step `0.5` -> actual leak `0.250000` == Lipschitz bound `0.250000`.
- Delayed scalar credit (`x=1, y=1, w0=0 -> w_cur=2`): source residual `+1.0` vs current-recompute `-1.0`.
