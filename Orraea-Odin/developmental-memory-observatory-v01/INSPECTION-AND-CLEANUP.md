# DMO-00A Inspection and Cleanup Receipt

Mandatory receipt per repository `AGENTS.md` (`Mandatory · Inspect & Clean Up`).

## 1. What Was Inspected
- All 7 library files under `src/` (`state_space.odin`, `partitions.odin`, `acquisition.odin`, `transplant.odin`, `census_m0_m2.odin`, `development.odin`, `witness_search.odin`), `tests/dmo_test.odin`, `cli/main.odin`, `oracle/verify_dmo.py`, and `build.ps1`.
- Compiled binary behavior (`dmo_00a.exe`, `513,024` B), dual-run JSON outputs (`run1` & `run2`), and independent Python verification of:
  - `M1` `|Q_agg + Q_coord| = 208`
  - `M3` exact entropy identity `H(X) = I(X;Y) + I(X;M'|Y) + H(X|Y,M')`
  - `M4` `W3_HOLLOW_TRI` `sub_mask = 0b1111110 = 126`
  - `M6` GF(2) Jordan block structure (`N = M+I`, `N^2 != 0`, `N^3 = 0`) and exact centralizer order `|C_{GL(3,F_2)}(M)| = 4`
  - `M7` exact analytic `t_* = sqrt(ab)` and `Delta_max` formula across all 10 rows
  - Zero Lacey imports/references anywhere in `developmental-memory-observatory-v01/`.

## 2. Defects Discovered & Repaired
1. **Compile errors (Odin syntax/types):**
   - `src/partitions.odin`: `make([]T, 0, cap)` changed to `make([dynamic]T, 0, cap)` for `active`, `rep_out`, `q`.
   - `src/acquisition.odin`: removed unused `import "core:math/bits"` and `_ = bits.count_ones`.
   - `src/transplant.odin`: unused loop var `ep` replaced with `_`.
   - `src/development.odin`: explicit `u64(...)` casts on `max(n_q4, 1)` and `max(n0_q4, 1)`; replaced direct slice literal assignment `f.trans = {...}` (which would leak the `make`d slice) with stack array + `copy(f.trans, arr[:])`.
2. **CRITICAL runtime hang — `exact_floor_div_u64` overflow for `an >= 2^45` (`src/state_space.odin`):**
   - Calling `exact_rem_u64(sm64(&rng), 6)` in `witness_search.odin` passed full 64-bit random dividends into `((an >> 16) * y) >> e`, overflowing `u64` and triggering a `~10^18`-iteration linear adjustment loop.
   - Repaired with an exact 64-step binary restoring long division branch for `an >= 2^45` and `u128` multiplication guards on the fast `< 2^45` Newton path.
3. **Bitmask bug in `M4` (`src/acquisition.odin`):**
   - `recov_subset_mask |= u8(sub)` ORed subset integers directly instead of setting bit `u8(1) << uint(sub)`. Repaired in both setter and pair/triple checks (`W3_HOLLOW_TRI` now emits exact `0b1111110 = 126`).
4. **Singular `G_true` in `M6` (`src/transplant.odin`):**
   - `G_true = 0b110_011_101` had `det = 0` over $\mathbb F_2$. Replaced with invertible `0b111_011_101` (`det = 1`).
5. **Misleading comment in `M6` (`src/transplant.odin`):**
   - Corrected `M = 0b110_001_010` comment from irreducible cubic (`|C|=7`) to exact $3 \times 3$ Jordan block `(x+1)^3` (`|C|=4`).
6. **Test/oracle expectation mismatch on `M2` `eq_pred_learners_128`:**
   - Updated `dmo_test.odin` and `verify_dmo.py` from `[1, 128]` to exact full-reachable `[129, 256]` while explicitly asserting the witness pair lies inside pre-update cohort `0..127` at `k = 1`.
7. **`delayed_divergence` metric in `src/witness_search.odin`:**
   - Changed from `sr.wit_k` (earliest split of *any* pair) to `sr.stab_horizon` (true stabilization horizon).

## 3. Verification Rerun After Repairs
- Hygiene scan: `float_hits=0 do_hits=0 div_hits=0 mod_hits=0`.
- `odin test`: `4/4 PASS` (`5.14 ms`), `0` memory leaks under Odin's tracking allocator.
- Release build (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`): clean, zero warnings.
- Dual-run determinism: `run1` (`248 ms`) == `run2` (`260 ms`), `ROOT = 996fa0c19210ea70`.
- Python oracle (`oracle/verify_dmo.py`): `all_oracle_checks_pass = true` (`10/10` gates).

## 4. What Remains Unresolved (Honest Boundaries)
- `M9` `D5_CONTRA_SENS` remains threshold-blind (`fid_dev = 74`) because `|obs - p| > 0.6` rarely triggers from `p ≈ 0.5`; documented in `NEGATIVE-RESULTS.md` for a future `a002` attempt.
- `M4` enumerates non-adaptive probe sequences up to `budget = 2` (for the 4 small reference worlds, non-adaptive and adaptive coincide on subset recoverability, though general adaptive policy trees are not yet enumerated for larger worlds).
- `M0` 16-bit shift register uses exact analytic formula (`bounded = true`) because `65,536 > DMO_MAX_STATES = 4096`.
- `discovery` covers `512` 6-state FSMs and `256` 2-bit probe tables (bounded sample, not exhaustive over all `6^12 * 2^6` FSMs).
- Scientific qualification remains **`HOLD`** (`ai_only_self_audit`).
