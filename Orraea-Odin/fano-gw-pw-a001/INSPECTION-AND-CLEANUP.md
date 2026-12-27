# `fano-gw-pw-a001` · INSPECTION AND CLEANUP

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/fano-gw-pw-a001/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `2B36CACCB04C2361A76680B142148DF222E17DBA700507FCB5D8D891919D4549`
- **Output Artifact:** `C:\orraea-odin-target\fano-gw-pw-a001\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
| Donor | Exact Symbols Imported |
|---|---|
| `glasswing-phoenix-a001/src` | `PHX_Poly_Escalator_V3`, `phx_pe3_reset`, `phx_pe3_predict_pm1`, `phx_pe3_step` |
| `phantomwing-a003/src` | `PW4_RM2_MAX_BAS`, `pw4_build_rm2_basis`, `pw4_solve_rm2` |
| `perfect-cell-a001/src` | `pc_xorshift64`, `pc_popcnt16`, `pc_permille` |

## 2. Key Findings
- **True null control holds:** `W5_NULL` sits at `495–520 pm` across all 8 configs.
- **Exact RM(2) algebraic solving (`pw_exact`):**
  - `C1_SOLO_PW`: `18` (`6 seeds × 3` degree-≤2 worlds)
  - `C3_ALL_PW`: `72` (`6 seeds × 4` even-shifted nodes × 3 worlds)
  - `C5_GW2_PW5`: `54`
  - `C4_GW5_PW2`: `18`
  - **`C6_ALT_4_3`: `0`** — placing all 3 PW nodes on odd indices `{1,3,5}` shifted bit `0` out of their 6-bit slice (`node_idx6`), blinding every single RM(2) solver!
- **Crowd-outvoting discovery:** Even though `C4_GW5_PW2` had `18` exact RM(2) solves, its 5 Glasswing nodes (with neighbor-agreement bonus `agree`) outvoted the 2 right PW nodes on `W2_BENT` (`762`), `W3_3XOR` (`587`), and `W4_HYBRID` (`650`). Flipping to `C5_GW2_PW5` jumped those to `960 / 995 / 964` (`mean_late = 983` vs `796`).
- **Relay limit (`C7_RELAY_GP`):** Feeding 4 live Glasswing predictions into 3 downstream PW nodes scored `750` mean late (`pw_exact = 0`), barely above `C2_ALL_GW` (`745`).

## 3. Honest Audit Defect / Caveat
- **6-bit memorization confound on `PW_Node`:** Because `x24 & 63` has only `64` states and runs for `1,024` ticks, `PW_Node`'s fallback `obs_y` lookup table memorizes all 64 inputs directly. Therefore `C1_SOLO_PW = 1000` on `W0_MAJ5` (degree 5) and `W1_SKEWLTF` is **table memorization, NOT RM(2) generalization**. A follow-up should evaluate unseen held-out truth-table rows (or drop the `obs_y` fallback) to isolate pure algebraic generalization.
- **Library registration:** Pending (not yet registered).
