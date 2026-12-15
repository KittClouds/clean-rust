# ACQUISITION, CONTINUED UPDATE & RETENTION HORIZON (`Stage B`)

## 1. Continued-Update Dependence (`8` partial support vs `16` full support on fresh probes)
| World | Frozen After `8` | Continued To `16` | Gain (`Fam 95% CI`) |
|---|---:|---:|---|
| `binary_gf2_d6` | `0.5281` | `1.0000` | `+0.4719` (`[+0.4358, +0.5081]`) |
| `scalar_polarity_k16` | `0.9917` | `1.0000` | `+0.0083` (`[-0.0148, +0.0315]`) |

## 2. Short-Horizon Distractor Retention (`1, 10, 100` unlabeled distractors)
| World | Post-Support (`0`) | After `1` | After `10` | After `100` | Mechanism Insight |
|---|---:|---:|---:|---:|---|
| `binary_gf2_d6` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | Materialized bit-vector `p` resists distractor decay |
| `scalar_polarity_k16` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | Decaying associative trace (`lam=0.90`) fades toward `0.50` by `100` distractors |
