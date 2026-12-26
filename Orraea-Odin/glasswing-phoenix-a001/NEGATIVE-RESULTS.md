# `glasswing-phoenix-a001` — Negative Results, Regressions & Honest Scope Limits

- **Campaign:** `glasswing-phoenix-v01` · **Attempt:** `phoenix-a001`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Predecessors:** `Orraea-Odin/glasswing-tempest` and `Orraea-Odin/glasswing-tempest-a002` (100% untouched; 12/12 SHA-256 verified)

Per repository discipline, every regression, failed hillclimb iteration, discovered mechanism flaw, and unresolved limit is preserved explicitly below rather than overwritten.

---

## 1. Stage-1 (`Phoenix V2`) Regressions Exposed by Head-to-Head Evaluation

1. **Feature-only Vault (`PHX_Crystal_Vault`) false recalls degraded `joint`, `unbalanced`, and `newSkills` (`701..732`):**
   - `PHX_WingV2`'s 64-tick `M1`-threshold vault recall (`probe_ticks / 4`) fired **104–117 false recalls** across brand-new worlds, wiping `view_n` mid-episode and dropping `joint` (`95.05% → 91.93%`), `unbalanced` (`95.50% → 93.63%`), and `newSkills` (`90.90% → 87.81%`).
   - On `A → B → C → D → A → B`, vaulting features without circuit wiring (`model[2][10]`) capped returning accuracy at `72.14%` (vs `a002`'s `61.01%`), because returning worlds still had to re-run `stage1` + `stage2` + `fb` wiring from scratch.
   - **Resolution in V3:** Replaced with `PHX_Vault_V3` (`3,920 B`), which archives **both** `bank` and `model` (`432 B/world`, 8 worlds) and verifies exact 32-tick bit error (`<= 12.5%`, `> 18σ` below a new world's `~50%`), cutting false recalls on new worlds to `0–1` and driving 6-stage continual return above `90%`.
2. **V2 `abrupt_swap` (`26/32`) and `pairedEven` (`85.53%`) remained capped by `a002`'s `.Plastic_Settling` and `age == 2048` restart traps:**
   - Entering `.Plastic_Settling` on abrupt (`lane == 1`) shifts froze CUSUM until `settle` relocked, causing missed subsequent shifts on `pairedEven`.
   - Running `grow` at `age == 2048` when `fb_ctx >= 0` wiped `view_n = [0, 0]` right before an abrupt shift at `t = 2048`.
3. **V2 `PHX_Poly_Escalator` had `2/32` false escalations on `true_maj5_ctrl` and `3/32` false `Maj` locks on `skew_42111` (`97.89%`):**
   - Caused by too-early anytime floor (`96t`) and short `128t` `Maj` validation (`< 4/128`).
   - **Resolution in V3 (`PHX_Poly_Escalator_V3`):** Raised anytime floor to `128t` (`SNR >= 8800`), extended `Maj` validation to `256t` (`< 6/256`), and added gentle L1-shrunk Polyak-averaged margin perceptron (`12%` prune cut) -> `0/32` false escalations on `true_maj5`, `0/32` false `Maj` locks on `skew_42111`, and `~99.8–100.0%` across `skew_42111`, `OOV_skew_43211`, and `OOV_7var_skew211111`.

---

## 2. Stage-2 (`Phoenix V3`) Discovery Hillclimb Failures & Rejected Variants (`seeds 501..532`)

Every hillclimb iteration was run strictly on discovery seeds `501..532` (never touching confirmation seeds `701..732` or `901..932`):

| Iter | Hypothesis Tested | Discovery Outcome (`501..532`) | Why Rejected / Lesson Learned |
| --- | --- | --- | --- |
| **Iter-0** | Replace `fast` CUSUM with `a001` absolute `high4 >= 34` + `PHX_Vault_V3` (`<= 4%` match), omit `locked_ok` at `age == 2048` | `abrupt=15/32`, `gradual=14/32 (75.64%)`, `6-stage=51.38% (0 hits)`, `stationary_fa=5/524k` | Omitting `locked_ok` triggered self-inflicted `grow` restart at `age == 2048`; `<= 4%` Vault threshold rejected `94.86%`-accurate `W0`; absolute `high4` fired on imperfect stationary worlds. |
| **Iter-1** | Add `locked_ok` + `views_committed` arming + `e_ready` for `high4` | `abrupt=32/32`, `gradual=31/32 (93.96%)`, **BUT** `joint=88.67%`, `pairedEven=72.14%`, `stationary_fa=6/524k` | Arming before `age >= 1024` fired premature alarms before 2nd `grow` pass; absolute `high4` does not subtract stationary error floor `mu_q8`. |
| **Iter-2** | Baseline-relative `gw_tsc_step` on `e_ready` + `512/1024/1536` grow + `<= 12.5%` Vault match | `abrupt=32/32`, `gradual=32/32 (95.42%)`, `joint=99.01%`, `unbal=97.71%`, `pairedEven=95.86%`, `6-stage=90.58%`, **BUT** `stationary_fa=22/524k` | Step-discontinuity when `fb` finishes an imperfect output + `gw_cusum_step` one-sided `mu_q8` ratchet! |
| **Iter-3** | `sum32`-initialized `mu_q8` + `slack + mu>>1` + `fb` recalibration | `joint=99.19%`, `pairedEven=97.94%`, `newSkills=95.53%`, `stationary_fa=2/524k`, **BUT** `abrupt=31/32`, `pure3xor=89.79%` | `mu>>1` widened fast slack too far; **diagnostic revealed `gw_cusum_step`'s one-sided downward `mu_q8` ratchet** at `t=9,545` & `t=10,008`! |
| **Iter-4** | `ready_outs >= 8` + `fb` reset on every output (`loss >= 0`) | `stationary_fa=6/524k`, `6-stage=82.76%` | Worse than Iter-3; resetting `lock_ticks` on clean `fb` outputs delayed arming and hurt 6-stage return (`-8 pp`). |
| **Iter-5/6** | Exact 32t/64t `e_scaled` mean + True Frozen-Baseline CUSUM (`mu_q8` frozen!) + `t3_triggers>0 && fb_ctx>=0` guard | `64t` warmup failed `seed 501` Vault test; `s_slack + mu>>1` dropped `gradual` to `28/32 (87.86%)` | `64t` warmup was too slow after late `fb`; `s_slack + mu>>1` dulled gradual ramp detection. |
| **Iter-7/8** | True Frozen-Baseline (`32t` exact mean, `slack + mu>>3`, `fb` reset only on `loss >= 4`) | **`stationary_fa = 0 / 524,288`**, **`abrupt = 32/32`**, **`gradual = 32/32 (94.22%)`**, **BUT** `pure3xor = 87.85%` | Diagnostic on `seed 510` & `502` exposed two distinct causes: (a) `phx_w3_grow` at `age=512` overwrote `hasA=12 -> 0` on a 24-feature T3 bank when `ep2` noise crossed `mom_flat`, and (b) `ep1 -> ep2` mid-`fb` shifts left 1–3 stale outputs that calibrated into `exact_mu`. |
| **Iter-9 (Locked V3)** | Protect `bn>=18 && t3_triggers>=2` in `grow` + 26 B surgical per-output `fb_need` self-healer | **`stationary_fa = 0 / 524,288`**, **`abrupt = 32/32`**, **`gradual = 32/32 (94.12%)`**, **`pure3xor = 94.91% (all 86.01%)`** | Accepted and frozen for untouched confirmation on `701..732` and `901..932`. |

---

## 3. Discovered Predecessor Defect: `gw_cusum_step` One-Sided Downward `mu_q8` Ratchet

During long-horizon (`16,384`-tick) stationary testing on real multi-output learners, we uncovered a mathematical selection bias in `glasswing-tempest-a002`'s `gw_cusum_step` (`gw_cusum.odin:39`):
- Because `mu_q8` is updated **only** when `cusum == 0 && e_q8 <= mu_q8 + slack_q8`, low-error noise ticks pull `mu_q8` downward while high-error noise ticks leave `cusum > 0` and freeze `mu_q8`.
- On imperfect stationary worlds (`~90–94%` accuracy, true mean `~1.8` bits/word), this one-sided truncation ratcheted `mu_q8` down to `139/256` (`0.54` bits/word) over `~7,000–10,000` ticks, eventually triggering false alarms on stationary streams (invisible under `a002`'s synthetic `p0 in {1%,3%,5%}` tests).
- **V3 fix:** Compute exact 32-tick mean `exact_mu = (mu_acc << 8) / 32` at lock entry and **freeze `mu_q8` strictly constant** for the entire locked epoch (`0` false alarms across `1,048,576+` stationary ticks).

---

## 4. Honest Unresolved Boundaries & Open Limits

1. **Depth-2 `Hier2_Composer` assumes Layer-1 intermediate crystals are already crystallized in the bank:** It proves `C2(C2)` breaks the `C(64,4) = 1.27 MiB` quartic wall in `1,204 B` once Layer-1 features exist, **not** blind single-stage end-to-end 4-XOR discovery from raw `x` with zero intermediate supervision or curriculum.
2. **Dense `D = 64` non-sparse parity / dense 64-var functions remain out of scope:** `PHX_Retina64_V3` exploits sparsity (`k <= 24` active coordinates out of `64`); dense 40-variable parity still hits exponential sample complexity (by SQ lower bounds).
3. **`OOV_11var_skew321..` exact 11-bit support recovery is ~80–85% (`~97.3–98%` accuracy) rather than `100%`:** On 11-variable skewed LTFs with unit tail weights (`1/3` of peak) inside `D = 24`, 640 ticks of online margin perceptron occasionally prunes 1 tail bit; higher tick budgets (`1,024+`) close the remaining `~2%` gap.
4. **Qualification remains `HOLD` (`proposed`, `ai_only_self_audit`):** No production promotion, no hardware deployment claims, and no modification of frozen `glasswing-tempest` or `glasswing-tempest-a002`.
