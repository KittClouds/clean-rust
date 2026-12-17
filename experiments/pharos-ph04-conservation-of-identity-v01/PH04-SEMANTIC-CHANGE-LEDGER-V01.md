# PH-04 · Semantic Change Ledger

**Campaign:** `pharos-ph04-conservation-of-identity-v01`  
**Append-Only Continuation From:** `PH03-SEMANTIC-CHANGE-LEDGER-V01.md` (`S-1` through `S-30`)

| ID | Change Summary | Disposition | Compatibility & Guardrails |
| :--- | :--- | :--- | :--- |
| **S-24..S-30** *(inherited)* | `UnicodeV3`, generalized `>4`-token admission, digest/seal separation, Three Eyes cooperation | **PRESERVED** | All `136` predecessor PH-03 tests continue passing unchanged alongside PH-04 |
| **S-31** | Explicit `DigestAlgorithm::{Blake3, Sha256}` separation on durable source bindings | **ADDED (`recognition.rs`, `source_provider.rs`)** | `SourceBinding::Bound` retains BLAKE3; `DurableSourceBinding` carries BC1 persistence `Sha256` payload digest + store instance/namespace + exact UTF-8 interval |
| **S-32** | Distinguished `IdentityLifecycleState` (`Live`, `Folded`, `Withdrawn`, `Conflicted`, `Dangling`, `Missing`, `Unknown`) & `AuthorityCapability` | **ADDED (`authority.rs`, `lexicon.rs`)** | Existing `lexicon.resolution()` (`ResolutionStatus::Absent`) kept backward-compatible; `inspect_identity_lifecycle` & `resolve_canonical_identity` refuse synthetic tombstones on `OmissionOnly` authorities, bound hops, detect cycles, and prevent absorbed-identity resurrection |
| **S-33** | Read-only Memory Ascent `Bc1SourceProvider` over `bc1-03-core::Database` | **ADDED (`source_provider.rs`)** | Wraps `&Database` (zero mutators in Pharos), checks SHA-256 on payload read and `read_text_range` intervals, never clamps invalid UTF-8 bounds |
| **S-34** | Five-dimension currentness (`evaluate_currentness`) & explicit `ReadPolicy::{RequireCurrent, AllowHistorical}` | **ADDED (`conservation.rs`)** | Independently tracks source, identity, recognition, policy, and permission; `RequireCurrent` fails closed when external authority is `Unavailable`; historical reads still obey current permissions |
| **S-35** | Pre-acquisition permission stages & pre-budget hidden candidate filtering (`recognise_prepared_filtered`) | **ADDED (`recognition.rs`, `conservation.rs`)** | Hidden identities excluded before occurrence/candidate budget accounting, ranking, and S-14 span selection without automaton rebuild |
| **S-36** | Bidirectional source-to-identity (`acquire_conserved_in_source`, `acquire_conserved_three_eyes_in_source`) and batched identity-to-source (`occurrences_for_identities`), plus `MultiSourceBudget` & `EphemeralOccurrenceCache` | **ADDED (`conservation.rs`)** | Distinguishes `ObservedIdentity` vs `CanonicalIdentity` and `EvidencePopulation` vs `SelectedPopulation`; typed `>65,536`-byte oversized refusal; surgical cache invalidation including previously-empty sources |
