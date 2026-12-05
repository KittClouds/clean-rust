# FPI-0A3T-ADAPTIVE-FRONTIER-CONTRACT · `fpi-00-adaptive-frontier-0a3t-v01`

**Mandate:** `OWNER:GO · Stage 0A.3-T — The Adaptive Baseline Frontier`  
**Posture:** Exploratory mechanistic development (`Qualification: HOLD`)  
**Compute:** Strictly CPU-only (`CUDA_VISIBLE_DEVICES="-1"`, `2` threads, `0x4000` BelowNormal, `<= 2,048 MiB` incremental process-tree RSS, `>= 2,048 MiB` host RAM free, `<= 7,200 s` cumulative CPU, `<= 1,800 s` wall per phase, ZERO LFM3/GPU contact).

---

## 1. Controlled Public Interface (`E2-T_TYPED_PUBLIC_OBSERVATION`)

Every baseline arm (`A0` through `B8`, `Static`, `GRU`) consumes identical per-event structs parsed strictly from rendered public strings:
- `observed_presence: bool`
- `observed_address: (local_ctx_id, local_ent_id, rel_id) | None` (mapped dynamically within-episode in first-occurrence string order; zero hidden generator slot IDs!)
- `observed_value_idx: int | None` (canonical `[safe=0, risky=1, idle=2]`, parsed from `Observation:` string — NOT generator label permutation index!)
- `queried_address: (local_ctx_id, local_ent_id, rel_id)`
- `correspondence: "MATCH" | "SWAP" | "MISMATCH" | "NO_OBS"` (deterministic canonical string comparison on `(obs_addr, qry_addr)`)
- `parse_status: "VALID_MATCH" | "VALID_SWAP" | "VALID_MISMATCH" | "NO_OBS"`

**Prohibited Inputs:** `world_seed`, `family`, `track`, `feedback_mode`, `step`, `due_step`, `source_step`, `regime_phase`, `target_index`, `world_state`, hidden correctness flags (`false_ev`), and raw oracle markers. Delayed `DELAYED8` feedback delivers strictly `{source_handle, source_key, true_value}` at `due_step = source_step + 8` after prediction is validated and locked (`0` tail deliveries beyond step `63`).

---

## 2. Locked Candidate Frontier & Optimization Limits

- **Deterministic Tier (`Gate 02`):**
  1. `A0_Stateless_Uniform` & `A0_Stateless_TrainPrior` (matched current observation -> predict value; else uniform `[1/3,1/3,1/3]` returning strict ties vs fixed `TRAIN` prior)
  2. `B1_LastObs` (stores latest parsed valid observation cleanly by `observed_address`; never overwrites `queried_address` on `MISMATCH`/`SWAP`)
  3. `B2_LatestAuthFeedback` & `B2b_FeedbackPlusCurrObs` (source-time-ordered confirmed feedback; never allows older delayed delivery to overwrite newer source-time truth)
  4. `B3_DecayedEvidence` (`gamma in {0.7, 0.85, 0.95}`, `alpha_obs in {0.0, 0.25, 0.5}` tuned strictly on `DEV_TUNE`)
  5. `B4_BoundedWindow` (`W = 1, 4, 8` FIFO over public records + feedback)
  6. `B5_ExactEpisodic` (`cap = 8, 32` exact-key associative LRU/FIFO cache with source recency)
  7. `B8_PublicBayesFilter` (public-prior latent `(track, phase)` filter with fixed-lag `<= 8` source-time smoothing & forward transition propagation)
  8. `PublicHistorySolver_Diag` (diagnostic causal solver over declared public family templates without actual hidden family/seed/phase)
- **Ordinary Learned Tier (`Gate 03`, `<= 50,000` params, `2` seeds `20261202, 20261203`, `<= 12` epochs, `<= 1,000` optimizer steps):**
  1. `StaticClassifier` (`MLP/Linear` over shared `E2-T` feature vector, frozen at eval, trained offline on `DEV_TRAIN`)
  2. `B6_OnlineReadout` (shared `E2-T` encoder + online SGD update using stored FIFO feature trace on due feedback; tuned `(lr, l2)` strictly on `DEV_TUNE`)
  3. `B7_GRU_W32` & `B7_GRU_W64` (chronological pre-obs -> predict -> post-feedback recurrent transition; weights frozen during `TUNE`/`CONFIRM`)

---

## 3. Hard Measurement & Stopping Rules

- Strict tie-aware metrics + `-ln(max(p[y], 1e-12))` + raw log-loss + Brier + 10-bin ECE reported alongside forced-choice references. No composite ranking winner.
- Paired whole-world-cluster bootstrap (`B=1,000`). Smallest worthwhile contrast noted prospectively: `+2.0 pp` accuracy or `>= 0.02 nats` paired log-loss difference.
- **Hard Stop:** Close Stage `0A.3-T` cleanly after Gate `04` `DEV_CONFIRM` evaluation (`HOLD`); zero CTM/CMM/Plastic CTM training, zero neural binding updates, zero `QUAL`/`EVAL` contact.
