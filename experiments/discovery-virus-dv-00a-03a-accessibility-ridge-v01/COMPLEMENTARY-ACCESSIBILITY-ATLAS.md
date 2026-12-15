# Complementary Accessibility Atlas (`P6` Unions & Leave-One-Out)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-B-PROPOSAL-ARMS.json`

## 1. Leave-One-Out Complementarity (`AR_FRESH`, `960` Supported `1..=6` Gold Entities)

| Union Configuration | Accessible Supported | Supported Rate | Unique Over `P0` ($\Delta A$) | Cands / Doc | Lowercase `AR03` | Nested `AR06` | `P0` Lost |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`P6_UNION_FULL_B03`** | **`930 / 960`** | **`0.9688`** | **`+790` (`+0.8229`)** | `13.26` | `0.8125` | `1.0000` | **`0`** |
| `P6_LOO_NO_REPAIR` | `930 / 960` | `0.9688` | `+790` (`+0.8229`) | `13.26` | `0.8125` | `1.0000` | `0` |
| `P6_LOO_NO_BF` | `850 / 960` | `0.8854` | `+710` (`+0.7396`) | `12.80` | `0.8125` | `1.0000` | `0` |
| `P6_LOO_NO_GEOM` | `720 / 960` | `0.7500` | `+580` (`+0.6042`) | `3.94` | `0.5000` | `0.5000` | `0` |
| `P2_BF5_EXHAUSTIVE_CHEAP_B02` | `880 / 960` | `0.9167` | `+740` (`+0.7708`) | `7.49` | `0.5000` | `1.0000` | `0` |

**Complementary Attribution (`AR-H05: SUPPORTED_WITHIN_SCOPE`):** Removing `G1_SHAPE` (`P6_LOO_NO_GEOM`) loses `210` gold entities (chiefly lowercase & nested cues); removing `BF5` (`P6_LOO_NO_BF`) loses `80` entities; removing `P5` (`P6_LOO_NO_REPAIR`) loses `0`. Combining `P0 + BF5 + G1_SHAPE` recovers **`930 / 960` (`96.88%`)** with zero `P0` loss (`AR-G2` passed).

## 2. Per-Family Breakdown (`AR01..AR12`, `P6_UNION_FULL_B03`)

| Family | Supported `1..=6` Gold | `P6` Accessible | Unique Over `P0` | Supported Rate |
|---|---:|---:|---:|---:|
| `AR01_unseen_literal_anchors` | `80` | `80` | `+40` | `1.0000` |
| `AR02_unseen_constructions` | `80` | `80` | `+60` | `1.0000` |
| `AR03_lowercase_ordinary_names` | `80` | `50` | `+50` | **`0.6250`** |
| `AR04_unfamiliar_singletons` | `80` | `80` | `+80` | `1.0000` |
| `AR05_multitoken_partial` | `80` | `80` | `+80` | `1.0000` |
| `AR06_nested_overlapping_adjacent` | `240` | `240` | `+240` | `1.0000` |
| `AR07_dialogue_quotes_markdown` | `80` | `80` | `+80` | `1.0000` |
| `AR08_technical_identifiers` | `80` | `80` | `0` (`A0`/`P0` covered) | `1.0000` |
| `AR09_long_spans_gt6` | `0` (`80 >6` overall) | `0` (`0/80 >6`) | `0` | `0.0000` (>6 length bound) |
| `AR10_entity_free_docs` | `0` (`80` non-entities) | `—` | `—` | `—` |
| `AR11_high_density_distractors` | `80` | `80` | `+80` | `1.0000` |
| `AR12_mixed_cohorts_unicode` | `80` | `80` | `+80` | `1.0000` |
