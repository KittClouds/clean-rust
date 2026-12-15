# ORRÆA Logical Memory Schema (18 Families)

All 18 logical memory families share a unified canonical storage envelope (`RecordEnvelope`, `schema_version = 1`, stored alongside immutable byte payloads in SQLite schema `user_version = 3`) while preserving independent semantics per family in `FamilyData` (`crates/orraea-foundation/src/records.rs`).

## 1. Common Identity & Versioning Contract

- **Resource Identity:** `RecordKey { domain_id, local_id }` (`domain_id::local_id` physical key, `::` forbidden inside components).
- **Revision Identity:** `RecordRef { key, revision_id }`. Every revision binds an immutable `payload_id` (SHA-256 content-addressed bytes) and an immutable `typed_record` row.
- **Content vs Attempt Identity:** Content deduplication in `payload` merges identical byte blobs without collapsing distinct `resource` identities (`attempt-01` and `attempt-02` remain separate resources).
- **Lifecycle:** `Working`, `Proposed`, `Verified`, `Governing`, `Withdrawn`, `Superseded`, `Rejected`.

## 2. The 18 Logical Families

| # | Family (`Family`) | Kinds Enum | Primary Fields & Purpose |
|---|---|---|---|
| 1 | `governance` | `GovernanceKind` (`domain`, `principal`, `scope`, `policy`, `authority`, `grant`) | Domain policy, principal capability descriptors, access rationale |
| 2 | `source` | `SourceKind` (`document`, `session`, `message`, `attachment`, `revision`) | Immutable raw bytes (`media_type`, `source_uri`, `source_digest`, `parent`) preserved regardless of extraction completeness |
| 3 | `identity` | `IdentityKind` (`actor`, `entity`, `alias`, `occurrence`, `binding`) | Canonical label, namespace, aliases, target binding, occurrence ID |
| 4 | `observation` | `ObservationKind` (`witness`, `measurement`, `event`, `episode`) | Empirical witness/measurement/event/episode anchored to `SourceBinding` spans |
| 5 | `epistemic` | `EpistemicKind` (`claim`, `hypothesis`, `conflict`, `uncertainty`, `belief`) | Proposition, polarity, epistemic `layer`, holder, confidence, disclosure ordinal |
| 6 | `evidential` | `EvidenceKind` (`evidence_binding`, `justification`, `dependency`) | Explicit justification/dependency connecting proposition to evidence revision |
| 7 | `temporal` | `TemporalKind` (`valid_interval`, `recorded_time`, `supersession`, `calendar`) | Calendar metadata and temporal coordinate summaries (indexed in `temporal_coordinate`) |
| 8 | `experiential` | `ExperienceKind` (`action`, `tool_invocation`, `outcome`, `feedback`) | Agent/user actions, tool execution parameters, outcomes, feedback links |
| 9 | `functional` | `FunctionalKind` (`capability`, `procedure`, `operation_contract`) | Admitted native capability descriptors (`operation_id`, `implementation_id`, `version`, contracts, `authorization_policy`, `resource_requirements`) |
| 10 | `organizational` | `OrganizationalKind` (`knowledge_view`, `maintained_page`, `collection`) | Maintained views, preference pages, structured collections |
| 11 | `computational` | `ComputationalKind` (`index_generation`, `graph_generation`, `derived_artifact`) | Re-buildable derived outputs (`generation_id`, `producer_id`, `configuration_digest`, `population_revision`, `input_revisions`) |
| 12 | `operational` | `OperationalKind` (`maintenance_job`, `watermark`, `checkpoint`, `receipt`) | Maintenance watermarks, operational checkpoints, execution receipts |
| 13 | `scientific` | `ScientificKind` (`campaign`, `experiment`, `run`, `attempt`, `qualification`, `negative_result`) | Structured research provenance (`canonical_key`, `program_id`, `campaign_id`, manifests, `negative_reason`) |
| 14 | `collaborative` | `CollaborativeKind` (`notebook_entry`, `annotation`, `proposal`, `review`, `obligation`) | Author notes, non-mutating peer annotations, checkpoints, open obligations |
| 15 | `narrative` | `NarrativeKind` (`world`, `branch`, `canon`, `manuscript`, `scene`, `character_perspective`) | Fictional world & branch scoping (`world_id`, `branch_id`, `epistemic_layer`, `holder_id`, `disclosure_chapter`, `alternate_of`) |
| 16 | `spatial` | `SpatialKind` (`place`, `geometry`, `containment`, `route`, `coordinate_system`) | Coordinate systems, WKB/structured geometry bytes, containment, routes |
| 17 | `custodial` | `CustodialKind` (`authorization`, `signature`, `promotion`, `revocation`, `audit_record`) | Custody audit trail, effective validity bounds, revocations |
| 18 | `continuity` | `ContinuityKind` (`chat_capsule`, `persona_profile`, `working_identity`, `continuity_item`, `session_binding`, `checkpoint`, `resume_package`, `handoff`, `capsule_fork`, `capsule_merge`, `retention_policy`) | Addendum 01 Chat Capsules (Lifeboats), project-scoped collaboration state, checkpoints, forks/merges; indexed in `capsule_index` & `capsule_session_binding` |

## 3. Physical Schema Mapping (`user_version = 3`)

- **Core BC1 tables (5):** `commit_log`, `payload`, `resource`, `revision`, `relation`
- **Extended ORRÆA tables (13):** `domain`, `principal`, `membership_event`, `typed_record`, `memory_relation`, `temporal_coordinate`, `source_binding`, `cross_domain_grant_event`, `external_reference`, `authority_history`, `legacy_identity`, `capsule_index`, `capsule_session_binding`
- **Total:** `18` tables, `26` append-only immutability triggers (`BEFORE UPDATE` / `BEFORE DELETE` aborts), `17` indexes, `0` persistent views.

## 4. Migration Contract

- `user_version == 0`: creates BC1 tables + triggers + full v3 extension schema.
- `user_version == 1`: validates exact BC1 5-table set, atomically applies `extension_schema.sql`, upgrades to `user_version = 3`.
- `user_version == 2`: validates exact 16-table v2 set, atomically rebuilds `typed_record` adding `'continuity'` to `family CHECK`, adds `capsule_index` and `capsule_session_binding`, upgrades to `user_version = 3`, re-enables `PRAGMA foreign_keys = ON`.
