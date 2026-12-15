# FPI-00 Stage 0B.2B-I-G — Coordinate Compatibility & Ordinary Resource Frontier (`Gate 10`)

Compared on exact common **`Cohort_G1_79` (`79` episodes / `1,264` queries)**.

| Method / Engine | Coordinate Basis Required | Streaming Online? | State Payload | Acc | CLL | Cost (`79`–`108` eps) | Notes |
|---|---|---|---|---:|---:|---:|---|
| **`Exact GF(3) Gauss-Jordan` (`G0` raw)** | Any rank-5 (`G0` or `G1`) | **Yes** (incremental) | `<= 30 B` RREF | **`1.0000`** | `0.0000` | `0.0156 s` | Ordinary exact finite-field baseline |
| **`Canonical Coeff Arithmetic` (`G1` adapted)** | `G1` canonicalized | **No** (buffers 8 `x`) | `36 B` frame + `5 B` `(w',b')` | **`1.0000`** | `0.0000` | `~0.08 s` (incl `G1`) | Fails `G0` directly without `G1` |
| **`243`-Rule Support-Free Public Prior** | Public query geometry | N/A | `0 B` labels | `0.3410` | `1.0986` | `< 0.01 s` | Reference baseline without labels |
| **`Frozen K_M11_s20261204 + G1 Adapter`** | `G1` canonicalized | **No** (`8 x` buffer) | `48,272` params + `36 B` frame + `384` state | **`0.5752`** | `0.7621` | `~0.16 s` (`G1`+fwd) | Learned acquisition rescue (`P`-dependent) |
| **`Frozen K_M11_s20261205 + G1 Adapter`** | `G1` canonicalized | **No** (`8 x` buffer) | Same | **`0.5696`** | `0.7897` | `~0.16 s` (`G1`+fwd) | Learned acquisition rescue (`P`-dependent) |
| `Frozen K_M11 (G0 Identity Raw)` | None | Yes | `48,272` params | `0.332–0.336` | `1.102–1.116` | `~0.08 s` | Unrescued raw `TUNE_R` chance |

## Scientific Frontier Takeaway

- **Zero claim of replacing exact `GF(3)` solving:** The coordinate adapter itself performs geometric `4 x 4` inversion over `GF(3)` (`0.2344 s` across `108 × 3` transforms) while buffering all `8` support operands upfront. Exact `GF(3)` elimination achieves `1.0000` (`0.0000` CLL) directly on streaming raw inputs in `0.0156 s`.
- **Real scientific finding:** Separating **public coordinate normalization** from **experience-conditioned fast-weight acquisition (`K_M11`)** demonstrates that the trained `PlasticCTM + conv3` acquisition engine **can generalize to unfamiliar `TUNE -> TUNE` rules (`0.6042 / 0.5868`, `+0.316 / +0.327` nats `P` contribution) once geometric representation compatibility is supplied**, isolating arbitrary basis alignment as the missing front-end capability.
