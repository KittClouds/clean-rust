# PHYSIS `a001` — Negative Results, Failure Modes & Limits

- **Scope:** Records every negative result, structural blind spot, intermediate bug discovered and fixed, and out-of-scope boundary.

## 1. Structural Limits & Negative Witnesses (Intentionally Preserved)

1. **Signed `i64` comparator overflow at $M = 19,484$:** Squaring `du` directly in signed `i64` wraps negative at amplitude ceiling `M = 19,484`. Mitigated by mandatory `i128` comparisons in `cmp_zsqrt2` and `u256` zero-div comparison in `cmp_zsqrt2_wide` (safe up to `SAFE_M_I128 = 1,276,901,416`, `SAFE_MAX_SDE = 61`).
2. **Relative phase-sign flip blind spot:** Normalization/unitarity admission (`check_state_admissible`) cannot detect phase-sign flips `(A, B) → (A, -B)` — both pass with `OK_REVERSIBLE`, yet Hadamard detection flips from `1/1` to `0/1`. Admissibility checks norm conservation, not phase integrity.
3. **Unreachable exact probability `1/3` over $\mathbb{Z}[\zeta_8, 1/\sqrt{2}]$:** `1/3` has factor `3` in the denominator and cannot be synthesized exactly with finite `H`/`T` depth. Best `sde ≤ 6` approximation found by deduped Clifford+T BFS is `(41 - 14√2)/64 ≈ 0.331266` (`|err| ≈ 0.002068`).
4. **Subsystem erasure breaks reversibility (`erased_sink_lost=2`):** On both BBM and HPP closed `8x8` lattices, erasing sink records discards mass information even though the complete coupled system remains bijective (`complete_system_rev_ok=true`).
5. **Local Hidden Variable ceiling (`max|S| = 2`):** Exhaustive check across all `16` deterministic LHV assignments confirms none exceed `|S| = 2` (`8` at `+2`, `8` at `-2`), distinct from the classical joint-state simulation of the singlet yielding `S = 2√2`.
6. **Classical simulation boundary:** All results are classical exact integer/symbolic computations on a standard CPU. No claim of physical quantum computing or faster-than-light nonlocality is made.

## 2. Intermediate Defects Encountered & Fixed During Build

1. **`hom_witness_dip` branch formulation:** Initial attempt encoded `(|0,1,w0>+|1,0,w1>)/sqrt(2)` asymmetrically (`sqrt(2)` vs `1`), failing `P_coinc = (1 - |γ|²)/2 = 1/4` at `γ = 1/√2`. Replaced with the exact orthogonal witness decomposition (`γ·|Psi+>` at `sde = gsde+1` plus `β·|01>` at `sde = gsde`), yielding exact `0/2`, `2/8`, `2/4`.
2. **`synth_one_third_pareto_ok` queue pruning:** Initial BFS used `nsde > cur.sde` without deduplication on `g_synth_q[8192]`, pruning valid equal-`sde` transitions and overflowing before reaching `sde=5/6`. Fixed with global-phase canonicalization and a static open-addressed hash table (`SYNTH_HASH_CAP = 16384`, zero heap, zero `/` or `%`), discovering `(41 - 14√2)/64` at `sde = 6`.
3. **Oracle expected fraction for `phase_flip_blind`:** `verify_physis.py` initially expected unreduced `[0, 0, 2, 0, 2]` while `sde_reduce` canonically reduced `(2, 0)/2` to `[0, 0, 1, 0, 1]`. Updated oracle to verify `[0, 0, 1, 0, 1]` and added independent numerical Pareto verification for `synth_1_3_pareto`.
4. **Prior minor compile warnings (fixed earlier):** Shadowed loop variables `ref_rem`/`cnt` in `physis_test.odin`; unreduced sub-pair calls in `hom_apply_bs_sym_pair`; stack buffer `g_synth_q` moved to package-private static storage.
