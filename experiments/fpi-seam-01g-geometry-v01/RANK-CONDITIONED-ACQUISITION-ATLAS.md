# Rank-Conditioned & Multi-Population Acquisition Atlas (`FPI-SEAM-01G`)

## 1. Strict `TUNE -> TUNE` Novelty Admission & Unconditional Populations (`Gates 02 & 12`)
All candidate operations come exclusively from `27 DEV_TUNE` rules (`54 DEV_CONFIRM` unmaterialized):

| Population | Candidate Count | Basis Policy | Admitted Strict `TUNE -> TUNE` | `F-KP` `s04 / s05` Acc / CLL | `F-P` `s04 / s05` Acc / CLL |
|---|---:|---|---:|---|---|
| `Fresh_Canon_Full_108` | `108` | Lex `G03` | Uncond `108` | `0.9948 / 0.0115` ; `1.0000 / 0.0061` | `0.8970 / 0.4279` ; `0.9317 / 0.3208` |
| `Fresh_Coord_G1_Orig_108` | `108` | Lex `G03` | `16` Lex (all `108` orig TUNE) | `1.0000 / 0.0063` ; `1.0000 / 0.0063` | `0.8970 / 0.4145` ; `0.9601 / 0.2785` |
| `Fresh_Geom_648` | `648` | Lex `G03` | **`67` Strict Lex (`>= 54`)** | Uncond `0.9988` / `1.0000`; **Strict Lex `1.0000 / 0.0049` ; `1.0000 / 0.0054`** | Uncond `0.9201` / `—`; **Strict Lex `0.9030 / 0.4139` ; `0.9468 / 0.3015`** |
| `Fresh_Geom_648` | `648` | Arrival `G05` | **`62` Strict Arr (`>= 54`)** | **Strict Arr `1.0000 / 0.0024` ; `1.0000 / 0.0095`** | **Strict Arr `0.8327 / 0.5076` ; `0.9254 / 0.3585`** |
| `Fresh_Geom_648` (`Lex ∩ Arr`) | `648` | Joint Strict | `4` (`G03 vs G05` joint diff) | `0.0000` acc diff (`s04/s05`) | `0.0000` (`s04`), `-0.0781` (`s05`) |

## 2. Rank-Conditioned Step Progression & Redundant Preservation (`F-KP G03` on `Fresh_Canon_Full_108`, `Gates 07 & 08`)
For `G03`, support rank progresses monotonically `0 -> 1 -> 2 -> 3 -> 4 -> 5` across steps `0..5`:

| Boundary (`Rank`) | `F-KP_s20261204` Acc / CLL / KL Regret | `F-KP_s20261205` Acc / CLL / KL Regret |
|---|---|---|
| Step `0` (`Rank 0`) | `0.3247 / 1.0986 / 0.0000` | `0.3247 / 1.0986 / 0.0000` |
| Step `1` (`Rank 1`) | `0.3275 / 1.0989 / 0.000119` | `0.3229 / 1.0986 / 0.000197` |
| Step `2` (`Rank 2`) | `0.3241 / 1.0899 / 0.001386` | `0.3339 / 1.0906 / 0.001013` |
| Step `4` (`Rank 4`) | `0.5069 / 0.8087 / 0.017401` | `0.5231 / 0.7984 / 0.023660` |
| Step `5` (`Rank 5`, full!) | **`1.0000 / 0.018749 / 0.018749`** | **`1.0000 / 0.018302 / 0.018302`** |
| Step `8` (`Rank 5 + 3 red`) | `0.9948 / 0.011537 / 0.011537` | **`1.0000 / 0.006135 / 0.006135`** |

- **Redundant Preservation (`Gate 08`, Step `5 -> 8`):** `F-KP_s05` maintains `1.0000 -> 1.0000` while dropping CLL from `0.018302 -> 0.006135` (`mean_max_dP_5_to_8 = 0.016890`); `F-P` exhibits slight redundant drift (`0.9225 -> 0.8970` `s04`, `0.9653 -> 0.9317` `s05`).
