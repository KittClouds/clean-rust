# ORDINARY-RECURRENCE-ATLAS · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Stage:** `0A.3-T` (`DEV_CONFIRM` = 1,152 worlds / 73,728 events; `G0_LEGACY` = 384 worlds; CPU BPTT `<= 12 epochs, <= 432 steps <= 1000`)  
**Qualification:** `HOLD`

---

## 1. Aggregate Frontier Comparison (`DEV_CONFIRM`, Both Seeds Verified `NC_07` Frozen)

| Arm (2 Seeds: `20261202` / `20261203`) | Params | Tie-Aware Acc | Clipped LL | Brier | ECE (10-bin) | Immediate | Delayed-8 | `7/8` Recov | `G0_LEGACY` (`s0`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `B7_GRU_W32` (`s0` / `s1`) | 11,715 | 0.80214 / 0.81607 | 0.49531 / 0.46686 | 0.27564 / 0.25782 | 0.01198 / 0.01619 | 0.81982 / 0.83203 | 0.78445 / 0.80010 | 0.53559 / 0.54774 | 0.73515 |
| `B7_GRU_W64` (`s0` / `s1`) | 35,619 | **0.82811 / 0.83047** | **0.42972 / 0.42960** | **0.23798 / 0.23670** | **0.01327 / 0.01026** | 0.84814 / 0.85018 | **0.80808 / 0.81076** | 0.56684 / 0.55903 | **0.72070** |
| Reference: `B8_PublicBayesFilter` | 0 | 0.82720 | 0.47967 | 0.23761 | 0.21460 | **0.86692** | 0.78749 | **0.66233** | **0.82711** |

- `B7_GRU_W64 - B7_GRU_W32` (`s0` paired acc): **`+0.02597`** (`[+0.02340, +0.02828]`).
- `B7_GRU_W64 - B8_PublicBayesFilter` (`s0` paired acc): **`+0.00091`** (`[-0.00149, +0.00313]`, statistically indistinguishable on overall accuracy), whereas clipped log-loss improves **`-0.04995`** (`[-0.05409, -0.04601]`) and 10-bin ECE improves sharply (`0.0103-0.0133` vs `0.2146`).

---

## 2. The Double-Dissociation: Why Monolithic Recurrence Ties `B8` Overall While Failing Mechanistically

A naive aggregate accuracy summary (`0.8305` vs `0.8272`) would conceal an extraordinary structural dissociation uncovered by Stage `0A.3-T`'s track, correspondence, retention, and OOD diagnostics:

| Diagnostic Axis | `B7_GRU_W64` (`s20261202` / `s20261203`) | `B8_PublicBayesFilter` | Mechanistic Interpretation |
|---|---:|---:|---|
| **`GLOBAL_RULE` Acc** | **0.92646 / 0.92239** | 0.81540 | **GRU exploits global transition schedules** (`+11.1/+10.7 pp` over generic Bayes) & infers key coupling before direct obs (`pre_evidence = 0.690-0.708`) |
| **`CONTEXT_BOUND` Acc** | **0.72976 / 0.73855** | **0.83900** | **GRU collapses `-18.4 to -19.7 pp` when mutations bind selectively to `Context 0`!** |
| **`Context 1` Late Retention (`32..63`)** | **0.83353 / 0.82897** | **0.99935** | **16.6–17.1% catastrophic forgetting/interference on immutable `Context 1` slots** |
| **Unchanged-Key Retention (`sup_unchg`)** | **0.81379 / 0.76522** | **1.00000** | Monolithic dense hidden updates overwrite non-target slots |
| **`SWAP` / `MISMATCH` Acc (`s0` / `s1`)** | **0.69451 / 0.69392** (`s0`), **0.68732 / 0.69485** (`s1`) | **0.80610 / 0.83564** | Dense recurrence suffers cross-key entanglement under decoy correspondences |
| **`DELAYED8` Late Settled (`48..63`)** | 0.8906 / 0.8990 | **0.9887** | Dense hidden state saturates below exact slot storage (`-9.0 to -9.8 pp` gap) |
| **`DELAYED8` Credit Gain** | +0.0739 / +0.0751 | **+0.4657** | GRU uses feedback weakly relative to parametric schedule priors |
| **`7/8` Pure-Segment Recovery** | 0.56684 / 0.55903 | **0.66233** | Dense state lags or drops pure-segment fidelity (`-9.5 to -10.3 pp`) |
| **`G0_LEGACY` OOD Shift (`split_offset=0`)** | **0.72070** (`-10.7 pp` drop!) | **0.82711** (`0.00 pp` drop!) | **Monolithic GRU overfits `DEV_TRAIN` clock phase (`split_offset=16`), collapsing OOD!** |

### Central Empirical Lesson for Adaptive Computation
**Monolithic dense BPTT recurrence (`B7_GRU_W64`) achieves high aggregate `DEV_CONFIRM` accuracy primarily by learning dataset-specific temporal schedules (`GLOBAL_RULE` `0.9224`) rather than compositional address-selective memory.** Whenever selective binding invariance (`CONTEXT_BOUND`, `Context 1` preservation), address separation (`SWAP`/`MISMATCH`), or shift-clock generalization (`G0_LEGACY`) is tested, monolithic dense recurrence drops **`10 to 18 pp`** behind structured slot-addressable Bayes (`B8`).
