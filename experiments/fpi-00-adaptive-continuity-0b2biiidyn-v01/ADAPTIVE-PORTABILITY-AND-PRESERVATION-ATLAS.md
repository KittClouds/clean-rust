# Adaptive Portability & Preservation Atlas (`4,000`-Rep Crossed Cluster Contrasts)

Primary decision rules evaluated across all 4 `(direction x stratum)` panels (`Pop_K_Canon_216`: `27` clusters; `Pop_G_Coord_85`: `26` transformed / `27` original rule clusters).

## 1. Key Contrasts on Resolving Branch (`D05_Dual_Core_Proj` — Primary Dual Arm)

| Panel | Contrast | Raw Admitted Diff | `4,000`-Rep Cluster Bootstrap `[CI95]` | Outcome |
|---|---|---:|---:|---|
| `04->05 Pop_K` | `D05 - D05_Frozen` (Unr Acc / CLL) | `-0.0775 / +0.1116` | `-0.0775 [-0.1354, -0.0231]` / `+0.1116 [+0.0315, +0.1964]` | **FAIL** (worse than Frozen) |
| `04->05 Pop_K` | `D05 - D00_Empty` (Unr Acc / CLL) | `-0.0966 / +0.1801` | `-0.0966 [-0.1597, -0.0353]` / `+0.1801 [+0.0922, +0.2759]` | **FAIL** (worse than Empty) |
| `04->05 Pop_K` | `D05 - D02_G10` (Unr Acc / CLL) | `-0.0440 / +0.0138` | `-0.0440 [-0.0781, -0.0150]` / `+0.0138 [-0.0178, +0.0529]` | **Negative vs G10** |
| `04->05 Pop_K` | `D05 - D07_RndNull` (Unr Acc / CLL) | `+0.0098 / -0.0445` | `+0.0098 [-0.0133, +0.0324]` / `-0.0445 [-0.0981, +0.0062]` | **Inconclusive vs Random** |
| `04->05 Pop_G` | `D05 - D05_Frozen` (Unr Acc / CLL) | `-0.1176 / +0.1715` | `-0.0720 [-0.1568, +0.0126]` / `+0.1363 [+0.0431, +0.2369]` | **FAIL** (`orig_rule`: `-0.1217` acc) |
| `04->05 Pop_G` | `D05 - D02_G10` (Unr Acc / CLL) | `-0.0382 / +0.0449` | `-0.0319 [-0.0960, +0.0188]` / `+0.0508 [+0.0038, +0.1042]` | **Negative vs G10** |
| `05->04 Pop_K` | `D05 - D05_Frozen` (Unr Acc / CLL) | `-0.0558 / +0.1050` | `-0.0582 [-0.1213, -0.0046]` / `+0.1061 [+0.0453, +0.1806]` | **FAIL** |
| `05->04 Pop_K` | `D05 - D02_G10` (Unr Acc / CLL) | `+0.0093 / -0.0609` | `+0.0093 [-0.0150, +0.0353]` / `-0.0613 [-0.0991, -0.0277]` | Partial CLL win over G10 |
| `05->04 Pop_K` | `D05 - D07_RndNull` (Unr Acc / CLL) | `+0.0209 / -0.1047` | `+0.0208 [-0.0070, +0.0498]` / `-0.1074 [-0.1866, -0.0381]` | Partial CLL win over Random |
| `05->04 Pop_G` | `D05 - D05_Frozen` (Unr Acc / CLL) | `-0.0456 / +0.1075` | `-0.0452 [-0.1114, +0.0083]` / `+0.0857 [+0.0240, +0.1651]` | **FAIL** |
| `05->04 Pop_G` | `D05 - D02_G10` (Unr Acc / CLL) | `+0.0529 / -0.0561` | `+0.0442 [+0.0028, +0.0872]` / `-0.0526 [-0.0952, -0.0199]` | Positive vs G10 (`orig`: `+0.0535`) |
| `05->04 Pop_G` | `D05 - D07_RndNull` (Unr Acc / CLL) | `+0.0838 / -0.1294` | `+0.0550 [-0.0145, +0.1207]` / `-0.1205 [-0.2030, -0.0455]` | Partial win over Random |

- **Exact Verdict:** Across **0 / 4** panels does any constrained cross-seed bridge (`D01, D02, D04, D05, D06, D08`) achieve positive continuation over its own Frozen baseline or Empty baseline. Even in `05 -> 04` where `D05` consistently beats `D02` and `D07`, it stays far below `D05_Frozen` (`1.218–1.243` vs `1.110–1.138` CLL) and native `D11_Recip_Clean_P` (`0.721–0.743` CLL).
