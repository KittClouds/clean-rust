# LEARNING AGE ATLAS (`Stage R3 · ReLU & tanh x SGD & Adam`)

| Cell | lr | Fails | Age 0 Term MSE | Age 500 Term MSE | 500-0 Diff (df=4 CI) | AULC Diff | Mean Inact (0->500) | Gate R-B Classification |
|---|---:|---:|---:|---:|---|---:|---|---|
| relu_sgd | 0.03 | 0 | 0.62909 | 0.60493 | -0.02416 `[-0.09082,+0.04250]` | -0.16452 | 0.0 -> 0.0 | **INCONCLUSIVE** |
| relu_adam | 0.003 | 0 | 1.14711 | 0.75719 | -0.38992 `[-0.54776,-0.23207]` | -0.41277 | 0.0 -> 0.0 | **NO_MEANINGFUL_TERMINAL_DEGRADATION** |
| tanh_sgd | 0.03 | 0 | 0.44643 | 0.41743 | -0.02900 `[-0.07223,+0.01423]` | -0.12798 | 0.0 -> 0.0 | **NO_MEANINGFUL_TERMINAL_DEGRADATION** |
| tanh_adam | 0.003 | 0 | 0.95057 | 0.60618 | -0.34438 `[-0.47119,-0.21758]` | -0.32358 | 0.0 -> 0.0 | **NO_MEANINGFUL_TERMINAL_DEGRADATION** |
