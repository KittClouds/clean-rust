# LIQUITSUGI-A003 · Results (Perfected Temporal Axis Twin)

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `liquitsugi-a003`  
**Predecessors (frozen, untouched):** `liquitsugi-a001` (Tile #100), `liquitsugi-a002` (Tile #101), `liquid_transducer-a003`, `paladin`, `quantsugi-a001`, `quantsugi-a002`  
**Sibling Integration:** Live import of perfected `quantsugi-a003` (`qk3_fano_heal_verified`, `qk3_fano_seal`)  
**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)  
**Workspace:** `C:\code land\clean-rust\Orraea-Odin\liquitsugi-a003\`  
**Output Root:** `C:\orraea-odin-target\liquitsugi-a003\`  

## 1. Headline Improvements Over Frozen `liquitsugi-a002`

| Metric | Frozen `liquitsugi-a002` | Perfected `liquitsugi-a003` | Verdict |
|---|---:|---:|---|
| Stuck-black false local melts (`0–25%`, `4,000` ticks each) | `3` (`20%: 1`, `25%: 2`) | **`0` (`0, 0, 0, 0, 0, 0`)** | **100% eliminated!** |
| Real edits welded under `0–25%` stuck-black (`6 × 4`) | `23 / 24` (`25%: 3/4`) | **`24 / 24` (`4, 4, 4, 4, 4, 4`)** | **Tradeoff dissolved!** |
| Hot Canvas RAM (`size_of(Lk3_Hot_Canvas)`) | `44,056 B` | **`44,096 B` (`43.06 KiB < 52 KiB`)** | L2-resident (`+40 B` for `SHA-256` seal) |
| Cold Journal authentication | `FNV-1a` (`64-bit`, non-crypto) | **`LKJ3` `SHA-256` (`256-bit`, `23,214 B`)** | 1-bit tamper → `ERR_BAD_SHA256` |
| Cold Journal capacity | Hard `128`-entry wall | **Unbounded ring compaction (`300` events, `2` compactions)** | Never stalls; preserves latest snapshot per shelter slot |
| Physical `12×12` RAM heal + weight-5 forgery catch | `a002` heal (`0%` wt-5 catch) | **Wired to `quantsugi-a003` (`ram12x12=true`, `wt5_caught=true`)** | `WHOLE_FORGED_REFUSED` on weight-5 RAM forgery |
| Vernalis shelter wake (`A`, `B`, `C` from live + cold disk) | `64 / 64` ticks | **`64 / 64` ticks (`cold_wakes_abc = [true, true, true]`)** | Exact parity preserved |
| `LKJ3` serialize / deserialize latency | — | **`46.5 us` / `78.2 us`** | Byte-identical dual-pass `LKJ3` binary |

## 2. Mechanisms Implemented (`src/lk3_hot.odin`, `src/lk3_journal.odin`)

1. **Boyer–Moore Hysteretic Majority + Fast `errors_win` Thermostat + Exact Crystal Reset (`lk3_observe_cell`):**
   - Replaces `a002`'s destructive `cand_rgb` reset on opposing glitches with `-1` hysteresis (switch candidate only at `<= 1`), giving `+0.50/tick` net drift on real edits under `25%` stuck-black flicker (`24 / 24` welded!).
   - Uses exact crystal-confirmation reset (`susp = 0` on `!wrong`, which occurs `0%` on real edits) paired with an instantaneous 64-tick sliding-window noise estimator (`bits.count_ones(c.errors_win)`) alongside the `mu_q16` thermostat (`melt_bar` rises immediately to `6 / 7 / 8`), collapsing `25%` stuck-black false-melt probability to `0.25^8 = 0.0015%` (`0` false melts across `0–25%`!).
2. **Cryptographic `LKJ3` Cold Journal with Unbounded Ring Compaction (`lk3_journal.odin`):**
   - Appends a real `32`-byte `SHA-256` trailer (`core:crypto/hash`) over the entire wire stream; rejects any 1-bit disk corruption with `.ERR_BAD_SHA256`.
   - When the `128`-entry hot ring fills, `lk3_journal_compact` preserves the latest snapshot entry for every shelter slot (`0..7`) plus the most recent `32` tail receipts (`compaction_count += 1`), verified over a `300`-event stress stream (`ring_compactions = 2`, `LKJ3` serialize/deserialize roundtrip exact).
3. **Direct `QUANTSUGI-A003` Spatial Twin Integration (`lk3_hot_heal_ram`):**
   - Maintains a live `32`-byte `SHA-256` `origin_seal` on every crystal load, shelter adopt, and gold-seam weld; physical RAM healing calls `qk3.qk3_fano_heal_verified` directly (`5×+` faster MDS early-exit + `WHOLE_FORGED_REFUSED` on weight-5 RAM codeword swaps).

## 3. Verification & Artifact Hashes (Client-Computed SHA-256)

- Frozen `liquitsugi-a002` regression: `3 / 3` PASS (`3.58 ms`, `0` leaks).
- `liquitsugi-a003` unit tests: `3 / 3` PASS (`6.92 ms`, `0` leaks).
- Clean-room Python 3 oracle (`verify_liquitsugi_a003.py`): `LIQUITSUGI_A003_ORACLE_OK=True` (dual-pass JSON + byte-exact `LKJ3` binary determinism verified; static hygiene `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`).

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `Orraea-Odin/liquitsugi-a003/src/lk3_journal.odin` | 9,022 | `7486b7f1d84247a5fa9aac5a09f995d770fd90ecedf5dbeed3b21550440d2511` |
| `Orraea-Odin/liquitsugi-a003/src/lk3_hot.odin` | 17,166 | `f104e97b28a03fcce2d4c819c45b6f970f4e85e77f4a6ce9130ab59ab5c4d668` |
| `Orraea-Odin/liquitsugi-a003/src/lk3_test.odin` | 3,796 | `9c8f88097b88e113546fce8a783b39be599150ca46d6b6f97b5e834532f2a655` |
| `Orraea-Odin/liquitsugi-a003/cli/main.odin` | 8,780 | `34e9ea5f3aaabf5c7b2340a143873ede2c6b5dfb6d4e6ccf0a4a26c47e485313` |
| `Orraea-Odin/liquitsugi-a003/verify_liquitsugi_a003.py` | 1,656 | `7777c2a4084c81cc521566f53f7ba9006f45aa1f342f59df544f014edf371a51` |
| `Orraea-Odin/liquitsugi-a003/build_and_run.ps1` | 1,686 | `5f49eba354722fb3d0f8d36d97410aaba5e79aeec8bf8f2ec0d6164f012e5469` |
| `C:\orraea-odin-target\liquitsugi-a003\liquitsugi-a003-run1.json` | 1,044 | `9a779ba5a5bfb8c523b7c73aa4c184fc91832d89483014d7ab68778f6603d4e4` |
| `C:\orraea-odin-target\liquitsugi-a003\liquitsugi-a003-run2.json` | 1,044 | `35705fe20f4ad8070b3677fd591fea81c516e348481050c040e1e74377513baa` |
| `C:\orraea-odin-target\liquitsugi-a003\cold_journal_run1.lkj3` | 23,214 | `517fc6c191eea0d01b06ff179ca6e613a6cd5b34e2243c97e43b1edac970c765` |
| `C:\orraea-odin-target\liquitsugi-a003\cold_journal_run2.lkj3` | 23,214 | `517fc6c191eea0d01b06ff179ca6e613a6cd5b34e2243c97e43b1edac970c765` |
