# `glasswing-tempest-a001` — Negative Results, Nulls & Honest Boundaries

*Tag: `Tempest` · Authority: `proposed` · Qualification: `HOLD` · Passing Gate: `NONE` · Review: `ai_only_self_audit`*

1. **No Rust `jingleton` / `seeker` / `ocellus` Source Found:** Repository search under `rust/` and `rust-native/` located zero Rust source files implementing Seeker Jingleton or the Ocellus ABI. Seeker Jingleton lives in Odin (`Orraea-Odin/fang-of-victory/`, `Orraea-Odin/mallabor/`, `Orraea-Odin/mallabor-a002/`), and the Ocelli Contract lives in Odin (`Orraea-Odin/orraea-eyes/ocellus_abi/` and `ocellus_abi_v2/`). Note spelling is **`ocellus`** (not `occulus`).
2. **Global `-disallow-do` Blocked by Frozen Dependency:** All newly authored files under `Orraea-Odin/glasswing-tempest/src/` contain `do_hits = 0`, `float_hits = 0`, and `bright_eye_hits = 0`. However, Odin's `-disallow-do` flag is global across imported packages and rejects frozen read-only `Orraea-Odin/mnemosyne-bc01/src/wal_frontier.odin` (which uses single-line `do` statements). Rather than editing the frozen root, `build-a001.ps1` enforces `do_hits == 0` via static scan on `src/*.odin` and runs `odin test`/`odin build` with `-vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors`.
3. **CRLF vs LF Line-Ending Difference vs C++ Reference CSVs:** Raw Windows C++ `results_v3_iter2.csv` (`12,195` B, `142` lines) and `results_v4_iter3.csv` (`3,352` B, `29` lines) use CRLF; Odin outputs LF (`12,053` B and `3,323` B). After normalizing `\r\n -> \n`, parity is **`142/142` (`0` mismatches)** for v3 and **`29/29` (`0` mismatches, LF SHA-256 `d7c0784c2d632d71c6bb285082aeaa691a0135c862980508cfa54c0bad382d00`)** for v4.
4. **Struct Alignment Difference (`GW_ShortlistSimLearner`):** Odin aligns `GW_ShortlistSimLearner` to **`81,048` B** (8 bytes larger than C++ `81,040` B). `GW_TinyWing` matches C++ exactly (**`40,220` B**), as do `GW_BoolTensor3` (`4,144` B), `GW_BoolTensor4` (`22,360` B), `GW_SupportLut6` (`202` B), `GW_MiniHist` (`8` B), and `GW_FallbackScratch` (`10,120` B).
5. **Preserved Algorithmic Negative Results (Exact Parity with C++ v3 & v4):**
   - `exp1_3xor` `decoy_maj3_50pct`: `anti_collapse_T3` scored `30/32` exact (`min_acc_x100 = 5150`), whereas `off_diag_only` and `full_boolean_T3` scored `32/32`.
   - `exp1_3xor` `random_free`: `off_diag_only=31/32`, `full_boolean_T3=28/32`, `anti_collapse_T3=31/32`.
   - `exp1_3xor` `tempest_v2_seeds_301_316`: `off_diag_only=16/16`, `full_boolean_T3=15/16`, `anti_collapse_T3=15/16`.
   - `exp2_oov` `skewed_ltf_2_1_1_1_1`: unweighted matched-filter majority reached `8754` bps (`0/32` exact); even-width `k in {2,4,6}` fail under odd-only vocab (`0/32` exact) and pass under full `1..9` vocab (`32/32`).
   - `exp3_sim_ep2` `pure3xor_gates`: `short_plain` = `5005` bps, `short_plain_fb` = `4996` bps (`~50%`, pure 3-XOR output gates remain outside the shortlist front-end).
   - `v4_tinywing` `pure3xor_gates`: `l256 = 5012` bps, `all = 5012` bps (`~50%`).
   - `v4_gradual_drift` (`512`-tick linear ramp `P0(A) -> P1(AB)`): only `10/32` shifts triggered, `post_all = 6730` bps, `l256 = 7422` bps — gradual drift remains an open frontier.
   - `exp5_myne_audit`: single-row non-`h` mutation missed **`32/32`** by `spot_check_h0`; caught by `audit_surprise` (`10t`), `audit_hb16` (`9t`), `audit_poll_rr` (`3t`, `114` probes).
   - `exp5_balance`: imposing a balanced prior on `unbalanced` produced **`177/3,208`** wrong agreed bits (`15,686` missing-hyp flags); on `skewed_4211` **`109/834`** (`16,986` flags); balance-free had **`0`** wrong agreed bits across all 4 table classes.
6. **Bring-Up Fixes Resolved Before Sealing:**
   - Tightened `build-a001.ps1` static scan regex to exclude string literals (avoiding false hits on `"f32=%d"` CSV keys) and restrict bright-Eye checks to `import` lines (preserving `Ocellus_Kind` slots `7..9`).
   - Fixed `gw_ocellus.odin` convenience emitter vs direct `ocellus_make_receipt` test for Law 3 (`missing_witness_refused: true` confirmed via direct `ocellus_make_receipt(..., .Confirmed_Distinct, witness=0)`).
   - Escaped literal `{` / `}` as `{{` / `}}` inside `fmt.sbprintf` for `GLASSWING-TEMPEST-A001-OCELLUS.json` and `GLASSWING-TEMPEST-A001-TIMING-SIDECAR.json`.
   - Released `v3_sb`/`v4_sb` and `temp_allocator` before reporting live allocation counts (`live_allocs_after_csv_free = 0`, `leaks = 0`, `bad_frees = 0`).
   - Updated `gw_test.odin` `Cold-H` warm-episode assertion from `64 * 20` to `640 * 20` matching `gw_cold_replay_episode`.
   - Renamed `p` to local copy in `gw_cc2_push_dedup` and replaced `context`-requiring `assert` with guard in `contextless` `gw_cc2_fit`.
