# `glasswing-tempest-a002` — Results (`Glasswing v5 Frontiers`)

- **Tag:** `Tempest`
- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` / `glasswing-tempest-a002` / `a002`
- **Disposition:** **`GLASSWING_TEMPEST_A002_PARTIAL__EXPLICIT_BLOCKER`**
- **Authority / Qualification / Review:** `proposed` / `HOLD` / `ai_only_self_audit`
- **Toolchain:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors`, bounds checks ON)
- **Zero-contamination locks:** `float_hits=0`, `bright_eye_hits=0`, `do_hits=0` in `src/*.odin`; zero backprop, zero surrogate gradients, zero external oracle (`calls=0`), zero raw-example bootstrap buffer, zero Jinai/`thist-space`/neural weights.
- **Final Binary:** `C:/orraea-odin-target/glasswing-tempest/a002/glasswing_tempest_a002.exe` (`683,520 B`, SHA-256 `6196f70cf7e03a2cf520623f41159af74cccba41fc824f99faef1aec6773e41e`)
- **Immutable `64 B` Mother SHA-256:** `a0b9c7e77b6f6120e0084aa186d08afe449222fc259329a2e193516e121e80b8` (`mother_immutable: true`)
- **Runtime (final `iter13`):** `RUN-01 = 40,484 ms`, `RUN-02 = 40,682 ms` (single-threaded CPU well inside `300 CPU s` / `600 wall s`; `TIMING-SIDECAR.json` `elapsed_ns = 40484114900`).

---

## 1. Exit-Gate Scoreboard (`GW2-G0` – `GW2-G5`)

| Gate | Requirement | Final (`iter13`, fresh seeds `701..732`) | Status |
| --- | --- | --- | --- |
| **`GW2-G0`** | Custody intact; `float=0, do=0, bright=0` in `src/`; `TinyWingV5 <= 53,248 B`; `0` leaks, `0` bad frees, `0` warm allocs (`256` eps); `5,000/5,000` label-flip; `RUN-01 == RUN-02` | `CUSTODY_OK=true`; `0/0/0`; **`47,788 B`** (`5,460 B` headroom, `> 4.64×` smaller than Lacey's `221,952 B`); `leaks=0`, `bad_frees=0`, `0` warm allocs; **`5,000/5,000`**; `4/4` deterministic outputs byte-identical | **PASS** |
| **`GW2-G1`** | Stationary `1.5M` `0` FA; mild `20%` `>= 30/32`; abrupt `32/32` `<= 4.0t`; gradual `512t` `32/32` & `last256 >= 95.0%` | Stationary `0/0/0` FA (`single`, `fast`, `slow`); mild `20%` `32/32` (both single & two-speed); abrupt **`30/32` @ `3.90t`**; gradual `512t` **`26/32`**, `oneshot=87.35%`, `settle_gate=83.06%` (`relock=26, flushes=0`) vs `a001` `10/32, 73.78%` | **PARTIAL** |
| **`GW2-G2`** | Dual-Track `BoolTensor3` (`4,144 B`, `0` extra bytes): `decoy=32/32`, `overlap_2=32/32`, `>= 366/368` | **`4,144 B`**, `decoy=32/32` (vs `anti_collapse=30/32`), `overlap_2=32/32`, **`367/368`** (`tempest_v2=16/16`, `off=367`, `anti=364`, `dual=367`) | **PASS** |
| **`GW2-G3`** | `pure3xor_gates >= 92.0%` + `0` regression on `joint`, `unbalanced`, `pairedEven`, `newSkills` vs `a001` | **`pure3xor_gates=95.25%`** (vs `a001` `50.07%`, **`+45.18 pp`**, `t3_trig=63`, `t3_feat=756`); `unbalanced=95.50%` (vs `95.43%`, **`+0.07 pp`**); `joint=95.05%` vs `99.38%` (`-4.33 pp`); `pairedEven=82.16%` vs `100.00%` (`-17.84 pp`); `newSkills=90.89%` vs `97.32%` (`-6.43 pp`); **`t3_trig=0`** on all four 2-XOR regimes | **PARTIAL** |
| **`GW2-G4`** | `true_maj5` `0/32` esc; `skew_21111 >= 99%`; `skew_321mm >= 99%`; `skew_42111 >= 98.5%`; mixed non-maj `>= 98%`; OOV logged | **`0/32` esc (`100.00%`)**; `skew_21111=100.00%` (`32/32` sup); `skew_321mm=100.00%` (`32/32` sup); `skew_42111_res_m1=99.96%` (`31/32` sup, vs no-boost `98.20%, 23/32`); `AND_3 / MUX_3_sab / DNF_ab_or_cd / even_maj_4 = 100.00%`; OOV `43211=99.80% (31/32)` & `7var=88.39% (0/32)` | **PASS** |
| **`GW2-G5`** | `V5-5` torture `>= 92.0%`; `ocellus_bridge/` `64 B` / 13-offset + `>= 9` checks; child `Cold-H` `0x00020500` | **`V5-5=99.99%`** (`cusum_det=32/32`, `stalls=0/32`, `b0=100.00%, b1=99.96%, b2=100.00%, b3=100.00%, b4=100.00%`); **`9/9` Ocellus checks `true`** (`s256_perm_invariant=true`); child `Cold-H` `0x00020500` `reopen_bytes=0`, `reopen_sha=0`, `live_h=0`, `^0x55` tamper refused | **PASS** |
| **Stretch `MetaWingV5`** | Optional `32 × 37,888`-tick rerun vs `MetaWingV4` | `paired_1401_1432`: `MetaWingV4` `tail512=99.66%, cost=18906, alarms=255` vs `MetaWingV5` `tail512=99.32%, cost=19235, alarms=254` (`fresh_701_732`: `99.30%, cost=19235, alarms=254`) — **PARKED** | **PARKED** |

**Explicit blockers explaining `PARTIAL__EXPLICIT_BLOCKER`:**
1. **`GW2-G1`:** `abrupt_swap_P0A_to_P1AB` reached `30/32` detected (`3.90` mean ticks; target `32/32`), and `gradual_512_ramp` reached `26/32` detected (`v5_oneshot_cusum=87.35%`, `v5_cusum_settle_gate=83.06%`; target `32/32` and `>= 95.0%`). Root cause verified in `diag_iter10`: on the remaining `2` abrupt seeds and `6` gradual seeds, `P0(A)` still had active `fb_ctx >= 0` at `t=2048` (keeping `views_ready` false during the swap/ramp).
2. **`GW2-G3`:** `pure3xor_gates` leaped from `50.07%` to **`95.25%`** (`+45.18 pp`) and `unbalanced` beat `a001` (`95.50%` vs `95.43%`) with **`t3_trig=0`** across all four 2-XOR regimes, but `joint` (`-4.33 pp`), `pairedEven` (`-17.84 pp`), and `newSkills` (`-6.43 pp`) trailed `a001` on fresh seeds `701..732` under the unified `CUSUM + Settle-Gate` wrapper. (Note: `iter10` achieved `joint=97.54%`, `unbalanced=94.23%`, `pairedEven=94.44%`, `newSkills=90.04%`, `pure3xor_gates=95.13%` with `flushes=5`.)

---

## 2. Structural Footprint & Determinism

- `sizeof(GW_TinyWingV5)` = **`47,788 B`** (ceiling `53,248 B`; `sizeof(GW_TinyWing)` `a001` = `40,220 B`; Lacey baseline = `221,952 B`)
- `sizeof(GW_BoolTensor3)` = **`4,144 B`** (`0` extra bytes for Dual-Track!)
- `sizeof(GW_T3Bank10_I8)` = **`20,240 B`** (overlaid with `GW_TinyMoments` via `#raw_union GW_Mom_Or_T3`)
- `sizeof(GW_SupportLut6)` = **`202 B`** (`12` slots in `GW_Lut6_Pool`)
- `sizeof(GW_Cusum_Gate)` = **`16 B`**; `sizeof(GW_Two_Speed_Cusum)` = **`32 B`**
- `odin test src/`: `4/4` passed in `237.5031ms`; `odin test ocellus_bridge/`: `1/1` passed in `164.1µs`
- **Dual-pass `RUN-01 == RUN-02` SHA-256:**
  - `GATE-RECEIPT.json`: `6df9f25e6a79041d72a7e2fc47fc36bc1aa76a1360b5ceaaca4b5d96ea3e1548` (`2,470 B`)
  - `GLASSWING-TEMPEST-A002-V5.csv`: `1eb1b706c1d0cf2a5b58777c4c4cea15058acb69a9afcc101be465b737f7821a` (`5,985 B`, `72` rows)
  - `GLASSWING-TEMPEST-A002-OCELLUS.json`: `5123431aef565a042706be43b77526a016a3349507c78ac42f234f8f3d41ecc9` (`2,207 B`, `9` receipts)
  - `GLASSWING-TEMPEST-A002-ETHOGRAM.json`: `9414d485bad9eedd2f67c52133c640bb6c1687ab5c9d550987d47f20785e0d4d` (`428 B`)
- **Child-Process `Cold-H` (`0x00020500`):** `records=3`, `inc=2->3`, `reopen_bytes=0`, `reopen_sha=0`, `live_h=0`, `mother_ok=true`, `receipt_ok=true`, `replay_ok=6598/12800`, `shifts=0`, `digest=0xd5ccf7f2b4d679fe`, `cap_sha=35a655ba224535855ad541c7fb0c49dd324d886cb88fc30b90e60d414db9caf8`; `^0x55` tamper: `rejected=true ok=false mother_ok=false receipt_ok=false`.

---

## 3. Honest Scope Note on `a001` Parity Carryover

`glasswing-tempest-a001` (`V3` `142/142`, `V4` `29/29`, LF SHA-256 `d7c0784c2d632d71c6bb285082aeaa691a0135c862980508cfa54c0bad382d00`) remained strictly frozen and verified intact by SHA-256 in `build-a002.ps1` (`a001` source manifest `1b5bf7ec…`, artifact manifest `3ee304f4…`). `glasswing-tempest-a002` re-verified `GW_BoolTensor3` on the full `368`-problem suite (`367/368`) including `tempest_v2_seeds_301_316` (`16/16`), and re-ran `GW_TinyWing` (`a001` code copied read-only) head-to-head inside `V5-3` on fresh seeds `701..732`; it did **not** re-emit the `a001` standalone `V3`/`V4` parity text files.
