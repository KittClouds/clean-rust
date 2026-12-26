# `CHRONOGENESIS-a001` · Negative Results, Failure Boundaries & Preserved Attempt History

Status: `proposed` / `HOLD` · Review: `ai_only_self_audit`. Every negative, partial, and confounded outcome — as well as every earlier attempt (Run 0, Rev 1, Rev 2, Rev 3) — is preserved explicitly.

## 1. Honest Negative & Partial Findings in Sealed Rev 4 (`0x5d6263d716fd4f3f`)

1. **Simple Reactive Priority (`S2_PRIORITY_STATIC`) Beat All Adaptive Physiologies on 256-Tick Overall Mean Accuracy (`81.52%` vs `66.22%` `S8` / `49.50%` `S11`):**
   - `S2_PRIORITY_STATIC` (`D >= 10 || rx_req != 0`) sat directly at the lowest per-episode sensory gain `env_sig_amp = 10` and woke unconditionally on any fresh incoming wire packet, avoiding threshold adaptation lag during short 256-tick episodes (`5,577 E`, `14.62` acc/1kE). Adaptive physiology (`S7/S11`) achieved lower energy (`4,464–4,519 E`) and lower starvation (`0.05–0.08%` vs `0.37%`), and `S11` dominated long `16,384`-tick lifetimes over `S0/S1/S4`, but did **not** surpass reactive `S2` on short-horizon aggregate accuracy.
2. **Strong Pairwise Antagonism Between `HOMEOSTASIS` and `VITALIS` / `HEPAR` (`D5`):**
   - In the exact `2^3` Yates decomposition (`S4..S11`), `V × M = -10.485 pp` and `H × M = -4.586 pp`: `HOMEOSTASIS`'s fixed activity-corridor clamp (`target_ema = 68..88`, ~25% duty) suppresses `VITALIS+HEPAR` (`S8 = 66.22%` at `30.1%` duty) down to `S11 = 49.50%` at `22.1%` duty — trading `-16.72 pp` accuracy for `-23.4%` energy savings and `10×` lower starvation (`2.26% → 0.22%`). True complementary accuracy synergy appeared only in the 3-way term (`V×H×M = +1.662 pp`) and in `H8_FEVER` / `16,384`-tick lifetimes.
3. **`D8_FREEZE_PLASTIC` Increased Late Accuracy (`+3.33 pp`) While Destroying Energy Efficiency (`-21.0%`):**
   - Freezing plasticity on `S11` prevented `HOMEOSTASIS` from capping duty (`25.1% → 36.4%`, energy `9,688 → 12,590`, **`+30.0%` energy blowup**), which traded higher energy burn for `+3.33 pp` higher late accuracy (`47.72% → 51.05%`). Thus causal necessity of acquired `S11` state is **strongly established for energy regulation (`-21%` efficiency on freeze) and negative-perturbation resilience (`-2.56 pp` on `SWAP_STATE`)**, rather than monotonic accuracy dominance on every habitat.
4. **Modest `D2` Developmental Personality Accuracy Divergence (`-1.281 pp`):**
   - While `S11` organisms raised in `Eclipse` vs `Fever` maintained clearly divergent duty cycles (`17.19%` vs `26.16%`) and interburst intervals (`6.66` vs `4.49`), their held-out test accuracy diverged by only `-1.281 pp` (`45.99%` vs `47.27%`), because `S11` partially re-adapted during the 256-tick second half.
5. **Unequal-Budget Maintenance Tax on `T5_DIST_PROTECTED` (`16 B`, `mcost = 2/tick`):**
   - On `H4_ECLIPSE`, `T5` achieved `99.98%` retention at `k = 8` flips (matching `T3_HOLOTSUGI_8B`'s `99.99%`), yet paid `2×` higher dormant maintenance energy, lowering task accuracy on Eclipse (`27.35%` vs `46.95%` for `T2/T3` in D3).
6. **`T0_ORDINARY_REG` `k = 8` Complement Footnote (`47.26%`):**
   - Flipping `8` distinct bits of an `8`-bit register complements the byte (`~v`). Because `T0` pays `0` maintenance, two consecutive dormancy periods complement `~(~v) == v`, artificially restoring `T0` on even-count dormancy episodes. At `k = 1, 2, 3, 4, 6`, `T0` collapses honestly (`0.5%–4.7%`).

## 2. Preserved Earlier Attempts (Run 0, Rev 1, Rev 2, Rev 3)

| Attempt | Root | Outcome | Root Cause Diagnosed & Preserved |
| --- | --- | --- | --- |
| **Run 0** | `0xc61aefc661220490` | `FAIL` (`8/10`) | `S7`/`S8` bitmask swap (`sched - 4`); `4`-tick event window starved 6-hop `G_CHAIN_7`/`G_SERPENT_7`; `T2` pre-mending degraded `k >= 4`; duplicate-bit corruption + unpaid maintenance masked `D3`. |
| **Rev 1** | `0x0fb63709966c5156` | `FAIL` (`8/10`) | Fixed `S7`/`S8` & 8-tick window (`T2 k4 = 100%`), but LCG low-bit lattice (`lcg() & 31`) prevented `mod-8` collisions in `T1_TMR` (`99.89%` even at `k=8`), and single-tick `act_mask` feedback starved upstream relays (`S11` duty collapsed to `15.1%`). |
| **Rev 2** | `0x9c274d9dcefb3606` | `FAIL` (`9/10`) | High-bit LCG fixed `D3` (`T2 99.90%` vs `T1 33.02%`) and `ev_part_mask` passed `D1`, but `-20` penalty on missed events caused a negative-utility sleep spiral (so `D8_SWAP_STATE` paradoxically woke sleeping organs!) and stale wire echoes jammed `G_SERPENT_7` (`12.5%`). |
| **Rev 3** | `0xd22dc14d78051366` | `FAIL` (`9/10`) | Hop-freshness anti-echo + miss-vs-waste fix lifted `G_SERPENT_7` to `45.0%` and mean acc to `71.0%`, but exposed hidden threshold pre-tuning: `S4_PHYS_FIXED`'s fixed `theta = 16` sat right between fixed signal `20` and noise `10` (`83.77%`). Removed in Rev 4 via per-episode unknown signal/noise regimes. |
