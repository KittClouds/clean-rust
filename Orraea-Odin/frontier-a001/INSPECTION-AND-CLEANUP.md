# FRONTIER-A001 · Inspection & Cleanup Receipt

Mandatory receipt per `AGENTS.md` (Preflight -> Post-Implementation -> Cleanup -> Final Adversarial Self-Review).

## 1. What Was Inspected
- **Preflight Donor Source Code Read:** `granularia-a001/src/gr1_granularia.odin`, `elitzur-a001/src/elz_pythag.odin`, `elitzur-a001/src/elz_zeno.odin`, `elitzur-a001/src/elz_physis_probe.odin`, `glasswing-phoenix-a001/src/phx_wing.odin`, `pantheon-reactions-a001/src/pr_r1_physis_fano.odin`.
- **Standalone Package Inspected:** `src/fr_types.odin`, `src/fr_f1_cycle_invention.odin`, `src/fr_f2_opzo_granularia.odin`, `src/fr_f3_elitzur_physis.odin`, `src/fr_test.odin`, `cli/main.odin`, `py_oracle/verify_frontier_a001.py`.

## 2. Defects Discovered & Repaired During Adversarial Self-Review
1. **Division-Free Unit Test Constant Bug:** Hand-computed constant for `fr_div_u128(1<<64, 641225)` in `fr_test.odin` had wrong lower digits (`...115794` vs exact `28767973915099`). **Repaired:** Corrected test constant; `fr_div_u128` verified exact.
2. **F3 Over-Carved Gel Confound (`hot = [91, 105, 112]` / 112):** Initial `F3` carving (`theta_write = 16`, 16 pulses) saturated almost the entire 8×8 sheet hot, destroying the hot-vs-cold balance. **Repaired:** Raised `F3_THETA_WRITE = 64` and localized pulses, yielding crisp localized conduits (`hot = [16, 17, 27]` out of 112 seams, `rx_before = 89`).
3. **F3 Asymmetric Silent-Decay Confound:** Initial `f3_gel_step` ticked global silent decay `(t & 7) == 0 -> ke -= 1` inside `f3_deposit_living_scar`, causing `P1_CLASSICAL_STEALTH` (112 calls) to erase the sheet (`scar = 7,192`) while non-absorbed Zeno probes skipped those decay ticks. **Repaired:** Separated `allow_decay = false` during fast tomographic scans so ONLY real wave-induced carving (`ad >= 64`) modifies `K`.
4. **F3 Classical Stealth Honesty Split:** Once Bug #3 was fixed, noiseless sub-threshold `P1a_STEALTH_CLEAN` honestly achieved `F1 = 1,000, scar = 0` inside Physis's hard write-threshold window. Rather than hiding this, **split `P1` into `P1a_STEALTH_CLEAN` and `P1b_STEALTH_NOISY` (`±8` sensor noise)** to map the exact phase boundary between classical stealth and Elitzur Zeno.
5. **F2 Rigid Threshold & Plateau-Walk Stall:** Initial single-start OPZO lacked integer plateau walking (`lt <= best_l`) and forced `tau_a = 1` on `MUX0`. **Repaired:** Added mixed dense/sparse Rademacher masks + plateau walking + strictly proportional base-threshold sweep (`tau_b = S * tau_a`), solving `MUX0` (`XOR@32` + `AND@128`, `rank_inverted = true`) and natural `XOR` (`A=32, tau=7`).
6. **F3 `P2` Label Nuance Caught by Python Oracle:** Independent Python replay revealed `f3_zeno_eval(F3_SP_N2)` applies the absorber on both cycles (`25%` IFM, `75%` boom, `0%` empty — 2-cycle Zeno rather than classic 1-pass EV 1993 `25%/50%/25%`). Documented explicitly in `RESULTS.md` rather than silently mislabeling.

## 3. Final Reruns & Verification
- Static hygiene scan: `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- `odin test`: `4/4 PASS` (`2.81 s`, `0` leaks, `-disallow-do`)
- `odin build -o:speed -disallow-do` + dual-run CLI execution: `900.27 ms`, `81,058,084` ops, `det_ok = true`, `origin_root = 0x7398b4ab502f3539`
- Independent pure-Python oracle (`py_oracle/verify_frontier_a001.py`): `FRONTIER_A001_ORACLE_OK = true`, `dual_run_json_sha256 = eb5811628d3f7b07332976d5a2b4ec843c99c944ee7a9923eb08110ca2c56bd0`, exact rational (`fractions.Fraction`) linear impossibility proof verified (`Gamma_lin = 0`, `z_lin(128) == 4 * z_lin(32)`).
- Source tree hygiene: zero build artifacts in `Orraea-Odin/frontier-a001/` (all binaries & JSON in `C:\orraea-odin-target\frontier-a001\`).

## 4. What Remains Unresolved
- `F1`: Purely local neuromodulated cycle invention without global episodic 4-class separability scoring.
- `F2`: Finding `8/8` `3-PARITY` on a 3×3 or 4×4 diffusive sheet, and solving triple-function multiplexing (`MUX3`, currently 1 integer unit away on `zA[3]`).
- `F3`: Adding an exact 1-pass EV 1993 arm alongside 2-cycle Zeno, and averaging `P4_ZENO_N64` across 32 seeds to match analytical `3.78%` mean scar empirically.
