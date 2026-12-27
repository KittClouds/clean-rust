# MAHORAGA-MIMESIS-A001 · Inspection & Cleanup Receipt

Mandatory receipt per `AGENTS.md` (Preflight -> Post-Implementation -> Cleanup -> Final Adversarial Self-Review).

## 1. What Was Inspected
- **Preflight Donor Code Read:** `mahoraga-wheel-a001/src/mw_wheel.odin`, `heph-mahoraga-a003/src/mh3_types.odin`, `mimesis/src/mind.odin`, `mimesis/src/box.odin`, `mimesis/src/mask.odin`.
- **Standalone Package Inspected:** `src/mm_types.odin`, `src/mm_curses.odin`, `src/mm_wheel.odin`, `src/mm_test.odin`, `cli/main.odin`, `py_oracle/verify_mahoraga_mimesis.py`.

## 2. Defects Discovered & Repaired During Adversarial Self-Review
1. **Consecutive-Error Blindness on Low-Duty-Cycle Mealy Curse (`S3`):** Initial `err_burst >= 4` trigger missed `C3_MEALY_4STATE` during `S3` because `C3` outputs `0` ~65% of the time (rarely producing 4 errors in a row against `y_hat = 0`). **Repaired:** Added a 16-tick sliding error bitmask (`err_win16`, escalating on `>= 5` errors in 16 ticks OR `err_burst >= 4`), cleanly adapting to `C3` in `S3` (`1,000 pm`) and recalling it with `0` pokes in `S6`.
2. **Law-4 `split_active` Prediction Desync on `S0` (Caught by Independent Python Oracle!):** When `mahoraga-wheel-a001`'s Law 4 quotient split activated on `S0`, `M2` kept reading unsplit `w.core.nem_prog` instead of `w.core.branch_prog[t & 1]`, triggering an unnecessary `5,040`-poke Mimesis escalation on an arithmetic curse Mahoraga had already solved natively. **Repaired:** Predicted via `w.core.branch_prog[pidx] if w.core.split_active else w.core.nem_prog` -> `S0` solved natively with **`0` Mimesis pokes** and `1,000 pm` post-32 accuracy.
3. **`S9` Confound With Already-Mounted Spoke 0 (`C1`):** Initial `C7_STOCHASTIC_12P` reused `C1_BENT_6W` + 12.5% flips, so `M2` rode its cached Spoke 0 cleanly without testing acquisition of a new noisy curse. **Repaired:** Changed `C7_STOCHASTIC_12P` to a brand-new unseen 6-wire function `(a&d)^(b&f)^(c|e)` + 12.5% flips, exposing the honest strict-`SURE` vs. stochastic-learning tradeoff (`M2 = 510 pm` refused vs. `M1 = 760 pm` approximate).
4. **Literal `/` & `%` Scan Hygiene:** Cleaned `/` and `%` characters inside test error message strings so `STATIC_SCAN` hits `0 / 0 / 0 / 0`.

## 3. Final Reruns & Verification
- `STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- `odin test`: `2/2 PASS` (`38.95 ms`, `0` leaks)
- Dual-run binary execution (`mahoraga_mimesis_a001.exe`): `8.20 ms`, `det_ok = true`, `all_ok = true`, `origin_root = 0x19387af70a636cd2`
- Independent Python Oracle (`py_oracle/verify_mahoraga_mimesis.py`): `MAHORAGA_MIMESIS_A001_ORACLE_OK = true`, `dual_run_json_sha256 = e9a7871883409b687cecb9eba4457a8c2d19be4eceb0781146903df5bbd2c5c8`
- Source tree hygiene: zero build artifacts in `Orraea-Odin/mahoraga-mimesis-a001/`.

## 4. What Remains Unresolved
- Adding a **Soft/Probabilistic Spoke tier** (e.g., `Glasswing-V3` or `GUESS`-tier airlock) so `M2` retains its `15.35×` white-noise defense on `S8` while also learning stochastic curses like `S9` (`760+ pm`).
- Homing-sequence state resynchronization for mid-stream stateful automaton entry without `wake`.
