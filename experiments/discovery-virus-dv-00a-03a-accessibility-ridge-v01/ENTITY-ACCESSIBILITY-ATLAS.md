# Entity Accessibility Atlas (`AR-A0` & `AR-A1`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-A-ACCESSIBILITY-ANATOMY.json`, `artifacts/receipts/STAGE-B-PROPOSAL-ARMS.json`

## 1. Parent Baseline Reconstruction (`AR-A0`)

Exact parity verified against `DV-00A.2R`:
- `DEV_ORIGINAL` (`Split::Eval`, `960` docs): `1,040 / 1,040` mentions accessible (`784 / 784` gold entities), `A3_LOGISTIC` `TP_j = 775, FP_j = 110, FN_j = 9, eF1 = 0.9287` (`0.9765` at calibrated `tau_exist = 0.95`).
- `R5_EXPOSED` (`seed = 777`, `480` docs): status explicitly retained as **`EXPOSED_DEVELOPMENTAL_CHALLENGE`** (`sha256: 7d8f1ceec24af501e0cc205ff21588e78683eb1a57cfc1510227ed89b6826c1b`).

## 2. Exact Entity-Only Occurrence Census on `R5_EXPOSED` (`AR-A1`)

| Population Slice | Gold Count | Frozen `P0` (`A0+A1`) Accessible | `P0` Rate | Exhaustive `1..=6` Accessible | Exhaustive Rate |
|---|---:|---:|---:|---:|---:|
| All annotated target mentions | `480` | `144` | `0.3000` (`30.0%`) | `480` | `1.0000` |
| **Gold entities (entity-only denominator)** | **`320`** | **`128`** | **`0.4000` (`40.0%`)** | **`320`** | **`1.0000`** |
| Gold non-entities | `160` | `16` | `0.1000` (`10.0%`) | `160` | `1.0000` |
| Novel entities | `320` | `128` | `0.4000` | `320` | `1.0000` |
| Singleton entities | `320` | `128` | `0.4000` | `320` | `1.0000` |
| Familiar-surface entities | `0` | `0` | `—` | `0` | `—` |
| Unfamiliar-surface entities | `320` | `128` | `0.4000` | `320` | `1.0000` |
| Single-token entities | `0` | `0` | `—` | `0` | `—` |
| Multi-token entities (`>= 2` tokens) | `320` | `128` | `0.4000` | `320` | `1.0000` |
| Supported-length (`1..=6` tokens) entities | `320` | `128` | `0.4000` | `320` | `1.0000` |
| Out-of-scope length (`> 6` tokens) entities | `0` | `0` | `—` | `0` | `—` |

**Exact answer:** Frozen `P0`'s entity-only accessibility on `R5` is **`128 / 320` (`40.0%`)**, distinct from the all-target denominator `144 / 480` (`30.0%`, which includes `16 / 160` accessible non-entities).

## 3. Baseline `P0` Accessibility on `AR_FRESH` (`960` docs, `seed = 2026`)

- **All gold entities (overall denominator including `AR09` `> 6`):** `140 / 1,040` (`0.1346`, `13.46%`)
- **Supported-length (`1..=6` tokens, excluding `80` `AR09` entities):** `140 / 960` (`0.1458`, `14.58%`)
- **Exhaustive `1..=6` reference:** `960 / 960` (`1.0000` on `1..=6`; `960 / 1,040 = 0.9231` overall because `80` `AR09` entities exceed 6 tokens).
