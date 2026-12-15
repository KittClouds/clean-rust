# PH-04 · Identity & Source Lifecycle Contract

**Campaign:** `pharos-ph04-conservation-of-identity-v01`  
**Modules:** [authority.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/src/authority.rs), [source_provider.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/src/source_provider.rs), [lexicon.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/src/lexicon.rs)

## 1. Three Conserved Identity Dimensions
1. **Entity identity (`IdentityRef`):** `(authority, namespace, local_id)`. Two authorities with identical `local_id` remain independent; Pharos never originates writes to any authority.
2. **Occurrence identity (`ConservedOccurrence`):** Binds immutable `observed_identity`, `DurableSourceBinding`, recognition mechanism/provenance, `profile_digest`, `generation_digest`/`generation_seal`, and `authority_revision`, excluding generation-local pattern ordinals or activation counters.
3. **Source identity (`DurableSourceBinding`):** `(store_instance, store_namespace, resource_id, revision_id, interval, content_digest, digest_algorithm)`. Separate `resource_id`s with identical payload bytes remain distinct.

## 2. Distinguished Authority Lifecycles & Bounded Merge Resolution
- `IdentityLifecycleState` distinguishes `Live`, `Folded { into }`, `Withdrawn { by_authority, authority_revision }`, `Conflicted { targets, own_live }`, `Dangling { into, reason }`, `Missing`, and `Unknown(UnknownLifecycleReason)`.
- `AuthorityCapability::{ExplicitWithdrawals, OmissionOnly}` prevents fabricating synthetic tombstones on omission-only snapshot authorities (`OmissionCannotDistinguishWithdrawal` vs `Withdrawn`).
- `resolve_canonical_identity` bounds fold traversal by `max_hops`, detects self/mutual cycles (`CycleDetected`), preserves governed conflicts without insertion-order tie breaking (`Ambiguous`), and blocks absorbed identities without resurrecting them if a merge target is missing or withdrawn (`TargetWithdrawn` / `TargetMissing`).

## 3. Memory Ascent BC1-03 Read-Only Integration
- `Bc1SourceProvider<'a>` wraps `&'a memory_ascent_bc1_03::Database` (pin `04e983a7fe989b36f9fc3117d77bfcbd68e9ce24`, `memory-ascent-bc1-03-numerical-successor-v02`), reading heads (`get_resource`), revision metadata, verified UTF-8 payloads (explicit SHA-256 check), exact text intervals (`read_text_range`), and `RelationKind::Supersedes` links.
- `DigestAlgorithm::{Blake3, Sha256}` separates BC1 persistence digests (`Sha256`) from Pharos recognition source bindings (`Blake3`).
- `resolve_verified_interval` verifies instance, namespace, digest algorithm, SHA-256/BLAKE3 payload hash, UTF-8 char boundaries, and interval bounds without silent clamping.
- **Authority Scope Limitation:** Existing `bc1-03-core` owns resource/revision persistence and does not provide a native entity merge/withdrawal ledger; schema modifications were disallowed and fixture authorities supply identity lifecycle feeds.
