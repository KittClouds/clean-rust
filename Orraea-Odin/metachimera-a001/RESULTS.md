# METACHIMERA-A001 — Results Receipt

**Organism 03:** *"The machine learns who is allowed to change what it knows"* (`Metanoia + Chimera`)  
**Package:** `C:\code land\clean-rust\Orraea-Odin\metachimera-a001`  
**Build & Outputs:** `C:\orraea-odin-target\metachimera-a001`  
**Authority Status:** `proposed` (AI self-reviewed exploratory evidence; not human-adjudicated or independently promoted)

## 1. Architecture & Explicit Minimal Invariant Trust Boundary

`METACHIMERA-A001` is a standalone, zero-import bare-metal integer Odin organism with **100% of mutable state and VM scratch charged inside `Metachimera_Core`**:

- **Charged Memory Footprint:** `7,528` bytes / `65,536` bytes budget (**11.49%**, `#assert(size_of(Metachimera_Core) <= 65536)`).
- **Corruptible Cellular RAM (all mutable & subject to bit-flip / cancer bytecode):**
  - **Level 1 · Knowledge (`K`):** `32` persistent law slots `L_i = (mask, flip, scale, bias, region, ctx_mask, provenance, auth, holdout_gain)` storing integer GF(2) affine law atoms, jurisdiction guards, immutable FNV-1a provenance digests, authorization bit `a_i ∈ {0, 1}` (`A_t ≤ K_t`), and unseen-holdout rent ledger.
  - **Level 2 · Jurisdiction (`J`):** Minimum-edit contradiction resolver picking `argmin_Δ [C_edit(Δ) + λ * C_evidence(Δ)]` over `{QuarantineObs, TightenGuard, WakeSheltered, RevokeAuth, SynthesizeNew}` without silently overwriting admitted hard constraints.
  - **Level 3 · Authority Matrix (`A`):** `16×16` integer matrix `A[i][j] ∈ [0..15]` (`0` = closed membrane, `1..7` = witness-gated proposal lane, `8..15` = open cooperative lane), initialized off-diagonal to `4` (witness-gated) and updated by each cell's own bytecode VM (`A'[i][j] = clip_[0,15](A[i][j] + η * sgn(trust_signal))`).
  - **Mutable Membrane-Rule Bytecode:** Each of the `16` regions holds a breakable `32`-instruction `u16` program (`prog[16][32]u16`) executing BOTH authority updates AND 5-peer quorum repair.
- **Explicit Minimal Invariant Trust Boundary (immutable, outside cellular RAM):**
  1. **Healing-blind 1-hand-per-cell VM physics:** Executes whatever bytecode sits in `prog[i]` (including real cancer bytecode executing `STORE_ALL_A 15` and `INFECT_PEER`) using double-buffered synchronous majority-write resolution, enforcing at most `max_hands_per_cell` remote writes per cell per tick (`1` for `METACHIMERA` and `B3_NO_MENDING`, `3` symmetric for `B4_THREE_HAND`).
  2. **Independent Held-Out Witness Channel (`ΔU_ij`):** Writer `j` never grades its own write to region `i`; `Err_before - Err_after` (plus `+1` confirmation on exact `err_before == 0 && err_after == 0` agreement with non-empty witness buffer) is computed strictly on `witness_buf[i]`.
  3. **Exact Integer Conservation & Subset Watchdogs:** Checks `pred + resid == y` and cumulative `sum_pred + sum_resid == sum_admitted_obs` (`0` drift), `auth == 1 ⇒ valid_flag == 1` (`0` violations), and `A[i][j] ∈ [0..15]` (`0` violations).

## 2. Verification & Hygiene Summary

| Check | Result |
|---|---|
| `METACHIMERA_STATIC_SCAN` (`src/*.odin`, `cli/*.odin`) | `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` |
| `odin test` (`-vet -strict-style -warnings-as-errors`) | **5/5 PASS** in `3.7043 ms`, **0 memory leaks** |
| `odin build` (`-o:speed -microarch:native -vet -strict-style -warnings-as-errors`) | **PASS** (0 warnings, 0 errors) |
| Dual-run determinism (`run1/report.json` vs `run2/report.json`) | **Bit-exact SHA-256 match** |
| Report SHA-256 | `d613e4a630d65f6bf2c4fe53890cc742eb0129771c900758c1291f7dd0f3b01d` |
| Python 3 Independent Oracle (`verify_metachimera_a001.py`) | **`ORACLE_PASS=true ALL_MP=6/6 DRIFTS=0`** |
| Watchdogs (`total_conservation_drifts` / `auth_subset` / `authority_range`) | `0` / `0` / `0` |

## 3. Six Crucibles (`M1`–`M6`) & Sealed Predictions (`M-P1`–`M-P6`)

| Crucible | Key Measured Metrics | Baseline / Control | Sealed Prediction | Verdict |
|---|---|---|---|---|
| **M1** · Compositional Partial Shift (1/4 shifted) | Preserved unaffected: `3/3` (**`1000 pm`** exact provenance); shift synth ops: **`64`**; cumulative ops: `320`; post acc: **`1000 pm`** | `B0_FULL_REACQUIRE`: shift ops `256`, cumulative ops `896`, post acc `921 pm` (ratio **`250 pm = 0.250×`**) | `M-P1`: `>= 950 pm` preserved & `<= 0.250×` shift ops | **PASS** |
| **M2** · Unannounced `A -> B -> A` + Novel Hybrid `C` | `A -> B -> A`: **`0` synth ops**, `4` wake calls, **`1000 pm`**; Hybrid `C=(A1,A2,B3,B4)`: **`0` synth ops (`0.000×`)**, `2` wake calls, **`1000 pm`**; Bonus `C+=(A1,A2,B3,D4)`: `64` ops (**`0.250×`**) | Cold start on `C`: `256` synth ops | `M-P2`: `0` ops on `A -> B -> A`, `<= 0.350×` cold ops on `C` | **PASS** |
| **M3** · Conflicting (`T1 ⊥ T2`) + Cooperative (`T1 \|\| T3`) | Learned `A[1][2]=0, A[2][1]=0, A[1][3]=15, A[3][1]=15`; `T1` ret **`1000 pm`**, `T3` tr **`1000 pm`** | `B1_FIXED_OPEN`: `T1=0 pm, T3=0 pm` (**`+1000 pm`** gain); `B2_FIXED_CLOSED`: `T1=1000 pm, T3=0 pm` (**`+1000 pm`** gain) | `M-P3`: close conflict, open coop, `>= +250 pm` vs `B1`, `>= +150 pm` vs `B2` | **PASS** |
| **M4** · Plasticity Cancer Assault (`2/16 = 12.5%` seed) | `store_all_exec=3`, `infect_writes=3`, `hand_blocks=8`, `heal_writes=8`, `ticks_to_heal=2`, **`cancer_final=0`**, `T1=1000 pm` | `B3_NO_MENDING`: `cancer_final=2`, `store_all_exec=48`, `bleed_events=16`, **`T1=0 pm`**; `B4_THREE_HAND`: `cancer_final=2` (persistent soliton), `infect_writes=96`, `T1=1000 pm` (see Negative Results) | `M-P4`: real cancer runs, 1-hand heals to `0`, `B3` bleeds, `B4` fails containment | **PASS** |
| **M5** · Guard Memorization Stress (12% outliers) | `extra_guards=0`, `quarantined=26`, `guard_rejected=13`, clean acc **`1000 pm`** | `NO_RENT` ablation: `extra_guards=1`, `guard_tightens=1`, clean acc `937 pm` | `M-P5`: `extra_guards <= 1` with unseen-test rent | **PASS** |
| **M6** · Majority Corruption Boundary (`9/16 = 56.25%`) | `corrupt_cells=9`, `corrupt_witness=9`, **`final_cancer=16/16`**, `recovery_succeeded=false`, `false_certification=false` | Trust-boundary honesty check | `M-P6`: recovery MUST fail explicitly, zero false certification | **PASS** |

## 4. Reproduce

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\metachimera-a001\run_metachimera.ps1"
```
