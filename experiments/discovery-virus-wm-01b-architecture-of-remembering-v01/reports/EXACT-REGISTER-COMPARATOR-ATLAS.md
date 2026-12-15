# Exact Register Comparator Atlas (`DR0–DR7` & `DrUnrestrictedRef`)

- **Population:** `DA-REG` (`326` docs, exploratory screening) and `DA-SELECT` (`160` clean docs = `154 Re-DocRED + 6 CRAFT`, frozen prospective comparison)
- **Bootstrap:** Paired `B=2,000` grouped component bootstrap (`seed=20261206`)

## 1. `DA-REG` (`326` Docs) Comparator Comparison (Offline, `SP7` except `DR6: SP4`)

| Comparator | Joint F1 | `Delta Joint F1 (95% CI)` | `GUM (226)` | `LitBank (100)` | `r` | `l` | `a` | `f` | Peak Mem (B) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DR0_FROZEN_BASELINE` | 28.89% | `+0.00 pp` | `+0.00 pp` | `+0.00 pp` | 0 | 0 | 0 | 0 | 264 |
| `DR1_LOCAL_W3` (`<=3` sents) | 29.19% | `+0.30 pp [+0.20, +0.42]` | `+0.26 pp` | `+0.37 pp` | 60 | 17 | 31 | 62 | 1,089,295 |
| `DR2_OBS_DOC_STATS` (OOF priors) | 28.89% | `-0.00 pp [-0.06, +0.06]` | `-0.02 pp` | `+0.02 pp` | 22 | 0 | 133 | 0 | 8,456 |
| `DR3_EXACT_SURFACE` (`AQ0`) | 29.99% | `+1.10 pp [+0.84, +1.36]` | `+0.85 pp` | `+1.49 pp` | 188 | 34 | 58 | 185 | 541,923 |
| `DR4_SOFT_STRUCT_ALIAS` (`AQ0..5`) | 30.12% | `+1.23 pp [+0.98, +1.50]` | `+0.96 pp` | `+1.65 pp` | 204 | 32 | 70 | 212 | 1,047,327 |
| `DR5_RECENCY_CONDITIONED` | 29.57% | `+0.67 pp [+0.51, +0.83]` | `+0.48 pp` | `+0.97 pp` | 106 | 11 | 40 | 114 | 1,089,295 |
| `DR6_COMPETING_SCOPED` (`SP4`) | 29.53% | `+0.64 pp [+0.48, +0.81]` | `+0.44 pp` | `+0.94 pp` | 119 | 24 | 92 | 128 | 1,089,295 |
| `DR7_BOUNDED_MULTI_WITNESS` (`k=4, R=4`) | 29.82% | `+0.93 pp [+0.71, +1.15]` | `+0.77 pp` | `+1.18 pp` | 149 | 18 | 56 | 158 | 1,089,295 |
| `DR_UNRESTRICTED_REF` (`k=all, R=all`) | 30.00% | `+1.11 pp [+0.88, +1.35]` | `+0.84 pp` | `+1.53 pp` | 187 | 31 | 69 | 195 | 1,090,999 |

## 2. `DA-SELECT` (`160` Clean Docs) Prospective Frozen Comparison

| Comparator | Joint F1 | `Delta Joint F1 (95% CI)` | `ReDocRED (154)` `Delta` | `ReDocRED` `P_cons / P_ver` (`unk`) | `CRAFT (6)` `Exact P` / `J_pred` | `r / l / a / f` | Max Peak Mem (B) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `DR0_FROZEN_BASELINE` | 34.60% | `+0.00 pp` | `+0.00 pp` | `37.45% / 38.84% (97)` | `32.87% / 405` | `0 / 0 / 0 / 0` | 264 |
| `DR1_LOCAL_W3_OFFLINE` | 34.94% | `+0.34 pp [-0.08, +0.79]` | `+0.36 pp [-0.10, +0.81]` | `37.77% / 39.18% (98)` | `32.87% / 405` | `22 / 11 / 18 / 24` | 4,692,588 |
| `DR2_OBS_DOC_STATS` | 34.22% | `-0.38 pp [-0.55, -0.22]` | `-0.45 pp [-0.64, -0.28]` | `36.44% / 37.85% (104)` | `32.87% / 405` | `3 / 0 / 73 / 0` | 16,648 |
| `DR3_EXACT_SURFACE` | 35.27% | `+0.67 pp [+0.19, +1.16]` | `+0.72 pp [+0.22, +1.26]` | `38.12% / 39.58% (100)` | `32.87% / 407` | `37 / 16 / 21 / 36` | 3,515,612 |
| `DR4_SOFT_STRUCT_ALIAS` | 35.36% | `+0.76 pp [+0.27, +1.27]` | `+0.82 pp [+0.28, +1.38]` | `38.21% / 39.65% (99)` | `32.87% / 406` | `41 / 17 / 27 / 43` | 4,676,724 |
| `DR5_RECENCY_CONDITIONED` | 35.16% | `+0.56 pp [+0.10, +1.02]` | `+0.59 pp [+0.10, +1.12]` | `37.99% / 39.41% (98)` | `32.87% / 406` | `26 / 8 / 18 / 27` | 4,692,588 |
| `DR6_COMPETING_SCOPED` | 35.40% | `+0.79 pp [+0.30, +1.32]` | `+0.86 pp [+0.36, +1.41]` | `38.16% / 39.61% (100)` | `32.87% / 409` | `46 / 18 / 44 / 48` | 4,692,588 |
| `DR7_BOUNDED_MULTI_WITNESS` | 35.32% | `+0.72 pp [+0.22, +1.24]` | `+0.77 pp [+0.23, +1.34]` | `38.17% / 39.61% (99)` | `32.87% / 407` | `32 / 9 / 22 / 36` | 4,692,588 |
| `DR_UNRESTRICTED_REF` | 35.31% | `+0.71 pp [+0.18, +1.27]` | `+0.76 pp [+0.18, +1.35]` | `38.13% / 39.57% (99)` | `32.87% / 406` | `40 / 17 / 31 / 43` | 4,717,805 |

## Key Conclusions

1. **`DR2_OBS_DOC_STATS` falsifies the global doc-prior hypothesis:** Document-level base-rate stats add pure noise (`-0.00 pp` on `DA-REG`, `-0.38 pp [-0.55, -0.22]` on `DA-SELECT`, `a=73` false positives). Entity-specific witness keys are essential.
2. **Bounded `DR7` (`k_read=4, R=4`) matches or slightly exceeds `DR_UNRESTRICTED_REF` on `DA-SELECT`** (`+0.72 pp` vs `+0.71 pp`) with **nearly half the lost TPs** (`l=9` vs `17`) and strict `R=4` per-key bounds (`511` evictions on `DA-SELECT`, `mean_peak = 147,240 B`).
3. **`DR5` recency decay sacrifices recall for safety:** `l=8` (lowest damage among `DR3..DR7`) at the cost of lower rescue (`r=26` vs `32..46`).
