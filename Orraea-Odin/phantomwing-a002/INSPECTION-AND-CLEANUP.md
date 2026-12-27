# `PHANTOMWING-A002` · Inspection & Cleanup Receipt

- **Inspected:** All 6 `src/*.odin` modules, `cli/main.odin`, `oracles/verify_pw_a002.py`, and all 10 frozen donor files under `phantomwing/src` + `phantomwing/v2`.
- **Defects discovered during unit testing & repaired before baseline run:**
  1. Missing `y := y_obs & mask` inside `pw3_compile_6wire`, `pw3_profile_law6`, and `pw3_wake_harvest_task` caught immediately by `test_pw3_label_isolation_fuzz_2000`; fixed and verified `2,000/2,000` bit-identical.
  2. Partial-rank hyperplane mask `0x0FFF_FFFF_FFFF_0000` exposed `RM(2)` claiming `exact_unique` at `rank = 21 < 22`; tightened `exact_unique` to require full column rank `res.rank == k && res.obs_count >= k + 2`.
  3. Fixed Odin `^` → `~` XOR typos and `{{` / `}}` JSON format escapes in `cli/main.odin`.
- **Defects discovered in executed results & explicitly left OPEN (recorded as `PARTIAL`, handed off to `phantomwing-a003`):**
  - All 5 failed oracle gates (`c1_random_bill_slashed`, `c2a_sealed_maj3_cracked`, `c2a_legacy_zero_regression`, `c6_phase_flip_cracked`, `c6_wide32_retina_bent_and_mux`) plus C3 abstention trade-off — documented verbatim in [`NEGATIVE-RESULTS.md`](NEGATIVE-RESULTS.md).
- **Hygiene & Custody:** `0` floats, `0` `do`, `0` `/`, `0` `%` in `src/*.odin`; `0` warm allocs; `0` build artifacts inside source tree; `10/10` frozen `phantomwing/` donor SHA-256 unchanged.
