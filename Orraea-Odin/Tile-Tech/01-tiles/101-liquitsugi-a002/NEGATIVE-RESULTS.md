# LIQUITSUGI-A002 · Negative Results, Tradeoffs & Known Boundaries

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `liquitsugi-a002`  
**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

Honest record of every observed limitation, tradeoff, and unclosed boundary:

1. **False-Melt Suppression vs. Real-Edit Acquisition Latency Tradeoff at `20%` Stuck-Black Flicker:**
   - Under `20%` consistent stuck-black `(0,0,0)` flicker, `a002`'s elevated `melt_bar = 6` eliminated all `4` false local melts (`4 -> 0`), but within a fixed `40`-tick/cell edit window only `3/4` cells of the real `2×2` edit completed welding (vs. `4/4` for `a001` at `melt_bar = 5`).
   - Cause: each `(0,0,0)` glitch during the edit resets `cand_rgb` and `susp = 1`, so requiring `6` consecutive clean observations (`p = 0.8^6 = 0.262`) increases the tail time to melt compared to `bar = 5` (`p = 0.8^5 = 0.328`). Increasing viscosity buys false-melt immunity at the honest cost of slightly slower local-edit confirmation under heavy noise.
2. **Non-Zero False Local Melt at `25%` Consistent Flicker (`1` residual):**
   - `a002` reduced `25%` stuck-black false local melts `6×` (`6 -> 1`), not to zero. A single cell hit `7` consecutive `(0,0,0)` draws during the `4,000`-tick bombardment before `mu_q8` climbed past `52` (`bar = 7`).
3. **In-Memory Cold Sink Still Fixed-Capacity (`128` entries = `426,048 B`):**
   - While `Lk2_Hot_Canvas` is now `44,032 B` (`10.67×` leaner) and the on-disk `LKJ2` format is sparse (`28,462 B` for `43` entries), the optional in-memory `Lk2_Cold_Journal` struct still allocates a fixed `[128]Lk_Journal_Entry` staging buffer (`426 KiB`) when instantiated, and caps at `128` entries (`lk2_journal_append` returns `false` when full). A streaming append-only disk writer / ring-compacted cold store remains future work.
4. **64-Bit Custom Integrity Digest, Not Cryptographic Hash:**
   - `LKJ2` uses a fast pure-integer 64-bit mixing digest (`lk2_bytes_digest`) coupled with `a001`'s 64-bit `origin_root` / `canvas_digest` chain. This detects accidental corruption and single-pass forgery cleanly (`ERR_BAD_DIGEST` / `ERR_BAD_CHAIN`), but is not collision-resistant against a cryptographic adversary (e.g., BLAKE3/SHA-256).
5. **Inherited `liquitsugi-a001` Melt-Snapshot `known` Mask Defect Remains in Frozen `a001`:**
   - Adversarial audit uncovered that clearing `c.known = {}` before `record_event(..., attach_snapshot=true)` drops `snapshot_known` for any gold-seam-edited world melted before crystallization. This was fixed and regression-tested in `liquitsugi-a002`, while frozen `liquitsugi-a001` remains untouched as historical evidence.
6. **No Independent Human Adjudication or Production Qualification:**
   - All verification is `ai_only_self_audit` on synthetic `32×32` pictures; qualification stays `HOLD`.
