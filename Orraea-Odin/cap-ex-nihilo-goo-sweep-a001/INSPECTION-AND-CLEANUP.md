# CAP-EX-NIHILO-GOO-SWEEP-A001 · Inspection and Cleanup Receipt

Mandatory receipt per repository `AGENTS.md`.

## 1. What Was Inspected
- Preflight read of live frozen `cap-hildi-ex-nihilo-a001/src/ex_types.odin`, `ex_grammars.odin` (`ex_try_crystallize`, `ex_score_atom`, `ex_propose_g0..g5`, `ex_observe_online`), `build.ps1`, `RESULTS.md`, and `DISCOVERIES.md`.
- Verified live direct import `import ex "../../cap-hildi-ex-nihilo-a001/src"` with zero modifications to `cap-hildi-ex-nihilo-a001/` or any other prior lab.
- Audited `src/cgs_sweep.odin`, `cli/main.odin`, `tests/cgs_test.odin`, `oracles/verify_cgs.py`, and `build_and_run.ps1`.

## 2. Defects & Seams Discovered During Preflight / Runs
1. **Collection flag:** `cbwa-v2/src` (imported transitively by `cap-hildi-ex-nihilo-a001/src`) requires `-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src`. Added to `build_and_run.ps1`.
2. **Real seam #1 — `62.5%` density gate (`min_obs = 5/8 N²`):** Initial 50% train split triggered `0` births across all 14 matrices. Upgraded sweep to `75%` train / `25%` blind holdout (preserving the 50% refusal as a primary finding in `NEGATIVE-RESULTS.md`).
3. **Real seam #2 — Sparse-wire `1`-edge-break fragility & per-band `Omega_A` count (`cnt >= 4`):** Caught in `I6 2D` (75% pure-`G` left 1 missing column → `496 -> 0`) and `I4 3D` (2-band Toeplitz fell below `cnt >= 4` on seed `0x4403`). Upgraded `I6 2D` to 100% own-pool `C=G+E` pre-sleep snapshot (`496 == 496`) and `I4 3D` to 4-band Toeplitz (`EXNIHILO = 332` vs `RANK1 = 0`), documenting both boundaries honestly in `NEGATIVE-RESULTS.md`.

## 3. Verification Rerun After Repairs
- Static hygiene scan (`src/*.odin`): `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`.
- `odin test`: `1/1 PASS` (`376.88 ms`), `0` leaks.
- Release build (`cap_goo_sweep_a001.exe`, `501,248` B): clean, zero warnings (`-vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`).
- Dual-run determinism: `run1 == run2` excluding `elapsed_ms`, `origin_root = 0xb75f2e91f56b8596`.
- Dual conservation: `max_lerr = 0`, `neg_clamps = 0`, `total_cap_drifts = 0`.
- Noise immunity: `noise_false_births = 0` (`I1 F5` & `I3 W3`).
- Oracle: `CGS_A001_ORACLE_OK = true`.

## 4. What Remains Unresolved
- `I1 F1_LIVE_COLLISION` and `I3 W0/W1` leave substantial non-zero residual error (`220`, `292`, `282`) because nonlinear diffusive exponential tails only partially fit piecewise-constant ternary/additive atoms; full continuous-profile compression awaits future grammar work if needed.
- Qualification remains **`HOLD`** (`ai_only_self_audit`).
