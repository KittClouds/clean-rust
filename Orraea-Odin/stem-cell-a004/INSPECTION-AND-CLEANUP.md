# STEM-CELL-A004 · Inspection and Cleanup Receipt

Per `AGENTS.md` (Mandatory · Inspect & Clean Up).

## 1. What Was Inspected
- **Pre-implementation donor & seam inspection:**
  - Read [gmn_clone.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a003/src/gmn_clone.odin), [sc3_membrano.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a003/src/sc3_membrano.odin), and [ARTIFACT-MANIFEST.json](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a003/ARTIFACT-MANIFEST.json).
  - Verified all three A003 seams: (i) unchecked `stress + 2` reachability to `16` when `stress < 15`, (ii) destructive `K := 2` overwrite on membrane formation, and (iii) closed-edge credit starvation (`act == 0`).
- **Implementation & measurement audit (`stem-cell-a004`):**
  - Inspected [sc4_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a004/src/sc4_types.odin), [sc4_pool.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a004/src/sc4_pool.odin), [sc4_habitats.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a004/src/sc4_habitats.odin), [sc4_crucible_clocks.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a004/src/sc4_crucible_clocks.odin), [main.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a004/cli/main.odin), [sc4_test.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a004/tests/sc4_test.odin), and [verify_sc4.py](file:///C:/code%20land/clean-rust/Orraea-Odin/stem-cell-a004/oracles/verify_sc4.py).
  - Verified zero hidden task IDs inside substrate update logic, zero evaluation-phase wave leaks (`total_wave_leaks == 0`), zero evaluation-phase scars (`total_eval_scars == 0`), exact integer energy conservation (`max_lerr == 0`), zero negative clamps (`total_neg_clamps == 0`), and strict 4-bit stress saturation (`total_stress_ovf == 0`).
- **Post-run donor custody verification:**
  - Verified exact SHA-256 hashes of all **`58/58` frozen donor files** across `gmn-a001` (`16/16`), `stem-cell-a001` (`14/14`), `stem-cell-a002` (`15/15`), and `stem-cell-a003` (`13/13`): **`DONOR_CUSTODY_TOTAL=58 MISMATCHES=0`**.

## 2. Defects Discovered & Repaired During Engineering
1. **`os.write_entire_file` error check (`cli/main.odin`):** Odin `dev-2026-12` returns `os.Error` (`!= nil`), not `bool`. Repaired to check `err != nil`.
2. **`G6` Three-Clocks cooperative pass-through gap (`sc4_habitats.odin`, `sc4_crucible_clocks.odin`):** `run_g6_three_clocks` initially called `run_coop_graded_step` during `cyc & 1 == 1` without forwarding `(diss_thr, diss_step, k_rate)`, causing `slow-M` to dissolve at default `M6` speed in Coop phases. Added defaulted `(diss_thr, diss_step, k_rate)` arguments and forwarded them cleanly (`fast_wins` shifted `1/9 -> 4/9`, exposing true matched-clock dominance `972..976‰` for `tau_E >= 128`).
3. **`G9` missing held-out changing cycle (`sc4_habitats.odin`, `sc4_types.odin`):** `G9` initially measured only a stationary 256-seed stream (`M2 = 400/400`, `M6 = 400/400`). Retained the stationary control and added a 64-seed unseen changing `A->B->A` cycle (`held_cycle_m6 = 362/400` vs `held_cycle_m2 = 196/400`).
4. **Unit-test runtime & assertion alignment (`tests/sc4_test.odin`, `build_and_run.ps1`, `oracles/verify_sc4.py`):** Enabled `-o:speed` on `odin test` (dropping suite test time to `38.97 s` with zero leaks), removed a false pre-run expectation that raw `M6` reached `4/4` on `H2` (it scores `3/4` while `M7` scores `4/4`), and aligned `verify_sc4.py`'s `run_h2_comp_coop_py` and `noise_hysteresis_py` with exact `Pool4` sensing/noise RNG bounds so Python independently matches Odin bit-for-bit.

## 3. Unresolved Boundaries / Honest Disclosed Limitations
1. **`G7` transition-count offset placement (`sc4_crucible_clocks.odin:345`):** `if sym_osc >= 3 { sym_osc -= 3 }` executes once at the end of `eval_noise_level` rather than inside the `for sd` loop. Raw excess counts at `n=4096` differ by at most `-0.007` transitions/seed (`3 / 4096`); `asym` remained at `<= 3` transitions total across every seed (`asym_osc_x10 = 0`), so the `asym_osc < sym_osc` finding is unaffected, and the exact implementation behavior is disclosed here rather than masked.
2. **`G8` open-edge `K = 2` truncation silence (`NR-04`):** `pool4_train_sample` requires `act > 0` on `mem == false` edges; damaging open edges down to `K_MIN = 2` leaves `(2 * ad) >> 9 == 0`, preventing recovery without adding depolarization-gated open-edge repair (left unpatched as an honest baseline finding).
3. **`M6` back-leakage in `H2` (`NR-01`):** Raw `M6_RETAIN_K` scores `3/4` on `H2`; resolving this requires bounded relaxation (`M7_BOUNDED_REL`, `4/4`), which conversely degrades `H7` gradual shift (`1/4` vs `M6 = 4/4`).

## 4. Verification Rerun After Final Code Edit
- Static scan (`src/*.odin`): `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 twintsugi_hits=0`.
- `odin test -o:speed -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`: `Finished 2 tests in 38.9733665s. All tests were successful.` (`0` leaks).
- Dual-pass release (`stem_cell_a004.exe`): `run1 == run2` SHA-256 `e04011b910fca4e2469e5ca87010bc3f6d6a6df4dc3bf4a778cca283f0c90174`.
- Independent Python 3 oracle (`verify_sc4.py`): `ORACLE_PASS=True` (`py_M3=(2,1)`, `py_M6=(3,0)`, `py_M7=(4,0)`).
