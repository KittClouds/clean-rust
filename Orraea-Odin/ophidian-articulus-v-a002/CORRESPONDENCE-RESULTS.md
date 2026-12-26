# CORRESPONDENCE RESULTS · `R0 → R1 → N1` (`REC-11`)

## Key Findings (EMA_Q4, `L=8`, `CLEAN`)

| Arm | `H5` `R0` | `H5` `R1` | `H5` `N1` | `H7` `R0` | `H7` `R1` | `H7` `N1` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `V1_FIXED_RATE` | 370,293 | 370,465 | 370,258 | 326,762 | 326,740 | 323,687 |
| `V2_COMPETENCE` | 344,868 | 344,915 | 344,965 | 347,285 | 347,263 | 353,068 |
| `V3_CUM_UCB` | 337,048 | 332,762 | 327,402 | 299,252 | 296,792 | **355,818** |
| `V4_FRESH_UCB` | 336,756 | 342,328 | 341,612 | 303,332 | **354,236** | **355,868** |
| `V5_FIXED_VISC` | 369,405 | 368,948 | 370,106 | 378,760 | 378,643 | 352,789 |
| `V6_ACQ_VISC` | 353,991 | 353,409 | 358,488 | 355,556 | 355,444 | 340,285 |
| `V8_DISC_UCB` | — | 349,119 | 343,586 | — | 346,235 | 330,774 |

## Correspondence Levels

| Level | Preserved? | Explanation |
| --- | --- | --- |
| Numerical | **NO** | `N1 - R1` for `V6` on `E2_RAND_DWELL` = **`-6,176.96`** (95% CI `[-7,283.86, -5,036.19]`, `d = -0.683`). On `H1_SYNERGIA CORRUPTED`, `V3` drops `350,385 → 310,732` (`-39,653`) due to real `Tw2_Cap_Ep` 1-shot overwrite variance (`2p(1-p)`). |
| Ordinal | **NO** | Instrument reconciliation (`R0→R1`) jumped `V4_FRESH_UCB` on `H7` by **`+50,904`**, and embodiment (`R1→N1`) jumped `V3_CUM_UCB` on `H7` by **`+59,026`** (instant 1-shot adaptation inside `Tw2_Cap_Ep`!), flipping the `H7` winner from `V5` to `V4`/`V3`. |
| Mechanistic | **YES** | Schedule mediation (`S3 == S0`), twin dissociation (`T2` vs `T3 = 0.0000`), and `H5` silent-bloom visitation advantage over `V3`/`V4` ALL survived live embodiment. |
| Developmental | **YES** | Twins diverged sharply under `D0` (`tau_B = 512`) vs `D1` (`tau_B = 217`), with unexpected `D2_DESERT` softening (`tau_B = 151`) caused by `V_ASYM` responding to random 8-tick coin-flip blips. |
| Transfer | See `TRANSFER-RESULTS.md` | Pending sealed `H8R_EXILE_RECON` completion (`task-15902`). |
