# Accessibility-Budget Pareto Frontier (`Stage D`: `B01..B05`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-D-FRONTIER.json`

## 1. Frontier Protocol

Score thresholds are frozen strictly on `Split::Calibration` targeting `[0.10, 0.25, 0.50, 1.00, Unrestricted]` spans/token, then evaluated untouched on `AR_FRESH` (`9,591` tokens, `960` supported `1..=6` entities, `1,040` total entities). All `P0` candidates remain protected (`lost_p0_entities = 0` in `P6` and `BF5`).

## 2. Measured Frontier (`AR_FRESH`)

| Arm & Operating Point | Cal Cutoff | Realized Cands/Tok | Total Cands | Deferred Cands | Gold Lost to Deferral | Supported `1..=6` Acc | Overall Acc | $\Delta A$ vs `P0` | Entities / 1k Extra Cands |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `BF5_B01_0.10` | `-4.580` | `0.3188` | `3,058` | `33,113` | `228` | `0.7500` (`720`) | `0.6923` | `+0.6042` | **`477.8`** |
| **`BF5_B02_0.25`** | `-5.580` | `0.7497` | `7,190` | `28,981` | `68` | **`0.9167` (`880`)** | `0.8462` | `+0.7708` | `138.4` |
| `BF5_B03_0.50` | `-7.213` | `1.4241` | `13,659` | `22,512` | `59` | `0.9260` (`889`) | `0.8548` | `+0.7802` | `63.4` |
| `BF5_B04_1.00` | `-8.687` | `2.2495` | `21,575` | `14,596` | `27` | **`0.9594` (`921`)** | `0.8856` | `+0.8135` | `39.6` |
| `BF4_B01..B04` | `-4.502` | `0.1884` | `1,807` | `910` | `0` | `0.6667` (`640`) | `0.6154` | `+0.6042` | `—` |
| `P6_UNION_B01_0.10` | `+2.830` | `1.0132` | `9,718` | `27,093` | `308` | `0.6667` (`640`) | `0.6154` | `+0.5208` | `63.5` |
| **`P6_UNION_B02_0.25`** | `-4.027` | `1.3269` | `12,726` | `24,085` | `18` | **`0.9688` (`930`)** | **`0.8942`** | **`+0.8229`** | `72.6` |
| `P6_UNION_B03_0.50` | `-7.276` | `2.0224` | `19,397` | `17,414` | `18` | `0.9688` (`930`) | `0.8942` | `+0.8229` | `45.0` |
| `P6_UNION_B04_1.00` | `-8.909` | `2.6278` | `25,203` | `11,608` | `18` | `0.9688` (`930`) | `0.8942` | `+0.8229` | `33.8` |

## 3. Pareto Interpretation

1. **`BF5_B01` achieves peak density efficiency (`477.8` recovered gold entities per 1,000 extra candidates)** at `3,058` cands (`75.0%`), whereas **`BF5_B02` reaches `91.67%` (`880/960`)** at `7,190` cands (`6.79 ms` eval batch).
2. **`P6_UNION_B02` is the global knee of the accessibility frontier:** raising accessibility to **`930/960` (`96.88%`, `81.25%` lowercase, `100%` nested)** at `12,726` candidates (`1.33` cands/tok). Expanding further (`B03`, `B04`) adds `6.7k–12.5k` background candidates with `0` additional gold span recovery.
