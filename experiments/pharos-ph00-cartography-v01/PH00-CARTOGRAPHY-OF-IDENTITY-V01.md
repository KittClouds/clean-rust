# PH-00 · The Cartography of Identity (v01)

**Campaign:** Pharos First Light · **Phase:** PH-00 · **Status:** read-only inspection complete; AI-only engineering review; no authority, promotion or production use.
**Companion records:** `PHAROS-NATIVE-CONTRACT-V01.md` (the frozen contract) and `PH00-SOURCE-INVENTORY-V01.json` (file hashes and repository heads).

## 1. Scope and method

- Question: who owns identity creation, mutation, supersession, merges, withdrawals and access policy in Memory Ascent and its neighbours, what identity and storage schemas exist, and what the actual consumers require.
- Method: read the contracts, schemas and source files listed in the inventory. No build, test, daemon or database was started. Nothing was modified outside this folder.
- Repositories: `KittClouds/clean-rust` at `5822d4e0` (working tree dirty; the cited files were read as they sit on disk). The Phoenix workspace is outside this repo at `C:/code land/phoenix-library-shell-integrated-20261203`, HEAD `5d16cb29`, clean.
- Hashes for every cited file are in the inventory. Line numbers below refer to those files.

## 2. Which "Memory Ascent"

In this lab, **Memory Ascent** is the lineage `experiments/memory-ascent-*`: the BC1 persistence and gateway line (BC1-01, BC1-02, BC1-03 and the numerical successor) and the II line (II-02A to II-02D, First Breath). The Phoenix V3 memory crates (`phoenix-memory-*`) are a separate Phoenix-side lineage that the brief's questions also touch. Both are mapped here. Which one the brief means is open decision O-5 in the contract.

## 3. Authority map

No single component owns identity across the lab. Five authorities and one proposal channel exist.

| ID | Authority | Creates | Mutates | Supersedes | Merges | Withdraws | Access | Evidence |
|---|---|---|---|---|---|---|---|---|
| **A** | Phoenix entity registry (`phoenix-workspace/src/entities.rs`, file `entity-registry-v1.json`) | `create_entity` (l.250); NER publication `publish_ner` | `update_entity` (l.277) | Not modelled; aliases are the nearest form | `merge_entities(kept, absorbed)` (l.339): absorbed label and aliases become aliases of kept; mentions move; NER absorbed id suppressed | `delete_entity` (l.306): removes entity and its mentions; drops merges whose kept is the deleted id; suppresses NER ids | No registry-level access policy; app-level vault policy applies (kammi store) | `entities.rs` l.12–13, 187–215, 240–248, 250–337, 812–832 |
| **B** | Memory Ascent store (BC1-01/03 SQLite) | `ResourceMutation` with `expected_current = None` (`types.rs` l.165) | Compare-and-swap head update (`expected_current = Some`) | `supersedes` relation kind; new revision | **Not modelled.** Relation kinds are only `supersedes`, `depends_on`, `supports`, `contradicts` (`schema.rs` relation CHECK) | **Not modelled.** Payload, revision, relation and commit rows are immutable by trigger; no delete path | `SourcePermissionGate` with `PermissionRevoked` (`genesis-core/src/native.rs` l.329, 342) | `BC1-01-FOUNDATION-CONTRACT.md` invariants 1–7; `bc1-03 types.rs` l.165–178 |
| **C** | Phoenix V3 memory decision ledger (`phoenix-memory-runtime`) | Decisions only (`commit`, `reject`, `defer`, `undo`; `contract.rs` l.16) | Memory actions: `Supersede`, `CloseAndReplace`, `RetainBoth`, `OpenDispute`, etc. (`adjudication.rs` l.93) | `Supersede` and `CloseAndReplace` require a replacement target | Not an action in the enum | Retraction is an event (`MemoryEventV1::Retraction`), not an identity operation | Source authority gate: only `SubjectExplicit` and `CuratorConfirmed` may change subject truth (`adjudication.rs` l.66, 86) | `phoenix-memory-runtime/README.md`; `adjudication.rs` |
| **D** | Producer identity decisions (`phoenix-entity-producer`) | Nothing. Producers may not infer identity from labels or surface equality (`types.rs` l.22–23) | — | — | `IdentityMergeDecision` (`types.rs` l.25), coordinator-authored | — | — | `types.rs` l.7–40 |
| **P** | Identity candidates (proposal channel) | Proposed only: `SameSurface`, `Alias`, `Coreference` (`types.rs` l.40–46; V3 page 19 `IdentityCandidates`) | — | — | — | — | Reviewed through a review catalog (`review.rs` l.38) | `format.rs` l.50; `review.rs` |
| **R** | Kammi Library | Run records, receipts and artifact metadata (research namespace) | — | — | — | — | Worker and local write routes, metadata-only | `AGENTS.md`; not an entity authority |

**Reading.** Entity identity that the application actually uses is Authority **A**. Authority **B** owns resource identity and revision lineage for Memory Ascent, and does not model merge or withdrawal at all. Authority **C** governs memory truth and supersession for Phoenix V3, and it has no identity operations. Authority **D** holds the only merge path that is not user-driven, and it coexists with the registry folds in **A**. Pharos can be a reader of all of these. It has no write authority over any of them (contract invariant I-1).

## 4. Identity schemas

| Identifier | Type and form | Scope | Durable | Source |
|---|---|---|---|---|
| Registry entity id | `u64`. Manual ids: BLAKE3 over domain, registry revision, kind, label and nonce, first non-zero unused value. NER ids come from publication. | One registry file | Yes, once stored | `entities.rs` l.812–832 |
| Alex entry | `phoenix_alex::Entry { id: u64, label, aliases, kind }` | Built from registry entities | Derived | `phoenix-alex/src/lib.rs` l.26–31, 104 |
| Genesis canonical entity | `EntityId(u64)`, described as canonical registry identity with surface text carried separately | Genesis | Type only; no producer found in this pass | `genesis-types/src/lib.rs` l.35 |
| Substrate-namespaced node | `NodeIdentity { substrate: SubstrateId(u16), local_id: NodeId(u64) }`. The source comment states local integers from Phoenix and Kammi are not interchangeable without a governed mapping. | Substrate | Yes | `genesis-types/src/lib.rs` l.17–30 |
| BC1 resource id | `String` (≤512 bytes in the operation schema), stable logical identity with a current-head pointer | One database | Yes | `types.rs` l.165; `BC1-03-OPERATION-SCHEMAS.json` |
| BC1 revision | Immutable revision id under a resource, `RevisionRef { resource_id, revision_id }` | Resource | Yes | `schema.rs` (revision table) |
| Payload identity | SHA-256 of bytes; not an authorization token | One database | Yes | `BC1-01-FOUNDATION-CONTRACT.md` invariant 1 |
| Source binding | `SourceBinding { doc_id, revision_id, content_blake3, span }` | Document revision | Yes | `genesis-types/src/lib.rs` l.132 |
| Numerical generation id | BLAKE3 over space, population digest, vector digest, bits, retention and label | Generation | Yes | `FIRST-BREATH-NUMERICAL-IDENTITY-CONTRACT.md` §1 |
| Numerical activation id | Process-local counter | Process | **No** | same, §1 |
| Chrysalis surface id | `u64` allocated by the store, never reused within one store lifetime | One store | **Not across stores or rebuilds** (decision D-01) | `DRAGONFLY-CHRYSALIS-INTEGRATION-CONTRACT-V01.md` §5, §9 |
| Chrysalis entry key | `EntryKey { entity_id, scope }` | Store | Yes | same, §4 |
| Alex pattern index | Position in sorted patterns; changes when inventory changes | Snapshot | **No** | `DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01.md` §2 |
| Alex hit id (entity) | FNV-1a-64 of normalized matched text; unchecked for collisions | Text | Deterministic, not collision-checked | same, §2 and H-7 |
| Phoenix V3 canonical binding | Page 14 `CanonicalEntityBindings`; the link to registry ids was not inspected in this pass | Generation | Open | `format.rs` l.45 |

## 5. Storage contracts

| Store | Form | Durability and integrity | Limits |
|---|---|---|---|
| Phoenix registry (A) | One JSON file beside the workspace, format `phoenix.native.entity-registry/v1`, `revision` bumped on each mutation | Temp file, write-synced, then replace or move (`save_atomic_at` l.187–215). `validate()` on load. | 100,000 entities (l.13); 1,000,000 mentions (private); 512-byte surfaces (private); 64 aliases; custom kind 64 bytes |
| Memory Ascent store (B) | One SQLite database per runtime. WAL, FULL synchronous, foreign keys on, single connection (BC1-03 gateway contract). Tables: `commit_log`, `payload`, `resource`, `revision`, `relation`. Immutability triggers on the append-only tables. | Transactional publication. Idempotency key bound to a canonical request digest; exact replay returns the original receipt. | 1 MiB frames; 128 KiB payload range per operation; 64 ranges; 128 relation rows; 256 KiB aggregate mutation payload; 64 mutation items; 256 MiB job-object commit ceiling (Windows) |
| Phoenix V3 generation (C) | Immutable `.phxgg3` mixed-source file; mmap verified opener | Hash-bound page directory; namespace and source-set hashes | Per the V3 page directory |
| Phoenix decision receipts (C) | Append-only `.phxpdecision` files with a global chain and per-candidate chains | Create-new, file-synchronised, mmap-verified | 64 KiB per receipt; 16 KiB reason |
| Phoenix current memory (C) | Derived `.phxmemory` projection, never an independent truth | Rebuilt from decisions | Constitutional recursion bounds: depth 8, 4,096 nodes, 65,536 edges |
| Chrysalis store (Dragonfly) | In-memory `LexiconStore`, one writer lock, snapshots share catalog and checkpoint | Mutations roll back on failure; poisoned store refuses use | 200,000 live keys; 4,096 keys per bulk batch; 256-byte keys |
| Generations (Dragonfly) | In-memory compiled recognition bundle with digests | Publication by compare-and-publish | Not persisted |

**Measured cost, recorded by the owner-accepted DA-06 contract:** a recognition-relevant upsert at 200,000 surfaces takes about 518 ms and a metadata-only upsert about 640 ms, because the catalog copies on write (D-02). Snapshot acquisition is about 100 ns and retains no bytes. This constrains the "living lexicon" design in PH-01.

## 6. Consumers and their requirements

| Consumer | What it reads | What it requires | Evidence |
|---|---|---|---|
| Speaker attribution in scene authority | Registry lexicon (`registry_lexicon`) built from registry entities | Exact matches by label and alias, deterministic spans, ids that honour folds and deletions | `phoenix-app-core/src/scene_authority_v2.rs` l.273 |
| Entity highlights | Lexicon built from registry entities with kind family and slot | Span-accurate highlights; registry revision pinning | `phoenix-app-core/src/entity_highlights.rs` l.49 |
| Other registry consumers | Continuity source, atlas, entity tags, appearances, bible, plot threads, graph view, scene publication, recovery authority | Registry revision reads; edit operations (`RegistryEdit`: Create, Update, Delete, Merge) in `entity_tags.rs` l.435–446 | Files found by searching `phoenix-app-core/src` for `EntityRegistry`; only `entity_tags.rs`, `scene_authority_v2.rs` and `entity_highlights.rs` were read |
| Entity producer | NER, user tags, registry name mentions, merge decisions, registry merges, identity candidates, speaker evidence | Identity mapping only from authorities; candidates stay proposals | `phoenix-entity-producer/src/types.rs` l.7–96 |
| Phoenix V3 memory | Candidates, evidence, temporal envelopes, decisions | Proposed status for all semantic products; decisions only through the ledger | `phoenix-memory-contract/README.md`; `phoenix-memory-coordinator/README.md` |
| GENESIS lexical acquisition | Source revision id and byte span | Joins by revision and interval, never by ordinal | `FIRST-BREATH-NUMERICAL-IDENTITY-CONTRACT.md` §4; `genesis-types` `SourceBinding` |
| First Breath numerical organ | Generation id, ordinal inside generation | Cross-generation comparison only through source revision and interval | same, §3 and §6 |
| Structural lineage graph (memory-ascent-graph) | `depends_on` and `supersedes` edges | Lineage traversal; outgoing edges only in the current provider | `memory-ascent-graph/src/lib.rs` l.327; `exercise.rs` l.606 |
| Kammi Library | Run records and artifact metadata | Metadata-only retention; AI-only review labels | `AGENTS.md` |
| Dragonfly Alex-compatible recognition | Exact surfaces, scope filter after arbitration | Reproduction of Alex behaviour as a reference profile | `DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01.md` §5–9 |

## 7. Findings

Each finding is from reading. Nothing was executed in this pass. Severity reflects consequence for Pharos, not a verdict on the historical systems.

**F1 · A fold's record is dropped when its kept target is deleted, so the absorbed id resolves as live (candidate defect, Phoenix registry).**
`delete_entity` removes every merge whose `kept` is the deleted id (`entities.rs` ~l.306–337). If the absorbed entity was user-created, it is not NER-sourced, so it is not added to the suppressed list. `resolve_identity(absorbed)` then falls through to `Some(absorbed)` (`entities.rs` l.240–248), although the absorbed entity no longer exists. The test `merge_chains_resolve_to_the_surviving_entity` asserts that the merge list is empty after the delete, but it does not check `resolve_identity` for the folded ids. The NER case is covered by `producer_ids_resolve_through_folds_and_deletions`, where suppression makes the id resolve to `None`, so the gap is limited to user-created absorbed entities.
*Consequence:* any stored reference to a withdrawn absorbed identity resolves as a live identity. Pharos must not rely on `resolve_identity` returning `None` for withdrawn folds until this is tested. **Status:** reading-based; needs a test in the Phoenix repo (PH-04 or a separate fix decision, which is not Pharos's to make).

**F2 · Two merge paths coexist (structural and registry).**
Registry folds (`merge_entities`) are user actions. Producer `IdentityMergeDecision` values are coordinator-authored (`types.rs` l.25). Both move identity without a shared record. Which one governs a given identity is not stated in the code. *Consequence:* Pharos cannot know from the registry alone whether a merge was decided by a user or by a coordinator. **Status:** open decision O-1.

**F3 · Memory Ascent cannot express merge or withdrawal.**
The BC1 relation kinds are `supersedes`, `depends_on`, `supports` and `contradicts` (`schema.rs`). Immutability triggers forbid delete. Genesis has `MergedInto`, `SameEntity` and `AuthorityTier::Retracted` (`genesis-types/src/lib.rs` l.59–75, 141–147). `MergedInto` is mapped in `genesis-graph/src/csr.rs` (l.310); `Retracted` is not constructed anywhere in the code read. *Consequence:* identity lifecycle beyond creation and supersession is unmodelled in the persistent store. **Status:** open decision O-3.

**F4 · Structural lineage is outgoing-only in the current provider.**
`exercise.rs` l.606 records that a superseding revision is not reached from the revision it supersedes without an incoming index. The First Breath contract (§5) records that the organ does not repair lineage. The brief's requirement for bidirectional accessibility (brief §7) is therefore not met by the existing provider. *Consequence:* reverse identity-to-occurrence queries need a new index or an explicit scan. **Status:** requirement for PH-04.

**F5 · Surface identifiers are not durable identities.**
Chrysalis surface ids are stable only while referenced within one store (decision D-01). Pharos therefore cannot persist them as identity. Durable Pharos surface identity must be `(authority identity, normalised surface, admission policy version)`. This is already in the contract, but it constrains any plan that stores Chrysalis ids.

**F6 · Substrate-local integers are not interchangeable.**
The Genesis type file states this explicitly (`genesis-types/src/lib.rs` l.16–23). Registry ids, resource ids and Kammi node ids must always carry their namespace. *Consequence:* the contract makes `(namespace, id)` the required key.

**F7 · Identity and permission controls for Genesis are authored but not executed.**
`GE03I-IDENTITY-AND-PERMISSION-CONTROLS-V01.json` records eight controls, all `not_run`, with the reason "the CLI control target was not compiled or executed." *Consequence:* the access-policy claim for Genesis rests on authored tests only. **Status:** open evidence gap; Pharos must not claim access control is verified until these run.

**F8 · Alex's exact path has no boundary check and shadows shorter in-scope matches.**
These are recorded divergences H-5 and H-6 in the Dragonfly contract, which reproduces them only in the Alex-compatible profile. They are known historical policies, not new defects, per the owner's direction.

## 8. Known policy limitations (recorded, not defects)

Per the owner's direction, the following are historical design decisions. They enter the semantic change ledger when Pharos changes them, and they are not treated as bugs:

- Honorific and speech-verb handling in the Alex lineage.
- Rome versus New Rome: overlapping candidates are dropped early by Alex arbitration. Pharos may keep both candidates and decide later.
- Scope shadowing (H-5), exact path without boundary checks (H-6), and the 256-byte key limit (H-2).

These were not re-verified in code during PH-00. Items above come from the owner's account and the Dragonfly contract. The honorific and speech-verb behaviour itself was not inspected in this pass.

## 9. What PH-00 did not do

- It did not run any test, build, daemon or Library write.
- It did not verify F1 by execution.
- It did not inspect the Phoenix V3 canonical-binding link to registry ids (open item in §4).
- It did not inspect the Phoenix entity-review catalog's decision outcomes.
- It did not search the Library graph for Memory Ascent identity records. Those would be read through the Kammi worker route and were not queried here.
- It did not verify the notebook entry cited in the owner addendum, and it did not touch the BC1-03 numerical successor decision files that a separate agent left uncommitted.

## 10. Readiness for PH-01

PH-01 (The Living Lexicon) can start on the contract's native API once the owner resolves O-1, O-2 and O-5. F1 should be tested before any Phoenix consumer depends on `resolve_identity` for withdrawn folds.
