# PROTEUS-A002 · Negative Results, Falsifications & Boundaries

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `proteus-a002`  
**Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

Every falsified conjecture, over-damped theory design, and unresolved boundary from `PROTEUS-A002` is preserved here verbatim.

---

## 1. Conjecture #1 Falsified in Current 8-Slab Regime (`MITOSIS_STAR_TO_Y` & `OUROBOROS_Y` Lose to `STATIC_STAR` and `FANO21`)

- **Observed Result (Held-Out):**
  - `CONJ1_STATIC_STAR`: `S128 = 81.32%`, `L1024 = 77.96%` (`+1.32 pp` / `+1.46 pp` over `A001`).
  - `CONJ1_OUROBOROS_Y`: `S128 = 79.81%`, `L1024 = 76.21%` (**`-0.19 pp` / `-0.29 pp` worse** than `A001`).
  - `CONJ1_MITOSIS_STAR_Y`: `S128 = 79.92%`, `L1024 = 76.24%` (**`-0.08 pp` / `-0.26 pp` worse** than `A001`).
- **Root Cause:** In an 8-slab arena with 4 molten (`0..3`) and 4 crystal (`4..7`) slabs, hard split-half twin adjudication (`OUROBOROS_Y`) broke multi-slab consensus on `H3_CTX3` (`67.8%` vs `77.5%` in `STAR`), and irreversible mitosis locked the organism into `OUROBOROS_Y` after `t ≈ 12`. Meanwhile, `FANO21` won Track A (`87.15% / 84.03%`) and `STAR` won Track B (`91.04% / 90.32%`) — **neither** Track A nor Track B placed `MITOSIS` or `OUROBOROS_Y` in the top 5!

## 2. Conjecture #3 Over-Damping Trap (`CONJ3_TRIAD_BM_AIR_W` Loses to `A001`)

- **Observed Result (Held-Out):** Combining all three Conjecture #3 mechanisms (`AIR2` 2-tick airlock + `BM_HYS` + `LAZY10`) slashed `H5` white-noise morphs **10×** (`47.27 → 4.79` at `T=128`, `352.31 → 39.07` at `T=1,024`) and reduced compute (`38,545` vs `47,415` ops/ep), **but degraded structured accuracy** to `S128 = 79.75%` (`-0.25 pp`) and `L1024 = 75.48%` (`-1.02 pp`), especially on `H1` (`82.5%` vs `84.7%`) and `H2` (`88.1%` vs `89.6%`).
- **Lesson (Refined Conjecture #3):** Double/triple damping (2-tick airlock + strict `LAZY10` + Boyer–Moore) adds adaptation latency. Replacing `AIR2 + BM_HYS + LAZY10` with **`AIR1` (1-tick airlock) + `ASYM14` (molten `1` / crystal `bm=4`) + `T16_9`** kept the noise shield while unlocking `+7.15 pp` (`BRK0`) to `+11.04 pp` (`BRK2`).

## 3. Daedalus Conjecture Confirmed Empirically (`DAEDALUS_THEORY_PRIOR` Crushed by Spaghetti)

- **Observed Result (Held-Out):** Our best scientist-composed `BRK0` theory design (`DAEDALUS_THEORY_PRIOR = MITOSIS|SOFT_Q|AIR2|MU_THR|LAZY10|D_DF6|PRI_FR|BRK0|EW_AD|SC_SYM`) scored `S128 = 82.34%` / `L1024 = 78.18%` at **`103,781` ops/ep** (`2.19×` heavier than `A001`), losing to the spaghetti-discovered `CHAMP_A2_BRK0` (`87.15% / 84.03%`, `40,646` ops/ep) by **`-4.81 pp` on `S128`**, **`-5.85 pp` on `L1024`**, and **`2.55×` higher compute**!
- **One Niche Where Theory Prior Won:** `DAEDALUS_THEORY_PRIOR` achieved the lowest `H5` white-noise morph rate of any morphogenic config (`1.93/ep` at `T=128`, `9.07/ep` at `T=1,024` — a **39×** reduction vs `A001`'s `352.31`), confirming a real Pareto tradeoff between extreme white-noise quiescence (`EW_AD + AIR2 + LAZY10`) and rapid structured switching (`EW4 + AIR1 + T16_9`).

## 4. Law 9 Context-Dependent Reversal (`PRI_FR` vs `PRI_BO`)

- **Observed Result:** Without an airlock (`AIR0`), `LAW9_FRUGAL_PRIOR` (`PRI_FR`) beat `A001` (`81.04%` vs `79.92%`, `+1.12 pp`). Once `AIR1` was active, **10 / 10** hill-climb champions rejected `PRI_FR` in favor of `PRI_BO` (`CONFIDENT_BOOST = 10`). Frugal priors protect against unverified mutations, but slow down already-verified out-of-sample airlock promotions.

## 5. Unresolved Residual `H5` White-Noise Morphing & Train-vs-Held-Out Slight Rank Shift

- **Residual `H5` Morphs:** Even with `AIR1`, `CHAMP_A2_BRK0` still fires `11.59` morphs/ep (`87.17` over `1,024t`) and `CHAMP_B4_FULL` fires `16.52` morphs/ep (`121.84` over `1,024t`) on pure white noise `H5` because both selected `T16_9` (unshielded during `t < 16`) over `LAZY10`/`STR11`.
- **Train vs. Held-Out Tie-Break:** On Track A (`128` eps/cell train), `CHAMP_A1_BRK0` (`D_A1_4`) edged `CHAMP_A2_BRK0` (`D_DUAL`) by `+0.03%`; on `4,096` eps/cell held-out confirmation, `CHAMP_A2_BRK0` won both `S128` (`87.15%` vs `87.10%`) and `L1024` (`84.03%` vs `84.01%`) while saving `12.2%` compute. Similarly on Track B, `CHAMP_B4_FULL` (`D_DUAL`, `45,786` ops) overtook train `#1` `CHAMP_B1_FULL` (`D_DF6`, `56,301` ops) on both `S128` (`91.04%` vs `91.01%`) and `L1024` (`90.32%` vs `90.29%`).
- **Brick Alphabet Attribution Discipline:** The `+3.89 pp` jump from Track A (`87.15%`) to Track B (`91.04%`) comes primarily from `H4_OOD` (`65.8% → 93.6%`) after `BRK2` added elementary post-combinators `+(xp&3)`, `^3` and odd constants `{3, 5}` into `pr2_eval_slab`. Track A (`+7.15 pp` / `+7.53 pp` at `BRK0`) is the strictly matched-brick architectural gain.
