# DEVELOPMENT-REPORT · `OWNER:GO | CLAUDIA-GF`

**Date:** `2026-12-01`  
**Research Mode:** `GREENFIELD_ITERATIVE_DEVELOPMENT` (`C:\code land\clean-rust\experiments\claudia-gf-v01\`)  
**Heavy Artifact Storage:** `D:\codex-runs\claudia-gf-v01\`

---

## 1. Chronology of Discovery, Failure Localization, and Hillclimbing

### Stage 1 · Historical Recovery & Exact Reproduction
- Audited all `336/336` `SEALED.json` hashes in `experiments/Claudia/world-state-architectures-20261003-v01/`, verified `20/20` unit tests via `CLAUDIA_SMOKE_OUT`, and reproduced all 5 checkpoints (`tp`, `graph`, `recurrent`, `recurrent-cond`, `ruler`) on PyTorch `2.11.0+cu128` (`0.0` `max_abs_diff`, exact `pred_sha256` match).
- Extracted the core structural dissociations: `BANK-v3-expanded` left recurrence inert at `R=1`, allowed R-GCNs to learn a fact-presence shortcut (`deletion-A = 0.028–0.070`), left `tp` weak on undeclared-slot swaps (`0.028`), and contained an asynchronous duplicate-index overwrite bug (`archs2.py:186`) in `recurrent-cond`.

### Stage 2 · Repaired Curriculum `gf_curriculum_v01` & Capacity Controls
- Built unified typed ABI ([gf_abi.py](file:///C:/code%20land/clean-rust/experiments/claudia-gf-v01/src/curriculum/gf_abi.py)), cycle-safe 3-valued Kleene oracle ([gf_oracle.py](file:///C:/code%20land/clean-rust/experiments/claudia-gf-v01/src/curriculum/gf_oracle.py)), and `B1–B4` generator ([gf_curriculum.py](file:///C:/code%20land/clean-rust/experiments/claudia-gf-v01/src/curriculum/gf_curriculum.py)) (`9,728` roots, `0` canonical collisions, `0` train/dev overlap, `100.00%` oracle agreement).
- Evaluated `OracleRef` (`1.0000`), `TypedMLP` (`0.0693 DEV_IN root_exact_all`), and `RulerBaseline` (`0.1729 root_exact_all`, `0.2109 B4 pair_exact`).

### Wave 3B-TP · From `tp_v0_wide` Falsification to `tp_v3`
1. **Width Control (`tp_v0` 434K vs `tp_v0_wide` 1.09M):** Parameter-matching `tp_v0_wide` (`+0.397%` vs `tp_v2`) produced identical failure (`0.2998 DEV_IN root_exact_all`, `0.0391 DEV_EXTRAP_DEPTH`), refuting parameter shortage as the bottleneck.
2. **Epistemic Tensor Separation (`tp_v1`, 754K):** Explicitly separating positive/negative/absent/slot-declared tensor channels solved all 5 `B2` role-swaps (`1.0000`), `q_conflict_f1` (`0.9994`), and `B3 d=1` (`1.0000`), while isolating a clean multi-hop ceiling (`d>=2` stalled at `0.53–0.58`).
3. **Compositional TP (`tp_v2`, 1.08M) & `tp_v3` Hillclimb (1.34M):** Adding transitive tensor multiplication (`T_reach`, `T_cont`) solved `DEV_EXTRAP_SIZE` (`1.0000`) and `d=5` (`1.0000`), yet inspection exposed two defects: (a) 1x-logit gate nets leaked `~0.08` across `VIOLATED` gates and `cap_total=3.07` attenuated `T_reach` over cycles (`d=6` dropped `0.9609 -> 0.8906` as `R=6->8`), and (b) blurry `sel` caused minor `B1` cross-talk. **`tp_v3`** introduced 2x-logit gates, smooth $p=4$ `cap_step>=1.5`/`cap_total>=4.0` headroom, multi-scale saturation, canonical $J\le 4$ argument pairs, and FiLM gates—locking **`1.0000` across `DEV_EXTRAP_DEPTH`, `DEV_EXTRAP_SIZE`, and `R=6..8`** with zero drift.

### Wave 3B-RGCN · Scatter Repair & Solving `DEV_EXTRAP_SIZE` Collapse (`rgcn_v3`)
1. **Scatter Fix (`recurrent_cond_v0`):** Replacing overwrite assignment with deterministic additive role accumulation eliminated CUDA `repeated_entity` divergence (`0.0000` max diff), while confirming `recurrent_cond_v0` remains slow (`15.17x` CPU `K1->K83` scaling, `1.00x` reuse) and drifts at `R=6..8` (`0.9765 -> 0.9259`).
2. **Depth vs Size Collapse (`rgcn_v1 -> rgcn_v2 -> rgcn_v3`):** Fixed-depth `rgcn_v1` (`L=3`, 1.32M) hit `1.0000` across `DEV_IN B2/B3/B4` but failed `d=5..6 CONTAINS_CHAIN` (`0.8750 DEV_EXTRAP_DEPTH`). Weight-tied `rgcn_v2` (953K) solved `DEV_EXTRAP_DEPTH` (`1.0000`) and `DEV_IN` (`0.9932`), then collapsed on `DEV_EXTRAP_SIZE` (`0.5430 root_all`, `0.125 B4 pair_exact`). Weight inspection localized this collapse to leaky sigmoid reductions whose row-sums grew `5.42 -> 11.86` at `N=24..48`. Replacing them with exact `max`-pool + sparse `ReLU`-clamped normalization + softmax-bounded 2-hop composition in **`rgcn_v3`** (955K) brought `DEV_EXTRAP_SIZE` to **`1.0000`** (`1.0000 DEV_EXTRAP_DEPTH`, `0.9873 DEV_IN`, `1.0000` across `R=4..8`).

### Expedition E & D · Hybrid Integration (`E1–E4`) and Multi-Domain `BANK-v4` / `BANK-v5`
- Built unified `claudia-gf.bank_abi.v1` ([bank_abi.py](file:///C:/code%20land/clean-rust/experiments/claudia-gf-v01/src/bank_adapters/bank_abi.py)) over 100% of `TRAIN`/`DEV` in `BANK-v4` (`28,672/3,584` roots) and `BANK-v5` (`81,920/10,240` roots) with zero leakage verified by 34 adversarial target-scramble checks (`0.0` diff) and strict separation of `DIAGNOSTIC_GOLD_SUBSTITUTION` (`allow_diagnostic=True`).
- Discovered an architectural ordering separation across parameter-matched hybrids (`1.08M–1.31M` curriculum, `727K–758K` BANK):
  - **`E1_TPToRGCN`** (TP role-binding front-end -> R-GCN propagation) yielded the highest overall curriculum exactness (`0.9922 DEV_IN`, `1.0000` DEPTH/SIZE, `16.18x` CUDA encode-once reuse) and `1.0000` exact grounding on both `BANK-v4` and `BANK-v5`.
  - **`E4_CoupledRecurrent`** achieved the strongest `BANK-v5` integrated decision performance (`0.9359 mode_acc`, `0.9451 act_argmax_in_opt`, `0.8164 act_set_exact`, `0.8658 v5_ask_set_exact`).
  - Both hybrids outperformed `E2_RGCNToTP`, `E3_ParallelFusion`, standalone `rgcn_v3`, and standalone `tp_v2` on integrated `BANK-v5` reasoning while reaching `0.8305` on V5's `512` tricky `partial_zero_unresolved` roots (vs `0.5466–0.5593` baselines).

---

## 2. Clean Engineering & Reproducibility Verification
- Every Python run executed with `-B` (`ZERO_PYCACHE_FOUND` verified prior to closeout).
- Historical `experiments/Claudia/`, `ff-s15-bank-04/`, `ff-s15-bank-05/`, and `fpi-00-frozen-plastic-interface-v01/` remained 100% read-only; zero forbidden splits (`TRANSFER`, `IID_AUDIT`, `MECHANISM_TRANSFER`, `JOINT_TRANSFER`, `JOINT_TRANSFER_FAMILIAR`, `BANK-06`) and zero pretrained backbones were contacted.
