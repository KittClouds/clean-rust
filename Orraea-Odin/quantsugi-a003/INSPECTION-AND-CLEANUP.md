# QUANTSUGI-A003 · Inspection and Cleanup Receipt

**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

## 1. What Was Inspected
- Frozen donors read strictly read-only before implementation:
  - `Orraea-Odin/quantsugi-a001/src/qk_gf16.odin`, `qk_fano.odin`
  - `Orraea-Odin/quantsugi-a002/src/qk2_fano.odin`
  - `Orraea-Odin/kintsugi-fano/src/heal.odin`
- All `quantsugi-a003` source, test, CLI, build, and oracle files inspected after final edits.

## 2. Defects Discovered & Repaired
1. **Stall in `capacity_safe_peel` (`430 / 432` on `side = 16`):** Guarding `fam_gone >= 4` without an unguarded fallback stalled `1` `BLANK` and `1` `SHIFTED` trial at `side = 16`. Repaired by adding an explicit unguarded `PEEL_BARS` fallback when guarded peeling stalls.
2. **Spurious `agree == 4` poisoning during `mend` (`19×19`–`20×20` regressions):** Discovered that `2` errors in `5` alive symbols hit spurious `agree == 4` codewords at `~7.8%` per family. Repaired by enforcing rock-solid `is_cert := (agree == alive) || (agree >= 5)` in `mend` and restricting punctured `alive <= 6, uniq, agree == 4` strictly to multi-family Wave-2 `whole_doubt` (`bar = 7, 6`).
3. **Round-1 `bar = 7` clean-cell erasure on `21×21`:** Proved mathematically that `against[clean] <= 7` always, so starting with Wave-1 `bar = 8` eliminates all Round-1 clean-cell erasures (`0 / 583`) and unlocks `24 / 40` full-cell recovery on `21×21` (`0 / 40` in `a002`).
4. **Dead scaffolding removed:** Removed intermediate `qk3_fano_certified_peel`, `has_live_contradiction`, and `full_cell_mode` red-handed slot purging (-117 net lines) in favor of the clean unified 2-wave peel (`bar = 8` → `bar = 7, 6` → exact mend).

## 3. Final Adversarial Self-Review
- **Zero donor modification:** Frozen `quantsugi-a001`, `quantsugi-a002`, `kintsugi-fano`, `qst`, `walshveil` untouched; `quantsugi-a002` regression passes `3 / 3` (`0` leaks).
- **Zero oracle leakage / hardcoded answers:** All decoding uses live GF(16) Cauchy triads, live `qst` Grover certification, live `walshveil` chromatic schedule, and real `core:crypto/hash` `SHA-256`.
- **Static hygiene:** `0` floats, `0` `do`, `0` `/` or `%` in `src/qk3_perfected.odin`, verified by `verify_quantsugi_a003.py`.
- **Dual-pass determinism:** Run 1 and Run 2 JSON outputs are exact-equal after stripping volatile `a3_timing_ms` (`chain_root = 0xd574ad8537a513fb`, `a3_triads = 244,399`, `a3_early_exits = 139,867`).
- **Reruns:** Full `build_and_run.ps1` pipeline (regression + unit tests + dual-pass CLI + Python oracle) rerun clean after all cleanup edits (`exit 0`).
- **Open items:** `21×21` structured-coalition tail (`16 / 40`) and `24×24 COLOURS_ONLY` (`1 / 8`) remain open and documented honestly in `NEGATIVE-RESULTS.md`.
