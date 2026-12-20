# ONLINE-AND-EPISODIC-ATLAS · `fpi-00-adaptive-frontier-0a3t-v01`

**Campaign:** `fpi-00-adaptive-frontier-0a3t-v01`  
**Stage:** `0A.3-T` (`DEV_CONFIRM` = 1,152 worlds / 73,728 events; tuned on `DEV_TUNE`)  
**Qualification:** `HOLD`

---

## 1. Finite-Window (`B4`) vs Associative Episodic (`B5`) Regimes

| Arm | Tie-Aware Acc | Forced Acc | Clipped LL | Immediate Acc | Delayed-8 Acc | `7/8` Recovery | Late `Ctx 1` Acc |
|---|---:|---:|---:|---:|---:|---:|---:|
| `B4_BoundedWindow_W1` | 0.07978 | 0.38445 | 1.20781 | 0.07964 | 0.07992 | 0.00000 | 0.08166 |
| `B4_BoundedWindow_W4` | 0.25509 | 0.49649 | 1.34378 | 0.32484 | 0.18533 | 0.00000 | 0.25909 |
| `B4_BoundedWindow_W8` | 0.42788 | 0.60244 | 1.78659 | 0.53714 | 0.31863 | 0.07118 | 0.45510 |
| `B5_ExactEpisodic_cap8` | 0.61416 | 0.71912 | 2.27829 | **0.47605** | **0.75228** | 0.32552 | 0.74101 |
| `B5_ExactEpisodic_cap32` | **0.78822** | **0.82326** | 3.04468 | **0.81879** | 0.75765 | **0.63889** | **0.98415** |

### Mechanistic Findings (`B4` & `B5`)
1. **Horizon-Lag Cliff (`B4_W4`/`B4_W8` vs `B5_cap32`):** When `W <= 8`, FIFO eviction discards both older observations across the `8`-key rotation and `DELAYED8` feedback whose `src_tick` aged past `W`. Increasing associative capacity to `cap=32` beats `B4_BoundedWindow_W8` (`+36.03 pp`) and `B4_W4` (`+0.53314`, 95% CI `[+0.53034, +0.53585]`).
2. **Capacity-Eviction Inversion Anomaly (`B5_ExactEpisodic_cap8`):** Strikingly, `B5_cap8` scores **`+27.62 pp` HIGHER on `DELAYED8` (`0.75228`) than `IMMEDIATE` (`0.47605`)**! Under `IMMEDIATE`, every visible observation + feedback pushes two records on the same tick into the 8-slot FIFO, thrashing older keys before their 8-step query cycle completes; under `DELAYED8`, non-visible feedback updates slowly in staggered arrival intervals without simultaneous double-write eviction pressure on immediate transitions.

---

## 2. Offline Static (`StaticClassifier`) vs Online Episodic SGD (`B6_OnlineReadout`)

Both arms share the exact frozen `32 -> 64 -> 64` MLP encoder (`6,467` offline params; `B6` adds `3 x 72 = 216` linear readout weights -> `6,488` params; encoder frozen `NC_07` verified pre/post `TUNE` and `CONFIRM`).  
`DEV_TUNE` grid over `lr in {0.1, 0.3, 0.8} x l2 in {0.0, 1e-4, 1e-3}` selected **`(lr=0.8, l2=0.0)`** (`tune_tie_aware_acc=0.77159`, `tune_cll=0.63448`).

| Metric | `StaticClassifier` (`s20261202` / `s20261203`) | `B6_OnlineReadout` (`s20261202` / `s20261203`) | Paired Contrast (`B6 - Static`, `s20261202`) |
|---|---:|---:|---|
| Tie-Aware Acc | 0.45055 / 0.45089 | **0.77067 / 0.76294** | **`+0.32012`** `[+0.31422, +0.32589]` |
| Clipped Log-Loss | 0.97891 / 0.97793 | **0.63234 / 0.65823** | **`-0.34657`** `[-0.35213, -0.34151]` |
| Brier Score | 0.58758 / 0.58710 | **0.33311 / 0.34405** | — |
| ECE (10-bin) | 0.02012 / 0.01869 | 0.04054 / 0.03495 | — |
| `NO_OBS` Accuracy | 0.33231 / 0.33524 | **0.74262 / 0.74094** | — |
| `IMMEDIATE` / `DELAYED8` | 0.4516 / 0.4495 (`s0`) | **0.7945 / 0.7468** (`s0`) | `+34.3 pp` Imm / `+29.7 pp` D8 |
| Late `Context 1` Acc | 0.37561 / 0.37995 | **0.97698 / 0.97014** | **`+60.1 pp` retention** |
| `7/8` Recovery Rate | 0.07812 / 0.09809 | **0.60938 / 0.60851** | Latency `8.2` steps |
| Delayed Credit Gain | `-0.06684` (`s0`) | **`+0.31250 / +0.30883`** | Source-time FIFO SGD credit works |
| `G0_LEGACY` Continuity | 0.53035 (`s0`) | **0.76034 (`s0`)** | Zero OOD collapse |

### Diagnostic Synthesis
- **Why `StaticClassifier` Exceeds `A0_TrainPrior` (`0.4507` vs `0.3853`):** Even with zero memory, `StaticClassifier` achieves `0.5514` (`SWAP`) and `0.6233` (`MISMATCH`) because `rel` / `ctx` parity and partial key overlap carry statistical signal when only 3 labels exist, yet collapses to chance (`0.3323`) on `NO_OBS`.
- **Why `B6_OnlineReadout` Bridges `+32.0 pp` With Pure Fast-Weight SGD:** Updating the fast linear head at `due_step` using the stored `source_handle` representation (`phi_src`) binds key slots cleanly without backprop through time or schedule memorization, yielding `97.0-97.7%` `Context 1` preservation and strong `G0_LEGACY` stability (`0.7603`), though trailing `B3` (`0.7940`) and `B8` (`0.8272`) by `2.3-5.6 pp` due to fixed single-step SGD magnitude without observation fusion.
