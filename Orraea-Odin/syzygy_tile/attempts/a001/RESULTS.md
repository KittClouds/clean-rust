# Tile `SYZYGY` (`syzygy-tile-a001`) — Dedicated Gauge-Transport & Invertibility-Audit Seam

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `syzygy-tile-a001` (`a001`)
- **Lineage:** Derived conceptually from `CAMP FANG-Ω · a001 (F2B)`; existing `Orraea-Odin/syzygy/` and `camp-fang-a001/` left **100% untouched**.
- **Authority / Qualification / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit`
- **Ocellus ABI Slots Added:** `0` (`ocellus_slots_added = 0`, Cold-H ABI `0x00020500`)
- **Hygiene:** `float_hits=0 do_hits=0 core_divmod=0` (zero floats, zero `do`, zero `/` or `%` in `syz_tile_kernels.odin`, zero warm-path heap allocation)

## Architecture (`Orraea-Odin/syzygy_tile/`)
- **`Syz_Seam_Frame_64`** (`64 B`, `#align(64)`): bus-ready frame carrying `gauge_gen`, `cert_digest`, `src_tile_id`, `dst_tile_id`, `dim`, `rank`, `lost_bits`, `shift_log2`, `kind`, `verdict`, `belnap`, `is_involution`, `transport_ops`, `checksum_crc32`.
- **`src/syz_tile_kernels.odin`:**
  1. **Permutation + XOR Gauge (`syz_audit_and_invert_perm`):** `u64` bijection bitmask, collision `lost_bits` count, exact roundtrip verification, `syz_transport_table_perm_i32`.
  2. **`GF(2)` Linear & Involution Gauge (`syz_audit_and_invert_gf2`):** exact Gauss-Jordan `[T | I]` up to `64×64`, involution detection, algebraic double-check `T * T^{-1} == I && T^{-1} * T == I`, `syz_transport_table_gf2_i32`.
  3. **Exact Integer Orthogonal Walsh-Hadamard / Signed-Perm (`syz_audit_and_invert_orth`):** verifies `T^T T = 2^shift * I` with zero float/sqrt/div, exact `syz_transport_vec_orth`.
  4. **Monotone Seam Epoch Audit (`syz_emit_seam_frame`):** refuses stale `gauge_gen` replays (`.Refused_Stale_Gen`), lossy erasures (`.Refused_Lossy`), rank drops (`.Refused_Rank_Deficient`), and non-orthogonal shears (`.Refused_Non_Orthogonal`).

## Verification Results
- **Unit Tests:** `3 / 3` passed in `2.3989ms` (`-vet -warnings-as-errors`, zero memory leaks).
- **Binary:** `C:\orraea-odin-target\syzygy_tile\a001\syzygy_tile_a001.exe` (`532,992` B, SHA-256 `2f32f68449638cdb90720d046a220a24a5ffdfe3b9f7a7f42bdc8c3534ae1687`).
- **Determinism:** Double-run identical `SYZT-A001-RECEIPT.json` SHA-256 `639d17374c991f076a67e6816d54fb7fefa9ca52a24275ba540307c5a610598e`.
- **`CAMP FANG-Ω · F2B` Arena (`1,024` seeds):**
  - Invertible gauge: **`944‰`** accuracy, **`0` self-collisions** (matches F2B `942.61‰` reference!).
  - 1-bit lossy erasure: **`1,024 / 1,024` refused**, **`0 / 1,024` admitted**.
- **Algebraic Stress:** `64 / 64` random invertible `GF(2)` `8×8` matrices certified & inverted; `64 / 64` 1-bit-lossy projections refused; `H8` exact Walsh-Hadamard roundtrip `ok=1`.
- **Vespera 4-Organ Co-Adaptation (`BOLMO-ZF`, `HOLO`, `ATTENTION`, `CREDIT`):**
  - With `SYZYGY` zero-retrain pullback transport: **`1,000‰` (100.0%)** accuracy!
  - Without `SYZYGY`: **`611‰` (61.1%)** accuracy (`+38.9 pp` delta!).
  - Corrupt downstream writes: **`0`** (`stale_refused=2`, `lossy_refused=2`, `non_orth_refused=1`).
- **Runtime Bench (`SYZT-A001-BENCH.csv`):** full suite (`GF(2)` 64× + `H8` + F2B `1,024` seeds + Vespera `256` ticks) = **`870,900 ns` (`0.87 ms`)**.
- **Cold-H (`abi=0x00020500`):** `H=0, 1, 32` write/verify OK (`records=4, reopen_bytes=0, sha_checks=0, handles=0`, receipt SHA `0926d442a48581f99e9f24a6f92b4f3b7d0348071853c84ff603aa4bbe86452a`), `3/3` tamper refusals, `H=32` byte-flip **`exit=4`**.
