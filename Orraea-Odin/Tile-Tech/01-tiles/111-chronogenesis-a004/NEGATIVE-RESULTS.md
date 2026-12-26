# CHRONOGENESIS-a004 · ANAMORPHOSIS — Negative Results & Honest Boundaries

**Status:** `proposed` / `HOLD` · **Review:** `ai_only_self_audit`  
All failed gates, negative findings, and donor algebraic boundaries are preserved verbatim without softening or post-hoc threshold edits.

---

## 1. Failed Pre-Registered Gates (`4/12` FAIL)

1. **`G1` — Short-Horizon Acquired vs Best Fixed (`FAIL: -6.76 pp`):**
   - At `512` ticks averaged across all 20 habitats and 4 regimes, `A7_ACQ_OBJ_VALUE` (`76.31%`) trailed `A1_FIXED_CHEAP` (`83.08%`).
   - *Cause:* Acquisition pays upfront exploration (`C_X`) and experiences initial losses before converging. In **Stage C** (`T = 16,384 → 65,536`), `A14_METACURIOSITY` (`84.40%`) and `A11_JOINT_DEV_INH` (`82.86%`) **both overtake `A1_FIXED_CHEAP` (`82.65%`) and `A6_METABOLIA_MEM` (`82.47%`)**. Short-horizon learning tax is real and not hidden.
2. **`G6` — Unseen Stranger Transfer (`FAIL: T8=63.84% < T0=69.51%`):**
   - On unseen `H6_STRANGER` (`Obj 3` enters at `t=128`), `T8_COMPLETE_DEV_INH` from stable `H2_CRYSTAL` beat `T9_RANDOM_DEV` (`55.59%`, `+8.25 pp`) yet **lost to `T0_NONE` (`69.51%`, `-5.67 pp`)**.
   - *Cause (echoing A003's `H8_FEVER` surprise!):* Inheriting high-confidence `H2` `meta_lock` and `R_hat` priors over-commits on a stranger object, whereas **`T10_INCOMPAT_DEV` (from `H16_INHERITED_ERROR`, which experienced a rent shift!) slightly *beat* both `T0` and `T8` on `H6_STRANGER` (`69.75%` vs `69.51%` / `63.84%`)**.
3. **`G9` — Composable Memory Program vs Matched Heuristic (`FAIL vs A6: -23.71 pp`):**
   - On `H17_CHANGING_RENT` and `H19_UNKNOWN_TOMORROW` (`R1_BALANCED`, `512`t), `A13_COMPOSABLE_MEM` (`61.65%`) **beat its own frozen ablation `ABL_G9_FROZEN_PRG` (`60.42%`, `+1.23 pp >= +0.3 pp`)** — proving live mutation genuinely helped — yet trailed `A6_METABOLIA_MEM` (`85.36%`) badly.
   - *Cause:* `A13`'s 3-stage program mutations spend `C_X` and oscillate on short `512`t episodes under tight `R1_BALANCED` rent, whereas `A6` uses zero exploration and a direct `E < 14` shed reflex.
4. **`G10` — Metacuriosity vs Fixed Exploration (`FAIL: -0.20 pp, -1.4% C_X`):**
   - `A14_METACURIOSITY` (`75.19%`, `caxw=278.3`) saved only `1.4%` (`4.0 E`) vs its fixed-exploration control `ABL_G10_FIXED_EXP` (`75.39%`, `caxw=282.3`) on `H16/H17/H19` (`512`t), missing both the `+0.4 pp` and `-10% C_X` thresholds.
   - *Note:* On long horizons (`65,536`t), `A14` clearly outpaced `A11` (`84.40%` vs `82.86%`, `+1.54 pp`).

---

## 2. Live Development Failures Preserved (`ATTEMPT1` → `ATTEMPT2`)

- **Attempt 1 (`4/12`, `ATTEMPT1-GATE-RECEIPT.json`):** Free-energy overflow (`e_inflow={7,11,11,16}` was `2×–4×` above maintenance rent), making all 4 regimes identical (`75.43–75.45%`) and letting `A4_FIXED_TSUGI` dominate freely (`98.76%`). Stage D also mistakenly fed `out_recon_pk` nibbles into `tx_q_val` bytes and `osc_cnt` into `ctx_bonus`, poisoning compatible transfers (`T8=91.46% < T0=98.67%`).
- **Attempt 2 (`4/12`, `ATTEMPT2-GATE-RECEIPT.json`):** Tightening energy immediately triggered **live Pathology #5 (Metabolic Cannibalism)**: optimistic prior `R_hat = 12` placed all 3 objects at `a=3`, letting loop index `i=0` (`Obj 0`, cheap) drain energy and starve `Obj 2` (`86.2%` vs `59.0%`, crashing `A11` to `62.65%`). Switching to frugal prior `R_hat = 4, P_hat = 2` cured this completely (`Obj 2=86.0%` vs `Obj 0=1.2%` in `A14`!).
- **Attempt 2 `G10` Ablation Bug:** `if (use_curio)` unconditionally overwrote `er_thr` even when `fl_fix_exp` was true, making Attempt 2's `G10` control identical to `A14` (`68.16% == 68.16%`). Fixed in Attempt 3 (`if (use_curio && !fl_fix_exp)`).

---

## 3. Real Donor Algebraic Boundaries (Never Hidden)

- **`holotsugi` (`8 B`, `d=24`):** An **11-bit contiguous row burst** (`0x07FF`) defeats local T-syndrome `doubt()` (`err11_contig_doubt_ok=false`), while global `recognise()` recovers `0xA7` cleanly (`err11_recog_ok=true`, within `2*11 <= 23`). A full `d=24` legal codeword (`0xA6`) fools `recognise()` completely without an external seal (`d24_legal_forgery_fools_recog=true`).
- **`quantsugi-a003` (`GF(16) [7,3,5]`):** Without `Qk3_Origin_Seal`, legal codeword forgery silently returns `WHOLE_UNSEALED`. Only the cryptographic SHA-256 Origin Seal refuses it (`WHOLE_FORGED_REFUSED`).
- **`hepar` Cold-H:** Catches 1-bit tampering deterministically (`tamper_caught=true`), but does **not** self-heal; recovery requires an intact external copy.
- **`cbwa-v2`:** Contains `f64` inside `Probability_Interval` in `cbwa-v2/src/types.odin`; audited and cited read-only, excluded from our zero-float kernel.
