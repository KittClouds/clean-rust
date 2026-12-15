# Stage 0B.1 Negative Data & Operational Defect Ledger

- **Campaign:** `fpi-00-plastic-interface-0b-v01`
- **Policy:** Honest documentation of all negative results, regressions, partial misses against reference thresholds, and execution friction encountered during Gate 00–04.

---

## 1. Scientific Negative Findings & Unmet Stretch Reference Thresholds

1. **Unbacked multi-tick recurrence hurts optimization (`CTM_Base_T4 < CTM_Base_T1`):**
   - `W64_s0`: `0.82038` (`T4`) vs `0.82804` (`T1`) (`-0.77 pp`, `95% CI [-0.96, -0.57] pp`)
   - `W64_s1`: `0.81014` (`T4`) vs `0.83194` (`T1`) (`-2.18 pp`, `95% CI [-2.44, -1.92] pp`)
   - `W32_s0`: `0.77163` vs `0.80452` (`-3.29 pp`); `W32_s1`: `0.77196` vs `0.79987` (`-2.79 pp`).
   - *Lesson:* Additional inner thinking ticks without associative state `M_t` exacerbate gradient/state interference rather than helping computation.
2. **Matched fixed-transform capacity (`CMM_MatchedFixedP`) adds zero benefit over `CMM_Ctrl`:**
   - `W64_s0`: `+0.033 pp` (`[-0.141, +0.199] pp`, indistinguishable from zero).
   - `W64_s1`: **`-0.479 pp`** (`[-0.627, -0.326] pp`, slight regression).
   - *Lesson:* Static extra weights in the `P` slot cannot substitute for online experience-dependent plasticity.
3. **Accuracy delta (`PlasticCTM_FastP - CMM_Ctrl` / `CMM_MatchedFixedP`) falls below the `+2.0 pp` stretch reference on `W64`:**
   - `W64_s0`: `+1.373 pp` vs `CMM_Ctrl`, `+1.340 pp` vs `CMM_MatchedFixedP`.
   - `W64_s1`: `+0.940 pp` vs `CMM_Ctrl`, `+1.419 pp` vs `CMM_MatchedFixedP`.
   - `W32`: `+2.044 pp` (`s0`) and `+1.038 pp` (`s1`) vs `CMM_Ctrl`.
   - While every contrast is cleanly positive across all 12 clusters AND proper log-loss improvement (`-0.034` to `-0.051 nats`) strongly clears `-0.020 nats` across both widths and both seeds, raw tie-aware accuracy gain over `CMM` stays in the `+0.94–1.42 pp` band at `W64` (under `+2.0 pp`).
4. **Delayed credit / supersession gap remains open (`~6.45–7.12 pp` `IMM - D8`, `recov_7/8 = 0.652`):**
   - `PlasticCTM` (`recov = 0.6519`, `sup_changed = 0.684 / 0.666`) does **not** beat `CMM_Ctrl` on `7-of-8` late switch recovery (`0.667 / 0.655`) or `sup_changed` (`0.687 / 0.666`), nor does it approach `PublicHistorySolver_Diag` (`0.8915` recov, `0.8992` `sup_changed`).
   - Under `CI-05` sham updates, `PlasticCTM` drops `-10.52 to -10.86 pp` (`0.796 / 0.788`), proving vulnerability if feedback were actively poisoned without filtering, and under `CI-07` sham forks on `33..40`, `ctx1` drops `-8.85 pp`.
5. **Linear online readout on static trunk (`B6_OnlineReadout`) regresses under higher learning rates on `DEV_TUNE`:**
   - Raising SGD `lr` from `0.3` to `1.5` degraded `DEV_TUNE` clipped NLL from `0.70656` to `1.19320` and accuracy from `0.72392` to `0.70825`. Even at optimal `lr=0.3`, `B6` achieves only `0.72396 / 0.72580` on `DEV_CONFIRM` — leaving `B6` well below `B3` (`0.79395`), `B6b` (`0.79347`), and `B8` (`0.82808`).
6. **`B2_LatestAuthFeedback` calibration catastrophe:**
   - Produces `7,097` infinite raw log-loss events (`9.626%`) and `2.83179` clipped log-loss despite `0.74714` tie-aware accuracy.

---

## 2. Execution & Host Resource Friction Ledgered Honestly

1. **Transient Host Memory Dip Prior to `Gate03_Tune_All`:**
   - Logged in `FULL-LIFECYCLE-RESOURCE-LEDGER.jsonl` (`Pause_Preserved_Host_RAM_Transient_681.52MiB`): host available RAM momentarily fell below the `2,048 MiB` guard (`681.52 MiB`), safely pausing before `TUNE` without checkpoint loss; resumed once host available RAM recovered to `10,430.61 MiB`.
2. **One Aborted Gate 04 Attempt (`Gate04_Aborted_Attempt_TelemetryKeyError`):**
   - Cost `305.0 s` elapsed wall / `305.0 s` conservatively billed CPU (`cum_cpu_incl_prior_s` rose from `7,711.97 s` to `8,016.97 s`) before a script telemetry `KeyError` halted prior to completing Gate 04. Fixed cleanly without touching `DEV_CONFIRM` model/hyperparameter locks; second clean Gate 04 run completed in `653.875 s` CPU (`504.993 s` eval wall / `507.787 s` supervisor wall), ending at `8,670.845 / 10,800.0 s` total campaign CPU (`2,129.155 s` unused headroom) and `9,526.86 MiB` host available RAM.
