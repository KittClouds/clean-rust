# `SYMBIOGENESIS-P3` — Pre-Committed Predictions (Phase III: Regenerative Hidden Memory with `QST-V3` × `KINTSUGI-FANO`)

- **Live read-only donors (100% untouched):**
  - `kintsugi-fano/src` (`kf.Sheet`, `kf.Picture`, `kf.draw`, `kf.hurt`, `kf.heal`, `kf.sound`, `kf.lost_families`)
  - `qst-v3/src` (`q3.Tracker`, `q3.Chain`, `q3.step`, `q3.Receipt_64`)
  - `credit/src` (`crd.crd_clamp`)
- **Central question:** Can acquired cellular identity survive physical erasure and adversarial corruption — and can `QST-V3` distinguish true regeneration from silent false-regeneration?

## Pre-Committed Predictions

1. **P3-1 (Erasure Regeneration):** `kf.heal` regenerates `100%` of cells **byte-for-byte identically** for contiguous square holes up to the exact Fano repair horizon (verified via `kf.lost_families == 0`!), while `NO_HEAL` and `SELF_COPY_NAIVE` fail completely inside the hole.
2. **P3-2 (Harm-Class Separation):** `kf.heal` achieves high exact recovery on localized `HOLE` / `COLOURS_ONLY` / `SCRIBBLE` / `BLANK` / `STAMP`, **whereas** large coherent attacks (`FOREIGN` cut from another valid whole sheet!) break the unique-recovery guarantee and can heal silently into a **wrong** `WHOLE` codeword!
3. **P3-3 (QST-V3 Silent False-Heal Detection):** On every trial where `kf.heal` reports `WHOLE` on a **wrong** tissue (`silent_false_heal`), **LIVE `QST-V3` (`PARITY_EITHER` / `ONE_HOT`)** flags an identity/signature mismatch with **`0%` false alarms** on cleanly healed tissues.
4. **P3-4 (Repeated Shocks + Genuine Identity Shift):** Under repeated `15%` scattered erasure/corruption shocks PLUS an unannounced genuine identity shift at tick `100`, `HEAL_PLUS_QST3` preserves the original identity across damage shocks while **still tracking** the genuine shift after tick `100` (outperforming `NO_HEAL`).
5. **P3-5 (Honest Overhead & Failure Boundary):** Report exact `size_of(kf.Sheet)` (`8,192 B`), `size_of(q3.Tracker)`, `size_of(q3.Receipt_64)` (`64 B`), and exact failure rates at extreme erasure (`50–60%`) and oversized `FOREIGN` transplants (`>= 18×18`).
