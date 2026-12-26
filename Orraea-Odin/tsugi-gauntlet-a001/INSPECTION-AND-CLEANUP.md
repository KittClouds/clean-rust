# TSUGI-GAUNTLET-A001 · Inspection and Cleanup Receipt

**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

## 1. What Was Inspected
- Actual donor source inspected read-only before implementation:
  - `Orraea-Odin/tubulina-v2/src/repair.odin`, `rules.odin`, `traffic.odin`, and `cli/gates.odin` (`damaged_run` exact tick/flip order)
  - `Orraea-Odin/quantsugi-a003/src/qk3_perfected.odin` and `Orraea-Odin/liquitsugi-a003/src/lk3_hot.odin`
  - `Orraea-Odin/heph-spaghetti-fano-a006/src/sf6_cpu_ref.odin`, `cli/main.odin`, `build-and-run.ps1`
  - `Orraea-Odin/pal-mem-stack-a001/src/pms_cpu_ref.odin`

## 2. Defects Discovered & Repaired During Execution
1. **`perp_qk3_turbo_heal` scratch-copy contamination on `R5 (23×23)`:** Single-plane `qk3_fano_heal_verified` fallback peeling over-erased clean border cells of `s0` before returning `.OPEN_SUPERPOSED`, blocking the `0° ⟂ 90°` Turbo loop (`0 / 8`). Repaired by running single-plane `qk3` on a scratch copy `s0_try := s0^` and committing only on `.WHOLE_VERIFIED` — immediately unlocking **`8 / 8`** on `R5 (23×23)`.
2. **`R7` false-melt counter bug:** Initial code checked `lk.metrics.local_melts == 0` *after* Phase 2 (which legitimately melts `4` cells to weld `4` real edits!), causing false failure on `C11`/`C13`/`C16`. Repaired by checking `phase1_false_melts == 0` (recorded strictly after the `1,000`-tick flicker phase) and extending noisy edit rounds `40 → 60` (`32 / 32` edits welded, `0` false melts, `8 / 8` recovered).
3. **JSON brace escaping in `cli/main.odin`:** Escaped `{`/`}` as `{{`/`}}` inside `fmt.sbprintf` format strings.
4. **Dead loop & unused imports removed:** Cleaned draft byte-packing loop in `pal_mirror_encode` and unused `bits`/`lk1` imports in `tg_armor_gauntlet.odin`.

## 3. Final Adversarial Self-Review
- **Zero donor modification:** All frozen donors and `quantsugi-a003`/`liquitsugi-a003` untouched.
- **Zero free backup copies:** Part A injects identical physical corruption coordinates into `s_work`, `s90_work`, `tub_ser`, `tub_prp`, and `pal.blocks` simultaneously.
- **Bit-exact GPU↔CPU parity:** `0 / 4,096` mismatches across all `12` configs × `2` noise × `8` habitats; dual-pass GPU determinism root `0x2724762544c0460b` exact.
- **Static hygiene & oracle:** `0` floats, `0` `do`, `0` `/` or `%` in `src/*.odin`; `TSUGI_GAUNTLET_A001_ORACLE_OK=True` on clean rerun after final edits.
- **Open items:** Extending `0° ⟂ 90°` Turbo to unmarked `22×22`/`23×23` scribbles (not only marked erasures) and reducing `C16` storage footprint remain open and documented in `NEGATIVE-RESULTS.md`.
