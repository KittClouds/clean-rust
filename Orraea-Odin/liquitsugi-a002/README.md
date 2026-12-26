# LIQUITSUGI-A002 (Tile #101)

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `liquitsugi-a002`  
**Predecessor:** `liquitsugi-a001` (Tile #100, frozen read-only)  
**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)  

## Overview

`liquitsugi-a002` is the **Hot/Cold Storage Separation & Adaptive Viscosity** successor to `liquitsugi-a001`:

1. **Separated Hot Runtime (`Lk2_Hot_Canvas` = `44,032 B`):** Drops the `410 KiB` embedded snapshot journal from the hot working state (`470,016 B -> 44,032 B`, **`10.67×` leaner**, fits comfortably inside L2 cache). Callers pass an optional `journal: ^Lk2_Cold_Journal = nil` sink only when durable cold replay is required.
2. **Sparse Deterministic `LKJ2` Cold Binary Wire Format (`src/lk2_journal.odin`):** Serializes non-snapshot events in `66 B` (`64 B Lk_Receipt_64 + 2 B flags`) and snapshot events in `3,266 B` (`66 B + 3,072 B RGB + 128 B known`), preceded by a `24 B` header (`"LKJ2"`, version `1`, count, `head_root`, and full-body 64-bit digest). Both `lk2_journal_deserialize` and `lk2_hot_restore_from_cold` verify the body digest, receipt hash chain, canonical flags, and `lk_picture_digest(snapshot_rgb) == receipt.canvas_digest`.
3. **Non-Broad Viscosity Adaptation (`src/lk2_hot.odin`):** Resolves `a001`'s `quiet == (slow == 0)` noise-clamp limit by permitting gentle upward `mu_q16` adaptation when sustained error pressure (`slow >= LK_SLOW_ALARM / 2`) is proven non-broad (`streak_cnt < LK_BROAD && broad_consistent < LK_BROAD`), dynamically thickening `melt_bar` (`4 -> 5 -> 6 -> 7`) under `15%–25%` consistent stuck-black flicker.

## Files

- `src/lk2_journal.odin` — Separated `Lk2_Cold_Journal` and sparse deterministic `LKJ2` serializer/deserializer
- `src/lk2_hot.odin` — `44,032 B` `Lk2_Hot_Canvas`, non-broad viscosity controller, and cold-journal restore
- `src/lk2_test.odin` — 3 native Odin unit tests (0 leaks, bounds ON, strict vet)
- `cli/main.odin` — Head-to-head harness (`L2-1` hot/cold disk roundtrip & tamper, `L2-2` lifecycle/gold-seams/quarantine, `L2-3` `a002` vs frozen `a001` stuck-black flicker)
- `verify_liquitsugi_a002.py` — Independent clean-room Python 3 oracle (static hygiene, 5 frozen donors, independent binary `LKJ2` disk parser & digest verifier, `L2-1..L2-3` invariants)
- `build_and_run.ps1` — Full build, `a001` regression, `a002` unit tests, dual-pass JSON & `LKJ2` binary determinism check, and oracle runner

## Build & Verify

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\liquitsugi-a002\build_and_run.ps1"
```

All outputs are written to `C:\orraea-odin-target\liquitsugi-a002\` (zero writes to `G:` and zero edits to any frozen donor).
