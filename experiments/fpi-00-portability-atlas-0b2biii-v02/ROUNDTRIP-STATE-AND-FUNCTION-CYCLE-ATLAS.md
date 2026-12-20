# Roundtrip State and Function Cycle Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Measurements (`Pop_C_G_Novel_89`):** [`G00-G15-MATCHED-TRANSPORT-RESULTS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/G00-G15-MATCHED-TRANSPORT-RESULTS.json)

## 1. Bidirectional Roundtrip ($D \to R \to D$) Contrast

| Mechanism | Roundtrip Direction | State Cycle $\|P_{\text{rt}} - P_D\|_F$ | Diff vs Row-Space Proj $\|P_{\text{rt}} - \Pi_{A_D} P_D\|_F$ | Function Cycle Mean TV | Admissible Count |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `G05 OrthGauge` | `04->05->04` | **`0.000000`** | `—` (`G_rev @ G_fwd = I`) | `0.000000` | `89 / 89` |
| `G05 OrthGauge` | `05->04->05` | **`0.000000`** | `—` | `0.000000` | `89 / 89` |
| `G09 ReaderBridge` | `04->05->04` | `2.421340` | **`0.000000`** | **`0.0000001`** (`1e-7`) | `89 / 89` |
| `G09 ReaderBridge` | `05->04->05` | `2.537430` | `0.048145` (from `2` rejected) | `0.007987` | `87 / 89` |

## 2. Core Insight: Invertibility vs Projectivity

- `G05 OrthGauge` forms a reversible group action ($G^{-1} = G^T$), so it **conserves 100% of matrix state on $D \to R \to D$**, even though single-hop execution through $A_R$ fails!
- `G09 ReaderBridge` acts as an affine quotient projection onto the `10`-dimensional row space $\text{row}(A_D)$: it **discards `100%` of the `246`-dim donor nullspace (`mean norm 2.42–2.54`) on the first hop** (`state_cycle == ||p_null||` when `89/89` admissible), while preserving `100%` immediate execution (`function_cycle_tv = 1e-7` on `89/89`).
