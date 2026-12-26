# VITALIS · `vitalis-a001` (`VITALIS Σ4 · The Developmental Economy`) Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `vitalis-a001` (tag: `Tempest`)
- **Workspace:** `C:/code land/clean-rust/Orraea-Odin/vitalis/`
- **Outputs:** `C:/orraea-odin-target/vitalis/a001/` and `attempts/a001/`
- **Authority:** `proposed` · **Scientific Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit` (`reviewers: []`)
- **Predecessor Reference Note:** On-disk `Vitalis Σ3` package found at `D:/1Download/Vitalis_Sigma3/vitalis3/` (`test.py` / `results.txt`, zip SHA-256 `61b5e4c08293637470b7206d831b57fd7564a67a7bede4d1c40442ad79947c77`), reproduced verbatim (`0/14` mismatches).
- **Hygiene & Custody:** Python AST `float_hits = 0`, `div_hits = 0`; Odin `float_hits = 0`, `do_hits = 0`, `bright_eye_hits = 0`; `ocellus_slots_allocated = 0` (`0..22` intact); `PREDECESSOR_CUSTODY = VERIFIED_UNCHANGED` across all 10 frozen roots (`ocellus_abi_v2`, `aether_mnemosyne`, `dendrite_axon`, `spectre`, `phantomwing`, `prism`, `reality-sigma`, `chronospindle`, `cbwa-v2`, `mnemosyne-bc01`).
- **Tests, Speed & Determinism:** `5/5` `odin test` PASS (`797.1339 ms`, `0` warm allocs / `0` leaks / `0` bad frees across `1,000,000` ticks); `vitalis_a001.exe` (`536,576 B`, `b03e7d363d57c6d44930192fd131bb615319432d12695bf4f41867d787c374c4`); `RUN1_WALL_MS = 970.93 ms`; byte-identical dual-pass `RUN-01 == RUN-02` across all 5 outputs.

---

## Exit Gate Summary (`VT-G0`–`VT-G7`)

| Gate | Verified Result | Status |
| --- | --- | --- |
| `VT-G0` | `Vitalis_Receipt_32 = 32 B` (`#align(16)`), `Vitalis_Treasury_64 = 64 B` (`#align(64)`), `Vitalis_Regulator_64 = 64 B` (`#align(64)`), `VT_Mother_64 = 64 B`, **`Vitalis_Core = 2,816 B`** (`<= 16,384 B`), `ocellus_slots_allocated = 0`, `0` floats/`do`/bright-eye, `0` warm allocs (`1,000,000` ticks), `RUN-01 == RUN-02` byte-identical, `10/10` frozen roots unchanged | **PASS** |
| `VT-G1` | Stage 1 zero-float Python (`PY_AST_HYGIENE=PASS`): verbatim `Vitalis Σ3` reproduction **`0/14` mismatches**; `V7-EqByte`, `V8-A..E`, `V9-B` locked into `VT-PY-RECEIPT.json`; hill-climb iterations `VT-PY-R01..R04` logged verbatim | **PASS** |
| `VT-G2` | **`1,000,000` native Odin ticks (`39.48 ms`):** `commits = 668,347`, `partial_reclaims = 86,985`, `cancellations = 108,330`, `dup_rejected = 62,499`, `budget_abstains = 136,338`, `drought_lux_ops = 43,750`, `total_reclaimed = 543,482`, **`conserv_viols = 0`**, **`neg_balance_viols = 0`** | **PASS** |
| `VT-G3` | `V7` **strictly equal `256 B`** (`64` seeds × `12,000` reqs = `768,000`): `LRU_16 = 63.90%` (`191,824` writes), `Anchor_16 = 61.76%` (`191,972`), `Admit_12d_8g8 = 63.02%` (`32,811`), **`Admit_14d_8g4 = 66.15%` (`+2.25 pp`, `28,113` writes = `-85.34%`!)**; separate `384 B` ref: `Admit_16d_16g = 68.25%` (`55,842` writes) | **PASS** |
| `VT-G4` | **`V8-A`** (`VT-PY-R02` bit-exact Odin parity, `0` viols): `sigma_reg` beats `fixed_adaptive` across all 5 worlds (`7494/4475/4298/4888/7421` vs `6628/4245/3904/4483/6625`), beats `fixed_lease` on `switch` (`4475 vs 4433`) & `hidden` (`4298 vs 4169`), and runs `5,639` funded `Lux` ops during drought. **`V8-B/C`** (`64` seeds × `8,192`, `1..16`-tick delay, no mandatory labels): **`fac_lease_adaptive = 5,286,435`** (`tail = 1,366,043`, **`fac_maxgap = 96 <= 128`**, **`0` conserv/credit viols**), beating `adaptive_joint` (`5,282,681`, `gap = 160`), `local` (`5,124,534`, `gap = 167`), `joint` (`5,086,686`), `lease_coalition` (`626,671`), and `uniform` (`1,225,988`) | **PASS** |
| `VT-G5` | **`V8-D` (`seen_thr = 12`):** `recurring_96` **`+27,136`** (`512/512` invested, `0` false ref); `transient_8` **`0`** (**`0/512` invested**, `0` false inv vs `always_invest = -12,288`); boundary logged honestly (`b_24=-9,728`, `b_32=-5,632`, `b_40=-1,536`). **`V8-E` (`trust_q8`):** `util` `9,295 → 9,342`, `fraud_picks` `6,077 → 5,410` (`231 → 206 bp`, floor `~208 bp` random explore), **exploitative fraud picks `835 → 168` (`-79.88%`!)**, `mean_trust = [250, 1, 230]`, post-shift honest recovery `95.06%` | **PASS** |
| `VT-G6` | **`V5` deliberation:** `192/192` exact `1/3/5`-hop chains (vs `64/192` 1-hop KV), `32/32` 2-cycles killed, `32/32` bogus refused, `864` Vita reclaimed, `0` viols. **Fair static overwrite KV:** `mutable/generation/recency KV = 8,192/8,192 (100%)` vs `Σ1+ Delta-FOEM = 7,948/8,192 (97.02%)`. **`V9-B` virgin transplant (`0` task weights):** newborn `[24,80,32] -> 1,141,914 (early 318,595)` vs transplant `[4,32,96] -> 1,130,364 (early 296,334)`, **`delta = -11,550 (early -22,261)`** *(honest negative result preserved!)*. **`V9-C` read-only `PRISM`:** volume **`[1, 5, 16, 45]`**, `prism_lux_debt = 44`, `0` mutations | **PASS** |
| `VT-G7` | Child-process `Cold-H` (`0x00020500`) `H0/H1/H32` `ok=true` (`reopen_bytes=0`, `reopen_sha=0`, `live_h=0`, `inflight=5`, `win_nz=true`, **`dup_caught=true`**), tamper `mom_ok=false`, byte-flip `exit=4`; `verify_vt.py`: **`10/10` PASS, `0` mismatches** (bit-exact Python-to-Odin parity) | **PASS** |

---

## Timing Sidecar (`VT-A001-TIMING-SIDECAR.json`, Quarantined)

`endurance_1m_us = 39,477` · `v7_eqbyte_us = 141,182` · `v8a_us = 426,852` · `v8bc_us = 282,946` · `v8de_us = 14,301` · `v5_v9bc_us = 14,881` (`970.93 ms` total wall time).

## Terminal Disposition

**`VITALIS_A001_COMPLETE__READY_FOR_REVIEW`** · **`Qualification: HOLD`** · **`Authority: proposed`**.
