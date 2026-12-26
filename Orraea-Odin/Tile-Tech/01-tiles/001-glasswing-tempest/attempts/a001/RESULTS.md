# `glasswing-tempest-a001` — Results Report (Pure Odin Port + Ocelli Contract + `Cold-H`)

- **Campaign / Run / Tag:** `ginger-kitsune-odin-lab-v01` / `glasswing-tempest-a001` / **`Tempest`**
- **Package / Binary:** `Orraea-Odin/glasswing-tempest/` · `G:/glasswing-tempest-target/glasswing_tempest_a001.exe` (`812,544` B, SHA-256 `3a5415a048672037b122a176f6ad4324523f44d0128284ca82c1fe3e3f56b843`)
- **Authority / Qualification / Passing Gate / Review:** `proposed` / **`HOLD`** / **`NONE`** / `ai_only_self_audit`
- **Source Attribution:** [SOURCE-ATTRIBUTION.md](SOURCE-ATTRIBUTION.md)

## 1. Hygiene, Footprint, Determinism & `Cold-H`

- **Static Scan (`src/*.odin`):** `float_hits = 0`, `bright_eye_hits = 0`, `do_hits = 0`.
- **Unit & Bridge Tests (bounds checks ON, `-o:speed -microarch:native -vet -warnings-as-errors`):**
  - `odin test src/` (`-vet-nil-deref -vet-uninitialized -vet-atomic-access`): **`3/3` passed in `3.4117735s`** (`test_gw_abi_and_indices`, `test_gw_ocellus_contract`, `test_gw_leakage_zero_warm_alloc_and_determinism`: `0` warm allocs across `256` episodes, `5,000` TinyWing complement label-flip checks, `0` leaks, `0` bad frees).
  - `odin test ocellus_bridge/`: **`1/1` passed in `173.4µs`** (compile-time `#assert` identity on size `64` B, align `64` B, and all 13 offsets `0..60` vs frozen `Orraea-Odin/orraea-eyes/ocellus_abi_v2`).
- **Mother Immutability:** `a0b9c7e77b6f6120e0084aa186d08afe449222fc259329a2e193516e121e80b8` (`mother_immutable = true`).
- **Struct Footprints:** `Mother = 64 B`, `Capsule_64 = 64 B`, `Event_32 = 32 B`, `Ocellus_Receipt = 64 B`, `BoolTensor3 = 4,144 B`, `BoolTensor4 = 22,360 B`, `SupportLut6 = 202 B`, `MiniHist = 8 B`, `FallbackScratch = 10,120 B`, `ShortlistPool = 4,480 B`, `ShortlistSimLearner = 81,048 B` (vs C++ `81,040 B`), `TinyWing = 40,220 B` (exact C++ match), `MetaWingV4 = 34,016 B`.
- **CLI Leak Audit:** `live_allocs_after_csv_free = 0`, `leaks = 0`, `bad_frees = 0` (`RUN-01`: `116,120 ms`, `RUN-02`: `114,147 ms`).
- **Dual-Pass Determinism (`RUN-01 == RUN-02`, all `5/5` outputs byte-identical):**
  - `GATE-RECEIPT.json`: `8e1b98c4a299256185abb817e599ea056cc248ae65f321e5ee1317b64949be25`
  - `GLASSWING-TEMPEST-A001-V3.csv`: `a5f555bc1a815d7528a34852e0292e8ea820c8ed4f9c0b3641baec24888971f9`
  - `GLASSWING-TEMPEST-A001-V4.csv`: `d7c0784c2d632d71c6bb285082aeaa691a0135c862980508cfa54c0bad382d00`
  - `GLASSWING-TEMPEST-A001-OCELLUS.json`: `1ad722660fa7f18c5cd2da8aa1272794906858a7cac5fabae9fd5fdd4b55f1eb`
  - `GLASSWING-TEMPEST-A001-ETHOGRAM.json`: `ce3e8be202786f0994d5f511b7b3fd961932d98a609a86ef30e955fcc64ca341`
- **Child-Process `Cold-H` (`0x00020500`, [GLASSWING-TEMPEST-A001-COLD-H.json](GLASSWING-TEMPEST-A001-COLD-H.json)):** `records=3`, `inc 1->2`, `reopen_bytes=0`, `reopen_sha=0`, `live_h=0`, `mother_ok=true`, `receipt_ok=true`, `cap_sha=68130026bd482e8b898ddcf94e702b7cd3af5e6ee894df870a562f0dd5f23d11`, deterministic replay `6598/12800 shifts=0 digest=0xd5ccf7f2b4d679fe`, middle-byte flip (`^ 0x55`) cleanly rejected (`rejected=true ok=false`).

## 2. Exact C++17 Parity Summary

| Suite | C++ Reference | Odin Output | Lines Matched (LF-normalized) | Notes |
| --- | --- | --- | --- | --- |
| Glasswing v3 (Suites 1–5) | `results_v3_iter2.csv` (`12,195` B CRLF) | `GLASSWING-TEMPEST-A001-V3.csv` (`12,053` B LF) | **`142/142` (`0` mismatches)** | Exact row-for-row match incl. `CoCrystalV2` shelter `32/0/0` |
| Glasswing v4 (Suites 1–5) | `results_v4_iter3.csv` (`3,352` B CRLF) | `GLASSWING-TEMPEST-A001-V4.csv` (`3,323` B LF) | **`29/29` (`0` mismatches)** | LF SHA-256 `d7c0784c2d632d71c6bb285082aeaa691a0135c862980508cfa54c0bad382d00` |

## 3. Ocelli Contract Verification (`7/7` Checks Passed)

- `gauge_13_tie_confirmed`: `true` · `gauge_swap_tie_confirmed`: `true`
- `causal_refused`: `true` · `missing_witness_refused`: `true`
- `missing_hyp_contested`: `true` · `dormant_shelter_neither`: `true`
- `s256_perm_invariant`: `true` (`256` handle permutations)
- Receipt dump: [GLASSWING-TEMPEST-A001-OCELLUS.json](GLASSWING-TEMPEST-A001-OCELLUS.json) (`8` receipts, `64` B `#align(64)` ABI).

## 4. Key Scientific Headlines Reproduced

- **v3:** `v3_3xor_disj_exact = 32/32`, `gauge_13_equiv = 3/3`, `gauge_swap_ext_diffs = 0` (`131,072` states), `v3_leakage_ok = 5,000/5,000`, `exp5_v2_shelter_forced` `AB first32`: `9210` vs `7016` bps (`32/0/0`).
- **v4:** `v4_4xor_disj_exact = 16/16`, `v4_lut6_all_full = 224/224`, `v4_leakage_ok = 5,000/5,000`, `v4_metawing_tail512_bps = 9966` (`cost = 18,906`, `sh_hits = 64`, `alarms = 255`), `v4_3layer_l2_bps = 9883`, `v4_3layer_l3_bps = 9640`, `v4_3layer_word_bps = 8219`, `v4_3layer_lin_bps = 6076`.
- **Negative results preserved:** See [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md).
