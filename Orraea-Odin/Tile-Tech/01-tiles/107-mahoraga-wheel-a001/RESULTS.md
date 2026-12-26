# `MAHORAGA-WHEEL-A001` (Tile #107) · Native Bare-Metal Mahoraga Wheel Organ

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `mahoraga-wheel-a001`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **5 Live Frozen Donors Wired Read-Only (0 edits, all hashes oracle-verified):**
  1. `pantheon/attempts/copywheel-a002/src` (`de64fb77...`) — live `cw2_acquire_cw13`, `cw2_model_eval`, `cw2_model_serialize/deserialize`
  2. `nemesis/src` (`d968c39f...`) — live `nm.Program`, `nm.apply_one`, `nm.encode/decode`
  3. `walshveil/src` (`f66390ee...`) — live `wv.fwht_column` integer FWHT spectral gate
  4. `jester_echo_v2/src` (`3790c356...`) — live `je2_worth_echo` zero-div `i128` insurance check
  5. `cbwa-v2/src` (`db0f5261...`) — live `CBWA_ABI_V2_5` `seal_generation_envelope` + `verify_gen_chain_handoff`
- **Verification:** `1/1` Odin test (`214.4 µs`, `0` leaks, bounds ON, strict vet) · dual-pass JSON SHA-256 `c85af88aa1d8b7af4657603b25c2fc8c4abe86f870208d8f08d586b5bef40a3d` · **`MAHORAGA_WHEEL_ORACLE_OK=True`** (`0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`).

## Suite Summary

- **`MW-1` Live `CW-13` $\mathbb{F}_{257}$ Acquisition + `A→B→A` Portfolio Recall:** Both sparse polynomials `A` and `B` acquired (`Exact_Recovered`), `A` recalled teacher-free (`0` re-acquisition teacher calls).
- **`MW-2` Live `Nemesis` 2-Step Program Synthesis + `L2` Prequential Airlock:** **`60 / 60 (100.0%)`** exact late-tick prediction (`airlock_promos = 1`) on out-of-family saturating `(x - r) ^ 2`.
- **`MW-3` Pure-Noise Negative Control (`L1` Lazy `Walshveil` + `L2` Airlock):** **`0`** false promotions across 128 pure-noise ticks.
- **`MW-4` Live `CBWA v2.5` (`0x00020500`) SHA-256 Crystal:** `verified = true`, `restore_exact = true` (passes `Ok`, rejects 1-bit tamper `Digest_Mismatch`, rejects forged parent `Broken_Gen_Chain`, executes restored polynomial & decoded `nm.Program` teacher-free).

## Limits & Honest Notes
- Native synthesis search covers a curated 64-program 2-step `nm.Program` subspace (`4×4×4`) rather than Nemesis's full 40M 4-step census; expanding to 3-step/4-step SIMD search is future work.
- All tests are synthetic `ai_only_self_audit`; qualification remains `HOLD`.
