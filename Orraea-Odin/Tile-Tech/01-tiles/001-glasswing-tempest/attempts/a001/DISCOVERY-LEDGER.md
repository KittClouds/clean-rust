# `glasswing-tempest-a001` — Discovery Ledger

*Tag: `Tempest` · Authority: `proposed` · Qualification: `HOLD` · Passing Gate: `NONE` · Review: `ai_only_self_audit`*

## Verified Results & Port Milestones

1. **Exact Cross-Language Parity (Odin vs C++17):** Pure zero-float Odin reproduced **`142/142`** rows of `results_v3_iter2.csv` and **`29/29`** rows of `results_v4_iter3.csv` with **`0` mismatches** after LF normalization (v4 LF SHA-256 `d7c0784c2d632d71c6bb285082aeaa691a0135c862980508cfa54c0bad382d00`).
2. **Exact Ocelli Contract Integration (`ocellus_bridge`):**
   - `glasswing_tempest.Ocellus_Receipt` is **`64` B, `#align(64)`**, with all 13 field offsets (`0, 8, 16, 24, 32, 40, 48, 52, 56, 57, 58, 59, 60`) compile-time `#assert`-identical to frozen `Orraea-Odin/orraea-eyes/ocellus_abi_v2.Ocellus_Receipt`.
   - Wave 1 (`0..6`) and Wave 2 (`7..10`) `Ocellus_Kind` slots are preserved verbatim; additive Glasswing slots occupy `11..14` (`Glasswing_Moment`, `Glasswing_Shortlist`, `Glasswing_Shelter`, `Glasswing_Meta`).
   - Exact integer `i64` bounds preserve `float_hits == 0` in `src/`, while `ocellus_bridge` verifies lossless `i64 -> f64` conversion within `[-2^53, 2^53]`.
   - All contract laws verified in unit tests and run receipts: Belnap 4-valued absorbing join, causal firewall (`source_epoch > available_epoch -> Refused_Fail_Closed`), mandatory nonzero `split_witness_hash` for `Confirmed_Distinct`, inverted-bounds & `i64` overflow guards, refuted balance prior / missing-hypothesis emitting `.Contested`, decoupled Shelter (`A_i=0, R_i>0 -> .Neither` provisional, never `.Tombstoned`), and `NB2-G1` `S_256` gauge-tie permutation invariance.
3. **Real OS Child-Process `Cold-H` Continuity (`0x00020500`):** Using frozen read-only `cbwa-v2/src` and `mnemosyne-bc01/src`, persisted 3 × 64 B records (`GW_Capsule_64`, `GW_Mother_Constitutional_State`, `Ocellus_Receipt`). Child verify passed with `reopen_bytes=0, reopen_sha=0, live_h=0, inc 1->2`, exact deterministic replay `6598/12800 shifts=0 digest=0xd5ccf7f2b4d679fe`, and middle-byte corruption (`^ 0x55`) cleanly rejected.
4. **Zero-Allocation Hot Path:** `mem.Tracking_Allocator` proved **`0` warm allocations**, **`0` leaks**, and **`0` bad frees** across `5,000` `TinyWing` complement label-flip leakage checks plus `256` consecutive replay episodes.
5. **Headline Scientific Numbers Reproduced in Pure Odin:**
   - `exp1_3xor disjoint`: `32/32` exact across all 3 methods (`anti_collapse_T3` verified).
   - `exp2_gauge13`: `3/3` exact 3-way symmetry (`Ocellus .Confirmed_Tie`).
   - `exp5_gauge_swap`: `0` external diffs across `4,096 x 32 = 131,072` states (`Ocellus .Confirmed_Tie`).
   - `exp5_v2_shelter_forced` (self-contained Odin port of `CoCrystalV2` + `V2BankShelter`): `32/0/0` wins on `AB first32` (`9210` vs `7016` bps).
   - `v4_4xor`: `16/16` exact across all 6 configurations (`BoolTensor4 = 22,360` B).
   - `v4_nonmaj_lut`: `224/224` exact (`SupportLut6 = 202` B).
   - `v4_unseg_metawing` (`32` seeds × `37,888` continuous ticks): `tail512 = 9966` bps, `cost = 18,906`, `sh_hits = 64`, `alarms = 255`.
   - `v4_3layer_recursive` (`32` seeds): `L2 = 9883` bps, `L3 = 9640` bps, `L3 word = 8219` bps vs linear `6076` bps.

## Open Scientific Frontiers (Pending Separate `OWNER GO`)

1. Gradual drift detection & tracking across slow linear mixing ramps (`10/32` shifts at `512` ticks).
2. Extending `ShortlistView` / `TinyWing` front-ends to crack pure 3-XOR output gates online without blowup.
3. Unweighted-majority vs skewed LTF online escalation inside `TinyWing` (`SupportLut6` integration).
