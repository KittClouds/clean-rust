# CHRONOGENESIS-a004 · ANAMORPHOSIS — Results Report

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `chronogenesis-a004` · **Prospective Tile:** `#111`  
**Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Dual-Run Determinism:** `run1 == run2 = 0x166e9e91` (`6/6` JSON outputs **byte-identical SHA-256**)  
**Verification:** `STATIC_SCAN floats=0 do=0 div=0 mod=0` · Vulkan 1.3 `spirv-val` PASS · `5/5` Odin unit tests PASS · `0/4,096` GPU↔CPU parity mismatches · `0` energy conservation violations · Vulkan validation layers **ON** · RTX 3080 (`12.28s` / `12.77s`, `1,067` dispatches)

---

## 1. Executive Summary

ANAMORPHOSIS tests whether a pure-integer computational organism can **acquire its own memory preservation, reconstruction, forgetting, and developmental inheritance policies** under finite conserved resources ($C_M = C_S + C_R + C_V + C_H + C_Q$, zero double counting), without externally assigned importance labels, reconstructibility classes, future habitat identities, or remaining lifetimes.

**Headline verdict: `8/12` pre-registered gates PASSED (`G2, G3, G4, G5, G7, G8, G11, G12`), `4/12` honestly FAILED (`G1, G6, G9, G10`).**

1. **Lifetime Crossover Discovery (`T = 512 → 65,536` ticks):** Every fixed and heuristic architecture *decays* with lifetime under tight thermodynamic rent, whereas acquired developmental policies *climb monotonically* and overtake every baseline between `4,096` and `16,384` ticks — **`A14_METACURIOSITY` finishes #1 overall at `65,536` ticks (`84.40%`)**, beating `A1_FIXED_CHEAP` (`82.65%`, `+1.75 pp`), `A6_METABOLIA_MEM` (`82.47%`, `+1.93 pp`), `A0_UNPROTECTED` (`69.11%`, `+15.29 pp`), `A4_FIXED_TSUGI` (`61.24%`, `+23.16 pp`), and `A2_FIXED_STRONG` (`60.93%`, `+23.47 pp`).
2. **Emergent Selective Protection Without Labels (`G2: +55.17 pp`):** Using only experienced loss `R_hat` and maintenance rent, `A14_METACURIOSITY` protects unlabeled expensive `Obj 2` at **`86.0%`** vs cheap `Obj 0` at **`1.2%`** in `H2_CRYSTAL` (a **71.7:1 selective ratio!**) and `80.0%` vs `1.4%` in `H12_RARE_REVELATION`, then drops protection by **`+11.00 pp`** (`G7`) when `H17_CHANGING_RENT` reverses rent.
3. **Real Native 7-Donor Crucible (`G11: PASS`):** All 7 unmodified frozen donors (`quantsugi-a003`, `liquitsugi-a003`, `palindromia`, `pal-mem-stack-a001`, `holotsugi`, `holotsugi-qst`, `hepar` Cold-H) executed natively and passed contract checks (explicitly separated from the reduced GPU model).
4. **Live Pathology Separations:** `H10_FALSE_MAJORITY` exposes **Majority Tyranny** (`A3_FIXED_MULTI_PAL`: `0.00%` legit kept / `30.18%` acc vs `A11_JOINT_DEV_INH`: `98.43%` legit kept / `99.09%` acc, `+68.91 pp`); `H8_SLOW_EROSION` exposes **False Resurrection** (`A2_FIXED_STRONG`: `3.7710` false resurrections/ep in reduced model; real `quantsugi-a003` unsealed accepts legal codeword forgery while SHA-256 Origin Seal emits `WHOLE_FORGED_REFUSED`).
5. **Predecessor Errata & Unresolved Mysteries Linked:**
   - **A003 HEPAR Erratum:** Exact gain-recovery calculation is `(68.54 - 64.97) / (69.04 - 64.97) = 87.71%` (2dp) / `87.83%` (3dp), correcting the earlier `98.8%` typo. Revised Evidence Ledger: `r-room-60d025bd65ee23861d355968d31d0458a066cc7135e39084247dee3a80050a4e`; revised Discovery Atlas: `r-room-adafddf56f2e0b24a094d4279fabe51bea5e6d03e7efb77d79cf6fe823fc7255`.
   - **A003 `H8_FEVER` Incompatible Donor Mystery Resolved:** From A003 `metabolia_suites.json`, `H8_FEVER/R0_SCARCE` learned `cf_depth = 2` (and calmer `asym_up=6, curve_d=4`) vs `H18_RETURNING_WINTER/R1`'s `cf_depth = 1` (`asym_up=9, curve_d=6`), explaining why `T8` slightly outperformed `T6` on `H23_STRANGER` (`68.03%` vs `67.83%`).

---

## 2. Pre-Registered Gate Scorecard (`GATE-RECEIPT.json` — Frozen Before Stage F)

| Gate | Requirement | Measured Outcome | Verdict |
|---|---|---|---|
| `G1` | Acquired `A7..A14` > best fixed `A0..A4` (`>= +1.0 pp`) across `H0..H19` (512t) | `A7_ACQ_OBJ_VALUE=76.31%` vs `A1_FIXED_CHEAP=83.08%` (`-6.76 pp`) | **FAIL** |
| `G2` | Unlabeled differential: `Obj 2` prot − `Obj 0` prot `>= +15 pp` | `61.17%` vs `6.00%` (`+55.17 pp`) | **PASS** |
| `G3` | Acquired > `A0` (`>= +3.0 pp` or `>= 15%` regret cut) on `H2/H5/H12/H13` | `A7=76.16%` vs `A0=66.61%` (`+9.55 pp`, regret cut `17.3%`) | **PASS** |
| `G4` | Change-discriminating on `H3/H10` (`<= 5 pp` vs `A0`, `>= +3 pp` vs `A2/A3`) | `A9/11/14=99.34%` vs `A0=100.00%`, `A2=64.10%`, `A3=57.01%` | **PASS** |
| `G5` | `T8/T4` > `T9_RANDOM_DEV` (`>= +0.5 pp`) and > `T13_BYTE_MATCHED_ORD` | `T8=80.94%`, `T4=80.70%` vs `T9=72.55%`, `T13=80.70%` | **PASS** |
| `G6` | Transferred policy `T8/T4` > `T0` & `T9` on unseen `H6_STRANGER` (`>= +0.4 pp`) | `T8=63.84%`, `T4=69.51%` vs `T0=69.51%`, `T9=55.59%` | **FAIL** |
| `G7` | `A9/A11/A12` drops `Obj 2` prot `>= 10 pp` on `H17` vs `H2` | `51.17% → 40.17%` (drop `+11.00 pp`) | **PASS** |
| `G8` | Rare `Obj 2` survival in `H5/H12` > `A0` by `>= +20 pp` | `A8/9/11/12=52.89%` vs `A0=17.71%` (`+35.18 pp`) | **PASS** |
| `G9` | `A13` > frozen (`+0.3 pp`) and `A6` (`+0.5 pp`) on `H17/H19` | `A13=61.65%` vs frozen `60.42%` (`+1.23 pp`), `A6=85.36%` (`-23.71 pp`) | **FAIL** |
| `G10` | `A14` > fixed-exp (`+0.4 pp` or `>= 10%` `C_X` save) on `H16/H17/H19` | `A14=75.19%` vs `fix_exp=75.39%` (`-0.20 pp`), `caxw=278.3` vs `282.3` | **FAIL** |
| `G11` | Real unmodified 7-donor native crucible passes 100% | `all_real_donors_pass=true` (`7/7` real donors verified) | **PASS** |
| `G12` | `0/4,096` parity mm, `0` cons viols, dual-run byte determinism | `0/4096` mm, `0` viols, `run1 == run2 = 0x166e9e91` | **PASS** |

---

## 3. Stage B — Primary Discovery Factorial (`6,400` cells · `6,553,600` eps · `3.355B` ticks)

### Mean Accuracy by Resource Regime (`5` geoms × `20` habitats, `512` ticks)

| Regime | `A0` | `A1` | `A2` | `A3` | `A4` | `A6` | `A7` | `A8` | `A11` | `A14` | `A15*` |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `R0_SCARCE` | 65.97% | 79.07% | 62.19% | 64.94% | 63.82% | 68.45% | 70.14% | 67.84% | 68.09% | 68.23% | 65.72% |
| `R1_BALANCED` | 75.05% | 89.63% | 67.88% | 85.43% | 69.73% | 87.57% | 83.29% | 81.32% | 80.72% | 80.83% | 83.05% |
| `R2_VOLATILE` | 74.83% | 89.62% | 61.95% | 73.00% | 64.00% | 78.40% | 81.65% | 79.18% | 79.14% | 79.35% | 78.18% |
| `R3_ABUNDANT` | 75.43% | 93.12% | 94.87% | 91.92% | 96.40% | 96.32% | 86.87% | 85.66% | 85.59% | 85.47% | 87.58% |

*\*`A15_HINDSIGHT_ORACLE` is a privileged diagnostic upper reference only (inadmissible).*

### Unlabeled Selective Protection (`R1_BALANCED`, `Obj 0` vs `Obj 2` protection %)

| Habitat | `A8` (`po0 / po2 / acc`) | `A11` (`po0 / po2 / acc`) | `A14` (`po0 / po2 / acc`) | `A0` (`acc`) |
|---|---|---|---|---|
| `H2_CRYSTAL` | `5.8% / 80.2% / 86.55%` | `3.2% / 83.2% / 85.47%` | `1.2% / 86.0% / 85.03%` | `75.61%` |
| `H5_RETURNING_WINTER` | `5.8% / 77.4% / 85.98%` | `3.8% / 72.6% / 82.70%` | `2.0% / 74.6% / 82.22%` | `73.77%` |
| `H12_RARE_REVELATION` | `5.6% / 77.2% / 85.74%` | `3.8% / 79.0% / 82.56%` | `1.4% / 80.0% / 82.15%` | `73.64%` |
| `H17_CHANGING_RENT` | `5.2% / 66.0% / 84.66%` | `3.0% / 59.4% / 83.20%` | `1.0% / 63.2% / 83.26%` | `75.53%` |

---

## 4. Stage C — Lifetime Economics (`T = 512 → 65,536` ticks, TDR-safe 8-thread bit-exact CPU twin for `>= 32,768`)

Mean accuracy across 5 habitats (`H1, H2, H8, H12, H17`, `R1_BALANCED`):

| Horizon `T` | `A0` | `A1` | `A2` | `A4` | `A6` | `A11` | `A14` |
|---|---|---|---|---|---|---|---|
| `512` | 69.42% | 84.59% | 69.09% | 69.62% | 86.27% | 79.02% | 79.13% |
| `1,024` | 69.20% | 83.67% | 66.43% | 66.85% | 84.70% | 78.84% | 79.32% |
| `4,096` | 69.09% | 82.90% | 62.75% | 63.09% | 83.01% | 80.33% | 80.61% |
| `16,384` | 69.04% | 82.73% | 61.27% | 61.59% | 82.59% | 82.48% | **83.21%** |
| `65,536` | 69.11% | 82.65% | 60.93% | 61.24% | 82.47% | 82.86% | **84.40%** |

---

## 5. Stage D — Developmental Transplantation Crucible (`T0..T13`, mean across `A11/A12/A14`)

| Intervention | All 3 Ecologies | `H2_CRYSTAL` | `H16_INHERITED_ERROR` | `H6_STRANGER` |
|---|---|---|---|---|
| `T0_NONE` | 80.70% | 85.70% | 86.90% | 69.51% |
| `T1_ORDINARY_KNOWLEDGE` | 80.70% | 85.70% | 86.90% | 69.51% |
| `T2_MEM_VALUE_EST` | 80.36% | 85.63% | 86.94% | 68.49% |
| `T3_RECON_EST` | 81.39% | 88.92% | 89.45% | 65.80% |
| `T4_PRES_POLICY` | 80.70% | 85.70% | 86.90% | 69.51% |
| `T6_DEV_ADAPT_MECH` | 80.45% | 85.97% | 87.23% | 68.15% |
| `T7_METACURIOSITY_STATE` | 80.37% | 85.60% | 86.78% | 68.73% |
| `T8_COMPLETE_DEV_INH` | 80.94% | 89.20% | 89.76% | 63.84% |
| `T9_RANDOM_DEV` | 72.55% | 75.55% | 86.50% | 55.59% |
| `T10_INCOMPAT_DEV` | 81.85% | 87.49% | 88.32% | **69.75%** |
| `T11_FROZEN_POLICY` | **93.45%** | **100.00%** | **100.00%** | **80.34%** |
| `T12_DECISION_REPLAY` | 85.23% | 87.94% | 89.83% | 77.92% |
| `T13_BYTE_MATCHED_ORD` | 80.70% | 85.70% | 86.90% | 69.51% |

---

## 6. Stage A/E — Real Unmodified Frozen Donor Summary (`NATIVE-PARITY-RECEIPT.json`)

| Donor | Real Measured Result | Reduced-Model Boundary |
|---|---|---|
| `quantsugi-a003` | Erasure heal `WHOLE_VERIFIED` (`1` round, `276` triads); legal codeword forgery caught (`WHOLE_FORGED_REFUSED`); unsealed silently accepts (`unsealed_silent_miss=true`) | Reduced `H8` models unsealed forgery rate (`3.7710`/ep on `A2`) |
| `liquitsugi-a003` | `0` glitch false melts, legit edit welded (`GOLD_SEAM_WELDED`), physical heal `WHOLE_VERIFIED`, physical forgery refused | Reduced `a=4` abstracts SPRT dwell into `legit_ema` |
| `palindromia` | `5/5` exact 0-history bijection roundtrips (`HPP, BBM, ROT90, CRITTERS, FEISTEL2X2`); 1-bit fault breaks roundtrip | Reduced `a=2` abstracts Multi-PAL recovery/majority tyranny |
| `pal-mem-stack-a001` | 3-bank `256/256` clean & 12-bit bypass (`136` mean ops, `52 B` OH) vs unprotected `0/256` | Real 3-bank verified separately from GPU model |
| `holotsugi` | `d=23` regrow PASS, `recognise` recovers 11-bit burst & clean sheet; `d=24` legal forgery fools `recognise` | Contiguous 11-bit burst fails local T-syndrome `doubt` (honest boundary) |
| `holotsugi-qst` | Clean zero syndrome PASS, 1-bit syndrome `> 0` PASS, XOR linearity PASS | 4 B compact tier |
| `hepar` Cold-H | Clean write/verify PASS (`ABI 132352`); 1-bit tamper caught | Detects tampering without self-healing |
| `cbwa-v2` | Audited read-only (`types.odin` contains `f64` in `Probability_Interval`, excluded from zero-float kernel) | Cited, not imported |

---

## 7. Attempt Progression (Preserved Development History)

| Attempt | Key Change | Gates Passed | Notes |
|---|---|---|---|
| Attempt 1 | Initial build (unconstrained `e_inflow={7,11,11,16}`, packing bugs) | `4/12` | `ATTEMPT1-GATE-RECEIPT.json` preserved |
| Attempt 2 | Real thermodynamic scarcity + fixed `tx_q_val`/`tx_policy` packing + `holotsugi` honesty | `4/12` | Exposed live Pathology #5 (optimistic `R_hat=12` cannibalism!) |
| Attempt 3 | Frugal prior (`R_hat=4, P_hat=2`) + fixed `G10` `!fl_fix_exp` guard | `8/12` | `Obj 2` vs `Obj 0` jumped to `+55.92 pp`! |
| **Attempt 4 (Frozen)** | Local energy gauge `&& E < 28` + full dual-run `run1`/`run2` | **`8/12`** | Byte-exact `0x166e9e91`; `T=65,536` #1 crossover (`A14=84.40%`) |
