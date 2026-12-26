# TSUGI-GAUNTLET-A001 · Negative Results & Hard Boundaries

**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

## 1. Catastrophic Stack-Order & Ablation Failures
1. **`C12_PAL_ON_TSUGI_A003` (`24 / 64` vs `45 / 64` for `C13_TSUGI_A003_ON_PAL`):** Placing Feistel diffusion (`PALINDROMIA`) *above* `QUANTSUGI-A003` avalanches a localized `20×20` patch into global 128-bit block noise before MDS decoding can act, collapsing `20×20` recovery from **`8 / 8` → `0 / 8`** (`-21 / 64` total).
2. **`C10_QK3_ON_LK3` / `C08_TUB_ON_LK3` (`0 / 32` edits survived on `R7`):** Placing any static origin-sealed armor *above* `LIQUITSUGI-A003` misclassifies legitimate local edits as physical corruption and reverts them.
3. **`K07_AXON_ONLY_CHORDS` (`83.79%`, `-3.92 pp` vs `K06_TUBULINA_ONLY_RING` `87.71%`):** Removing the sequential Tubulina ring collapses `H7_n20` from `85.3%` → `73.8%` (`-11.5 pp`) and `H6c` from `93.4%` → `89.9%` because non-chord nodes (`WV`, `PW`) lose circulation to the memory twins.
4. **`K09_SWAP_AXON_ON_TUB` (`87.14%`, `-0.47 pp` vs `K08_SWAP_TUB_ON_AXON` `87.61%`):** Letting Axon push raw lag *before* Tubulina consensus degrades `H6_LAG` (`93.0% → 90.4%`) via premature stale-lag propagation.

## 2. Hard Ceilings & Honest Scope Boundaries
- **`C16_PERP_3D_HYPERCUBE` (`61 / 64`):** Still misses `3 / 8` trials on `R4` (`21×21` unmarked SCRIBBLE) because `R5` (`23×23`) tested **marked erasures** (`FANO_LOST`) for the `0° ⟂ 90°` Turbo decoder whereas unmarked `21×21` SCRIBBLE relies on single-plane Bar-8 peeling; extending `0° ⟂ 90°` cross-plane consensus to unmarked `21×21`–`23×23` scribbles remains future work.
- **Memory Overhead of `C16_PERP_3D_HYPERCUBE`:** Combining `S0` (`8 KiB`) + `S90` (`8 KiB`) + `112` perpendicular `tb2.Log` cylinders (`11.6 KiB` lattices + `2 B/tick` notes per cylinder) multiplies storage `~3.5×` over a single `QUANTSUGI-A003` sheet; perpendicular resilience is an explicit memory-for-survivability trade, not free compression.
- **Part B `K00`/`K01` Absolute Score Difference vs `heph-spaghetti-fano-a006` (`87.32%` vs `89.42%`):** Part B uses a compact unified 128-tick harness with slightly stricter `H4_OOD` (`72.3%` vs `88.8%` because `sf6` used an extra 8-tick history window on `PAL` Nemesis synthesis); all `K00..K11` head-to-head deltas (`+0.96 pp` for `K10_PERP_TUB_X_AXON`, `-3.92 pp` for `K07_AXON_ONLY`) are measured on the exact same paired seeds and habitats.
- **`K10_PERP_TUB_X_AXON` `H1n` Mild Tradeoff:** While `#1` overall (`88.28%`, `H7n = 87.5%`), `K10` dips slightly on `H1_PER` noisy (`85.2%` vs `K05`'s `87.1%`) due to faster partition sync during transient ambush ticks.
