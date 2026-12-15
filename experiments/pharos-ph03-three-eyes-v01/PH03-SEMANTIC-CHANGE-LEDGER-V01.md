# PH-03 · Semantic Change Ledger

**Campaign:** `pharos-ph03-three-eyes-v01`  
**Append-Only Continuation From:** `experiments/pharos-ph02-first-light-v01/PH02-SEMANTIC-CHANGE-LEDGER-V01.md` (`S-1` through `S-23`)

| ID | Change Summary | Disposition | Compatibility & Guardrails |
| :--- | :--- | :--- | :--- |
| **S-19 / F-A7** *(inherited)* | Single-token / derived alias loses to canonical label under tie-breaking; metadata vs surface separation | **PRESERVED** | `PH-02` compatibility preserved in `v1`, `v2`, and `v3`; existing regression tests pass unchanged |
| **S-23** *(inherited restriction)* | Inherited 4-token cap on admitted surfaces (`dragonfly-chrysalis`) | **RESOLVED in `v3` (`Legacy` preserved in `v1`/`v2`)** | `LexicalProfile::v1()` and `v2()` retain `AdmissionPolicy::LegacyAlex4`; `LexicalProfile::v3()` activates `AdmissionPolicy::Generalized` (`GeneralizedStore`), lifting the 4-token cap up to `256` bytes without editing `rust/` |
| **S-24** | Unicode-preserving canonicalization (`NormalizationPolicy::UnicodeV3`) | **ADDED in `v3`** | Preserves accented Latin and non-ASCII Unicode letters instead of stripping them, mapping UTF-8 offsets back accurately; `AlexV1` digest untouched |
| **S-25** | Profile family expansion (`AdmissionPolicy`, `NormalizationPolicy`, `BoundaryPolicy`, `phrase_token_limit`) | **ADDED** | `LexicalProfile::v1()` and `v2()` digests remain bit-for-bit identical; `LexicalProfile::v3()` carries a distinct `ProfileDigest` |
| **S-26** | Separation of O(1) compositional metadata digest (`digest()`) from lazy ordered cryptographic seal (`canonical_seal()`, `canonical_export_seal()`) | **ADMITTED (PH-02 Speed Lab A2)** | Exact metadata changes stay O(1) at build time; cryptographic content seals compute lazily on audit/export |
| **S-27** | Store incarnation tracking & quarantine integrity guards (`store_incarnation`, `verify_currency()`, `Quarantine`) | **ADMITTED (PH-02 Speed Lab A2)** | Partial failures quarantine the authority and block sync/build until explicit `resynchronise`; `verify()` detects out-of-band store tampering or replacement |
| **S-28** | Structural witness & capture layer (`dragonfly-nfa` Attempt II) | **ADMITTED & INTEGRATED** | Exposes `StructuralVocabulary`, `StructuralRuleSpec`, `StructuralProgramSet`, `PreparedTokens`, and `StructuralWitness` with region isolation and explicit scan-limit completeness |
| **S-29** | Approximate surface lookup (`dragonfly-lev` + `dragonfly-lev-chrysalis` Attempt II) | **ADMITTED & INTEGRATED** | Distinguishes `Policy::Levenshtein` from `Policy::Osa` (restricted transposition), preserves exact ties, and computes `ApproximateIndex` lazily via `OnceLock` |
| **S-30** | Selective eye cooperation (`AcquisitionMode::Composed`, `CooperationPolicy`, `RecruitmentReceipt`, `AccessPolicy`) | **ADDED** | Mandatory literal proof skips unneeded tokenization/Thompson work; only unmatched captures recruit Eye III; `Currentness` + `AccessPolicy` govern historical/redacted reads |

## Preserved Inherited Boundaries

- **Source Size Envelope:** `65,536`-byte maximum prepared source bound preserved (`AcquisitionBudget::FROZEN`, oversized sources refused rather than truncated).
- **Private Bulk Cap:** Up to `16,384` entries in private bulk registration (`ph02_speed_lab_private_bulk_envelope_preserves_public_limits_and_atomicity`); public limit remains `4,096`.
- **Protected `rust/` Crates:** Zero modifications to `rust/dragonfly/*` or `rust/incremental-fst`; inherited `dragonfly-chrysalis` single-key clone floor remains quarantined inside the legacy `v1`/`v2` path only.
