# AE-01 Clean-Room Specimen Architecture & Documented Differences

This document records the clean-room mathematical reimplementations under `python/ae01/specimens.py` and their documented differences from external reference architectures (`contracts/DUAL-SCIENTIST-DESIGN-BINDING.json`).

## 1. Matched Backbone & Shared Contract
All neural specimens (`AE01-S1..S4` + `S3-SEAM`) share an identical `MatchedEpisodeEncoder` and `SharedPredictionHeads` parameterized by `width in {32, 64}` (`d_model`), Clock-II internal ticks `T_ticks in {1, 2, 4, 8}`, and optional structural diagnostic modules (`none`, `typed_role_slots`, `bilinear_interaction`, `tp_binding`), plus a `ThreeClockLedger` enforcing Clock I (event replay/conflict dedup), Clock II (internal ticks without fabricating external supervision), and Clock III (candidate commits).

## 2. `AE01-S2` (`CMMInspiredMachine`, inspired by `SakanaAI/continuous-memory-machines`, `cmm.py`)
- **Clean-room reimplementation:** Rolling raw STM trace buffer (`M_stm=8`), persistent learnable LTM tokens (`K_ltm=8`), pre-LN multihead `MemoryTransformerBlock` + residual FFN over `[sink_or_noop, ltm, stm]`, and per-slot `SuperLinearGLU` NLMs.
- **Documented differences:**
  1. Batch-first PyTorch tensor layout (`[B, L, d_model]`) integrated directly with `MatchedEpisodeEncoder` and AE-01's three-head output (`world_logits`, `rel_logits`, `abstain_logit`).
  2. Explicit ablation between `sink_mode="soft_sink"` (learnable sink token discarded post-attention) and `sink_mode="explicit_noop"` (learnable attention key paired with an exact zero value vector `v_noop = 0`, preventing value leakage).
  3. Non-destructive Clock-II query ticks: `stm_out` is consumed for readout/LTM gating without overwriting raw `stm`.
  4. Built-in matched controls `S2-MDISABLED` (LTM excluded) and `S2-FIXED` (LTM frozen at `ltm_init`).

## 3. `AE01-S3` & `S3-SEAM` (`FPIErrorPlasticMachine`, `SEAMExecDevVariant`, inspired by `FAST-WEIGHT-UPDATE-SPEC.md`)
- **Clean-room reimplementation:** Addressable content slots `M_slots` (`[B, 8, 16]`) + context-partitioned fast weights `P_t` (`[B, 2, 16, 16]`, bounded Frobenius norm `P_max=4.0`, decay `lambda_P=0.02`) updated strictly on Clock-I lawful feedback via the normalized delta outer-product rule.
- **Documented differences / SEAM extension:**
  1. `trace_fifo` delayed-feedback snapshots serialize directly inside the `AE_CAPSULE_V1` `DEVELOPMENT` section (`continuation_cursor` + `event_consumption_ledger`).
  2. `S3-SEAM` enforces strict `(e, d)` separation: `Q(e, x)` consumes only execution state `e = (h, m_slots, p_fast)` (verified `0.0` diff under arbitrary `d`-perturbation and `CR1_EXEC_ONLY` restoration), while `U(e, d, xi)` uses developmental state `d` to modulate plasticity gating.
  3. Controls `S3-FIXED`, `S3-ZERO` (`eta=0`, `P=0`), `S3-ADAPTIVE`, and `S3-GUARDED` (Three-Clock + novelty threshold).

## 4. `AE01-S4` (`PlasticCTMSyncMachine`, inspired by `SakanaAI/plastic-rnns`, `ctm.py`)
- **Clean-room reimplementation:** Activity-driven pairwise neuron synchronization (`d_syn=16`, `n_pairs=256`) with exponential accumulators `alpha_t`, `beta_t`, RMS-normalized `S_t` reshaped to `weights_plastic`, combined with orthogonal `weights_fixed` via adaptive Frobenius scaling (`scale = sigmoid(beta_scale) * ||W_fixed||_F / ||W_plastic||_F`), plus per-neuron `SuperLinearGLU` over rolling trace `trace_len=8`.
- **Documented differences:**
  1. Operates completely without FPI supervised error residuals (`delta_err`), isolating activity-driven synchronization plasticity from error-driven delta plasticity.
  2. Clock-II internal ticks (`T_ticks in {1, 2, 4, 8}`) legitimately evolve `(z_t, trace_buf, alpha_t, beta_t, weights_plastic)` without incrementing or fabricating Clock-I events.
  3. Controls `S4-FIXED`, `S4-NOSYNC` (`scale=0`), `S4-ADAPTIVE`, and `S4-GUARDED` (Three-Clock guard + Frobenius norm cap).
