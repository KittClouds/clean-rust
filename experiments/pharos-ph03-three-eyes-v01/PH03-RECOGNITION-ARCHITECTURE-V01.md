# PH-03 · The Three Eyes — Recognition Architecture

**Campaign:** `pharos-ph03-three-eyes-v01`  
**Contract:** [PH03-FROZEN-CONTRACT-V01.md](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-FROZEN-CONTRACT-V01.md)  
**Authority Status:** `proposed` (`production_promoted: false`, `#![forbid(unsafe_code)]`)

## 1. Architectural Overview

PH-03 establishes `pharos-lexicon` inside the isolated experiment workspace as a coherent native **three-mechanism recognition organ** sharing one authority ledger, one generation publication lifecycle, and one prepared-source pipeline:

| Eye | Underlying Engine | Responsibility | Activation Model |
| :--- | :--- | :--- | :--- |
| **Eye I · Exact** | `dragonfly-aho` + `dragonfly-alex` (`dragonfly-chrysalis` or `GeneralizedStore`) | Exact surface acquisition, leftmost-longest selection, fold resolution, scope filtering | Always active on generation; O(1) generation metadata reuse |
| **Eye II · Structural** | `dragonfly-nfa` (Thompson Attempt II) | Non-backtracking region-isolated token-sequence matching and capture extraction | Lazy `PreparedTokens` per source + mandatory literal anchor skip (`can_skip_canonical`) |
| **Eye III · Approximate** | `dragonfly-lev` + `dragonfly-lev-chrysalis` (Attempt II) | Levenshtein and Restricted OSA typo-tolerant surface lookup with explicit radius and completeness accounting | Lazy `OnceLock<ApproximateIndex>` initialized only when approximate or composed recruitment runs |

Strict layer separation guarantees that exact-only callers incur zero structural tokenization and zero approximate indexing allocation (`v3_zero_structural_and_approx_on_exact_only: true`).

## 2. Dual-Backend Generation Model & Generalized Store (`S-23` Resolution)

`LexicalGeneration` abstracts over `GenerationBackend`:

- **`LegacyChrysalis` (`LexicalProfile::v1()`, `LexicalProfile::v2()`):** Preserves exact bit-for-bit behavior and `4`-token literal bounds of PH-02 Speed Lab (`AdmissionPolicy::LegacyAlex4`, `NormalizationPolicy::AlexV1`).
- **`Generalized` (`LexicalProfile::v3()`):** Routes through `generalized::GeneralizedStore` backed by `incremental_fst::IncrementalFstMap` and `dragonfly_alex::Inventory::build` + `compile_with`, delivering:
  - `AdmissionPolicy::Generalized`: Removes the `4`-token literal bound while enforcing the `256`-byte surface bound, emitting explicit `PhraseEligibility::ExcludedOverTokenBound` diagnostics (`PhraseExcludedSurface`) if callers set tighter profile token limits.
  - `NormalizationPolicy::UnicodeV3`: Normalizes text via NFC/Unicode-preserving canonicalization (`canonicalize_unicode_v3_with_offsets`) while retaining a shared <= 4 KiB stack ASCII fast path (`canonicalize_ascii_stack`) and a `< 0x80` fast path in `UnicodeWord`.
  - O(1) `entries_epoch` generation reuse (`build_generation`) so metadata-only / governance mutations avoid recompiling Aho-Corasick automata (`v3_metadata_only_mutation_us: 7.000 us`), alongside lazy cryptographic sealing (`canonical_seal()`, `canonical_export_seal()`) distinct from the O(1) structural metadata digest (`digest()`).
  - Atomic bulk upsert (`max_live_keys`, `StoreError::KeyLimit` without partial state) and `store_incarnation` verification inside `verify()`.

## 3. Selective Cooperation & Evidence Boundary

In `eyes.rs`:

1. **`PreparedSource` -> Lazy `PreparedTokens`:** Exact canonical scanning and UTF-8 offset recovery share the prepared source; structural tokenization partitions text into region-isolated `Region` spans (trimming non-vocabulary trailing punctuation) only when requested and only after `StructuralProgramSet::can_skip_canonical` proves no mandatory anchor rules can skip.
2. **Cooperation Modes (`AcquisitionMode`):**
   - `Exact`, `Structural`, `Approximate`: Single-eye isolation.
   - `Composed(CooperationPolicy)`: Evaluates `ExactToStructuralPolicy::MandatoryAnchorProofOrFallback` and routes only eligible `StructuralToApproxPolicy::UnmatchedCaptures` to Eye III, producing a `RecruitmentReceipt` explaining every mechanism decision (`MechanismDecision`).
   - `Diagnostic`: Forces full inspection across all enabled eyes for validation and parity measurement.
3. **No Silent Fabrication:** Conflicting governed identities stay ambiguous, approximate ties remain explicit sorted candidate sets (`ApproximateCandidate`), generation age is stamped via `Currentness::{Current, Historical}`, `AccessPolicy` governs evidence redaction (`PermissiveAccess` vs custom policy), and `IncompleteReason` flags budget/limit truncation rather than asserting absence.
