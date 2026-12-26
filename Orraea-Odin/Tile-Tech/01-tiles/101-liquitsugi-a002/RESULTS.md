# LIQUITSUGI-A002 · Experimental Results (Tile #101)

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `liquitsugi-a002`  
**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)  
**JSON Output:** `C:\orraea-odin-target\liquitsugi-a002\liquitsugi-a002-results.json`  
**JSON Raw SHA-256:** `5c3cba84e6491768ed41e9cdc8f4b9a1a68ab59a5497b9685546721f82298711`  
**JSON Timing-Stripped Dual-Pass SHA-256:** `c45eb1e79ff6e476ffb8388ef697eea91549691f72c92f57a6dad7cbc5bb361b`  
**Cold Binary (`cold_journal.lkj2`) Dual-Pass SHA-256:** `9cbc70ef098aa02500eea6dcdd499737b5e200e14932f5b6f29f8a9ed34130fe`

---

## 1. Test, Regression & Oracle Summary

| Check | Result |
|---|---|
| Frozen `liquitsugi-a001` regression (`odin test`) | `2/2` PASS (`42.97 ms`, `0` leaks) |
| `liquitsugi-a002` unit tests (`odin test`, bounds ON, strict vet) | `3/3` PASS (`7.04 ms`, `0` leaks) |
| Dual-pass JSON determinism (`run1` vs `run2`) | Exact SHA-256 match |
| Dual-pass `cold_journal.lkj2` disk binary determinism | Exact SHA-256 match |
| Clean-room Python 3 oracle (`verify_liquitsugi_a002.py`) | `LIQUITSUGI_A002_ORACLE_OK=True` (`3/3` suites + LKJ2 Disk Verify + Hygiene + 5 Frozen Donors) |
| Static hygiene (`liquitsugi-a002/src/*.odin`) | `0` float types, `0` `do`, `0` `/` or `%` |

---

## 2. L2-1 · Hot/Cold Footprint & Sparse `LKJ2` Disk Durability

| Metric | Measured Value |
|---|---:|
| Frozen `liquitsugi-a001` `size_of(Lk_Canvas)` | `470,016 B` |
| `liquitsugi-a002` `size_of(Lk2_Hot_Canvas)` | **`44,032 B`** (**`10.67×` leaner**) |
| Separated `size_of(Lk2_Cold_Journal)` (optional sink) | `426,048 B` |
| Recorded cold journal entries (`A→B→C→A→B→A'`) | `43` entries |
| Dense struct-array equivalent (`43 × 3,328 B`) | `143,104 B` |
| Sparse `LKJ2` disk file (`cold_journal.lkj2`) | **`28,462 B`** (**`5.03×` smaller**) |
| Serialize / Deserialize + Verify latency | `87 µs` / `102 µs` |
| Disk deserialize status | `OK` |
| Cold-start hot restore (`disk_restore_ok`, `slots`, `dropped`) | `true`, `3`, `0` |
| Disk-restored wake of Worlds `A, B, C` (with `journal = nil`) | `[true, true, true]` |
| 1-bit disk receipt flip rejection | `ERR_BAD_DIGEST` |
| 1-bit disk snapshot pixel flip rejection | `ERR_BAD_DIGEST` |
| Re-digested forged snapshot pixel rejection (unit test) | `ERR_BAD_CHAIN` |
| In-RAM snapshot pixel tamper rejection (`canvas_digest` binding) | `true` |
| Disk-restored PALADIN `E_8(16)` 2-lane repair / `(+16,+16)` reject | `true` / `true` |

---

## 3. L2-2 · Lifecycle, Wake Quarantine & Gold-Seam Parity

| Metric | Measured Value |
|---|---:|
| Learn `B` / `C` from scratch | `2,138` / `2,138` ticks |
| `VERNALIS_WAKE` to `A` / `B` | **`64`** / **`64`** ticks (`33.4×` faster than from-scratch) |
| Wake to edited `A'` (`4×4` handle edit) | `triggered = true`, `quarantined_on_wake = 2`, `gold_seams = 16`, `exact = true` |
| Post-edit `12×12` RAM `SCRIBBLE` healed to edited `A'` | `true` |
| Gold-seam-edited `A'` melted before crystallization -> cold `LKJ2` restore -> wake | PASS (`test_gold_seam_edit_melt_preserves_snapshot_known_across_cold_restore`) |

---

## 4. L2-3 · Non-Broad Viscosity Adaptation vs. Frozen `a001` (Adversarial Stuck-Black Flicker)

4,000 observations per noise level concentrated on 64 active cells (repeated hits to stress consistent `(0,0,0)` flicker), followed by a matched symmetric `2×2` real-edit test (`40` ticks/cell under the same flicker rate). Pre-edit noise metrics are snapshotted strictly before the real-edit test.

| Stuck-Black Noise | `a001` `mu_q8` / `bar` | `a001` False Local | `a001` 2×2 Welded | `a002` `mu_q8` / `bar` | `a002` False Local | `a002` 2×2 Welded |
|---:|---:|---:|---:|---:|---:|---:|
| `0%` | `12` / `4` | `0` | `4/4` | `12` / `4` | `0` | `4/4` |
| `5%` | `16` / `4` | `0` | `4/4` | `16` / `4` | `0` | `4/4` |
| `10%` | `28` / `5` | `0` | `4/4` | `28` / `5` | `0` | `4/4` |
| `15%` | `17` / `4` | `0` | `4/4` | **`42` / `6`** | `0` | `4/4` |
| `20%` | `19` / `5` | `4` | `4/4` | **`43` / `6`** | **`0`** | `3/4` |
| `25%` | `20` / `5` | `6` | `4/4` | **`65` / `7`** | **`1`** | `4/4` |
| **Total false local (`0–25%`)** | — | **`10`** | `24/24` | — | **`1`** (`10×` lower) | `23/24` |

False whole-sheet melts were `0` across every noise level for both `a001` and `a002`.
