# Cross-Class Corroboration & PhysicalOccurrenceGroup Atlas (`DV-WM-01C` · Stage C2)

> **Exposure Discipline Notice:** All Stage C2 design and screening was conducted on `DA-REG (326)` and controlled integrity fixtures (`IE01..IE16`). `DA-SELECT (160)` (`154 Re-DocRED + 6 clean CRAFT`; `4` tainted CRAFT quarantined; `1,285` Re2 M1 edges stripped) was executed in a single frozen pass and any changed-policy arm on `DA-SELECT` is explicitly labeled **`EXPOSED_DEVELOPMENTAL_SELECT`** until Phase E `DA-FRESH`.

## 1. Natural Cross-Class Overlap Census (`DA-REG 326` & `DA-SELECT 160`)
| Population | Execution Mode | Non-Empty Bundles | Any Overlap Bundles | Same-Class Overlap Bundles | Cross-Class Overlap Bundles | Identical-Span Cross-Class | Partial-Crossing Cross-Class | Title-Alias Cross-Class | Genuine Nested Pairs (Preserved) | Groups Raw Weight > 1.0 | Doc Genuine Nested Entities | Phase B vs C2 Decision Diffs | Unit-Weight Inv OK |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| DA-REG (326) | OFFLINE_SYMMETRIC | 6728 | 129 | 66 | 1 | 0 | 1 | 0 | 85 | 0 | 1407 | 0 | true |
| DA-REG (326) | CAUSAL_PREFIX_ONLY | 4731 | 73 | 38 | 1 | 0 | 1 | 0 | 49 | 0 | 1407 | 0 | true |
| DA-SELECT (160) [EXPOSED_DEV] | OFFLINE_SYMMETRIC | 2075 | 63 | 28 | 0 | 0 | 0 | 0 | 36 | 0 | 497 | 0 | true |
| DA-SELECT (160) [EXPOSED_DEV] | CAUSAL_PREFIX_ONLY | 1482 | 40 | 19 | 0 | 0 | 0 | 0 | 23 | 0 | 497 | 0 | true |

## 2. Phase B (`DR7_SP7_RG3`) vs Phase C (`PhysicalOccurrenceGroup`) Natural Corpus Metrics
| Population | Comparator | Exposure Label | Joint F1 (%) | Delta vs Frozen (pp) | r | l | a | f | Net TP | Net FP | Damage D | CRAFT Added Exact FP | Paired B=2,000 95% CI vs Frozen (pp) | Paired B=2,000 95% CI vs Phase B (pp) |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| DA-REG (326) | DR0_FROZEN_BASELINE | SCREENING_REG | 28.89 | +0.00 | 0 | 0 | 0 | 0 | +0 | +0 | 0 | 0 | — | — |
| DA-REG (326) | DR1_LOCAL_W3_SP7_RG3 | SCREENING_REG | 29.18 | +0.29 | 57 | 16 | 30 | 58 | +41 | -28 | 46 | 0 | — | — |
| DA-REG (326) | DR7_SP7_RG3 (Phase B) | SCREENING_REG | 29.74 | +0.85 | 133 | 14 | 49 | 144 | +119 | -95 | 63 | 0 | — | — |
| DA-REG (326) | DR7_SP7_RG3_PROVENANCE (C2) | SCREENING_REG | 29.74 | +0.85 | 133 | 14 | 49 | 144 | +119 | -95 | 63 | 0 | +0.844 [+0.644, +1.046] (P>0=1.000) | +0.000 [+0.000, +0.000] (P>0=0.000) |
| DA-SELECT (160) | DR0_FROZEN_BASELINE | FROZEN_BASELINE | 34.60 | +0.00 | 0 | 0 | 0 | 0 | +0 | +0 | 0 | 0 | — | — |
| DA-SELECT (160) | DR1_LOCAL_W3_SP7_RG3 | PHASE_B_ANCHOR | 34.98 | +0.37 | 20 | 8 | 15 | 22 | +12 | -7 | 23 | 0 | — | — |
| DA-SELECT (160) | DR7_SP7_RG3 (Phase B) | PHASE_B_INCUMBENT | 35.39 | +0.79 | 31 | 6 | 18 | 34 | +25 | -16 | 24 | 0 | — | — |
| DA-SELECT (160) | DR7_SP7_RG3_PROVENANCE (C2) | EXPOSED_DEVELOPMENTAL_SELECT | 35.39 | +0.79 | 31 | 6 | 18 | 34 | +25 | -16 | 24 | 0 | +0.784 [+0.319, +1.276] (P>0=1.000) | +0.000 [+0.000, +0.000] (P>0=0.000) |

- **Phase C Provenance vs Local Window (`DR1_LOCAL_W3`) B=2,000 CI:**
  - `DA-REG (326)`: +0.560 [+0.395, +0.722] (P>0=1.000)
  - `DA-SELECT (160)` (`EXPOSED_DEVELOPMENTAL_SELECT`): +0.410 [+0.131, +0.741] (P>0=0.998)

## 3. Source-Stratified Breakdown (`DR7_SP7_RG3_PROVENANCE` Offline)
| Stratum | Docs | Joint F1 Frozen (%) | Joint F1 C2 (%) | Delta (pp) | r | l | a | f | Damage D |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| GUM_226 | 226 | 23.86 | 24.51 | +0.65 | 61 | 5 | 31 | 71 | 36 |
| LitBank_100 | 100 | 36.82 | 37.98 | +1.16 | 72 | 9 | 18 | 73 | 27 |
| CRAFT_clean_6 | 6 | 0.00 | 0.00 | +0.00 | 0 | 0 | 2 | 0 | 2 |
| ReDocRED_154 | 154 | 37.17 | 38.02 | +0.85 | 31 | 6 | 16 | 34 | 22 |
