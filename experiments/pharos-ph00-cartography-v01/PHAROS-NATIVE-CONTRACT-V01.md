# PHAROS-NATIVE-CONTRACT-V01

**Phase:** PH-00 · **Status:** frozen as v01 for the PH-00 phase. AI-only engineering review. Owner decisions O-1 to O-6 (section 11) are not taken here. No authority, promotion or production use is granted.
**Basis:** `PH00-CARTOGRAPHY-OF-IDENTITY-V01.md` (authorities, schemas, storage, consumers, findings F1–F8) and the source inventory in `PH00-SOURCE-INVENTORY-V01.json`.

## 1. Position

Pharos is a **derived lexical organ** inside Memory Ascent. It maintains lexical representations (surfaces, phrases, anchors and structural vocabulary) that are bound to identities owned by authoritative registries. It recognises, discriminates and reports. It does not decide identity.

> Pharos maintains derived lexical representations. It never becomes a second source of identity truth.

Phoenix is one consumer of Pharos. It is not the boundary of Pharos.

## 2. Authorities Pharos reads and never writes

Identity operations belong to the authorities below, as mapped in the cartography (§3). Pharos has no operation that creates, merges, withdraws or supersedes an identity in any of them.

| Operation | Owner today | Pharos treatment |
|---|---|---|
| Create entity identity | Phoenix registry (A): `create_entity`, NER publication | Read only |
| Mutate identity metadata | Phoenix registry (A): `update_entity` | Consume as a change event |
| Merge identities | Phoenix registry (A): `merge_entities` (user); coordinator decisions (D) | Read only; record which path governed; see O-1 |
| Withdraw identity | Phoenix registry (A): `delete_entity` (user) | Read only; must treat as withdrawal, see I-5 and F1 |
| Supersede revision | Memory Ascent store (B): CAS update plus `supersedes` relation; Phoenix memory (C): ledger | Read only |
| Access policy | Memory Ascent (B): `SourcePermissionGate`; Phoenix: vault policy | Consult; never bypass |
| Research record | Kammi Library (R) | Out of scope for identity |

## 3. Identity keys

Every Pharos result carries these keys. None is optional.

| Key | Composition | Rule |
|---|---|---|
| **Authority identity** | `(namespace, id)`. Phoenix registry: `(namespace label, u64)`, where the label is fixed in PH-01 (proposed: `phoenix.registry.entity/v1`). Memory Ascent: `RevisionRef { resource_id, revision_id }` | Never a bare integer across namespaces (F6). |
| **Source binding** | `(source resource id, revision id, byte interval [start, end), content hash)` | The only cross-organ join key. Ordinals never cross generations. |
| **Surface identity (durable)** | `(authority identity, normalised surface, admission policy version)` | Store-allocated surface ids are not durable (Chrysalis D-01). |
| **Generation identity** | Content digest of the inventory, its normalisation policy and its admission rules | Never wall-clock time (Alex H-4). |
| **Snapshot pin** | Registry revision or resource revision, plus the generation digest | Every output is pinned. |
| **Activation identity** | Process-local | Never stored as evidence. |

Scope eligibility and access permission are separate predicates. Neither is part of identity.

## 4. Lexical representation

Pharos keeps five keyspaces. They have different meanings, so equal bytes in two keyspaces are not interchangeable.

| Keyspace | Contents |
|---|---|
| Surface | Literal labels and aliases, normalised for matching |
| Phrase | Normalised identity phrases after stop-word removal |
| Anchor | Selective entry points for approximate acquisition |
| Structural vocabulary | Prepared token and predicate identities |
| Association | Entity reference, scope, lexical role and revision for each surface |

Admission follows the Alex rule as the reference: a surface is admitted only when its phrase key is non-empty and at most four tokens (Alex §1). The Pharos envelope adds a 256-byte key limit (Chrysalis §2), and every refusal is reported, not dropped (I-6).

When two surfaces share a normalised key, the lowest source rank wins: canonical, then alias, then auto-alias (Alex §1).

## 5. Recognition and resolution

Each stage is separate, and each stage's outcome is recorded:

1. **Acquisition.** Every overlapping exact candidate is returned, up to a declared candidate budget per source.
2. **Eligibility.** Scope is evaluated field by field: an entry value of `None` matches any request, and `Some(v)` requires an equal request value (Alex §6). Eligibility is recorded; it does not delete the candidate.
3. **Authority arbitration.** Source rank and lexical authority are applied. A candidate that loses here is recorded as lost to a stronger authority.
4. **Overlap selection.** The policy is explicit and versioned. Leftmost-longest is the default, and it reproduces Alex. Other policies are separate profiles.
5. **Result states.** Each candidate ends in exactly one of: `selected`, `overlapped_by_selected`, `excluded_by_scope`, `lost_to_authority`, `ambiguous`, or `not_recognised`.

The Alex-compatible profile is a **reference instrument**. It is not the Pharos contract. Every deliberate difference from Alex is recorded in the semantic change ledger, with previous behaviour, new behaviour, motivation, evidence and consequences.

The richer candidate path must stay resource-bounded. An overlapping population with no declared bound is not an acceptable output.

## 6. Mutation contract

Pharos consumes authority changes as events that name the authority revision they came from. It applies them as follows:

| Change class | Pharos response |
|---|---|
| Display metadata only | No recognition rebuild |
| New explicit alias | Recognition inventory changes; new occurrences may appear in previously scanned sources |
| Alias removal | Recognition inventory changes; prior occurrences become stale |
| Scope modification | Eligibility changes; no recognition rebuild |
| Merge | Canonical resolution changes; surfaces move to the kept identity; the absorbed identity is withdrawn from the current inventory |
| Withdrawal | Surfaces are removed from the next inventory; prior occurrences are marked stale; the id must resolve to withdrawn, not live (I-5) |
| Physical reconstruction | No logical change; the generation digest is unchanged |
| Normalisation policy revision | New profile version; compatibility is recorded |

New aliases can create occurrences in sources that were already scanned. Until PH-04 implements a sound discovery mechanism, Pharos must report the affected population as **stale**, not as complete.

## 7. Storage contract

- **Pharos persists derived state only.** Inventories, generations and occurrence views are rebuildable from authority snapshots plus a policy version. Pharos is never the only copy of identity state.
- **Artifacts are immutable and digest-named.** They are verified on open. Paths are not trusted (I-9).
- **Memory Ascent publication** goes through the BC1 changeset: CAS heads, an idempotency key bound to the request digest, and an exact-replay receipt.
- **Envelope.** Pharos adopts the smallest bound of its consumers unless the owner raises it (O-2):
  - 256-byte surface keys (Chrysalis), not the 512-byte registry surface limit;
  - 64 aliases per entity (registry);
  - 200,000 live keys per store (Chrysalis);
  - 4,096 keys per bulk batch (Chrysalis);
  - 128 KiB payload per operation and 64 ranges (BC1 gateway).

## 8. Consumer requirements

These are requirements on Pharos's output, not designs for Pharos's internals.

- **C1 · Phoenix application lexicon.** Exact matches by label, alias and kind. Deterministic spans. Identity ids that honour folds and deletions, subject to F1. Used by speaker attribution, entity highlights, continuity, atlas, entity tags, appearances, bible, plot threads, graph view and scene publication.
- **C2 · Phoenix entity producer.** Receives candidate mention spans of the shape of `RegistryNameMentionInput`. Receives no identity decisions from Pharos. Candidates stay proposals.
- **C3 · Phoenix V3 memory.** Pharos candidates enter as proposed evidence with exact source bindings. They never enter as decisions. Decisions go only through the ledger.
- **C4 · Memory Ascent organs.** GENESIS lexical acquisition and First Breath numerical acquisition join on source revision and byte interval. Lineage traversal uses registered relations only.
- **C5 · Registered identity seeds.** Pharos may supply seeds to identity-guided traversal only for relations that are registered in an authority. Recognition alone never creates a registered association.
- **C6 · Kammi Library.** Records runs, receipts and artifact metadata only. No identity lookup.
- **C7 · Dragonfly reference.** The Alex-compatible profile reproduces DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01 §5–8 exactly, as a reference instrument.

## 9. Invariants

- **I-1** Pharos never creates, merges, withdraws or supersedes an authority identity.
- **I-2** Recognition never creates a registered association. A candidate is evidence.
- **I-3** Equal bytes never merge identities. Two sources with identical text keep independent identities (Confluence §2).
- **I-4** Every result carries an authority identity, a source revision and a byte interval. No cross-generation ordinal is ever used for comparison.
- **I-5** Withdrawn identities must resolve as withdrawn, never as live. A merge target that is later withdrawn must not leave its absorbed ids resolving to themselves. This is the F1 requirement, and it is not met by the current registry until tested.
- **I-6** Every refusal, drop and loss is recorded with a reason. Nothing is silently dropped.
- **I-7** Output order is deterministic: increasing source start, then stable identity order.
- **I-8** Scope eligibility and access permission are separate. A denied access returns an explicit refusal, never an empty success.
- **I-9** Persisted Pharos artifacts are verified by digest on open. Paths and file names are not trusted.
- **I-10** Retention is metadata-only unless an experiment's explicit retention rule allows more (AGENTS rule 5).
- **I-11** Stale output is reported as stale. Pharos never presents a result as current when its pinned snapshot has moved.

## 10. Native API (frozen names and semantics)

No implementation exists yet. The names and semantics below are frozen for PH-01 and PH-02. They are native Rust operations; no transport is part of V01.

| Operation | Semantics |
|---|---|
| `snapshot(authority_ref) -> Snapshot` | Reads an authority at a pinned revision. Read-only. |
| `build_inventory(snapshot, profile) -> Generation` | Builds an inventory with a content digest. Refusals are reported. |
| `apply_change(generation, change) -> Generation` | Applies one change of the classes in §6. Deltas are preferred over rebuild where the class allows it. |
| `acquire(generation, text, scope, budget) -> Candidates` | Exact acquisition with all overlaps up to the budget. Reports budget exhaustion. |
| `resolve(candidates, profile, scope) -> Resolution` | Applies §5 and records each stage's outcome. |
| `occurrences(identity, source_set) -> Views` | Reverse direction (identity to occurrence). Derived and bounded. Persistence is O-6. |
| `verify(generation) -> IntegrityReport` | Checks digests, keys, pins and bindings. |

Pharos writes only its own artifacts. No operation targets the Phoenix registry, the Memory Ascent store, the decision ledger or the Library.

Transport (MCP or gateway) is deferred. It is added only if a consumer requirement in §8 demands it.

## 11. Historical inheritance

| Inheritance | Treatment |
|---|---|
| Established capabilities (registry-owned recognition, labels and explicit aliases, phrase lookup, whole-word eligibility on the cue path, leftmost-longest, ambiguity reporting) | Preserve and verify |
| Historical implementation decisions (normalisation, scope shadowing H-5, exact path without boundary check H-6, FNV pattern id H-7, honorific and speech-verb handling, Rome versus New Rome early arbitration) | Reconsider when justified, and record each change |
| Phoenix-specific application contracts (`RegistryEdit`, `phoenix-alex` `Entry` shape, V2 page layout) | Support through adapters, never as foundational requirements |

These historical behaviours are recorded as known policy limitations, not defects. They are not reopened in PH-00.

## 12. Non-goals

- No new Double Wing campaign. No reimplementation of Thompson or Levenshtein.
- No replacement of Discovery Virus or GENESIS.
- No Phoenix Reader repairs, no TTS qualification.
- No obligation to preserve arbitrary historical application contracts.
- No exhaustive benchmark matrices. The 15-minute timed ceiling applies to focused performance checks.
- No persistent identity-to-occurrence index in V01 unless a consumer requires it (O-6).

## 13. Owner decisions (not taken by agents)

- **O-1 · Canonical merge path.** Registry folds (A) and coordinator decisions (D) both move identity. Which governs, and does Pharos record both? (F2)
- **O-2 · Envelope.** Adopt the 256-byte surface key (Chrysalis) or the 512-byte registry limit? Is 64 aliases the cap?
- **O-3 · Lifecycle in the store.** Should Memory Ascent gain `merged_into` and a withdrawal representation, or does lifecycle stay with the Phoenix registry? (F3)
- **O-4 · F1 fix.** The registry fold-after-delete gap is in the Phoenix repository, outside this lab. Who owns the fix and the test? Pharos must not work around it silently. (F1)
- **O-5 · Which Memory Ascent.** Does "Memory Ascent" in the brief mean the `experiments/memory-ascent-*` lineage (the reading used here), the Phoenix V3 memory crates, or both?
- **O-6 · Occurrence views.** Persist the reverse index, or derive it per request? (F4)

## 14. Freeze and evidence

- Cited sources and their SHA-256 hashes are in `PH00-SOURCE-INVENTORY-V01.json`.
- The cartography is `PH00-CARTOGRAPHY-OF-IDENTITY-V01.md`. Its hash is recorded in the inventory.
- The hash of this contract is recorded in the inventory. Any later edit requires a new version (V02), not an in-place change.
- Nothing in this record is committed, pushed or registered in the Library by PH-00 itself. Registration is a separate step.
