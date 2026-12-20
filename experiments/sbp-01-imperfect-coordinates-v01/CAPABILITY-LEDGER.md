# CAPABILITY LEDGER · `SBP-01`

Verified exploratory capabilities under strict CPU-only execution (`CUDA_VISIBLE_DEVICES="-1"`, `BELOW_NORMAL_PRIORITY_CLASS=0x4000`, `torch_num_threads=2`, `0` canonical `TRAIN`/`DEV` overlap, zero oracle coordinate leaks).

## 1. Public Identifiability & Continuous Uncertainty (`exp_a_imperfect_obs.py`)
- Continuous noise & collision sweeps quantify the transition from near-complete public belief-state agreement (`1.0000` at $\sigma=0.05$, `0.9833` at $\sigma=0.15$) through an ambiguity-deferral zone ($\sigma=0.25$: `deferred_rate = 0.2167`) down to unidentifiable chance ($\sigma=0.60$: `0.2500`).
- Across `40` observationally equivalent hidden-truth world pairs, public belief-state classification achieved **`1.0000` consistency** while hidden-truth distinguishability stays mathematically bounded at `0.5000`.

## 2. Coherence Decoupled From Relevance (`exp_b_coherence.py`)
- **Multifeature Analytic (`7_multifeature_analytic`)**, **Learned MLP (`8_learned_mlp_admission`)**, and **Hybrid Learned + Provenance (`9_hybrid_learned_plus_provenance`)** achieved **`1.0000` accuracy (`FAR=0.0000, FRR=0.0000`) across all 7 suites**: `B1_coherent_irrelevant`, `B2_orthogonal_valid`, `B3_duplicate_vs_independent`, and `B4_N16` through `B4_N1024`.
- Proved admission can be learned without oracle relevance AND broke SBP-00 `Iter4`'s `0.9000` `N=1024` scalar-score rate cleanly (`1.0000` when address coordinates participate).

## 3. Computational Address Discovery (`exp_c_addressing.py`)
- Trained from noisy `(id_sig, role_sig, val_vec)` pairs using `pos_weight`-balanced supervision (`160` TRAIN episodes, `0` DEV overlap):
  - `7_learned_address_bounded_sparse` and `8_hybrid_det_learned_addressing` achieved **`0.9917` correct retrieval rate**, **`0.0050` false merge rate**, **`0.0067` false split rate**, **`0.0050` wrong-address write rate**, and **`1.0000` unrelated association preservation** on `DEV_STANDARD`, plus **`1.0000` preservation on `DEV_ROLE_PERM`** (`8,092` peak accounted bytes).
  - Under severe fixed-capacity starvation (`max_slots=6` on `14` addresses), distributed **`4_dense_tensor_binding` (`1,792` bytes)** preserved **`0.7536`** vs **`0.0786`** for LRU-evicted `2_exact_public_key_dict` and `0.4190` for `8_hybrid_det_learned_addressing`.

## 4. Selective Revision & Temporal Adaptation (`exp_d_revision.py`)
- Under strict delayed-feedback prediction ordering across `13` temporal regimes:
  - Fixed-transform address-conditioned bounded dual-polarity state (`7_addr_conditioned_bounded_fixed`) reached **`0.8737` overall cumulative accuracy** (vs `0.5075` static, `0.5795` global decay, `0.4829` uniform norm, `0.4433` additive), **`1.0000` stale rejection**, **`1.0000` uninvolved preservation**, `0` false overwrites, `0` wrong-address writes, **`0.9375` conflict handling**, and `0.9064` delayed-feedback hit rate.
  - Adding delayed-feedback rule plasticity (`10_learned_full_plastic`) lifted `13_rule_change` from **`0.4410` -> `0.7812`** (at a localized cost on unguarded stale/corrupted streams).

## 5. Multi-Seed Modular Integration & Pareto Frontier (`exp_e_hillclimb.py`)
- Across `3` seeds (`42, 1042, 2042`):
  - `P4_Integrated_Hybrid` improved `query_acc` from `0.6825 ± 0.0143` (`P0`) and `0.8142` (`P1_SBP00_StaticGuard`) to **`0.8400 ± 0.0143`** while cutting `false_splits` from `183.33` (`P1`) and `49.0` (`P0`/`P2`) down to **`1.0`**.
  - **`P5_CosineDefer_LearnedAliasBridge`** established the balanced Pareto sweet spot: **`0.8317 ± 0.0125` query acc**, **`0.7000` ambiguity deferral accuracy**, **`0.67` false splits**, `13.0` wrong writes, `3,156` peak bytes, and **`150.27 ms` eval latency** (~2× faster than `P4` at `299.25 ms`).
