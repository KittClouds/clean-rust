# GENESIS-GEN · GEN-02 Phase 2 Preflight Report (`PF1–PF6`)

**Target Disposition:** `GEN_02_PHASE_2_PREFLIGHT_PASSED_READY_FOR_OWNER_GO`  
**Execution Status:** Preflight verification ONLY (`phase2_executed: false`, `prospective_consumed: false`).  
**Canonical QPS Head:** `4daf48d04c9930255f2df05139f97343cc0c0f04` (clean).

## 1. PF1 — Repaired Competence Auditor & Failure-Injection Results
- **Unit & Failure-Injection Suite:** **`31/31` passed** (every single hard floor predicate + `4` missing/`NaN` fail-closed checks + clean `A0` passing fixture).
- **Re-Audited `52` Phase 1 Configs:** **`37/52` eligible**, **`15/52` disqualified** (`C0_ORDER_ZERO` and `M05.1_max_seg_win6` both fail `structural_competence_ok`; `M02.2_*_f0p10` fails `SEM_G4_FOIL_SPIKE`; `M01.2_*` & `M03.1_*_da0p25` & `M02.1_*` fail `SEM_G5_LEN_FOIL_SPIKE` `0.8889 > 0.8000`; `A0_INCUMBENT` passes cleanly).

## 2. PF2 — Interleaved Resource Reconciliation (`29.6 µs` / `88.8 µs` vs. `112.7 µs` Harness)
- **Interleaved Matched Measurement (`416` observable queries):** Live `neon_lexical_substrate` `p95 = 53.0 us`; compiled `DenseIndex(A0)` `p95 = 25.2 us` (`<< 88.8 us` locked absolute ceiling!); prototype `Gen02Index(A0)` (`String` hashing + `HashMap` materialization) `p95 = 124.5 us`; isolated packing `pack_greedy p95 = 2.0 us`, `M01.2 p95 = 14.2 us`.
- **Actual Composed `IndexBytes` (`<= 2.0x` frozen `{266_200, 656_940, 1_120_847}`):** Full 5-operator composition `M04.1+M04.2+M05.2+M01.2+M03.1` measures `(1.248x ORD, 1.702x TX, 1.907x GE)` at `dense p95 = 45.60 us <= 88.8 us` (`PASS`).

## 3. PF3 & PF4 — Measurement Contract & Frozen `CVaR 0.20` Policy
- **PF3 Verified:** `ORD` `macro/micro = [1.0, 1.0]`, `TX` `[0.5, 0.5]`, `G-E` strictly isolated from `DEV` splits, `28/28` invariance pairs (`0.0000` flip), depths `(10, 24, 32)` tracked independently.
- **PF4 Policy Freeze:** [GEN_02_DISCOVERY_POLICY_LOCK_V02.json](file:///C:/code land/clean-rust/experiments/genesis-gen-02/GEN_02_DISCOVERY_POLICY_LOCK_V02.json) binds fractional `CVaR_0.20` (`m = 3.20` ORD, `m = 6.80` `ORD U TX`), fail-closed missing endpoints, `OPT-DEV-POOLED` / `OPT-GEN` information symmetry, `T = 5` horizon, `M00` identity option, and `PF5` step-ledger schema.

## 4. PF6 — Scientific Errata & Custody
- Documented cleanly in [GEN_02_PHASE1_SCIENTIFIC_ERRATA_V01.md](file:///C:/code land/clean-rust/experiments/genesis-gen-02/GEN_02_PHASE1_SCIENTIFIC_ERRATA_V01.md); all prior Phase 1, `GEN-01`, `GEN-00`, and canonical QPS artifacts remain unmodified.
