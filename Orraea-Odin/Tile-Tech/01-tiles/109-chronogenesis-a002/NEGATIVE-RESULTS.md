# CHRONOGENESIS-a002 · Negative Results, Boundary Conditions & Preserved Failed Attempts

**Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

In accordance with `AGENTS.md` Rule 2 and Mandatory Inspection & Cleanup, all failed gates, negative empirical findings, and superseded developmental attempts are preserved intact and documented honestly without concealment.

---

## 1. Preserved Prior Attempts (Not Overwritten)

| Attempt | Root | Gates | Key Diagnosed Failures | Preserved Artifact |
|---|---|---:|---|---|
| **Attempt 1** | `0xee60224063b937c4` | `5 / 10` | (1) `q_full` (`-6`) + `r_i < 0` (`-6`) collapsed `target_ema` downward to `47.7`, causing `V×M` double-suppression (`-2.55 pp` vs `A2` `-1.70 pp`); (2) excessive `inflow=6..7` gave infinite energy (`0.0` HEPAR transfers/ep); (3) 2-arm ARTICULUS penalized arm 0 by `+4` (`-1.76 pp` vs `ART_NONE`); (4) hardcoded transplant leaked into `A0` (`diff=4.45`); (5) `pack_habit` truncated `68 -> 56` and overwrote `A0`. | `ATTEMPT1-DIAGNOSTIC.json` (`fdd56a55…`) |
| **Attempt 2** | `0x4daac3a36e864e85` | `7 / 10` | (1) One-way `desired >= target_ema + 4` ratchet pushed `target_ema` up to `110.9` at `16,384` ticks, degrading `A6` (`40.63%` vs `A2` `41.51%`); (2) `if (hep_mode == 0) hep_mode = 3` silently turned `HEPAR_UNIFORM` into `HEPAR_LOCAL_LEASE` (`102.37` transfers/ep!). *(Note: Attempt 2 achieved `-0.056 pp` `V×M` — `95.2%` reduction — and `55.06%` `A8` overall, but was rejected as the final run due to the two real code defects!)* | `ATTEMPT2-DIAGNOSTIC.json` (`4df03b8b…`) |
| **Attempt 3 (Final)** | `0xbe02f80c691488ab` | **`8 / 10`** | Both code bugs fixed cleanly; bit-exact dual-run RTX 3080 verified (`run1 == run2`). Two genuine scientific gate failures (`G1`, `G8`) remain and are reported honestly below. | `oracle_summary.json` |

---

## 2. Honest Scientific Negative Findings in Attempt 3

### N1. `G1` Failure — Uncoupled Plastic `target_ema` (`A3`/`A6`) Loses `HEPAR` Tier Protection on Asymmetric-Cost & Dormant Habitats
- On the 5 new habitats (`H10..H14`), `A3_PLASTIC_HOMEO` (`45.72%`) and `A6_JOINT_ALLOSTASIS` (`45.62%`) fell slightly short of `A2_ORIG_FULL` (`45.80%`, `-0.08..-0.18 pp`), failing `G1`'s `+0.50 pp` criterion.
- **Root Cause:** When `plastic_target` was enabled, `eff_tgt` replaced `A2`'s `HEPAR`-tier target (`44/68/88`) with `target_ema + (U >> 1)`, **discarding direct `HEPAR` tier-0 starvation suppression**. Consequently, `A4_PLASTIC_VITALIS` (`47.73%`) and `A5_PLASTIC_HEPAR` (`47.98%`)—which retained `HEPAR` tier coupling—crushed `A2` (`42.96%`) by **`+5.02 pp`** on `H12_ASYM_COST`, whereas `A6` gained only `+1.67 pp` (`44.63%`).
- **Implication:** Plastic allostatic set-points must *compose* with, rather than overwrite, fast metabolic-tier alarms.

### N2. `G8` Failure — Healthy Non-Ratcheting Allostasis Erases Transplanted Childhood State Within 256 Ticks
- Using genuine empirical-donor transplantation (zero fabricated constants, verified by exact `0.000` `A0_FIXED_PHYS` control difference), transplanting `CHILD_DENSE` (`tgt = 73.5, lduty = 28.75`) into `CHILD_SPARSE` (`tgt = 68.2, lduty = 24.80`) produced only a transient late-duty shift (`24.80 -> 25.40`) while final `target_ema` re-equilibrated to `68.4` (delta `+0.2`, failing `G8`'s `> 1.0` persistent-shift gate).
- **Scientific insight:** Contrasting Attempt 2 (where ratcheting state stayed stuck at `98.65` and passed `G8`) against Attempt 3 shows a fundamental plasticity–persistence tradeoff: **fast, unbiased allostasis is self-correcting**, so an external transplant into a new environment is overwritten by ongoing local experience unless protected by structural consolidation or slowed plasticity.

### N3. `T5_DIST_PROTECTED` Metabolic Starvation Paradox (`100%` Bit Retention, `3.64%` Organism Accuracy!)
- Under `H4_ECLIPSE` and `H13_DORMANT_REL` (`inflow_per_org = 2`), `T5_DIST_PROTECTED` (`16 B`, `16-bit` dual-hologram) achieved **`100.00%` exact acquired-habit retention** across `k = 1, 2, 3, 4, 6, 8` bit flips, yet organism accuracy **collapsed to `3.64%`** (compared to `39.48%` for `T2_HOLOTSUGI_4B` and `39.56%` for `T3_HOLOTSUGI_8B`).
- **Root Cause:** Paying `mcost = 2` energy per dormant tick equals `100%` of the dormant inflow (`2`), preventing reserve accumulation during dormancy so organs starve immediately upon awakening.
- **Implication:** In energy-conserved organisms, memory error-correction overhead has a hard metabolic ceiling; a `100%` fault-tolerant memory that bankrupts the cell is worse than an unprotected register (`T0_ORDINARY_REG`, `0%` retention, `40.27%` accuracy!).

### N4. Short-Horizon ARTICULUS Exploration Tax vs Long-Horizon Dominance
- At `256`–`512` ticks (`S_ART`), **every** ARTICULUS II–III rule (`50.12%`–`50.48%`) trailed `ART_NONE` (`50.62%`) by `-0.13` to `-0.50 pp` while costing `+10,844` extra `work_ops`/ep (`82,043` vs `71,198`), because testing 4 bounded configurations one at a time without simultaneous counterfactuals incurs unavoidable transient exploration cost.
- Only over longer developmental horizons (`1,024`–`16,384` ticks, `G10`) did ARTICULUS amortize that exploration tax and leap ahead by **`+5.25 pp` over `A2` and `+6.63 pp` over `A10`**.

### N5. Strong Static Priority (`A10_STATIC_PRIORITY`) Remains Pareto-Undominated on Compute & Stationary Habitats
- Unweakened `A10_STATIC_PRIORITY` (`D >= 10 || rx_req != 0`) still won `8/15` habitats (`H0, H1, H3, H7, H8, H9, H11, H14`) at `256` ticks and required **`2.34×` fewer `work_ops`** (`13,605` vs `31,832`) than `A8_FRESHNESS_UNCERT`, proving that physiological regulation is not a free lunch when stationary trigger thresholds are well-calibrated and `work_ops` are billed honestly.

### N6. `CAUS_RESET_MID` Slightly Exceeded `CAUS_NORMAL` on `H10`/`H12` (`41.94%` vs `41.41%`)
- Resetting acquired state at `t = t_half` on `H10_SHIFTING_RATE` + `H12_ASYM_COST` marginally improved accuracy by `+0.54 pp` (`41.94%` vs `41.41%`) while freezing plasticity (`CAUS_FREEZE`) caused a sharp `-5.75 pp` drop (`35.66%`). On regime-shifting habitats, resetting stale mid-episode bias can act as a beneficial freshness reset—consistent with why `A8_FRESHNESS_UNCERT` (periodic evidence decay) outperformed `A6_JOINT_ALLOSTASIS` overall (`54.66%` vs `53.05%`).
