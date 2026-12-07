# Proposal Mechanism Comparison (`P0`–`P6` Across `R5_EXPOSED` and `AR_FRESH`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-B-PROPOSAL-ARMS.json`

## 1. Comprehensive `R5_EXPOSED` Comparison (`320` Supported `1..=6` Gold Entities)

| Arm | Gold Acc | Rate | $\Delta A$ vs `P0` | Cands / Doc | Lost `P0` | Eval ms (batch) |
|---|---:|---:|---:|---:|---:|---:|
| `P0_FROZEN_A0_A1` | `128 / 320` | `0.4000` | `0.0000` | `3.23` | `0` | `5.40` |
| `P1.0_EXHAUSTIVE_1_6` | `320 / 320` | `1.0000` | `+0.6000` | `83.60` | `0` | `4.14` |
| `P2_BF4_GATED_JOIN_B02` | `320 / 320` | `1.0000` | `+0.6000` | `1.39` | `0` | `5.45` |
| `P1.1_P2_BF5_EXHAUSTIVE_CHEAP_B02` | `320 / 320` | `1.0000` | `+0.6000` | `7.35` | `0` | `6.58` |
| `P3_BILOU_GREEDY` | `320 / 320` | `1.0000` | `+0.6000` | `0.73` | `0` | `5.78` |
| `P3_BILOU_CONSTRAINED_DP` | `320 / 320` | `1.0000` | `+0.6000` | `0.73` | `0` | `6.41` |
| `P4_G1_SHAPE` | `320 / 320` | `1.0000` | `+0.6000` | `9.64` | `0` | `5.53` |
| `P4_G2_ASSOCIATION` | `176 / 320` | `0.5500` | `+0.2500` | `0.37` | `32` | `7.20` |
| `P4_G_SHAM` | `192 / 320` | `0.6000` | `+0.3000` | `0.41` | `32` | `9.01` |
| `P5_REPAIR_ON_P0` | `0 / 320` | `0.0000` | `0.0000` | `0.58` | `128` | `8.46` |
| `CONTROL_RANDOM_SAME_BUDGET_B02` | `128 / 320` | `0.4000` | `0.0000` | `7.63` | `0` | `7.95` |
| `P6_UNION_FULL_B03` | `320 / 320` | `1.0000` | `+0.6000` | `12.54` | `0` | `12.79` |

## 2. Comprehensive `AR_FRESH` Comparison (`960` Supported `1..=6` Entities; `1,040` Overall with `80` `AR09` `>6`)

- **`P0_FROZEN_A0_A1`**: `140 / 960` (`0.1458` supported; `0.1346` overall), `1.92` cands/doc, `5.86 ms`.
- **`P1.0_EXHAUSTIVE_1_6`**: `960 / 960` (`1.0000` supported; `0.9231` overall), `43.69` cands/doc, `41,946` intervals (`4.38 ms`).
- **`BF5_B02_0.25`** (`P1.1`): `880 / 960` (**`0.9167`** supported; `0.8462` overall), `+740` unique over `P0`, `7.49` cands/doc, `138.4` entities per `1k` extra cands, **`0` lost `P0`**, `1.0000` nested, `0.5000` lowercase (`5.42 ms`).
- **`BF4_B02_0.25`**: `640 / 960` (`0.6667` supported), `1.88` cands/doc, `80` lost `P0`, `0.0000` lowercase (`5.08 ms`).
- **`P3_BILOU`**: Underperforms `BF5` on diverse/nested `AR_FRESH` (`P3_BILOU_GREEDY: 470/960 = 0.4896`; `P3_BILOU_CONSTRAINED_DP: 550/960 = 0.5729` vs `BF5` `0.9167`) and structurally cannot emit simultaneous nested spans (`AR06` `0.0000` Greedy / `0.5000` DP). Constrained DP (`+80` spans) outperforms Greedy on `AR_FRESH` while tying on `R5`.
- **`P4_G1_SHAPE`**: Strong standalone structural sensor (`850 / 960 = 0.8854` supported; `0.8173` overall, `11.51` cands/doc, `5.51 ms`), recovering `81.25%` lowercase quote/prepositional & `100.0%` nested `AR06` spans (`0` lost `P0`).
- **`P4_G2_ASSOCIATION` vs `P4_G_SHAM`**: `G2` hits `40 / 960` (`0.0417`) vs `G_SHAM` `80 / 960` (`0.0833`).
- **`P6_UNION_B03` / `P6_UNION_NO_REPAIR_B02`**: **`930 / 960` (`0.9688` supported; `0.8942` overall)**, `+790` unique entities over `P0`, `81.25%` lowercase (`AR03`), `100.0%` nested (`AR06`), **`0` lost `P0`**.
- **`CONTROL_RANDOM_SAME_BUDGET_B02`**: `211 / 960` (`0.2198`, `+71` random hits over `P0`, `4.54` cands/doc), far below `BF5`'s `+740`.
