# `glasswing-phoenix-a001` — Mandatory Inspection & Cleanup Receipt

- **Campaign:** `glasswing-phoenix-v01` · **Attempt:** `phoenix-a001`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. What Was Inspected

### A. Preflight Source Audit (Before Implementation)
- Read complete Odin source of frozen `Orraea-Odin/glasswing-tempest-a002/src/`: `gw_types.odin`, `gw_tensors.odin`, `gw_cocrystal_v2.odin`, `gw_metawing_v5.odin`, `gw_tinywing_v5.odin`, `gw_lut6_escalate.odin`, `gw_cusum.odin`, `gw_v5_suites.odin`, `gw_learners.odin`, plus `build-a002.ps1`, `attempts/a002/DISCOVERY-LEDGER.md`, and `NEGATIVE-RESULTS.md`.
- Identified 5 concrete source-level limitations in `a002`: `D = 24` compile-time cage, `fb_ctx < 0` + `.Plastic_Settling` drift blockade, 6-var `SupportLut6` wall on `OOV_7var_skew211111` (`0/32`), single-world `before` shelter (`A→B→C→D→A` amnesia), and hardcoded `512`-tick warmup egg-timer.

### B. Post-Implementation & Adversarial Self-Review
- Audited all 7 source files in [`Orraea-Odin/glasswing-phoenix-a001/src/`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src): `phx_vault.odin`, `phx_vault_v3.odin`, `phx_poly_crystal.odin`, `phx_poly_v3.odin`, `phx_wing.odin`, `phx_wing_v3.odin`, `phx_retina64.odin`.
- Verified predict-before-update zero-leakage invariant via `4,000` complement label-flip checks (`2,000` on `PHX_WingV2` + `2,000` on `PHX_WingV3`) in [`tests/phx_test.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/tests/phx_test.odin).
- Verified zero floats, zero `do` statements, and zero heap allocations in `src/*.odin` via [`oracles/check_phoenix.py`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/oracles/check_phoenix.py).
- Verified frozen predecessors (`Orraea-Odin/glasswing-tempest` and `Orraea-Odin/glasswing-tempest-a002`) remained 100% untouched (`12/12` SHA-256 exact match + clean `git status`).
- Verified strict Discovery (`501..532`) vs Untouched Confirmation (`701..732` and `901..932`) seed separation and dual-run byte-for-byte SHA-256 determinism (`phoenix_confirm_run1.json == phoenix_confirm_run2.json`).

## 2. Defects Discovered & Repaired

1. **`PHX_Hier2_Composer` initial test failure (`259/512`):** `gw_discover_2xor` with `diag_mode = 2` and `score >= 8500` missed `k = 1` at `T = 128` (Cauchy–Schwarz peak `8476 < 8500`). Repaired to `diag_mode = 0` (`off_only`) and `score >= 6000` guarded by 64-tick `>= 94%` validation -> **`64/64` locked, `100.00%`**.
2. **Stage-1 `PHX_WingV2` false vault recalls (`104–117` false hits degrading `joint`/`unbalanced`/`newSkills`):** Replaced in V3 with `PHX_Vault_V3` (`3,920 B`), archiving both `bank` and `model` (`432 B/world`) and verifying exact 32-tick bit error (`<= 12.5%`) -> `0–2` false hits on new worlds and `+25.3 pp` on 6-stage `A→B→C→D→A→B`.
3. **Discovered predecessor `gw_cusum_step` one-sided downward `mu_q8` ratchet (`t = 9,545` & `10,008`):** Updating `mu_q8` only when `cusum == 0 && e_q8 <= mu_q8 + slack_q8` biased `mu_q8` downward over long stationary horizons on imperfect multi-output learners. Repaired in `PHX_WingV3` with True Frozen-Baseline CUSUM (exact 32-tick mean `exact_mu` frozen constant while locked) -> **`0 / 1,048,576` stationary false alarms**.
4. **24-feature T3 bank overwrite + mid-`fb` stale outputs on `pure3xor_gates`:** `phx_w3_grow` at `age == 512` could overwrite `hasA = 12 -> 0` when 30-channel noise crossed `mom_flat`, and mid-`fb` shifts left 1–3 stale outputs. Repaired via `bn >= 18 && t3_triggers >= 2` guard + `26 B` surgical per-output `fb_need` self-healer -> `99.55%` (`701..732`) / `93.89%` (`901..932`).
5. **Odin `fmt.sbprintf` JSON brace escaping bug in `cli/main.odin`:** Caught immediately by `oracles/check_phoenix.py` (`JSONDecodeError`), fixed with `{{` / `strings.write_string`, and re-verified cleanly across both runs.

## 3. Cleanup Performed

- Removed all disposable diagnostic scratch scripts (`diag_fa.odin`, `fast_probe*.odin`, `diag_3xor.odin`, `diag_510*.odin`, `diag_502.odin`) from `C:\orraea-odin-target\glasswing-phoenix-a001\`.
- Kept build outputs strictly in `C:\orraea-odin-target\glasswing-phoenix-a001\` (zero binary clutter in the repository tree).
- Preserved V2 files (`phx_vault.odin`, `phx_poly_crystal.odin`, `phx_wing.odin`), discovery hillclimb tool (`tools/hillclimb_v3.odin`), and full negative results log (`NEGATIVE-RESULTS.md`) for reproducibility and lineage transparency.

## 4. Re-Run Verification

- Full [`build-phoenix.ps1`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/build-phoenix.ps1) executed after final edits: `6/6` Odin unit tests PASS, dual-run confirmation (`701..732` + `901..932`) byte-for-byte SHA-256 identical, and independent Python oracle PASS (`0` floats, `0` `do`, `0` allocs, `12/12` predecessor custody match, `0 / 1,048,576` stationary FA).

## 5. What Remains Unresolved

- Depth-2 `PHX_Hier2_Composer` assumes Layer-1 intermediate crystals already exist in the bank (does not solve blind single-stage 4-XOR without curriculum).
- Dense non-sparse `D = 64` high-degree parity remains bounded by statistical-query complexity.
- `OOV_11var_skew321..` achieves `97.9%` (`~78%` exact 11-bit support) at `640` perceptron ticks; `1,024+` ticks would be needed for `100%` 11-bit exact support.
- Qualification remains **`HOLD`** (`proposed` · `ai_only_self_audit`).
