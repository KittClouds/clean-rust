# Frozen Experimental Design (`sbp-03-authority-of-change-v01`)

**Freeze Timestamp:** Frozen BEFORE executing Stages A–D. Immutable shared public episode streams generated deterministically per family/seed, SHA-256 hashed before running comparators, and verified across reversed arm execution order (`Stage 0.1`).

## 1. Primary Stochastic Evaluation Schedule
- **Seeds (`5` fresh seeds):** `[611, 722, 833, 944, 1055]` (disjoint from SBP-01 `[42..]`, SBP-02 `[101..303]`, SBP-02R `[501..905]`).
- **Episodes per seed:** `24` independent episodes per seed -> **`N = 120` paired episodes per regime cell**.
- **Separate Policy RNG:** Stochastic policies (`L`-arm or ties) consume a dedicated `policy_rng` stream distinct from the immutable environment `ep_rng`.

## 2. Stage Comparisons & Primary Baselines
- **Stage A (`Field Validity`, `V00..V07`):** Compares `V04` / `V05` / `V06` against matched `V02_packet_freshness` & `V03_source_time` across 12 isolated/crossed validity regimes (including delayed arrival, historical ID helper, identity reassignment, missing/forged timestamps, future-valid, valid historical queries, and unreplaced retractions), first under clean supplied target IDs then under noisy ordinary `obs_id_sig`.
- **Stage B (`Evidence Dependency & Relevance`):** Compares `E5_event_dedup`, `E6_source_collapse`, `E7_public_dep_graph`, `E8_corr_discounted`, `E9_calibrated_chain`, `E10_lightweight_learned` against `E1_raw_additive`, `E2_max_evidence`, `E3_coherence_only`, `E4_addr_relevance` across 12 worlds and 4 provenance-access regimes (`public_full`, `partial`, `inaccurate`, `hidden_twins`).
- **Stage C (`Computational Arbitration`):** Compares `C6_indep_IV_gates`, `C7_joint_calibrated`, `C8_indep_IVF_feasibility`, `C9_bounded_evidence_req` against `C1_always`, `C2_never`, `C3_raw_threshold`, `C4_margin`, `C5_unified_calibrated` across identical public features & matched parameter/state budgets, plus crossed `I&V x Feasibility` and 5 `TOCTOU` proposal invalidation tests.
- **Stage D (`Bounded Supersession Microstudy`):** Compares `S1_write_back`, `S2_write_through`, `S3_wb_flush`, `S4_wb_version_watermark`, `S5_wb_tombstone_unknown`, `S6_no_retention`, `S7_always_defer` on a static 2-tier bounded store across all 8 operations, plus metadata eviction starvation & `2^N` lower bound check.

## 3. Preregistered Engineering Candidate Gate
A candidate achieves a practical harmful-commitment improvement over its strongest matched baseline iff:
- Relative harmful commitment reduction `>= 20%` (or `diff <= +0.005` when baseline harm `< 0.005`),
- `commitment_coverage >= baseline_coverage - 0.02`,
- `valid_committed_effect_acc >= baseline_effect - 0.02`,
- Paired episode 95% CI confirms improvement with zero hidden stratum blowup.
