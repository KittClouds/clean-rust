# EPIGENESIS-A001 · Predictions & Pre-Registered Boundaries

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `epigenesis-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## Central Hypothesis

> *"What if catastrophic forgetting is partly a developmental regulation failure, rather than fundamentally a memory failure? What if the knowledge doesn't need to change nearly as often as we think? What if it's the conditions governing its expression that need to learn?"*

## Predictions Tested

| ID | Prediction | Falsification Criterion | Outcome |
| --- | --- | --- | --- |
| P1 | **Zero-edit noise stability (`E0_NOISE_STBL`):** Keeping knowledge genes bitwise immutable (`FrzE = 0`) and gating expression with `qst-v3` + Schmitt hysteresis achieves `>= 99%` clean accuracy under `12.5%` corrupted feedback, outperforming mutable baselines (`A0_PLASTIC1`, `A2_SYN_MUT`) and jittery switching (`A1_HARD_SW`). | Any `FrzE != 0`, or `A3_EPI_GLOB < 99%`, or margin `<= +4.0 pp` over best baseline. | **SUPPORTED** (`100.00%` vs `95.36%` / `93.38%` / `93.26%`, `FrzE = 0`) |
| P2 | **Unannounced noisy cycle forgetting rescue (`E2_NOIS_CYC`):** Global chromatin regulation (`A3_EPI_GLOB`) rescues return-to-`G0` accuracy without rewriting weights (`MutE = 0`), beating `A0_PLASTIC1` by `> +35 pp` and `A2_SYN_MUT` by `> +5 pp`. | `A3 RetEx <= A0 + 35 pp` or `<= A2 + 5 pp`. | **SUPPORTED** (`90.67%` vs `50.34%` / `82.52%`, exact `5.0` sw/seed) |
| P3 | **Simultaneous spatial chimera (`E3_CHIM_XOR`):** Conditional promoter selection over a generic 12-feature bank (`A4_EPI_COND`) discovers `(a ^ b) & 1` without regime cues and decisively beats global-only `A3_EPI_GLOB` (`ChiEx > 85%`, margin `> +25 pp`). | `A4 ChiEx <= 85%` or `<= A3 + 25 pp`. | **SUPPORTED** (`100.00%` vs `57.05%`, `1.0` `CLck`/seed, `FrzE = 0`) |
| P4 | **Contextual shift-and-return (`E4_CHIM_ROW`):** `A4_EPI_COND` beats `A3_EPI_GLOB` on both chimera accuracy (`> +20 pp`) and return accuracy (`> +5 pp`) without cues or genome edits. | `A4 ChiEx <= A3 + 20 pp` or `A4 RetEx <= A3 + 5 pp`. | **SUPPORTED** (`ChiEx 77.51%` vs `50.39%`; `RetEx 79.05%` vs `72.75%`) |
| P5 | **Falsification boundary & immutable gene birth (`E5_NOVEL_D`):** Pure regulation (`A4_EPI_COND`) fails on absent DNA (`NovEx < 25%`). Adding expressed-regulator-mismatch-gated `RANK1` birth (`A5_EPI_GROW`) births `G4` without mutating `G0..G3` (`FrzE = 0`), achieves `NovEx > A4 + 25 pp`, `NovRet > 80%`, `RetEx > 85%`, and `0` spurious births across `E0..E4`. | `A4 NovEx >= 25%`, `A5 NovEx <= A4 + 25 pp`, `A5 NovRet <= 80%`, `A5 RetEx <= 85%`, `births == 0`, or any spurious birth on `E0..E4`. | **SUPPORTED** (`A4 17.87%` vs `A5 69.34%`, `NovRet 80.86%`, `RetEx 88.18%`, `16/16` births, `0` spurious) |
| P6 | **256-bit reversible transform branching (`T2_CTX_BRCH`, `T3_CMP_SHFT`):** Live `palindromia` (`HPP/BBM/ROT90/CRITTERS`) + `qst-v3` conditional chromatin beats global-only `A3_EPI_GLOB` (`T2 RetEx > 90%`, `> +35 pp`; `T3 RetEx > +20 pp`) with `FrzE = 0`. | `T2 <= 90%`, `T2 <= A3 + 35 pp`, `T3 <= A3 + 20 pp`, or `FrzE != 0`. | **SUPPORTED** (`T2 100.00%` vs `51.48%`; `T3 69.97%` vs `40.89%`) |
