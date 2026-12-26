# LIQUITSUGI-A002 · Inspection and Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `liquitsugi-a002`  
**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

---

## 1. What Was Inspected

- Full source code of `liquitsugi-a002/src/lk2_journal.odin`, `liquitsugi-a002/src/lk2_hot.odin`, `liquitsugi-a002/src/lk2_test.odin`, `liquitsugi-a002/cli/main.odin`, `liquitsugi-a002/verify_liquitsugi_a002.py`, and `liquitsugi-a002/build_and_run.ps1`.
- Frozen donor contracts and SHA-256 custody of `liquitsugi-a001/src`, `liquid_transducer-a003/src`, `paladin/src`, `quantsugi-a001/src`, and `quantsugi-a002/src`.
- Raw JSON output (`liquitsugi-a002-results.json`) and binary disk file (`cold_journal.lkj2`) from both initial and post-repair runs.

---

## 2. Defects Discovered During Preflight & Adversarial Self-Review

1. **Odin XOR Operator Typo (`lk2_journal.odin:92`):**
   - Initial draft used Python-style `^` instead of Odin bitwise XOR `~` in `lk2_bytes_digest`.
   - **Repaired** before first build (`^` -> `~`).
2. **Metric-Snapshot Ordering Defect in `L2-3` (`cli/main.odin`):**
   - First-pass CLI printed `c_a2.metrics.local_melts` *after* executing the real `2×2` edit test (`4` legitimate edit cells), conflating real edit melts with false noise melts (`a002_false_local` falsely reported `4,4,4,4,3,5` instead of `0,0,0,0,0,1`) and did not run a symmetric `2×2` edit check on `a001`.
   - **Repaired:** snapshotted `a1_false_local`, `a2_false_local`, `mu_q8`, and `melt_bar` strictly before the edit phase, and evaluated both `a001` and `a002` on the identical RNG-matched `2×2` edit stream.
3. **Melt-Snapshot `known` Mask Zeroing Seam (`lk2_hot.odin`):**
   - `lk2_melt_whole_sheet` zeroed `c.known = {}` before calling `lk2_record_event(..., attach_snapshot=true, snap_slot=slot)`. On unmodified crystallized worlds this was masked by shelter deduplication against the earlier `.CRYSTALLIZED` snapshot, but for a gold-seam-edited world melted *before* a fresh `.CRYSTALLIZED` event, the journaled snapshot stored `snapshot_known = {}` (all zeros) and could not wake after cold restore.
   - **Repaired:** `lk2_record_event` now sources `entry.snapshot_known` from `c.shelter[snap_slot].known` whenever `snap_slot < c.shelter_len`, and added adversarial unit test `test_gold_seam_edit_melt_preserves_snapshot_known_across_cold_restore` confirming 64-tick wake of an edited-then-melted world after `LKJ2` roundtrip.
4. **Unbound Snapshot Pixel Forgery Seam (`lk2_journal.odin` & `lk2_hot.odin`):**
   - Initial `lk2_journal_deserialize` and `lk2_hot_restore_from_cold` verified the outer `LKJ2` body digest and receipt `origin_root` chain, but did not cross-check `lk1.lk_picture_digest(&e.snapshot_rgb) == rec.canvas_digest` or canonical `has_snapshot <= 1`. A re-digested forged snapshot pixel or in-RAM snapshot mutation would have passed.
   - **Repaired:** enforced `src[off + 64] <= 1` and `lk1.lk_picture_digest(&e.snapshot_rgb) == rec.canvas_digest` in both `lk2_journal_deserialize` and `lk2_hot_restore_from_cold`, and added both a re-digested forgery unit test (`ERR_BAD_CHAIN`) and an in-RAM tamper CLI check (`tamper_in_ram_snapshot_rejected = true`).

---

## 3. What Was Reruned & Verified After Repairs

- Frozen `liquitsugi-a001` regression (`2/2` tests, `0` leaks) — PASS.
- `liquitsugi-a002` native unit tests (`3/3` tests, bounds ON, strict vet, `0` leaks) — PASS.
- Dual-pass CLI determinism for both JSON (`c45eb1e79ff6e476ffb8388ef697eea91549691f72c92f57a6dad7cbc5bb361b`) and `cold_journal.lkj2` (`9cbc70ef098aa02500eea6dcdd499737b5e200e14932f5b6f29f8a9ed34130fe`) — PASS.
- Clean-room Python 3 oracle (`verify_liquitsugi_a002.py`) verifying hygiene, 5 frozen donor digests, independent binary `LKJ2` parsing + body digest, and `L2-1..L2-3` invariants — `LIQUITSUGI_A002_ORACLE_OK=True`.

---

## 4. What Remains Unresolved / Deferred

- Fixed `[128]Lk_Journal_Entry` RAM staging size for the optional `Lk2_Cold_Journal` struct (streaming/ring-compacted disk journal deferred).
- `64`-bit non-cryptographic mixing digest vs. BLAKE3/SHA-256 (deferred).
- `3/4` vs `4/4` real-edit acquisition latency tradeoff at `20%` stuck-black flicker under a `40`-tick window (documented honestly in `NEGATIVE-RESULTS.md`).
- Frozen `liquitsugi-a001` retains its historical `melt` snapshot `known`-mask defect untouched by custody policy.
