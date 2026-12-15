# FPI-00 · Stage 0B.2B-III-DYN · Execution Contract

- **Proposed & Executed Run:** `FPI-00-0B2BIII-DYNBRIDGE-V01`
- **Authorization:** `BOUNDED_DUAL_INTERFACE_ADAPTIVE_TRANSPORT_ONLY`
- **Qualification:** `HOLD` (54 `DEV_CONFIRM` rules remain sealed and untouched; `0` new neural fits)
- **Science Lead / Operator:** Scientist 1 / Antigravity

## 1. Frozen Substrates & Immutable Upstream Caches

Evaluates strictly over the two frozen `W=64` Stage `I-CM` checkpoints (`K_M11_s20261204_u300` and `K_M11_s20261205_u300`) and immutable Camp III Procrustes (`G05`) / `III-H1` populations (`Pop_K_Canon_216`, `Pop_G_Coord_85`):
- Calibration rules: `ALIGN_FIT` (`584` rank-4 prefix episodes across `108` `TRAIN` rules) and `ALIGN_CHECK` (`115` rank-4 prefix episodes across `27` `TRAIN` rules), verified `0` rule overlap with evaluation populations.
- Continuation horizon: `S = 4` suffix steps (`H0` -> `B1`..`B4`) under `Resolving` and `Redundant` branches.

## 2. Primary Scientific Hypothesis Tested

Test whether solving a constrained quadratic trust-region objective inside `ker(A_R)` (`p = p_0 + U_R n`, `||n|| <= sqrt(16 - ||p_0||^2)`) to match the frozen recipient core input preactivation drive `W_{R,P} P z_R` against Camp III-mapped donor drive `W_{R,P} G_{out} P_D z_D` recovers cross-seed adaptive continuity while preserving exact `H0` reader equivalence (`<= 1e-6`).

## 3. Hard Resource & Threadpool Envelope

- `CUDA_VISIBLE_DEVICES = -1` (CPU-only)
- Maximum `2` aggregate threads (`OMP`, `OPENBLAS`, `MKL`, `BLIS`, `VECLIB`, `NUMEXPR` = `2` exported BEFORE importing `numpy` or `torch`, plus `torch.set_num_threads(2)` and runtime process-CPU / wall-time thread audit)
- Cumulative CPU ceiling: `600.0 s`; RAM floor: `2,048 MiB`; incremental RSS cap: `2,048 MiB`; `0.25 s` watchdog polling; zero retries on abort.

## 4. Predeclared Advancement Thresholds

1. **Pre-eval Gate 07 (`ALIGN_CHECK`):** Require `>= 10%` relative core-action residual reduction vs `D02_G10_Hybrid_Bridge`.
2. **Evaluation (`Pop_K_216` & `Pop_G_85`):** Require new resolved query gain `>= +5pp` accuracy AND `>= +0.02` nat CLL vs own Frozen, Withheld, and Empty (`D00`) baselines, with `H0` reader parity `<= 1e-6`, preservation regression `<= 0.05` nat vs `H0`, and superiority over `D02` & norm-matched random nullspace (`D07`).
