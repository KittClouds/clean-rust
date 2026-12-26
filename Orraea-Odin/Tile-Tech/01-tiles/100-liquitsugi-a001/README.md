# `LIQUITSUGI-A001` (`L-KINTSUGI` · Tile `#100`) — Temporal-Axis Liquid-State Kintsugi

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` · `liquitsugi-a001` (Tile `#100` in `Tile-Tech`)
- **Live Read-Only Donors (5 frozen trees SHA-256 verified unchanged):** `liquid_transducer-a003/src` (`lst_decay`, `lst_clamp`, `lst_armor`), `paladin/src` (live `E_8(16)` lattice armor via `lst_armor`), `quantsugi-a001/src` (`GF(16)` Cauchy `[7, 3, 5]` MDS sheet & code), `quantsugi-a002/src` (`walshveil` `CHROMATIC` + member-level MDS self-healing), `kintsugi-fano/src` (untouched baseline)
- **Hygiene:** Pure integer Odin (`dev-2026-12`), zero floats, zero `do`, zero `/` or `%` in core `src/`
- **Authority / Scientific Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

## Temporal-Axis Architecture (`32 × 32` Living Self-Healing Tissue)

Solves classic Kintsugi's **Paint-vs.-Damage Paradox** by lifting `lst-a003`'s exact integer selective-plasticity physics into a `32 × 32` (`1,024`-cell) `[7, 3, 5]` Cauchy `GF(16)` MDS self-healing canvas:

1. **Per-Cell Matter Phase & Gold-Seam Welding ([lk_engine.odin](src/lk_engine.odin), [lk_shelter.odin](src/lk_shelter.odin)):**
   - Every cell carries a physical phase (`.CRYSTAL`, `.LIQUID`, `.GOLD_SEAM`, `.QUARANTINED`), a 4-bit log-likelihood suspicion counter, and a consistent candidate RGB register.
   - **Transient damage** (random scratches, `<= 25%` inconsistent observation noise, and physical RAM corruptions) leaves `.CRYSTAL` frozen and heals 100% via live `quantsugi-a002` with `0` melts.
   - **Persistent localized edits** (e.g. a `4×4` handle) shelter the intact ancestor FIRST (`lk_keep_ancestor`), melt ONLY the contradicted cells, refreeze them into `.GOLD_SEAM`, and incrementally update all 4 distant Cauchy `GF(16)` MDS parity notes in **`O(1)`** (`lk_paint_mds_cell`) — so future RAM damage heals to the **new gold-seamed picture**, not the old ancestor.
2. **Whole-Sheet Metamorphosis, `VERNALIS_WAKE` & Quarantine ([lk_engine.odin](src/lk_engine.odin)):**
   - Dual fast/slow CUSUM + `>= 32`-distinct-cell unbroken streak (`streak_mask`) / repeated-doubt broad detector cleanly separates localized edits from global world switches (`A → B → C → A → A'`).
   - An 8-slot **Shelter Bank** (never silently overwriting when full -> `LK_FLAG_SHELTER_FULL`) wakes remembered canvases in **`64` ticks** (`32` melt + `32` probe, **`33.4×` faster** than from-scratch re-learning) while **quarantining** locally contradicted cells so a returning picture `A'` keeps its brand-new mutation.
3. **Live `PALADIN` `E_8(16)` Shelter Latch Armor & Hash-Chained Cold-Start Journal ([lk_shelter.odin](src/lk_shelter.odin), [lk_types.odin](src/lk_types.odin)):**
   - Each shelter slot is backed by an `E_8(16)` lattice latch (`±128` occupied, `0` empty) stabilized via live `lst.lst_armor` (`pal.lattice_stabilize_8d`).
   - Every phase change seals a `64 B` `#align(64)` `Lk_Receipt_64` into a hash-chained journal supporting cold-start RAM recovery and tamper rejection.

## Build & Verification

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\liquitsugi-a001\build_and_run.ps1"
```

See [RESULTS.md](RESULTS.md), [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md), and [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
