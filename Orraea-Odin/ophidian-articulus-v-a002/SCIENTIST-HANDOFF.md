# SCIENTIST HANDOFF · `ophidian-articulus-v-a002` (for Luz · Scientist 1)

## Disposition

**`COMPLETE__RECONCILIATION_READY_FOR_SCIENTIFIC_REVIEW`** · **Authority:** `proposed` · **Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

## What A002 Established

1. **The living anatomy is real and causally verified (`PF-01..PF-15` PASS):** `Tw2_Walsh_Ep` (`wv.fwht_column`) + `Tw2_Cap_Ep` (`cap.cap_pred`/`cap_observe_online`) + `TileChip` `Axon_Packet_64` CRC32 delay pipes executed `394.3M` live ticks (`5.4M/s`, `8.7M pkts/s`). Physical sever (`255→135`), quiesce (`255→135`), payload flip (`100%`), CRC tamper (`384/384` dropped), 1-tick delay (`255→137`), and no-feedback (`113`) all behave strictly causally.
2. **Causal state dissociation (`V` vs `J`) survives live embodiment:** Between `D0_STILLWATER` (`tau_B=512`) and `D1_TEMPEST` (`tau_B=217`), `T2_VISC_ONLY` transferred `T_probe=1.1134`, `T_interval=1.0897`, `T_net=0.4681`, `T_hits=0.4994`, while `T3_UTIL_ONLY` transferred **`0.0000` on every metric**. Task knowledge `K` (`T4`) accounted for `0.4370` of net utility transfer.
3. **`V6`'s effect is 100% schedule-mediated:** `S3_STATIC_TIME_ID == S0_NATURAL_V6` identically on both `N1_H5` (`361,114`) and `N1_H7` (`340,149`), and `S4` (giving `V6` static `V5`'s schedule) *outperformed* natural `V6` (`+8,854` on `H5`, `+12,659` on `H7`).

## What A002 Disproved / Corrected

1. **`V6` superiority over UCB / static baselines does NOT hold after reconciliation:** Fixing `S=16` `Q4` scale + equalizing `L=8` promoted `V4_FRESH_UCB` by `+50,904` (`R0→R1` on `H7`). On live `N1`, **`V4_FRESH_UCB` beat `V6` on every `E0..E6` generator** (`E2`: `-16,623`, `d=-1.829`), on **`H8R_EXILE_RECON`** (`296,888` vs `288,504`), and on **`H8_HIST_N1`** (`307,809`, overturning A001's confounded `V3 > V4` order). Optimized static `V5*` (`tau=256`, replacing resonant `tau=192`) beat `V6` on `E0..E6` (`E2`: `-3,737`, `d=-0.372`), though **`V6` narrowly edged `V5*` on `E7_STATIONARY` (`+1,886`) and unseen `H8R` (`+2,165` `N1`, `+2,895` `R1`)**.
2. **Relationship-specific viscosity is NOT supported:** `T8_REL_SHUFFLE` (`0.6215`) and `T9_RAND_VISC_MAG` (`0.5980`) beat `T2_VISC_ONLY` (`0.4681`); `D_DISC_REL_SHUFFLE` (`tau_B=469`, `tau_COOP=400`) changed net utility by `+15` (`0.009%`).
3. **Reduced-model numerical & ordinal correspondence failed:** Live `Tw2_Cap_Ep`'s 1-shot overwrite simultaneously boosted clean `H7` switching (`V3`: `+59,026`) and degraded corrupted `H1` (`V3`: `-39,653`).

## What Motivates `PERMEABILITAS` (Not Started)

1. **`D2_DESERT` noise-softening paradox:** Under pure coin-flip `VOID`, `V_ASYM`'s sharp `nu >> 2` release reacts to lucky 8-tick blips, collapsing `tau_B` to `151` (more probe-happy than Stillwater's `512`!). A permeability/plasticity gate that distinguishes sustained gain from 8-tick noise bursts is directly motivated.
2. **Epistemic rigidity vs silent-bloom sustainability:** `V4_FRESH_UCB` won net utility yet sustained only `12%` of `H8R` silent blooms (`V3`: `6%`), whereas `V6` sustained `34%` (and `V1` `57%`, `V5*` `53%`) at the cost of slower `H5` adoption (`Ta_rmst = 1,567` vs `V5` `638`).
3. **Global scalar vs relationship-specific state:** Future `PERMEABILITAS` should explicitly test whether a relationship-specific state can earn its complexity over a single global scalar resistance.
