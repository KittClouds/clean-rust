# Regime Field Specification (`WM-01B · Stage B5`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Governing Module:** `src/regime/mod.rs` (`observe_document_regime`, `evaluate_regime_hook`)

## 1. Strictly Observable Document Telemetry

The **Regime Field** computes document-level structural observables exclusively from `OperationalDocument`:
- **Orthographic & Lexical:** `cap_ratio`, `all_caps_ratio`, `lexical_novelty_ttr`
- **Structural Geometry:** `token_count`, `sentence_count`, `paragraph_count`, `section_transitions`, `section_transition_rate`, `sentence_len_mean`, `sentence_len_cv`
- **Pass-1 Operational Observables:** `p6_candidate_density`, `admitted_mention_density`, `pass1_deferred_fraction`, `pass1_ooo_fraction`, `pass1_repeat_surface_fraction`, `pass1_mean_q_admitted`

## 2. Regime Conditioning Modes (`RG0..RG3`)

| Policy | Mechanism |
| :--- | :--- |
| `RG0_UNCONDITIONED` | Disabled (`ObservableRegimeTelemetry::default()`, `gain_scale=1.0`, `preserve_floor_shift=0.0`) |
| `RG1_TELEMETRY_ONLY` | Computes observable telemetry for audit without altering `gain_scale` or thresholds |
| `RG2_DISCRETE_REGIME_GATED` | Classifies document into `{DENSE_REPEAT_PROPER, SPARSE_CAP_OR_HIGH_OOO, MIXED_SECTION_NARRATIVE, LOW_FOOTPRINT_SHORT}` and sets discrete `(gain_scale, preserve_floor_shift, require_strict_corroboration)` |
| `RG3_CONTINUOUS_MODULATED` | Smooth continuous modulation: `gain_scale = clamp((1 - 0.65 * ooo_fraction) * (0.75 + 0.25 * repeat_surface_fraction), 0.35, 1.0)`, `preserve_floor_shift = clamp(0.10 * ooo_fraction, 0.0, 0.08)`, `require_strict_corroboration = (ooo_fraction >= 0.40)` |

## 3. Hard Firewall & Invariance Guarantee

- **Zero Source/Corpus/Gold Access:** `src/regime/mod.rs` NEVER inspects `doc_id`, `source_id`, `la02_partition`, gold spans, gold types, or gold OOO statistics.
- **Programmatic `doc_id` Invariance:** Verified across `DA-REG` and `DA-SELECT` that replacing `doc_id` with arbitrary corpus strings leaves `ObservableRegimeTelemetry` and `RegimeModulation` bit-identical.
- **Non-Substitutability:** Regime modulation scales situational correction gain (`Entity x Regime`), never substituting for per-entity witness keys (`DR2` Entity=OFF + Regime=ON fails).
