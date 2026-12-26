# `QUANTSUGI-A002` (`Q-KINTSUGI` + Live `walshveil` `CHROMATIC` & Member-Level MDS Doubt)

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` · `quantsugi-a002`
- **Mandatory Inheritance (Untouched):** Inherits frozen [`quantsugi-a001`](../quantsugi-a001/) (`098-quantsugi-a001`) directly via read-only imports (`qk1 "../../quantsugi-a001/src"`), plus live frozen `walshveil/src`, `qst/src`, `kintsugi/src`, and `kintsugi-fano/src` (all 5 donor trees SHA-256 verified unchanged).
- **Classification:** `quant-inspired` (100% deterministic classical exact integer arithmetic over `Z[i]` and `GF(16)`; zero floats, zero `do`, zero `/` or `%` in `src/`, zero quantum hardware/speedup claims)
- **Authority / Scientific Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

## Spatial-Axis Upgrades Over `quantsugi-a001`

1. **Live `walshveil` `CHROMATIC` Morphogenetic Blueprint Compiler ([qk2_chromatic.odin](src/qk2_chromatic.odin)):**
   - Builds the local-window ambiguity conflict graph on any raw multi-colour motif (`<= 256` cells = `walshveil.MAX_BLOCKS`), invokes live `wv.graph_color(.DSATUR)` + `wv.color_recolor` + `wv.coloring_clashes` + `wv.schedule_from_coloring`, and maps the resulting chromatic states directly into `Q-KINTSUGI`'s `16` `Z[i]` lanes (`1..15`) with zero random search.
2. **Live `walshveil` `CHROMATIC` Zero-Conflict Fano-MDS Schedule ([qk2_chromatic.odin](src/qk2_chromatic.odin)):**
   - Partitions the `32 × 32` torus's `1,024` families into 4 parity cosets of `256` families (`wv.MAX_BLOCKS`), colors the exact cell-sharing conflict graph with live `walshveil` (`DSATUR` + `color_recolor` + `.CERTIFIED_EXACT` Walsh schedule), and yields `32` zero-collision independent color classes for lock-free Gauss–Seidel cascading repair.
3. **Joint 8-Bit Byte MDS Decoding + Surgical Member-Level Doubt ([qk2_fano_member.odin](src/qk2_fano_member.odin)):**
   - Replaces separate 4-bit nibble coalition checks (`~98%` spurious-tie rate on 4-member coalitions) with joint full-byte triad consensus (`1/256` random match).
   - Separates full-cell consensus (`bar = 7` first, blocking forged 4-member `BLANK`/`FOREIGN`/`SHIFTED` coalitions from self-confirming) from surgical member-level slot erasure (`s[cell].gone |= 1 << m`) + cross-family cell-scar tie-breaking for partial-cell damage (`COLOURS_ONLY` and sparse identical-delta pairs).

## Build & Verification

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\quantsugi-a002\build_and_run.ps1"
```

Outputs build artifacts and canonical JSON receipts to `C:\orraea-odin-target\quantsugi-a002\` (zero writes to `G:`).
See [RESULTS.md](RESULTS.md), [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md), and [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
