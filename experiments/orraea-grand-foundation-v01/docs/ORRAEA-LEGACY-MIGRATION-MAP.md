# ORRÆA Legacy Migration & Mapping Contracts

This document maps existing storage contracts from frozen **ORRÆA I (`70a79eba`)**, **Kammi V3 (`kammi-v3`)**, **Scientist Notebook (`kammi-notebook-store`)**, and **Foxglove** into the ORRÆA Block I v3 schema (`orraea-foundation`).  
Live production application databases were **NOT** modified, migrated, or retired during Block I; mappings apply strictly through controlled exports and representative fixtures pending a separate owner-authorized cutover.

## 1. Frozen ORRÆA I (`memory-ascent-bc1-01` / `bc1-03`)

| Source Table / Construct | ORRÆA Block I Target | Mapping Fidelity & Rules |
|---|---|---|
| `commit_log`, `payload`, `resource`, `revision`, `relation` (`user_version = 1`) | Preserved verbatim (`bedrock_schema.rs`, `store.rs`) | **Exact.** `Database::open` migrates `v1 -> v3` additively via `EXTENSION_SCHEMA` inside a single `BEGIN IMMEDIATE` transaction without altering existing rows. |
| ORRAEA v2 (`user_version = 2`) | Migrated cleanly (`v2 -> v3`) | **Exact.** Rebuilds `typed_record` adding `'continuity'` to `family CHECK`, adds `capsule_index` and `capsule_session_binding`, preserves all rows and FK integrity. |
| Registry entries & Reality `LivingGraphGeneration` | `Family::Identity`, `Family::Computational`, `Family::Observation`, `source_binding` | **Exact provenance binding.** Derived computational generations reference input revisions without promoting derived hypotheses into `Governing` authority. |

## 2. Kammi V3 Library (`program-infrastructure/kammi-v3`)

| Kammi V3 Table / Struct | ORRÆA Target | Mapping Fidelity & Lossy/Unsupported Notes |
|---|---|---|
| `KammiNode` (`Namespace::Research`, `Agent`) | `typed_record` + `Family::Scientific` / `Epistemic` / `Operational` + `legacy_identity` | **Exact key preservation.** Original `research:*` / `agent:*` key recorded immutably in `legacy_identity(source_system='kammi_v3', source_key, resource_id, mapping_status='exact')`. |
| `evidence_sha256` & `source_uri` | `Family::Source`, `payload.digest`, `source_binding` | **Exact.** Missing local files or unverified hashes record `mapping_status='partial'` cleanly rather than fabricating digests or promoting authority. |
| `UpsertNodeInput` pain signals (`graph_record_pain`) | `Family::Scientific` (`NegativeResult`) or `Family::Epistemic` (`Conflict`) + `MemoryRelationInput` (`pain_for`) | **Exact.** Preserves lesson, tags, and target bindings. |
| `AuthorityStatus` (`Proposed`/`Verified`/`Governing`) | `Lifecycle` + `authority_history` | **No fabricated custody.** Legacy `Proposed` nodes stay `Proposed`; `Verified`/`Governing` records are never promoted without imported custodian receipt evidence (`mapping_status='partial'` if receipt absent). |
| `Namespace::Custody` | `DomainKind::ScientificLibrary` / `Family::Custodial` + `AccessTier::Sealed` | Only imported under explicit owner cutover with verified custodian signatures. |

## 3. Scientist Notebook (`kammi-notebook-store`)

| Legacy Table | ORRÆA Target | Mapping Fidelity & Rules |
|---|---|---|
| `notebook_entries` & `notebook_revisions` | `DomainKind::ScientistNotebook` + `Family::Collaborative` (`NotebookEntry`) + immutable `revision` | **Exact.** `head_revision` history imports in strict chronological revision order with original `author_id` as `owner_principal_id`. |
| `notebook_annotations` | Separate `CollaborativeKind::Annotation` resource + `MemoryRelationInput` (`annotates`) | **Non-mutating preserved.** Original note revisions remain untouched. |
| `notebook_links` & `notebook_feedback` | `memory_relation` & `Family::Experiential` (`Feedback`) | **Exact.** |
| `notebook_revocations` | Latest `access_tier = 'private'` / `Lifecycle::Withdrawn` | **Immediate historical & current block** via `authorize_read_for_key`. |
| `temporal_events` | `Family::Temporal` + `temporal_coordinate` | Preserves `calendar_system`, `date_precision`, `branch_id`, and explicit `unknown_reason`. |

## 4. Foxglove (`kammi-notebook-store` Foxglove tables)

| Legacy Table | ORRÆA Target | Mapping Fidelity & Rules |
|---|---|---|
| `epistemic_assertions` | `DomainKind::Foxglove` (`IsolationMode::DedicatedDatabase`) + `Family::Narrative` / `Epistemic` | **Exact isolation.** Preserves `epistemic_layer`, `knowledge_holder_ref`, `branch_id`, and `disclosed_to_reader_chapter`. |
| `foxglove_entity_profiles` & `foxglove_assets` | `Family::Identity` / `Family::Source` | Preserves aliases, chapter bounds, approval metadata (`AccessTier::Sealed` for protected world secrets). |
| `foxglove_spatial_nodes` | `Family::Spatial` | Preserves coordinate system, hierarchy (`parent_place`), precision, chapter window. |
| `foxglove_mythography` | `Family::Source` / `Narrative` (`external_source` layer) | Keeps external sources isolated from in-world canon. |
| `connecting_gallery_links` | `external_reference` or `CrossDomainGrantChange` + `memory_relation` | Requires explicit active custodian authorization receipt; ungranted links import as `ExternalReferenceState::Unresolved` or `Revoked` (`never implicitly granted`). |

## 5. Unsupported / Lossy Boundaries Recorded Explicitly

- Legacy SQLite FTS5 shadow indexes (`notebook_fts`, `mythography_fts`, `lab_messages_fts`) are rebuildable derived search structures and are NOT treated as canonical state.
- Any legacy row missing `author_id`, `content_sha256`, or custodian signature imports as `Lifecycle::Working` / `Proposed` with `legacy_identity.mapping_status = 'partial'` — custody is never synthesized.
