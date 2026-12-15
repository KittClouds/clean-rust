# Attention Regret Atlas (`DV-WM-01C` · Stage C3)

- **Definition (Post-Hoc Evaluator Metric Only — Never Seen at Runtime):**
  - $R_{\text{F1}}(\pi) = \text{JointF1}(\text{AT0}) - \text{JointF1}(\pi)$ (pp; negative values indicate the selective controller *outperformed* full reference `AT0`).
  - $U_{\text{net}} = (r - l) - (a - f) = \text{NetTP} - \text{NetFP}$, $R_{\text{net}}(\pi) = U_{\text{net}}(\text{AT0}) - U_{\text{net}}(\pi)$.
  - $U_{\text{dmg}}(\lambda) = (r - l) - \lambda \cdot D$ for $\lambda \in \{0.5, 1.0\}$.

## 1. Attention Regret on `DA-REG (326)` (Offline)
| Arm | $R_{\text{F1}}$ (pp) | 95% CI vs `AT0` (pp) | $U_{\text{net}}$ | $R_{\text{net}}$ | $R_{\text{dmg}}(\lambda=0.5)$ | $R_{\text{dmg}}(\lambda=1.0)$ | Queries Saved (%) | Postings Saved (%) |
|---|---:|---|---:|---:|---:|---:|---:|---:|
| `AT0_FULL_REF` | +0.000 | [+0.000, +0.000] | +214 | +0 | +0.0 | +0.0 | 0.0% | 0.0% |
| `AT1_EMPTY_BUCKET_EXIT` | +0.000 | [+0.000, +0.000] | +214 | +0 | +0.0 | +0.0 | 1.9% | 0.0% |
| `AT2_EXACT_ELIGIBILITY_EXIT` | +0.000 | [+0.000, +0.000] | +214 | +0 | +0.0 | +0.0 | 52.4% | 51.1% |
| `AT3_AMBIGUITY_ROUTING` | +0.044 | [-0.081, -0.014] | +202 | +12 | +6.0 | +6.0 | 60.1% | 60.0% |
| `AT4_PROGRESSIVE_STAGED` | -0.027 | [+0.000, +0.061] | +220 | -6 | -2.5 | -1.0 | 52.4% | 70.2% |
| `AT5_CONTRADICTION_OVERRIDE_WC_NC38` | -0.044 | [+0.014, +0.079] | +226 | -12 | -6.0 | -6.0 | 11.7% | 4.3% |
| `AT6_BUDGET_STOPPED_P8_L128` | +0.000 | [+0.000, +0.000] | +214 | +0 | +0.0 | +0.0 | 52.4% | 64.3% |
| `AT7_COMPOSITE_CONTROLLER` | -0.108 | [+0.026, +0.199] | +237 | -23 | -14.0 | -12.0 | 78.8% | 56.1% |

## 2. Attention Regret on Single-Pass Frozen `DA-SELECT (160)`
| Arm | Exposure Label | $R_{\text{F1}}$ (pp) | 95% CI vs `AT0` (pp) | $U_{\text{net}}$ | $R_{\text{net}}$ | $R_{\text{dmg}}(\lambda=0.5)$ | $R_{\text{dmg}}(\lambda=1.0)$ | Queries Saved (%) | Postings Saved (%) |
|---|---|---:|---|---:|---:|---:|---:|---:|---:|
| `AT0_FULL_REF` | `EXACT_IMPLEMENTATION_PARITY` | +0.000 | [+0.000, +0.000] | +41 | +0 | +0.0 | +0.0 | 0.0% | 0.0% |
| `AT1_EMPTY_BUCKET_EXIT` | `EXACT_IMPLEMENTATION_PARITY` | +0.000 | [+0.000, +0.000] | +41 | +0 | +0.0 | +0.0 | 3.0% | 0.0% |
| `AT2_EXACT_ELIGIBILITY_EXIT` | `EXACT_IMPLEMENTATION_PARITY` | +0.000 | [+0.000, +0.000] | +41 | +0 | +0.0 | +0.0 | 56.1% | 84.6% |
| `AT7_COMPOSITE_CONTROLLER` | `EXPOSED_DEVELOPMENTAL_SELECT` | +0.032 | [-0.249, +0.187] | +42 | -1 | +0.5 | -1.0 | 84.1% | 89.1% |
| `RG_C7_W1_R1_I1_OFFLINE` | `EXPOSED_DEVELOPMENTAL_SELECT` | +0.056 | [-0.169, +0.022] | +39 | +2 | +1.0 | +0.0 | 64.3% | 86.9% |
| `AT5_CONTRADICTION_OVERRIDE_WC_NC38` | `EXPOSED_DEVELOPMENTAL_SELECT` | +0.000 | [+0.000, +0.000] | +41 | +0 | +0.0 | +0.0 | 26.6% | 72.7% |
