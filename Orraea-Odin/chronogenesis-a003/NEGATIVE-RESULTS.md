# CHRONOGENESIS-a003 · Negative Results, Boundary Conditions & Preserved Attempts

**Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

All failed gates, negative findings, and superseded configurations are retained intact and reported honestly per `AGENTS.md` Rule 2.

---

## 1. Preserved Attempt History

| Attempt | Root | Gates | Key Findings & Diagnosed Defects | Preserved Artifact |
|---|---|---:|---|---|
| **Attempt 0 (Parity Catch)** | aborted | — | First GPU↔CPU parity run (`3,723/4,096` mismatches) immediately caught a swapped `n_nodes`/`n_wires` header order in `metabolia.comp` before any sweep ran. | Caught at parity gate |
| **Attempt 1 (TDR + Development Run)** | `0xf3ab9564a12aa866` | `8 / 11` | (1) `65,536`-tick single Vulkan dispatch hit Windows WDDM 2 s TDR timeout → resolved cleanly by routing `ticks >= 32768` to the 8-thread bit-exact native Odin CPU twin; (2) `M12` blind random 8-bit mutation & noisy `+4` commit threshold degraded `M12` (`74.94%` primary, `-1.93 pp` vs `M12_ABL_PROG`); (3) `M8` refused to shed below tier 1 during famine (`73.81%` vs `T0` `75.96%`). | `ATTEMPT1-DIAGNOSTIC.json` (`53c30220…`) |
| **Attempt 2 (Frozen Finalist)** | `0xb6d11341de418c18` | **`9 / 11`** | Incremental typed `M12` edits + smoothed `prog_base` admission lifted `M12` `+1.12 pp` primary (`76.06%`) & `+1.28 pp` at `65k` ticks (`79.37%`, beating `M0`!); `G5` flipped PASS (`M11` `79.87%` vs `M0` `78.66%`); bit-exact dual-run verified (`run1 == run2`). Two genuine scientific negative boundaries (`G3`, `G9`) remain open below. | `oracle_summary.json` |

---

## 2. Honest Scientific Negative Results & Boundaries (Attempt 2)

### N1. `G3` Failure — The Zero-Cost Unprotected Memory Paradox (`T0 = 75.96%` vs `M8 = 73.94%`)
- Adaptive memory policy `MEM_ACQ_M8_ACQ_MEM_POLICY` (`73.94%`, `C_M = 819.5`) massively outperformed every fixed error-correcting tier (`T1` 4 B Holotsugi `61.68%`, `T2` 8 B Holotsugi `47.85%`, `T3` 16 B Dual-Holotsugi `63.79%`) by **`+10.15` to `+26.09 pp`**, and intermittent tier-3 Dual-Holotsugi completely eliminated `a002`'s `3.64%` starvation crash while slashing unquantized L1 restoration error from `63.00` (`T1`) to **`10.38`**.
- **Negative boundary:** Completely unprotected zero-cost registers (`MEM_FIX_T0`: `0.0` `C_M`, `0.0%` codeword retention, `172.38` L1 error) STILL achieved `75.96%` (`+2.02 pp` above `M8`) on `H4/H13/H15/H19`.
- **Root cause:** When the stored state is solely fast-reacquirable Level I settings (`target_ema, theta, U`), losing them during dormancy costs only ~10–15 ticks of re-adaptation—less energy than paying even intermittent `C_M`. Protected holographic memory only pays a net survival advantage when the stored artifact is **expensive or irreplaceable to reacquire** (e.g., long-horizon associative maps or acquired multi-stage programs).

### N2. `G9` Failure — Short-Horizon Exploration Tax of Online Program Composition (`M12` vs `M12_ABL_PROG`)
- At long horizons (`65,536` ticks), `M12_COMPOSED_MECH` (`79.37%`) beat `M10_JOINT_DEV_PHYS` (`78.20%`, `+1.17 pp`) and beat unweakened `M0_STATIC_PRIORITY` (`78.66%`, `+0.71 pp`), confirming that genuine 3-stage operator composition yields long-run returns.
- **Negative boundary:** On the short `512`-tick `S_CF` suite, live-mutating `M12` (`82.50%`, `cdev = 175.0`) trailed frozen `M12_ABL_PROG` (`84.83%`, `cdev = 133.8`, **`-2.33 pp`**).
- **Root cause:** Without simultaneous counterfactual simulation of candidate operators, every 16-tick mutation trial risks transient degradation and consumes `C_X` energy (`+41.2` `cdev` over 512 ticks). Amortizing online operator synthesis requires longer lifetimes (`>= 4,096` ticks) or cheaper local screening.

### N3. Critical HEPAR Control (`G4`) Refutes "Decentralization Beats Omniscience" Claim
- In `a002`, edge-local `HEPAR_LOCAL_REQ` beat `HEPAR_CENTRALIZED` (`+1.26 pp`) because `a002`'s centralized controller only allocated *new inflow* while local exchange redistributed *stored reserves*.
- Under `a003`'s matched-permission control (`HEP2_CENTRAL_RESERVE`), omniscient centralized reserve redistribution actually led by **`+0.50 pp`** (`69.04%` vs `HEP3_LOCAL_REQ` `68.54%`). Decentralization did **not** beat omniscient reserve redistribution in raw accuracy; instead, it achieved **`98.8%` of omniscient efficiency with zero global visibility and `-9.8%` fewer `work_ops`**.

### N4. Unweakened `M0_STATIC_PRIORITY` Still Dominates Short `256`-Tick Mean Accuracy & Compute Efficiency
- Across the `256`-tick primary sweep, unweakened `M0_STATIC_PRIORITY` remained #1 overall (`82.98%`, `16,861 ops/ep`, `4,130 E`) vs `M11_METAPLASTICITY` (`77.57%`, `34,919 ops/ep`, `4,779 E`) and is the sole Pareto-undominated architecture on the global 4-metric aggregate—proving that developmental machinery only overtakes static reactive priority on **unfamiliar ecologies (`H23_STRANGER`: `M11` `+5.87 pp`), competing-futures obligations (`H22`: `+33+ pp`), and long developmental lifetimes (`1,024`–`65,536` ticks: `M11` `+1.21 pp` at `65k`t)**.

### N5. Individual Isolated Level II Knobs (`M5`, `M6`, `M7`) Underperform `M2_ALLOSTASIS_A6` Alone
- Enabling `M5_ACQ_RATES` (`71.16%`), `M7_ACQ_CURVES` (`71.96%`), or `M6_ACQ_ASYMMETRY` (`72.79%`) in isolation while paying `108` `C_L` developmental energy/ep scored **below** `M2_ALLOSTASIS_A6` (`73.57%`, `0` `C_L`). Only **joint Level II (`M10` `76.44%`)** and **Level III Metaplasticity (`M11` `77.57%`)** recouped the metabolic cost of developmental plasticity!
