# DISCOVERY EVENT CONTRACT (`REC-07`)

Three separately observable stages replace `a001`'s visitation-only `bloom_disc`:

1. **Visitation (`T_v`):** first tick `t >= t0` executing target relationship (`REL_B` on `H5_SILENT_BLOOM`, `REL_COOP` silent bloom on `H8R_EXILE_RECON`).
2. **Recognition (`T_r`):** first tick `t >= T_v` with observable internal event `recog_flag_rel == target_rel` (`gain_q4 > 64` at probe close).
3. **Adoption (`T_a`):** first tick `t >= T_r` where `incumb_rel == target_rel`. Sustained adoption requires **`OP2_SUSTAIN_DWELL = 64`** consecutive ticks as incumbent (frozen before `H8R`).

## Outcome Categories & Censoring

Every lifetime receives one classification: `UNVISITED`, `VISITED_UNRECOGNIZED`, `RECOGNIZED_UNADOPTED`, `ADOPTED_TRANSIENT`, `ADOPTED_SUSTAINED`, `FALSE_RECOGNITION`, or `FALSE_ADOPTION`. Right-censored latencies are reported as both conditional means (`tv_c`, `tr_c`, `ta_c`) and restricted mean survival latencies (`tv_r`, `tr_r`, `ta_r` censored at horizon `T - t0`).

## Bit-Exact `H5_SILENT_BLOOM` Observational Equivalence

Verified in `PF-13`: `P_{E_0}(H_A) == P_{E_1}(H_A)` bit-for-bit over 4,096 ticks (strictly separated RNG streams `rng_in`, `rng_trans`, `rng_na`, `rng_nb`, `rng_aux`).
