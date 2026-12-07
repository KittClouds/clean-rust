# DV-EK-01 Execution Contract & Frozen Exact Reference (`EK0`)

- **Campaign:** `discovery-virus-dv-ek-01-exact-kernel-v01`
- **Authorization:** `OWNER_GO__EXACT_RECOGNITION_KERNEL__SEMANTIC_PRESERVATION`
- **Qualification:** `HOLD`
- **Scope:** Standalone CPU-only single-threaded native Rust crate (`[dependencies]` empty), preserving exact semantic behavior of the reproducible 6-channel `K3` recognition competence model from `DV-00A.3b-R` without additional linguistic learning or Atlas-Q / official test access.

## 1. Frozen Exact Reference (`EK0`)

1. **Candidate Proposal:** Frozen `P6_UNION_B02` (`propose_p6_raw(..., -4.0, true, true, true)` filtered via `apply_p0_preserving_cutoff(raw, sys.p6_thresholds[1].1)`), `SentencePolicy::UnicodeClosingQuotes`, `normalize::canonicalize`.
2. **Feature Space:** Exact `ExtFeatureConfig::PARENT_EXACT`, `LaneMask::ALL` (`C0Shape`, `C0Surface`, `C1Window`, `C2Frame`, `C3Sentence`, `C4Section`), collision-free 64-bit keys (`pack_key(lane, kind, a, b)`), deterministic stream order (`emit_candidate_features`).
3. **6-Channel Generation Weights:** Deterministic fit via `AG3 1:4` on `strict_primary_acq_stratified_4096.jsonl` + `strict_primary_cal_stratified_1024.jsonl` (Drive D:, zero eval leakage):
   - Channel `0` (`w_e`, `bias[0]`): scalar admission linear weights (`[f32; 5][0]` in `MultiHeadSparseModel`).
   - Channels `1..4` (`W_t`, `bias[1..5]`): 4-class conditional typing weights (`[f32; 5][1..5]`).
   - Channel `5` (`w_u`, `b_u`, `tau_u`): `U4` ontology support head (`FrozenOntologyHead`, shared `feat_map`).
   - Calibration (`CalibratedPolicy`): Platt `(scale, shift)` + global/group-conditioned `tau_exist`, `tau_type`, `min_feature_support_ratio`.
   - Boundary Resolver (`BC0` un-suppressed vs `BC3` `PairwiseBoundaryCompat` with trained `[f64; 7]`, `bias`, `suppress_threshold = 0.65`).
4. **Production vs Diagnostic Contract:**
   - **Production Mode:** Evaluates `w_e` first; candidates below calibrated threshold (`q < tau`) emit `RecognitionDisposition::NonEntity` without needing `W_t` or `u`. Admitted candidates compute exact `W_t` + `u`, then pass `BC0`/`BC3`.
   - **Diagnostic Mode:** Explicitly requests full un-deferred `[w_e, W_t[0..4], u]` scores on every candidate for telemetry/audit without modifying production semantics.

## 2. Staged Experimental Protocol (`EK1–EK6`)

- **EK1 (`Exact Lookup`):** `EK-K0` (SipHash `HashMap<u64, u32>`), `EK-K1` (Sorted immutable full-key array), `EK-K2` (Verified Mix64 open-addressed flat table, full `u64` key check, empty sentinel `fid = u32::MAX`), `EK-K3` (Dense direct array for enumerated unary/shape/sentinel keys + `EK-K2` verified open-addressed fallback for pairs). **Zero lossy hash merging permitted.**
- **EK2 (`Dependency-Directed Scheduling`):** `FULL` (eager 5-ch + U4 on admitted) vs `DEFERRED` (hot `f32` `w_e` admission scan first, deferring `W_t` + `U4` to `q >= tau`; plus optional post-`BC3` deferral check). Measured cleanly under BOTH `EK-K0` SipHash AND fast lookup (`EK-K2`/`EK-K3`).
- **EK3 (`Feature Reuse`):** `FR0` (un-fused head emission), `FR1` (retained document sparse `(fid, val)` IDs per candidate with explicit memory cost), `FR2` (admission-then-re-emission only on `q >= tau` with fused `W_t + U4` single pass), `FR3` (shared document/sentence/window unary FID pre-resolution + admitted-only re-emission, preserving exact IEEE-754 stream sum order).
- **EK4 (`Independent Semantic Parity`):** Verify `0` decision mismatches (`occurrences`, `feature identities`, `admission`, `boundaries`, `nested spans`, `type outcomes`, `OOO/TypeUnknown`, `output ordering`, `provenance`) plus adversarial collision, OOV, boundary, empty-row, `0u64`/`u64::MAX` key tests.
- **EK5 (`3×5×30 Interleaved Benchmark`):** 3 fresh child processes × (5 warmup + 30 measured interleaved repetitions = 90 obs/cell) loading the frozen binary generation artifact (`D:\Kinetic-Kammi\Research-Banks\DV-EK-01\frozen_gen_k3_v1.bin`). Flag `PROVISIONAL_PARTIAL_ISOLATION` if median host CPU > `15%`. Covers `W1_shortrun`, `NL_HIGH_DENSITY`, `NL_CROSSNER_TECH`, `NL_WNUT_UGC_LOWER`, `W7_ORIG_RUNON_25K`, and entity-bearing run-on companion `W7B_ENTITY_RUNON_25K`.
- **EK6 (`Portable Generation ABI`):** Explicit versioned binary & trait interface (`PortableRecognitionGenerationV1` / `PORTABLE-KERNEL-ABI.md`) accepting a future `DV VII` generation **without claiming unverified `DV VII` parity transfer**.
