# PH-04 · Frozen Contract: The Conservation of Identity

**Directive:** `PHAROS-PH04-CONSERVATION-OF-IDENTITY-V01`  
**Campaign:** `pharos-ph04-conservation-of-identity-v01`  
**Notebook Anchor:** `note_2a1de740002d4d92`  
**Predecessor:** `PHAROS_PH03_THREE_EYES_COMPLETE_SCOPED` (lockfile `635ccbfa3f060a47cf6eedbdc4267161ac213254b72891d13b6c01017285549b`, 57 manifest entries, 32/32 frozen candidate files)  
**Pinned Memory Ascent Release:** commit `04e983a7fe989b36f9fc3117d77bfcbd68e9ce24`, tag `memory-ascent-bc1-03-numerical-successor-v02` (`experiments/memory-ascent-bc1-03-numerical-successor-v01-20261206/workspace/crates/bc1-03-core`)  
**Status:** Frozen prior to PH-04 implementation and prior to any timed execution.

---

## 1. Protected Boundaries & Workspace Isolation
- Zero edits to `rust/`, `experiments/pharos-ph03-three-eyes-v01/`, `experiments/memory-ascent-bc1-03-numerical-successor-v01-20261206/`, or any predecessor bundle.
- BC1 SQLite schema stays untouched; no new production identity adjudicator or persistent reverse index created inside `bc1-03-core`.
- `#![forbid(unsafe_code)]` enforced across `pharos-lexicon` and `ph04-screen`.
- Preserved operating envelope: `65,536` bytes prepared source (`256` bytes lexical key, `64` aliases/entity, `200,000` live keys, `4,096` public bulk, `16,384` PH-03 private bulk, `4,096` literal occurrences/source, `16,384` candidates/source). Oversized `>65,536`-byte sources return a typed refusal rather than truncating.

## 2. Authority, Lifecycle & Conservation Rules
- **Distinguished identity lifecycles (`IdentityLifecycle`):** `Live`, `Folded { into }`, `Withdrawn`, `Conflicted { targets, own_live }`, `Dangling { into }`, `Missing`, `Unknown`.
  - Authorities lacking explicit withdrawal records report omission vs `Missing`/`Unknown` without fabricating tombstones.
  - Bounded merge-chain traversal detects cycles and missing/withdrawn terminal targets without infinite loops, insertion-order tie breaking, or resurrecting absorbed identities.
- **Original vs Current Interpretation:** Occurrences record immutable `original_observed_identity` alongside `generation_id`, `authority_revision`, and `DigestAlgorithm`-explicit `DurableSourceBinding`; current merges reinterpret canonical targets without altering historical observations.

## 3. Native BC1 Source Provider, Currentness & Pre-Read Permissions
- Read-only `SourceProvider` trait + `Bc1SourceProvider` adapter over an isolated `memory_ascent_bc1_03::Database` (`AuthorizationPolicy::ReadOnly` / `&Database` only). Test consumers create/supersede revisions strictly through `bc1-03-core`'s own `ChangeSet` APIs.
- Explicit `DigestAlgorithm::{Blake3, Sha256}` prevents interchange between recognition BLAKE3 bindings and BC1 SHA-256 payload digests.
- `ReadPolicy::{RequireCurrent, AllowHistorical}` evaluates 5 orthogonal dimensions (`source`, `identity`, `recognition`, `policy`, `permission`), failing closed if authority is unavailable under `RequireCurrent` and enforcing *current* permission even on historical reads.
- Permission checks execute pre-enumeration, pre-read, across acquisition transitions, and pre-return. Hidden identities cannot participate in selection tie-breaking, S-14 suppression, anchor skipping, or candidate counts (`PermissionView` mask without recompiling whole automata on revocation).

## 4. Bidirectional Accessibility & Multi-Source Budgets
- Forward (`acquire_in_source` / `acquire_sources`) and reverse (`occurrences_for_identities`) queries distinguish `ReverseInterpretation::{ObservedIdentity, CanonicalIdentity}` and `PopulationMode::{Evidence, Selected}` under explicit `MultiSourceBudget` (`max_sources`, `max_total_bytes`, `max_total_occurrences`, `max_expanded_associations`, `max_structural_work`, `max_approximate_work`, `max_materialized_bytes`, cancellation flag).
- Bidirectional invariant: under identical authorized source population, pinned revisions, authority snapshot, generation, profile, interpretation mode, permission context, and complete execution, forward and reverse source-bound occurrence sets match tuple-for-tuple.
- Optional bounded `EphemeralOccurrenceCache` strictly keyed by source population, revision digest, generation ID, profile digest, authority revision, and permission context digest; invalidated cleanly including on previously empty sources when aliases change.

## 5. Pre-Frozen Screen & Hard Experimental Ceiling
- **Hard ceiling:** **900.0 seconds** total aggregate elapsed timed expenditure (`PH04-BUDGET-LEDGER-V01.json`), with at most one focused correction pass.
- **Screen scope:** Pure exact-only baseline preservation vs PH-03 (`<= 1.25x` or `+2.0 µs` noise floor), currentness-verified acquisition, BC1 source resolution, single reverse occurrence scan, batched multi-ID reverse scan reuse, mutation/invalidation (including previously-empty source), and bounded cache accounting.
- **Terminal dispositions:** `PHAROS_PH04_CONSERVATION_OF_IDENTITY_COMPLETE`, `PHAROS_PH04_CONSERVATION_OF_IDENTITY_COMPLETE_SCOPED`, or `PHAROS_PH04_CONSERVATION_OF_IDENTITY_BLOCKED`.
