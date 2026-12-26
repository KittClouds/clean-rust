# CHRONOGENESIS-a002 · Mandatory Inspection, Cleanup & Adversarial Self-Review Receipt

**Commission:** `CHRONOGENESIS-a002` (`ALLOSTASIS · The Acquisition of Physiological Law`)  
**Workspace:** `C:\code land\clean-rust\Orraea-Odin\chronogenesis-a002\` (greenfield sibling; zero edits to `chronogenesis-a001` or any frozen donor)  
**Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## 1. Preflight Inspection (Inherited Code & `chronogenesis-a001` Defects Resolved)

Before writing `chronogenesis-a002`, we audited the complete `chronogenesis-a001` CPU reference (`cg_cpu_ref.odin`), Vulkan shader (`chronogenesis.comp`), runner (`cli/main.odin`), oracle (`verify_cg.py`), frozen donors (`hepar/src`, `holotsugi/src`, `holotsugi-qst/src`, `heph-fano-mind-a001/src`, `tilewires/src`, `tilewires-a002/src`, `hephaestus/src`), and live `orraenix-rooms` records:

| # | Inherited `a001` Defect / Obligation | Resolution in `chronogenesis-a002` |
|---|---|---|
| 1 | `rng_env` coupled to feedback delay draws | Separated 5 PRNG streams (`rng_env`, `rng_fb`, `rng_lrn`, `rng_cor`, `rng_int` + `rng_test`); `rng_env` drawn unconditionally every tick; `seed_env` paired identically across architectures per `(geom, habitat)`. |
| 2 | Biased linear-probe distinct-bit corruption | Replaced with exact **uniform sampling without replacement** (Fisher-Yates partial shuffle using bit-exact `umulExtended` / `(u64*u64)>>32`, zero `/` or `%`). |
| 3 | Hop-age-only packet staleness | Added rolling 6-bit **event-bound packet identity `ev_id`** + hop freshness (`al_ev_is_newer`), eliminating echo loops and cross-event aliasing. |
| 4 | Artificial `n_active > 4` fever rejection & `n_active >= 3` coalition hack | Removed completely. Replaced with natural finite per-node RX queue (`Q_CAP = 3`, `2` during `H14` bottleneck) causing real packet drops, and natural 3-operand distributed inputs (`nodes 0, 2, 3 -> 6`) in `H6_COALITION`. |
| 5 | Conflated simulated energy & actual compute work | Separated conserved simulated `energy_spent` from measured computational expenditure `work_ops` (honestly billing `256`-op `HOLOTSUGI` Gray decoding, regulatory updates, ARTICULUS trials, centralized `42`-op HEPAR vs edge-local `2+3`-op transfers). |
| 6 | Supplied constant rule stored in `HOLOTSUGI` | Replaced with **actual acquired physiological habits** (`target_ema`, `theta`, `U`, `art_arm`, plus `tau_est`, `conf` in `T5`), reporting storage bytes (`1/4/8/16 B`) separately from payload bits (`8/16 b`) and decode ops. |
| 7 | `S7`/`S8` bitmask swap in `a001` | Replaced with explicit faculty override bits (`bit8=V, bit9=H, bit10=M, bit11=override`). |
| 8 | Malformed `chronogenesis-a001` Discovery Atlas revision reference | Audited via exact `orraenix_discovery_atlas` `read` on `chronogenesis-a001-emergent-scheduling-v01`. Verified exact live revision ID: **`r-room-1bf53d39c41310c7ca28793f00c2ab807b613f165a47a335e38ee8318ddf5438`** (SHA-256 `0bf6bf79c6efa2e80bf10ebff2aa94c8ea8a7123c439d3c5bf7f730c1e8b28ee`). |
| 9 | Missing prior `articulus` crate/tile | Confirmed absent via workspace scan and archive search; implemented bounded ARTICULUS II–III directly from Section III with strictly single-expressed-config credit and **zero simultaneous counterfactuals**. |

---

## 2. Post-Implementation Defects Discovered & Repaired (Attempts 1 → 2 → 3)

Adversarial inspection of Attempt 1 (`5/10` gates, `0xee60224063b937c4`) and Attempt 2 (`7/10` gates, `0x4daac3a36e864e85`) caught **7 genuine code/modeling defects**, all repaired cleanly in lockstep between `shaders/allostasis.comp` and `src/al_cpu_ref.odin`:

1. **Downward `target_ema` collapse (Attempt 1):** `q_full != 0` (`-6`) and `r_i < 0` (`-6`) drove `target_ema` down to `47.7`, aggravating `V×M` double-suppression (`-2.55 pp`). Repaired by tracking actual packet drops (`q_drop_i`) separately from `q_full`, removing harsh `q_full` damping, and coupling plastic `M`'s `eff_tgt` with `VITALIS`'s utility `U[i] >> 1`.
2. **Non-binding energy economy (Attempt 1):** `E_init = 48, E_cap = 256, inflow = 6..7` left organs saturated with `0.0%` starvation and `0.0` HEPAR transfers/ep. Repaired to realistic conserved scarcity (`E_init = 20, E_cap = 96, inflow = 1..4`, `H12_ASYM_COST = {2, 4, 6, 8, 10, 12, 14}`).
3. **Penalized 2-arm ARTICULUS startup (Attempt 1):** Arm 0 imposed `+4` threshold penalty vs `ART_NONE` (`0`). Repaired to 4 bounded physiological configurations (`arm 0..3`) starting at neutral `arm 0` (`thr_off = 0, tgt_off = 0, refrac_len = 2`), spanning threshold, target, hysteresis, and refractory duration.
4. **Hardcoded transplant leaking into `A0_FIXED_PHYS` (Attempt 1):** Static transplant constants mutated `A0` (`a0_control_diff = 4.45`). Repaired by empirically measuring `TR_CHILD_DENSE`'s actual `(avg_tgt, avg_th)` output and passing that real donor state into `TR_TRANSPLANT_D2S`, yielding exact `a0_control_diff = 0.000` naturally without special-casing.
5. **Quantization bias overwriting `A0` on wakeup (Attempt 1):** `pack_habit` floored `68 -> 56` and wrote decoded state back into fixed `A0`. Repaired with rounded quantization (`+8 >> 4`) and guarded physiological overwrite to plastic architectures (`arch != 0 && arch != 10`) while still grading `habit_ret_ok` on all architectures.
6. **Silent `HEPAR_UNIFORM` promotion bug (Attempt 2):** `if (hep_mode == 0) hep_mode = 3` silently overwrote `HEPAR_UNIFORM` into `HEPAR_LOCAL_LEASE` (`102.37` transfers/ep!). Repaired with explicit `hep_ovr` bit (`bit 7` of `sub_mode`), restoring true `0.0`-transfer `HEPAR_UNIFORM` (`47.41%`) and proving `HEPAR_LOCAL_REQ` (`49.17%`) beats both `HEPAR_UNIFORM` and `HEPAR_CENTRALIZED` (`47.92%`).
7. **One-way `target_ema` upward ratchet (Attempt 2):** `if (desired < target_ema + 4) desired = target_ema + 4` forced monotonic upward drift to `110.9` at `16,384` ticks. Removed the clamp so hits track actual winning activity symmetrically, raising `A6` at `16,384` ticks from `40.63%` to `42.87%` and `A9_ARTICULUS_EXP` to `46.76%`.

---

## 3. Verification & Adversarial Self-Review

- **Static Scan:** `float_hits=0`, `do_hits=0`, `div_hits=0`, `mod_hits=0` across all `src/*.odin` and `shaders/allostasis.comp`.
- **SPIR-V Validation:** `glslc --target-env=vulkan1.3 -O` + `spirv-val --target-env vulkan1.3` clean (`109,856 B`).
- **Unit Tests (`odin test`, bounds ON, `-vet -warnings-as-errors`):** `2/2` passed (`26.2 ms`), `0` leaks, `0` bad frees, exact `256/256` parity with frozen `holotsugi` & `holotsugi-qst`, exact `256`-op Gray decode billing, exact conservation across all `11×15` archs×habitats.
- **Live GPU↔CPU Parity:** `0 / 4,096` mismatches across all `11` archs, `11` geoms, `15` habs, `6` mats, `ART 0..5`, `HEPAR 0..3`, faculty overrides, and transplant/freeze/reset flags.
- **Conservation & Validation:** `0` conservation violations across `3,538,944,000` ticks; `0` Vulkan validation errors.
- **Dual-Run RTX 3080 Determinism:** Independent `run1` vs `run2` matched bit-for-bit on all 4 stage roots (`0x327931b66895d5b1`, `0x6ecf1e7b51a08b22`, `0x82e1676dd6bc4a1f`, `0x77dac7ee46ea5a1e`), `allostasis_suites.json` (`0x5dd731b8eb1e7381`), `allostasis_trace.json` (`d35910269116b1b3…`), and `FINAL_RECEIPT_ROOT = 0xbe02f80c691488ab`.
- **Donor Immutability:** Zero files edited in `chronogenesis-a001/` or any frozen donor directory; zero writes to `G:`; zero git commits/pushes.

---

## 4. What Remains Unresolved (Explicitly Open — Not Classified Closed)

1. **`G1` (`FAIL`):** Coupling `plastic_target` cleanly with `HEPAR`'s `tier` alarm so joint allostasis (`A6`) preserves `A4`/`A5`'s `+5.02 pp` advantage on `H12_ASYM_COST` without suppressing adaptation on `H10_SHIFTING_RATE`.
2. **`G8` (`FAIL`):** Persistent cross-environment transfer of transplanted childhood operating points without introducing runaway ratcheting (requires structural consolidation / slowed meta-plasticity).
3. **`T5_DIST_PROTECTED` metabolic starvation:** Reducing dormant maintenance cost below `inflow_per_org = 2` (e.g., intermittent refresh rather than per-tick tax) so 16-bit holographic protection does not starve awakening cells (`3.64%` acc).
4. **Short-horizon ARTICULUS exploration cost:** Accelerating 4-arm physiological selection so `A9` outperforms `ART_NONE` at `256`–`512` ticks as well as `1,024`–`16,384` ticks.
