# NEGATIVE RESULTS · `ophidian-articulus-v-a002`

Preserved first-class per commission charter and `AGENTS.md`:

1. **`V6_ACQ_VISC` loses to `V4_FRESH_UCB` on EVERY nonstationary generator `E0..E6` (live `N1`):**
   - `E2_RAND_DWELL` (`n=256` paired lives): `V6 - V4 = -16,622.54` (`[-17,746.07, -15,534.93]`, `d = -1.8287`).
   - `V6 - V3 = -13,268.73` (`d = -1.2830`).
   - `V6` won ONLY on `E7_STATIONARY` (`398,242` vs `V5*` `396,356` vs `V4` `392,533`).
2. **`V6_ACQ_VISC` loses to dev-optimized static `V5*` (`tau=256`) on `E0..E6`:**
   - `E2_RAND_DWELL`: `V6 - V5* = -3,737.31` (`[-4,998.61, -2,492.65]`, `d = -0.3721`).
   - Static `V5`'s schedule (`S4`) beats `V6`'s natural schedule (`S0`) by `+8,854` on `H5` and `+12,659` on `H7`.
3. **Epistemic rigidity on `H5_SILENT_BLOOM` (`N1`, `L=8`, `CLEAN`):**
   - Although `V6` visits (`100%`) and recognizes (`99%`) silent blooms far better than `V3` (`11%`) and `V4` (`32%`), its restricted mean adoption latency `Ta_rmst = 1,567` ticks is **2.46× slower** than `V5` (`638`) and **4.35× slower** than `V1` (`360`), with lower sustained adoption (`77%` vs `V5` `85%` vs `V1` `100%`).
4. **Relationship-specific viscosity specificity failed:**
   - `T8_REL_SHUFFLE` (`0.6215` net transfer) and `T9_RAND_VISC_MAG` (`0.5980`) both exceeded `T2_VISC_ONLY` (`0.4681`).
   - On `D_DISC_REL_SHUFFLE`, swapping `REL_B` (`tau=469`) and `REL_COOP` (`tau=400`) changed net utility by only `+15` (`0.009%`).
5. **`D2_DESERT` (pure coin-flip `VOID`) collapsed `V_ASYM` viscosity downward (`tau_B = 151` vs `D0 = 512`):**
   - Occasional 8-tick lucky blips trigger `V_ASYM`'s sharp `nu >> 2` release on pure noise, making a Desert-raised twin *more* probe-happy than a Stillwater twin.
6. **Reduced-model numerical & ordinal correspondence failed (`REC-11`):**
   - `N1 - R1` for `V6` on `E2`: **`-6,176.96`** (`d = -0.683`).
   - On `H1_SYNERGIA CORRUPTED`, `Tw2_Cap_Ep`'s 1-shot overwrite lost `-39,653` vs smoothed `R1` (`V3`: `350,385 → 310,732`).
   - On `H7_SEASONS CLEAN`, `Tw2_Cap_Ep`'s instant adaptation jumped `V3` by `+59,026` (`296,792 → 355,818`).
7. **Aggressive `V8_DISC_UCB` (`γ = 15/16`) over-probed heavily (`H7`: `1,744` inv ticks, `H5`: `f_ado = 258`), losing to `V6` by `-13,534.01` on `E2`.**
8. **Window length `L` amplified `V6` waste on `H2_VOID` (`132 → 772 → 1,974` ticks across `L = 1, 8, 32`).**
9. **Static `V5` `tau=192` in A001 partially resonated with `H7` period `192`:** dev sweep across `E1(257)+E2+E3+E7` selected `tau=256`.
