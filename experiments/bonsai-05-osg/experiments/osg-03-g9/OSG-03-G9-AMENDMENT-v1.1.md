# BONSAI-05 · OSG-03-G9 Pre-Exposure Amendment v1.1 (AMD-01 through AMD-06)

**Amendment ID:** `OSG-03-G9-AMENDMENT-v1.1`  
**Disposition:** `PRE_EXPOSURE_AMENDMENT_COMPLETE — AWAITING DUAL-SCIENTIST CONCURRENCE & OWNER GO`  
**Fresh Sources Opened:** `0` (`fresh_packet_curated = false`)  
**Supersedes / Appends:** Preserves original sealed [OSG-03-G9-PROTOCOL.md](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/osg-03-g9/OSG-03-G9-PROTOCOL.md), [OSG-03-G9-STATISTICAL-ANALYSIS-PLAN.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/osg-03-g9/OSG-03-G9-STATISTICAL-ANALYSIS-PLAN.json), and [OSG-03-G9-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/osg-03-g9/OSG-03-G9-COMMITMENT-MANIFEST.json) **byte-exact**; introduces updated v1.1 SAP, custody specification, engine/script fixes, successor commitment, and full ancestry receipt.

---

## AMD-01 — Exact Statistical Denominators & Power Reconciliation
- **Integer-Count Stratum Thresholds:** Replaces decimal `66.7%` gates with exact integer counts: `>= 2/3` families on Stratum `B` (reachable conflicts, both slices), Stratum `D` (supersession discrimination), Stratum `H` (matched starved-target recovery), and Stratum `L` (unavailable-verification abstention); `<= 1/15` false contradictions across non-conflict strata `A, D, E, F, G`; `<= 2/33` false closures and `>= 27/33` completions on identifiable strata.
- **Actual Denominator Power (`N = 33` identifiable vs `N = 36` total):** Exact one-sided family-level McNemar power (`alpha = 0.05, p01 = 0.01`) on `N = 33` identifiable families is **`86.91%`** at `p10 = 0.25`, **`94.78%`** at `p10 = 0.30`, and **`98.17%`** at `p10 = 0.35` (vs `90.53%` at `N = 36, p10 = 0.25`). Wilson 95% CIs are separated strictly: `0/3` -> `[0.00%, 56.15%]`, `0/33` -> `[0.00%, 10.43%]`, `2/33` -> `[1.68%, 19.61%]`, `0/36` -> `[0.00%, 9.64%]`. Three-family strata check empirical gates ONLY and never certify population reliability.
- **Exact Family-Level Aggregation & Clustering:** Conservative OR for family false closure across `matched`/`full` slices; strict AND for positive completion. Evaluator reports family, slice, and repository-clustered rates (`max 10 families/repo`).

## AMD-02 — Obligation Provenance & Public-Information Firewall
- **Compile-Time Raw Source Isolation:** Raw `before_text`/`after_text` are sealed inside private `SealedRawSources` fields in `contract.rs`; `public_obligations.rs` and `ladder.rs` CANNOT read raw text at compile time. Only `acquisition::execute_legal_targeted_span_acquisition` may inspect raw sources and log a complete `InformationBoundaryRecord`.
- **`source_present` Removed from Executable Policy Traces:** `SevenStageVisibilityTrace` reports `legal_observation_visibility_established` strictly from legal observations; `source_present` belongs strictly to the evaluator.
- **Residual Anchor Audit:** Removed `"entitled"`, `"display-only"`, `"arming"`, `"non-promotable"` from `is_critical_predicate` in `public_obligations.rs`, leaving zero `q01–q10`-specific tokens. Added `ObligationProvenance` proof and automated firewall invariance unit tests (`test_information_firewall_invariance_under_hidden_and_unacquired_mutations`).

## AMD-03 — Complete Acquisition Resource Accounting
- Measures separately in `DetailedResourceAccounting`: `raw_source_bytes_inspected`, `raw_source_tokens_inspected`, `index_construction_tokens`, `candidate_selection_ops`, `unique_evidence_tokens_returned`, `repeated_acquisition_tokens`, `provider_invocation_tokens`, `verification_units`, and `prg_maintenance_ops`.
- **Uniform Frozen Pricing Formula:** Applied identically across all 14 arms (`1.00*provider + 1.00*returned + 0.05*inspected_tokens + 0.02*(index + selection) + 0.25*repeated + 80.0*verif_units + 2.0*prg_ops`), charging `39,000`-token scans (`1,950` scan-equiv) even when only `<= 500` tokens return.
- **`VerifyAll` Channel Boundary:** `G_VerifyAll_Reference` respects `verification_channel_available`, paying channel-probe cost (`1.0` unit) and emitting `VerificationUnavailable` rather than privileged oracle truth.

## AMD-04 — Split `G9-G1` (Validity) vs. `G9-G2` (Operational Benefit)
- **`G9-G1`:** Validates 7-axis nonzero uncertainty widths, zero `q01–q10` point-seeding, `100%` pre-label chronological commitment, and zero cross-arm state transfer.
- **`G9-G2`:** Evaluates `F_PRG_OnlineEvidenceChronological` directly against `Ab4_StaticMatchedPolicy_NoPRG` running the identical `run_matched_prg_decision_step` policy function, requiring paired bootstrap 95% CI superiority on cost (`< 0`) or net utility (`> +50.0`) with `0` excess false closures across `>= 12` informative post-warmup chronological families—otherwise strictly preserving `RELIABILITY_MEMORY_BENEFIT_NOT_DEMONSTRATED` without invalidating Track 1 static composition.

## AMD-05 — Frozen Primary Candidate Identities & Cross-Arm Isolation
- Preregisters **`F_PRG_ColdStart`** as the sole primary Arm `F` for Track 1 (`G9-F`, `G9-D`, `G9-E`), and **`F_PRG_OnlineEvidenceChronological`** as the sole online Arm `F` for `G9-G2`, with zero post-evaluation switching. `Ab4` and `Ab5` run isolated fresh states and remove only their declared mechanisms.

## AMD-06 — Eight-Step Fresh Packet Custody & Adjudication Specification
- Locks exact 8-step ordering in `OSG-03-G9-CUSTODY-AND-ADJUDICATION-v1.1.json` and enforces Steps 1–5 mechanically in `scripts/run_g9_qualification.py`.
- Defines unweighted family-level Cohen's $\kappa$ over the 8-class adjudication variable alongside Brennan-Prediger $G$ for degenerate marginals, preserves reviewer disagreements / `uncertain` / `unsupported_interpretation` flags verbatim in `score_g9_blind_adjudication.py`, and excludes nondeterministic wall-clock/memory `ResourceTelemetryRecord` from `semantic_run_digest_blake3`.
