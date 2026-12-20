package orraea_memory

import "core:c"
import "core:fmt"
import "core:strings"
import kv "../../kitsune-vault/src"
import ps "../../pharos-substrate/src"

// ── Exact 25-Table ORRÆA v5 Schema + BC0 Locator Columns ──────────────────────

CORE_SCHEMA_V5 :: `
CREATE TABLE IF NOT EXISTS commit_log (
	commit_id TEXT PRIMARY KEY NOT NULL,
	idempotency_key TEXT NOT NULL UNIQUE,
	request_digest BLOB NOT NULL CHECK(length(request_digest) = 32),
	committed_unix_ms INTEGER NOT NULL CHECK(committed_unix_ms >= 0)
);

CREATE TABLE IF NOT EXISTS payload (
	payload_id INTEGER PRIMARY KEY,
	digest_algorithm TEXT NOT NULL CHECK(digest_algorithm = 'sha256'),
	digest BLOB NOT NULL CHECK(length(digest) = 32),
	blake3_root BLOB NOT NULL CHECK(length(blake3_root) = 32),
	byte_length INTEGER NOT NULL CHECK(byte_length >= 0),
	storage_mode INTEGER NOT NULL DEFAULT 0 CHECK(storage_mode IN (0, 1, 2)),
	bc0_pack_id INTEGER NOT NULL DEFAULT 0,
	bc0_offset INTEGER NOT NULL DEFAULT 0,
	bc0_frame_len INTEGER NOT NULL DEFAULT 0,
	bc0_bao_id INTEGER NOT NULL DEFAULT 0,
	bc0_bao_offset INTEGER NOT NULL DEFAULT 0,
	vault_payload_id INTEGER NOT NULL DEFAULT 0,
	bytes BLOB,
	UNIQUE(digest_algorithm, digest),
	CHECK(storage_mode <> 0 OR (bytes IS NOT NULL AND byte_length = length(bytes)))
);

CREATE TABLE IF NOT EXISTS resource (
	resource_id TEXT PRIMARY KEY NOT NULL,
	current_revision_id TEXT NOT NULL,
	FOREIGN KEY(resource_id, current_revision_id)
		REFERENCES revision(resource_id, revision_id)
		DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE IF NOT EXISTS revision (
	revision_id TEXT PRIMARY KEY NOT NULL,
	resource_id TEXT NOT NULL,
	payload_id INTEGER NOT NULL,
	format_id TEXT NOT NULL,
	schema_id TEXT NOT NULL,
	created_commit_id TEXT NOT NULL,
	created_unix_ms INTEGER NOT NULL CHECK(created_unix_ms >= 0),
	UNIQUE(resource_id, revision_id),
	FOREIGN KEY(resource_id) REFERENCES resource(resource_id)
		DEFERRABLE INITIALLY DEFERRED,
	FOREIGN KEY(payload_id) REFERENCES payload(payload_id),
	FOREIGN KEY(created_commit_id) REFERENCES commit_log(commit_id)
);

CREATE TABLE IF NOT EXISTS relation (
	relation_id TEXT PRIMARY KEY NOT NULL,
	relation_kind TEXT NOT NULL CHECK(relation_kind IN ('supersedes','depends_on','supports','contradicts')),
	from_resource_id TEXT NOT NULL,
	from_revision_id TEXT NOT NULL,
	to_resource_id TEXT NOT NULL,
	to_revision_id TEXT NOT NULL,
	created_commit_id TEXT NOT NULL,
	UNIQUE(relation_kind, from_resource_id, from_revision_id,
		   to_resource_id, to_revision_id),
	FOREIGN KEY(from_resource_id, from_revision_id)
		REFERENCES revision(resource_id, revision_id),
	FOREIGN KEY(to_resource_id, to_revision_id)
		REFERENCES revision(resource_id, revision_id),
	FOREIGN KEY(created_commit_id) REFERENCES commit_log(commit_id)
);

CREATE INDEX IF NOT EXISTS revision_by_resource
	ON revision(resource_id, created_unix_ms, revision_id);
CREATE INDEX IF NOT EXISTS relation_from
	ON relation(from_resource_id, from_revision_id, relation_kind, relation_id);
CREATE INDEX IF NOT EXISTS relation_to
	ON relation(to_resource_id, to_revision_id, relation_kind, relation_id);
`

IMMUTABILITY_TRIGGERS_CORE :: `
CREATE TRIGGER IF NOT EXISTS payload_immutable_update
BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
CREATE TRIGGER IF NOT EXISTS payload_immutable_delete
BEFORE DELETE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
CREATE TRIGGER IF NOT EXISTS revision_immutable_update
BEFORE UPDATE ON revision BEGIN SELECT RAISE(ABORT, 'revision is immutable'); END;
CREATE TRIGGER IF NOT EXISTS revision_immutable_delete
BEFORE DELETE ON revision BEGIN SELECT RAISE(ABORT, 'revision is immutable'); END;
CREATE TRIGGER IF NOT EXISTS relation_immutable_update
BEFORE UPDATE ON relation BEGIN SELECT RAISE(ABORT, 'relation is immutable'); END;
CREATE TRIGGER IF NOT EXISTS relation_immutable_delete
BEFORE DELETE ON relation BEGIN SELECT RAISE(ABORT, 'relation is immutable'); END;
CREATE TRIGGER IF NOT EXISTS commit_immutable_update
BEFORE UPDATE ON commit_log BEGIN SELECT RAISE(ABORT, 'commit is immutable'); END;
CREATE TRIGGER IF NOT EXISTS commit_immutable_delete
BEFORE DELETE ON commit_log BEGIN SELECT RAISE(ABORT, 'commit is immutable'); END;
`

EXTENSION_SCHEMA_V5 :: `
CREATE TABLE IF NOT EXISTS domain (
	domain_id TEXT PRIMARY KEY NOT NULL,
	domain_kind TEXT NOT NULL CHECK(domain_kind IN ('scientific_library','scientist_notebook','foxglove','agent_memory','generic')),
	display_name TEXT NOT NULL,
	isolation_mode TEXT NOT NULL CHECK(isolation_mode IN ('shared_database','dedicated_database')),
	policy_version INTEGER NOT NULL CHECK(policy_version > 0),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id)
);
CREATE TABLE IF NOT EXISTS principal (
	principal_id TEXT PRIMARY KEY NOT NULL,
	principal_kind TEXT NOT NULL CHECK(principal_kind IN ('human','agent','service','custodian')),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id)
);
CREATE TABLE IF NOT EXISTS membership_event (
	event_seq INTEGER PRIMARY KEY,
	event_id TEXT NOT NULL UNIQUE,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	role TEXT NOT NULL CHECK(role IN ('owner','custodian','editor','reader','agent')),
	scopes_json TEXT NOT NULL,
	active INTEGER NOT NULL CHECK(active IN (0,1)),
	actor_principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id)
);
CREATE INDEX IF NOT EXISTS membership_latest ON membership_event(domain_id, principal_id, event_seq DESC);
CREATE TABLE IF NOT EXISTS typed_record (
	resource_id TEXT NOT NULL,
	revision_id TEXT NOT NULL,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	local_id TEXT NOT NULL,
	family TEXT NOT NULL CHECK(family IN ('governance','source','identity','observation','epistemic','evidential','temporal','experiential','functional','organizational','computational','operational','scientific','collaborative','narrative','spatial','custodial','continuity')),
	schema_version INTEGER NOT NULL CHECK(schema_version > 0),
	record_kind TEXT NOT NULL,
	lifecycle TEXT NOT NULL CHECK(lifecycle IN ('working','proposed','verified','governing','withdrawn','superseded','rejected')),
	access_tier TEXT NOT NULL CHECK(access_tier IN ('private','domain_shared','sealed')),
	owner_principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	branch_id TEXT,
	title TEXT NOT NULL,
	family_data_json TEXT NOT NULL,
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	PRIMARY KEY(resource_id, revision_id),
	UNIQUE(domain_id, local_id, revision_id),
	FOREIGN KEY(resource_id, revision_id) REFERENCES revision(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS typed_record_scope ON typed_record(domain_id, family, lifecycle, access_tier, branch_id, local_id, revision_id);
CREATE INDEX IF NOT EXISTS typed_record_owner ON typed_record(domain_id, owner_principal_id, access_tier, local_id, revision_id);
CREATE TABLE IF NOT EXISTS memory_relation (
	relation_id TEXT PRIMARY KEY NOT NULL,
	relation_kind TEXT NOT NULL CHECK(length(relation_kind) BETWEEN 1 AND 128),
	from_resource_id TEXT NOT NULL,
	from_revision_id TEXT NOT NULL,
	to_resource_id TEXT NOT NULL,
	to_revision_id TEXT NOT NULL,
	rationale TEXT NOT NULL,
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	UNIQUE(relation_kind, from_resource_id, from_revision_id, to_resource_id, to_revision_id),
	FOREIGN KEY(from_resource_id, from_revision_id) REFERENCES typed_record(resource_id, revision_id),
	FOREIGN KEY(to_resource_id, to_revision_id) REFERENCES typed_record(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS memory_relation_from ON memory_relation(from_resource_id, from_revision_id, relation_kind);
CREATE INDEX IF NOT EXISTS memory_relation_to ON memory_relation(to_resource_id, to_revision_id, relation_kind);
CREATE TABLE IF NOT EXISTS temporal_coordinate (
	coordinate_id TEXT PRIMARY KEY NOT NULL,
	resource_id TEXT NOT NULL,
	revision_id TEXT NOT NULL,
	axis TEXT NOT NULL CHECK(axis IN ('event_valid','observation','recorded','disclosure')),
	calendar_id TEXT NOT NULL,
	precision TEXT NOT NULL CHECK(precision IN ('unknown','year','month','day','second','millisecond','chapter','ordinal','interval','custom')),
	lower_bound INTEGER,
	upper_bound INTEGER,
	value_label TEXT,
	unknown_reason TEXT,
	branch_id TEXT,
	disclosure_ordinal INTEGER,
	FOREIGN KEY(resource_id, revision_id) REFERENCES typed_record(resource_id, revision_id),
	CHECK((precision = 'unknown' AND unknown_reason IS NOT NULL) OR precision <> 'unknown'),
	CHECK(lower_bound IS NULL OR upper_bound IS NULL OR lower_bound <= upper_bound)
);
CREATE INDEX IF NOT EXISTS temporal_lookup ON temporal_coordinate(axis, calendar_id, branch_id, lower_bound, upper_bound);
CREATE INDEX IF NOT EXISTS temporal_record ON temporal_coordinate(resource_id, revision_id, axis);
CREATE TABLE IF NOT EXISTS source_binding (
	binding_id TEXT PRIMARY KEY NOT NULL,
	target_resource_id TEXT NOT NULL,
	target_revision_id TEXT NOT NULL,
	occurrence_id TEXT NOT NULL,
	source_resource_id TEXT NOT NULL,
	source_revision_id TEXT NOT NULL,
	byte_start INTEGER NOT NULL CHECK(byte_start >= 0),
	byte_end INTEGER NOT NULL CHECK(byte_end >= byte_start),
	coordinate_kind TEXT NOT NULL CHECK(coordinate_kind IN ('binary_bytes','utf8_bytes')),
	evidence_role TEXT NOT NULL,
	FOREIGN KEY(target_resource_id, target_revision_id) REFERENCES typed_record(resource_id, revision_id),
	FOREIGN KEY(source_resource_id, source_revision_id) REFERENCES revision(resource_id, revision_id),
	UNIQUE(target_resource_id, target_revision_id, occurrence_id, source_resource_id, source_revision_id, byte_start, byte_end)
);
CREATE INDEX IF NOT EXISTS source_binding_source ON source_binding(source_resource_id, source_revision_id, byte_start, byte_end);
CREATE INDEX IF NOT EXISTS source_binding_target ON source_binding(target_resource_id, target_revision_id, evidence_role);
CREATE TABLE IF NOT EXISTS cross_domain_grant_event (
	event_seq INTEGER PRIMARY KEY,
	grant_id TEXT NOT NULL,
	source_domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	target_domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	permission TEXT NOT NULL CHECK(permission IN ('read_reference','read_content','write_reference')),
	active INTEGER NOT NULL CHECK(active IN (0,1)),
	actor_principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	UNIQUE(grant_id, event_seq)
);
CREATE INDEX IF NOT EXISTS cross_domain_latest ON cross_domain_grant_event(source_domain_id, target_domain_id, principal_id, permission, event_seq DESC);
CREATE TABLE IF NOT EXISTS external_reference (
	event_seq INTEGER PRIMARY KEY,
	reference_id TEXT NOT NULL,
	event_id TEXT NOT NULL UNIQUE,
	from_resource_id TEXT NOT NULL,
	from_revision_id TEXT NOT NULL,
	target_domain_id TEXT NOT NULL,
	target_resource_id TEXT NOT NULL,
	target_revision_id TEXT NOT NULL,
	permission TEXT NOT NULL CHECK(permission IN ('read_reference','read_content','write_reference')),
	authorization_resource_id TEXT NOT NULL,
	authorization_revision_id TEXT NOT NULL,
	authorization_digest TEXT NOT NULL CHECK(length(authorization_digest)=64),
	resolver_id TEXT NOT NULL,
	state TEXT NOT NULL CHECK(state IN ('authorized','unresolved','unavailable','revoked')),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	FOREIGN KEY(from_resource_id, from_revision_id) REFERENCES typed_record(resource_id, revision_id),
	FOREIGN KEY(authorization_resource_id, authorization_revision_id) REFERENCES typed_record(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS external_reference_origin ON external_reference(from_resource_id, from_revision_id, reference_id, event_seq DESC);
CREATE TRIGGER IF NOT EXISTS external_reference_immutable_update BEFORE UPDATE ON external_reference BEGIN SELECT RAISE(ABORT, 'external reference revision is immutable'); END;
CREATE TRIGGER IF NOT EXISTS external_reference_immutable_delete BEFORE DELETE ON external_reference BEGIN SELECT RAISE(ABORT, 'external reference revision is immutable'); END;
CREATE TABLE IF NOT EXISTS authority_history (
	event_id TEXT PRIMARY KEY NOT NULL,
	resource_id TEXT NOT NULL,
	revision_id TEXT NOT NULL,
	prior_state TEXT,
	next_state TEXT NOT NULL,
	actor_principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	evidence_resource_id TEXT,
	evidence_revision_id TEXT,
	rationale TEXT NOT NULL,
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	FOREIGN KEY(resource_id, revision_id) REFERENCES typed_record(resource_id, revision_id),
	FOREIGN KEY(evidence_resource_id, evidence_revision_id) REFERENCES revision(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS authority_history_target ON authority_history(resource_id, revision_id, created_commit_id);
CREATE TABLE IF NOT EXISTS legacy_identity (
	source_system TEXT NOT NULL,
	source_key TEXT NOT NULL,
	resource_id TEXT NOT NULL,
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	mapping_status TEXT NOT NULL CHECK(mapping_status IN ('exact','partial','unsupported')),
	rationale TEXT NOT NULL,
	PRIMARY KEY(source_system, source_key),
	FOREIGN KEY(resource_id) REFERENCES resource(resource_id)
);
CREATE TRIGGER IF NOT EXISTS typed_record_immutable_update BEFORE UPDATE ON typed_record BEGIN SELECT RAISE(ABORT, 'typed record revision is immutable'); END;
CREATE TRIGGER IF NOT EXISTS typed_record_immutable_delete BEFORE DELETE ON typed_record BEGIN SELECT RAISE(ABORT, 'typed record revision is immutable'); END;
CREATE TRIGGER IF NOT EXISTS memory_relation_immutable_update BEFORE UPDATE ON memory_relation BEGIN SELECT RAISE(ABORT, 'memory relation is immutable'); END;
CREATE TRIGGER IF NOT EXISTS memory_relation_immutable_delete BEFORE DELETE ON memory_relation BEGIN SELECT RAISE(ABORT, 'memory relation is immutable'); END;
CREATE TRIGGER IF NOT EXISTS temporal_coordinate_immutable_update BEFORE UPDATE ON temporal_coordinate BEGIN SELECT RAISE(ABORT, 'temporal coordinate is immutable'); END;
CREATE TRIGGER IF NOT EXISTS temporal_coordinate_immutable_delete BEFORE DELETE ON temporal_coordinate BEGIN SELECT RAISE(ABORT, 'temporal coordinate is immutable'); END;
CREATE TRIGGER IF NOT EXISTS source_binding_immutable_update BEFORE UPDATE ON source_binding BEGIN SELECT RAISE(ABORT, 'source binding is immutable'); END;
CREATE TRIGGER IF NOT EXISTS source_binding_immutable_delete BEFORE DELETE ON source_binding BEGIN SELECT RAISE(ABORT, 'source binding is immutable'); END;
CREATE TRIGGER IF NOT EXISTS authority_history_immutable_update BEFORE UPDATE ON authority_history BEGIN SELECT RAISE(ABORT, 'authority history is immutable'); END;
CREATE TRIGGER IF NOT EXISTS authority_history_immutable_delete BEFORE DELETE ON authority_history BEGIN SELECT RAISE(ABORT, 'authority history is immutable'); END;
CREATE TRIGGER IF NOT EXISTS legacy_identity_immutable_update BEFORE UPDATE ON legacy_identity BEGIN SELECT RAISE(ABORT, 'legacy mapping is immutable'); END;
CREATE TRIGGER IF NOT EXISTS legacy_identity_immutable_delete BEFORE DELETE ON legacy_identity BEGIN SELECT RAISE(ABORT, 'legacy mapping is immutable'); END;
CREATE TABLE IF NOT EXISTS capsule_index (
	resource_id TEXT NOT NULL,
	revision_id TEXT NOT NULL,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	project_id TEXT NOT NULL,
	curator_principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	capsule_status TEXT NOT NULL CHECK(capsule_status IN ('active','forked','merged','archived')),
	parent_resource_id TEXT,
	parent_revision_id TEXT,
	item_count INTEGER NOT NULL CHECK(item_count >= 0),
	checkpoint_count INTEGER NOT NULL CHECK(checkpoint_count >= 0),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	PRIMARY KEY(resource_id, revision_id),
	FOREIGN KEY(resource_id, revision_id) REFERENCES typed_record(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS capsule_project_lookup ON capsule_index(domain_id, project_id, capsule_status, resource_id, revision_id);
CREATE TRIGGER IF NOT EXISTS capsule_index_immutable_update BEFORE UPDATE ON capsule_index BEGIN SELECT RAISE(ABORT, 'capsule index is immutable'); END;
CREATE TRIGGER IF NOT EXISTS capsule_index_immutable_delete BEFORE DELETE ON capsule_index BEGIN SELECT RAISE(ABORT, 'capsule index is immutable'); END;
CREATE TABLE IF NOT EXISTS capsule_session_binding (
	binding_row_id TEXT PRIMARY KEY NOT NULL,
	capsule_resource_id TEXT NOT NULL,
	capsule_revision_id TEXT NOT NULL,
	session_id TEXT NOT NULL,
	principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	conversation_label TEXT NOT NULL,
	state TEXT NOT NULL CHECK(state IN ('active','detached','abruptly_terminated')),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	FOREIGN KEY(capsule_resource_id, capsule_revision_id) REFERENCES typed_record(resource_id, revision_id),
	UNIQUE(capsule_resource_id, capsule_revision_id, session_id)
);
CREATE INDEX IF NOT EXISTS capsule_session_lookup ON capsule_session_binding(capsule_resource_id, capsule_revision_id, state);
CREATE TRIGGER IF NOT EXISTS capsule_session_binding_immutable_update BEFORE UPDATE ON capsule_session_binding BEGIN SELECT RAISE(ABORT, 'capsule session binding is immutable'); END;
CREATE TRIGGER IF NOT EXISTS capsule_session_binding_immutable_delete BEFORE DELETE ON capsule_session_binding BEGIN SELECT RAISE(ABORT, 'capsule session binding is immutable'); END;
CREATE TABLE IF NOT EXISTS representation_generation (
	generation_id TEXT PRIMARY KEY NOT NULL,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	producer_id TEXT NOT NULL,
	representation_kind TEXT NOT NULL CHECK(representation_kind IN ('lexical_context','numerical_tq4','structural_region','graph_projection')),
	configuration_digest TEXT NOT NULL,
	model_identity_json TEXT NOT NULL,
	status TEXT NOT NULL CHECK(status IN ('active','stale','retired','failed')),
	source_count INTEGER NOT NULL CHECK(source_count >= 0),
	entry_count INTEGER NOT NULL CHECK(entry_count >= 0),
	byte_size INTEGER NOT NULL CHECK(byte_size >= 0),
	failure_reason TEXT,
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	last_verified_unix_ms INTEGER NOT NULL CHECK(last_verified_unix_ms >= 0)
);
CREATE INDEX IF NOT EXISTS representation_gen_scope ON representation_generation(domain_id, representation_kind, status, generation_id);
CREATE TABLE IF NOT EXISTS contextual_entry (
	entry_id TEXT PRIMARY KEY NOT NULL,
	generation_id TEXT NOT NULL REFERENCES representation_generation(generation_id),
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	resource_id TEXT NOT NULL,
	revision_id TEXT NOT NULL,
	resolution_kind TEXT NOT NULL CHECK(resolution_kind IN ('document','session','episode','chapter_region','paragraph_message','sentence_observation','occurrence','relationship','record')),
	byte_start INTEGER NOT NULL CHECK(byte_start >= 0),
	byte_end INTEGER NOT NULL CHECK(byte_end >= byte_start),
	title TEXT NOT NULL,
	project_id TEXT,
	campaign_id TEXT,
	chapter_or_section TEXT,
	session_id TEXT,
	speaker_id TEXT,
	branch_id TEXT,
	epistemic_layer TEXT,
	holder_id TEXT,
	disclosure_ordinal INTEGER,
	family TEXT NOT NULL,
	lifecycle TEXT NOT NULL,
	access_tier TEXT NOT NULL,
	owner_principal_id TEXT NOT NULL,
	temporal_min INTEGER,
	temporal_max INTEGER,
	entities_json TEXT NOT NULL,
	relationships_json TEXT NOT NULL,
	contextual_keys_text TEXT NOT NULL,
	body_text TEXT NOT NULL,
	content_sha256 TEXT NOT NULL,
	FOREIGN KEY(resource_id, revision_id) REFERENCES typed_record(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS contextual_lookup ON contextual_entry(domain_id, generation_id, resolution_kind, family, access_tier, branch_id);
CREATE INDEX IF NOT EXISTS contextual_source ON contextual_entry(resource_id, revision_id, resolution_kind);
CREATE TABLE IF NOT EXISTS numerical_vector_entry (
	entry_id TEXT PRIMARY KEY NOT NULL,
	generation_id TEXT NOT NULL REFERENCES representation_generation(generation_id),
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	resource_id TEXT NOT NULL,
	revision_id TEXT NOT NULL,
	resolution_kind TEXT NOT NULL,
	byte_start INTEGER NOT NULL CHECK(byte_start >= 0),
	byte_end INTEGER NOT NULL CHECK(byte_end >= byte_start),
	space_id TEXT NOT NULL,
	model_id TEXT NOT NULL,
	role TEXT NOT NULL CHECK(role IN ('document','query')),
	dimension INTEGER NOT NULL CHECK(dimension > 0),
	bits_per_coord INTEGER NOT NULL CHECK(bits_per_coord IN (2, 4, 32)),
	normalized INTEGER NOT NULL CHECK(normalized IN (0, 1)),
	metric TEXT NOT NULL,
	tq4_codes BLOB NOT NULL,
	tq4_scale REAL NOT NULL,
	exact_f32 BLOB,
	FOREIGN KEY(resource_id, revision_id) REFERENCES typed_record(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS numerical_gen_lookup ON numerical_vector_entry(domain_id, generation_id, space_id, dimension);
CREATE TABLE IF NOT EXISTS dependency_edge (
	edge_id TEXT PRIMARY KEY NOT NULL,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	dependent_kind TEXT NOT NULL,
	dependent_resource_id TEXT NOT NULL,
	dependent_revision_id TEXT NOT NULL,
	dep_role TEXT NOT NULL CHECK(dep_role IN ('consumed','cited','retrieved','presented','required','optional','alternative','negative_absence')),
	pin_mode TEXT NOT NULL CHECK(pin_mode IN ('immutable_revision','current_head','scope_population')),
	target_resource_id TEXT,
	target_revision_id TEXT,
	target_domain_scope TEXT,
	target_family TEXT,
	negative_predicate TEXT,
	expected_absence_count INTEGER,
	policy_version INTEGER NOT NULL DEFAULT 1,
	active INTEGER NOT NULL CHECK(active IN (0,1)),
	created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	FOREIGN KEY(dependent_resource_id, dependent_revision_id) REFERENCES typed_record(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS dependency_reverse ON dependency_edge(domain_id, target_resource_id, active);
CREATE INDEX IF NOT EXISTS dependency_neg_scope ON dependency_edge(domain_id, dep_role, target_domain_scope, active);
CREATE INDEX IF NOT EXISTS dependency_forward ON dependency_edge(domain_id, dependent_resource_id, dependent_revision_id, active);
CREATE TABLE IF NOT EXISTS maintained_artifact_state (
	artifact_key TEXT PRIMARY KEY NOT NULL,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	resource_id TEXT NOT NULL,
	revision_id TEXT NOT NULL,
	artifact_kind TEXT NOT NULL,
	maintenance_state TEXT NOT NULL CHECK(maintenance_state IN ('current','stale','revalidation_required','unavailable','withdrawn','historical','invalid')),
	evidential_state TEXT CHECK(evidential_state IS NULL OR evidential_state IN ('supported','refuted','both_supported_and_refuted','unknown')),
	stale_reason TEXT,
	input_digest TEXT NOT NULL,
	access_tier TEXT NOT NULL CHECK(access_tier IN ('private','domain_shared','sealed')),
	owner_principal_id TEXT NOT NULL REFERENCES principal(principal_id),
	branch_id TEXT,
	holder_id TEXT,
	disclosure_ordinal INTEGER,
	updated_unix_ms INTEGER NOT NULL CHECK(updated_unix_ms >= 0),
	commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	FOREIGN KEY(resource_id, revision_id) REFERENCES typed_record(resource_id, revision_id)
);
CREATE INDEX IF NOT EXISTS maintained_state_lookup ON maintained_artifact_state(domain_id, maintenance_state, artifact_kind, access_tier);
CREATE TABLE IF NOT EXISTS maintenance_job (
	job_id TEXT PRIMARY KEY NOT NULL,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	operation_kind TEXT NOT NULL,
	trigger_resource_id TEXT,
	trigger_revision_id TEXT,
	input_bindings_json TEXT NOT NULL,
	scope_json TEXT NOT NULL,
	status TEXT NOT NULL CHECK(status IN ('pending','running','completed','failed','cancelled','uncertain_side_effect')),
	attempt_count INTEGER NOT NULL CHECK(attempt_count >= 0),
	idempotency_key TEXT NOT NULL,
	watermark_unix_ms INTEGER NOT NULL CHECK(watermark_unix_ms >= 0),
	receipt_json TEXT,
	error_detail TEXT,
	created_unix_ms INTEGER NOT NULL CHECK(created_unix_ms >= 0),
	updated_unix_ms INTEGER NOT NULL CHECK(updated_unix_ms >= 0)
);
CREATE INDEX IF NOT EXISTS maintenance_job_scope ON maintenance_job(domain_id, status, created_unix_ms);
CREATE TABLE IF NOT EXISTS functional_execution_receipt (
	execution_id TEXT PRIMARY KEY NOT NULL,
	domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	capability_id TEXT NOT NULL,
	capability_version TEXT NOT NULL,
	implementation_id TEXT NOT NULL,
	input_digest TEXT NOT NULL,
	dependency_digest TEXT NOT NULL,
	reusable INTEGER NOT NULL CHECK(reusable IN (0,1)),
	side_effect_class TEXT NOT NULL CHECK(side_effect_class IN ('pure_read_only','derived_domain_write','external_uncertain')),
	status TEXT NOT NULL CHECK(status IN ('succeeded','reused','failed','denied','unavailable','incompatible','uncertain')),
	output_resource_id TEXT,
	output_revision_id TEXT,
	receipt_json TEXT NOT NULL,
	created_unix_ms INTEGER NOT NULL CHECK(created_unix_ms >= 0)
);
CREATE INDEX IF NOT EXISTS functional_reuse_lookup ON functional_execution_receipt(domain_id, capability_id, capability_version, implementation_id, input_digest, dependency_digest, reusable, status);
`

EXPECTED_TABLES := [25]string{
	"authority_history",
	"capsule_index",
	"capsule_session_binding",
	"commit_log",
	"contextual_entry",
	"cross_domain_grant_event",
	"dependency_edge",
	"domain",
	"external_reference",
	"functional_execution_receipt",
	"legacy_identity",
	"maintained_artifact_state",
	"maintenance_job",
	"membership_event",
	"memory_relation",
	"numerical_vector_entry",
	"payload",
	"principal",
	"relation",
	"representation_generation",
	"resource",
	"revision",
	"source_binding",
	"temporal_coordinate",
	"typed_record",
}

EXPECTED_TRIGGERS := [26]string{
	"authority_history_immutable_delete",
	"authority_history_immutable_update",
	"capsule_index_immutable_delete",
	"capsule_index_immutable_update",
	"capsule_session_binding_immutable_delete",
	"capsule_session_binding_immutable_update",
	"commit_immutable_delete",
	"commit_immutable_update",
	"external_reference_immutable_delete",
	"external_reference_immutable_update",
	"legacy_identity_immutable_delete",
	"legacy_identity_immutable_update",
	"memory_relation_immutable_delete",
	"memory_relation_immutable_update",
	"payload_immutable_delete",
	"payload_immutable_update",
	"relation_immutable_delete",
	"relation_immutable_update",
	"revision_immutable_delete",
	"revision_immutable_update",
	"source_binding_immutable_delete",
	"source_binding_immutable_update",
	"temporal_coordinate_immutable_delete",
	"temporal_coordinate_immutable_update",
	"typed_record_immutable_delete",
	"typed_record_immutable_update",
}

EXPECTED_INDEXES := [27]string{
	"authority_history_target",
	"capsule_project_lookup",
	"capsule_session_lookup",
	"contextual_lookup",
	"contextual_source",
	"cross_domain_latest",
	"dependency_forward",
	"dependency_neg_scope",
	"dependency_reverse",
	"external_reference_origin",
	"functional_reuse_lookup",
	"maintained_state_lookup",
	"maintenance_job_scope",
	"membership_latest",
	"memory_relation_from",
	"memory_relation_to",
	"numerical_gen_lookup",
	"relation_from",
	"relation_to",
	"representation_gen_scope",
	"revision_by_resource",
	"source_binding_source",
	"source_binding_target",
	"temporal_lookup",
	"temporal_record",
	"typed_record_owner",
	"typed_record_scope",
}

// ── Schema Initialization, Validation & Legacy Rust v5 Importer ───────────────

db_query_i64 :: proc(db: ^kv.SQLite3_DB, sql: cstring) -> (i64, bool) {
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != kv.SQLITE_OK {
		return 0, false
	}
	defer kv.sqlite3_finalize(stmt)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return 0, false
	return i64(kv.sqlite3_column_int64(stmt, 0)), true
}

db_query_str :: proc(db: ^kv.SQLite3_DB, sql: cstring, allocator := context.allocator) -> (string, bool) {
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != kv.SQLITE_OK {
		return "", false
	}
	defer kv.sqlite3_finalize(stmt)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return "", false
	return kv.bc1_col_string(stmt, 0, allocator), true
}

schema_names :: proc(db: ^kv.SQLite3_DB, obj_type: string, allocator := context.allocator) -> ([]string, bool) {
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT name FROM sqlite_master WHERE type=?1 AND name NOT LIKE 'sqlite_%' ORDER BY name;"
	if kv.sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != kv.SQLITE_OK {
		return nil, false
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, obj_type)
	out := make([dynamic]string, 0, 32, allocator)
	for {
		rc := kv.sqlite3_step(stmt)
		if rc == kv.SQLITE_DONE do break
		if rc != kv.SQLITE_ROW {
			str_slice_destroy(out[:], allocator)
			return nil, false
		}
		append(&out, kv.bc1_col_string(stmt, 0, allocator))
	}
	return out[:], true
}

configure_sqlite_connection :: proc(db: ^kv.SQLite3_DB, sync_mode: kv.Sync_Mode) -> Memory_Error {
	if kv.bc1_exec_sql(db, "PRAGMA busy_timeout=5000;") != .None do return .Sqlite_Failure
	if kv.bc1_exec_sql(db, "PRAGMA foreign_keys=ON;") != .None do return .Sqlite_Failure
	sync_sql: cstring = "PRAGMA synchronous=FULL;" if sync_mode == .Full else "PRAGMA synchronous=NORMAL;"
	if kv.bc1_exec_sql(db, sync_sql) != .None do return .Sqlite_Failure
	if kv.bc1_exec_sql(db, "PRAGMA cache_size=-32768;") != .None do return .Sqlite_Failure
	if kv.bc1_exec_sql(db, "PRAGMA temp_store=MEMORY;") != .None do return .Sqlite_Failure

	jm, ok_jm := db_query_str(db, "PRAGMA journal_mode=WAL;", context.allocator)
	if !ok_jm do return .Sqlite_Failure
	defer delete(jm)
	if strings.to_lower(jm, context.temp_allocator) != "wal" do return .Invalid_Input

	fk, ok_fk := db_query_i64(db, "PRAGMA foreign_keys;")
	if !ok_fk || fk != 1 do return .Invalid_Input
	return .None
}

// V1's five-table payload table predates the BC0 locator columns consumed by the
// v5 statement cache. Rebuild only that table while foreign keys are disabled by
// the caller; all other v1 records and immutable core tables remain untouched.
migrate_v1_payload_layout :: proc(db: ^kv.SQLite3_DB) -> Memory_Error {
	if kv.bc1_exec_sql(db, "DROP TRIGGER IF EXISTS payload_immutable_update; DROP TRIGGER IF EXISTS payload_immutable_delete;") != .None {
		return .Sqlite_Failure
	}
	create_sql: cstring = `
CREATE TABLE payload_v5_new (
	payload_id INTEGER PRIMARY KEY,
	digest_algorithm TEXT NOT NULL CHECK(digest_algorithm = 'sha256'),
	digest BLOB NOT NULL CHECK(length(digest) = 32),
	blake3_root BLOB NOT NULL CHECK(length(blake3_root) = 32),
	byte_length INTEGER NOT NULL CHECK(byte_length >= 0),
	storage_mode INTEGER NOT NULL DEFAULT 0 CHECK(storage_mode IN (0, 1, 2)),
	bc0_pack_id INTEGER NOT NULL DEFAULT 0,
	bc0_offset INTEGER NOT NULL DEFAULT 0,
	bc0_frame_len INTEGER NOT NULL DEFAULT 0,
	bc0_bao_id INTEGER NOT NULL DEFAULT 0,
	bc0_bao_offset INTEGER NOT NULL DEFAULT 0,
	vault_payload_id INTEGER NOT NULL DEFAULT 0,
	bytes BLOB,
	UNIQUE(digest_algorithm, digest),
	CHECK(storage_mode <> 0 OR (bytes IS NOT NULL AND byte_length = length(bytes)))
);`
	if kv.bc1_exec_sql(db, create_sql) != .None do return .Sqlite_Failure

	select_stmt: ^kv.SQLite3_Stmt = nil
	insert_stmt: ^kv.SQLite3_Stmt = nil
	defer if select_stmt != nil do kv.sqlite3_finalize(select_stmt)
	defer if insert_stmt != nil do kv.sqlite3_finalize(insert_stmt)
	select_sql: cstring = "SELECT payload_id, digest_algorithm, digest, byte_length, bytes FROM payload ORDER BY payload_id;"
	insert_sql: cstring = `INSERT INTO payload_v5_new(payload_id,digest_algorithm,digest,blake3_root,byte_length,storage_mode,bc0_pack_id,bc0_offset,bc0_frame_len,bc0_bao_id,bc0_bao_offset,vault_payload_id,bytes) VALUES(?1,'sha256',?2,?3,?4,0,0,0,0,0,0,0,?5);`
	if kv.sqlite3_prepare_v2(db, select_sql, -1, &select_stmt, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	if kv.sqlite3_prepare_v2(db, insert_sql, -1, &insert_stmt, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	for {
		rc := kv.sqlite3_step(select_stmt)
		if rc == kv.SQLITE_DONE do break
		if rc != kv.SQLITE_ROW do return .Sqlite_Failure
		payload_id := kv.sqlite3_column_int64(select_stmt, 0)
		algorithm := kv.bc1_col_string(select_stmt, 1, context.temp_allocator)
		defer delete(algorithm)
		expected_sha, hash_ok := kv.bc1_col_blob_32(select_stmt, 2)
		byte_length := u64(kv.sqlite3_column_int64(select_stmt, 3))
		raw_n := int(kv.sqlite3_column_bytes(select_stmt, 4))
		raw_ptr := kv.sqlite3_column_blob(select_stmt, 4)
		if algorithm != "sha256" || !hash_ok || raw_n < 0 || u64(raw_n) != byte_length || (raw_n > 0 && raw_ptr == nil) {
			return .Payload_Digest_Collision
		}
		raw := make([]u8, raw_n, context.temp_allocator)
		if raw_n > 0 do copy(raw, ([^]u8)(raw_ptr)[:raw_n])
		if kv.compute_sha256(raw) != expected_sha {
			delete(raw)
			return .Payload_Digest_Collision
		}
		blake3_root := ps.blake3_hash(raw)
		kv.sqlite3_reset(insert_stmt)
		kv.sqlite3_clear_bindings(insert_stmt)
		kv.sqlite3_bind_int64(insert_stmt, 1, payload_id)
		kv.bc1_bind_blob(insert_stmt, 2, expected_sha[:])
		kv.bc1_bind_blob(insert_stmt, 3, blake3_root[:])
		kv.sqlite3_bind_int64(insert_stmt, 4, c.int64_t(byte_length))
		kv.bc1_bind_blob(insert_stmt, 5, raw)
		delete(raw)
		if kv.sqlite3_step(insert_stmt) != kv.SQLITE_DONE do return .Sqlite_Failure
	}
	if kv.bc1_exec_sql(db, "DROP TABLE payload; ALTER TABLE payload_v5_new RENAME TO payload;") != .None do return .Sqlite_Failure
	trigger_sql: cstring = `
CREATE TRIGGER payload_immutable_update BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
CREATE TRIGGER payload_immutable_delete BEFORE DELETE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
`
	if kv.bc1_exec_sql(db, trigger_sql) != .None do return .Sqlite_Failure
	return .None
}

initialize_schema_v5 :: proc(db: ^kv.SQLite3_DB) -> Memory_Error {
	ver, ok_v := db_query_i64(db, "PRAGMA user_version;")
	if !ok_v do return .Sqlite_Failure
	if ver == SCHEMA_VERSION do return .None

	if ver >= 1 && ver <= 4 {
		// Support v1..v4 upgrades cleanly when opening an older ORRAEA SQLite DB
		if ver == 1 {
			if kv.bc1_exec_sql(db, "PRAGMA foreign_keys=OFF;") != .None do return .Sqlite_Failure
			if kv.bc1_exec_sql(db, "BEGIN IMMEDIATE;") != .None {
				_ = kv.bc1_exec_sql(db, "PRAGMA foreign_keys=ON;")
				return .Sqlite_Failure
			}
			if migrate_v1_payload_layout(db) != .None ||
				kv.bc1_exec_sql(db, EXTENSION_SCHEMA_V5) != .None ||
				kv.bc1_exec_sql(db, IMMUTABILITY_TRIGGERS_CORE) != .None ||
				kv.bc1_exec_sql(db, "PRAGMA user_version = 5;") != .None {
				_ = kv.bc1_exec_sql(db, "ROLLBACK;")
				_ = kv.bc1_exec_sql(db, "PRAGMA foreign_keys=ON;")
				return .Sqlite_Failure
			}
			if kv.bc1_exec_sql(db, "COMMIT;") != .None {
				_ = kv.bc1_exec_sql(db, "PRAGMA foreign_keys=ON;")
				return .Sqlite_Failure
			}
			_ = kv.bc1_exec_sql(db, "PRAGMA foreign_keys=ON;")
			return .None
		}
		if ver == 2 {
			_ = kv.bc1_exec_sql(db, "PRAGMA foreign_keys=OFF;")
			if kv.bc1_exec_sql(db, "BEGIN IMMEDIATE;") != .None do return .Sqlite_Failure
			v2_fix: cstring = `
CREATE TABLE typed_record_v3 (
	resource_id TEXT NOT NULL, revision_id TEXT NOT NULL, domain_id TEXT NOT NULL REFERENCES domain(domain_id),
	local_id TEXT NOT NULL,
	family TEXT NOT NULL CHECK(family IN ('governance','source','identity','observation','epistemic','evidential','temporal','experiential','functional','organizational','computational','operational','scientific','collaborative','narrative','spatial','custodial','continuity')),
	schema_version INTEGER NOT NULL CHECK(schema_version > 0), record_kind TEXT NOT NULL,
	lifecycle TEXT NOT NULL CHECK(lifecycle IN ('working','proposed','verified','governing','withdrawn','superseded','rejected')),
	access_tier TEXT NOT NULL CHECK(access_tier IN ('private','domain_shared','sealed')),
	owner_principal_id TEXT NOT NULL REFERENCES principal(principal_id), branch_id TEXT, title TEXT NOT NULL,
	family_data_json TEXT NOT NULL, created_commit_id TEXT NOT NULL REFERENCES commit_log(commit_id),
	PRIMARY KEY(resource_id, revision_id), UNIQUE(domain_id, local_id, revision_id),
	FOREIGN KEY(resource_id, revision_id) REFERENCES revision(resource_id, revision_id)
);
INSERT INTO typed_record_v3 SELECT * FROM typed_record;
DROP TRIGGER IF EXISTS typed_record_immutable_update;
DROP TRIGGER IF EXISTS typed_record_immutable_delete;
DROP TABLE typed_record;
ALTER TABLE typed_record_v3 RENAME TO typed_record;
CREATE INDEX IF NOT EXISTS typed_record_scope ON typed_record(domain_id, family, lifecycle, access_tier, branch_id, local_id, revision_id);
CREATE INDEX IF NOT EXISTS typed_record_owner ON typed_record(domain_id, owner_principal_id, access_tier, local_id, revision_id);
CREATE TRIGGER IF NOT EXISTS typed_record_immutable_update BEFORE UPDATE ON typed_record BEGIN SELECT RAISE(ABORT, 'typed record revision is immutable'); END;
CREATE TRIGGER IF NOT EXISTS typed_record_immutable_delete BEFORE DELETE ON typed_record BEGIN SELECT RAISE(ABORT, 'typed record revision is immutable'); END;
`
			if kv.bc1_exec_sql(db, v2_fix) != .None ||
				kv.bc1_exec_sql(db, EXTENSION_SCHEMA_V5) != .None ||
				kv.bc1_exec_sql(db, "PRAGMA user_version = 5;") != .None {
				_ = kv.bc1_exec_sql(db, "ROLLBACK;")
				_ = kv.bc1_exec_sql(db, "PRAGMA foreign_keys=ON;")
				return .Sqlite_Failure
			}
			_ = kv.bc1_exec_sql(db, "COMMIT;")
			_ = kv.bc1_exec_sql(db, "PRAGMA foreign_keys=ON;")
			return .None
		}
		if kv.bc1_exec_sql(db, "BEGIN IMMEDIATE;") != .None do return .Sqlite_Failure
		if kv.bc1_exec_sql(db, EXTENSION_SCHEMA_V5) != .None ||
			kv.bc1_exec_sql(db, "PRAGMA user_version = 5;") != .None {
			_ = kv.bc1_exec_sql(db, "ROLLBACK;")
			return .Sqlite_Failure
		}
		_ = kv.bc1_exec_sql(db, "COMMIT;")
		return .None
	}
	if ver != 0 do return .Unsupported_Schema_Version

	existing, ok_ex := db_query_i64(db, "SELECT count(*) FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%';")
	if !ok_ex || existing != 0 do return .Invalid_Input

	if kv.bc1_exec_sql(db, "BEGIN IMMEDIATE;") != .None do return .Sqlite_Failure
	if kv.bc1_exec_sql(db, CORE_SCHEMA_V5) != .None ||
		kv.bc1_exec_sql(db, IMMUTABILITY_TRIGGERS_CORE) != .None ||
		kv.bc1_exec_sql(db, EXTENSION_SCHEMA_V5) != .None ||
		kv.bc1_exec_sql(db, "PRAGMA user_version = 5;") != .None {
		_ = kv.bc1_exec_sql(db, "ROLLBACK;")
		return .Sqlite_Failure
	}
	if kv.bc1_exec_sql(db, "COMMIT;") != .None do return .Sqlite_Failure
	return .None
}

validate_schema_v5 :: proc(db: ^kv.SQLite3_DB) -> Memory_Error {
	ver, ok_v := db_query_i64(db, "PRAGMA user_version;")
	if !ok_v || ver != SCHEMA_VERSION do return .Unsupported_Schema_Version

	tables, ok_t := schema_names(db, "table", context.allocator)
	if !ok_t do return .Sqlite_Failure
	defer str_slice_destroy(tables)
	if len(tables) != len(EXPECTED_TABLES) do return .Invalid_Input
	for i in 0 ..< len(EXPECTED_TABLES) {
		if tables[i] != EXPECTED_TABLES[i] do return .Invalid_Input
	}

	triggers, ok_tr := schema_names(db, "trigger", context.allocator)
	if !ok_tr do return .Sqlite_Failure
	defer str_slice_destroy(triggers)
	if len(triggers) != len(EXPECTED_TRIGGERS) do return .Invalid_Input
	for i in 0 ..< len(EXPECTED_TRIGGERS) {
		if triggers[i] != EXPECTED_TRIGGERS[i] do return .Invalid_Input
	}

	indexes, ok_idx := schema_names(db, "index", context.allocator)
	if !ok_idx do return .Sqlite_Failure
	defer str_slice_destroy(indexes)
	if len(indexes) != len(EXPECTED_INDEXES) do return .Invalid_Input
	for i in 0 ..< len(EXPECTED_INDEXES) {
		if indexes[i] != EXPECTED_INDEXES[i] do return .Invalid_Input
	}

	views, ok_vw := schema_names(db, "view", context.allocator)
	if !ok_vw do return .Sqlite_Failure
	defer str_slice_destroy(views)
	if len(views) != 0 do return .Invalid_Input

	return .None
}

// Migrates an existing Rust `orraea-foundation` v5 SQLite database into a `Memory_Store`
// (streaming every `payload.bytes` into `kitsune-vault` BC0 `.kpak` segments with SHA-256 verification
// and copying all 25 tables faithfully with zero BLOB bloat in BC1 SQLite).
import_legacy_sqlite_v5 :: proc(s: ^Memory_Store, legacy_sqlite_path: string) -> (migrated_payloads: int, err: Memory_Error) {
	if s == nil || s.db == nil || s.vault == nil || len(legacy_sqlite_path) == 0 {
		return 0, .Invalid_Input
	}

	cpath := strings.clone_to_cstring(legacy_sqlite_path, context.allocator)
	defer delete(cpath)

	leg_db: ^kv.SQLite3_DB = nil
	if kv.sqlite3_open_v2(cpath, &leg_db, c.int(kv.SQLITE_OPEN_READONLY), nil) != kv.SQLITE_OK || leg_db == nil {
		if leg_db != nil do kv.sqlite3_close_v2(leg_db)
		return 0, .Sqlite_Failure
	}
	defer kv.sqlite3_close_v2(leg_db)

	leg_ver, ok_lv := db_query_i64(leg_db, "PRAGMA user_version;")
	if !ok_lv || leg_ver != SCHEMA_VERSION do return 0, .Unsupported_Schema_Version

	// 1. Stream all legacy payload rows and commit non-empty payloads into kitsune-vault BC0
	Legacy_Pay :: struct {
		payload_id:  i64,
		sha256:      [32]u8,
		blake3_root: [32]u8,
		byte_length: u64,
		mode:        Payload_Storage_Mode,
		inline_bytes: []u8,
		vault_key:   string,
	}
	leg_pays := make([dynamic]Legacy_Pay, 0, 128, context.allocator)
	defer {
		for lp in leg_pays {
			if lp.inline_bytes != nil do delete(lp.inline_bytes)
			delete(lp.vault_key)
		}
		delete(leg_pays)
	}
	vault_inputs := make([dynamic]kv.Commit_Input, 0, 128, context.allocator)
	defer {
		for vi in vault_inputs do delete(vi.bytes)
		delete(vault_inputs)
	}
	vault_pay_idx := make([dynamic]int, 0, 128, context.allocator)
	defer delete(vault_pay_idx)

	{
		stmt: ^kv.SQLite3_Stmt
		sql: cstring = "SELECT payload_id, digest_algorithm, digest, byte_length, bytes FROM payload ORDER BY payload_id ASC;"
		if kv.sqlite3_prepare_v2(leg_db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return 0, .Sqlite_Failure
		defer kv.sqlite3_finalize(stmt)

		for {
			rc := kv.sqlite3_step(stmt)
			if rc == kv.SQLITE_DONE do break
			if rc != kv.SQLITE_ROW do return 0, .Sqlite_Failure

			pid := i64(kv.sqlite3_column_int64(stmt, 0))
			alg := kv.bc1_col_string(stmt, 1, context.allocator)
			alg_ok := (alg == "sha256")
			delete(alg)
			if !alg_ok do return 0, .Typed_Record_Integrity

			exp_dig, ok_d := kv.bc1_col_blob_32(stmt, 2)
			blen := u64(kv.sqlite3_column_int64(stmt, 3))
			raw_n := int(kv.sqlite3_column_bytes(stmt, 4))
			raw_ptr := kv.sqlite3_column_blob(stmt, 4)
			if !ok_d || u64(raw_n) != blen do return 0, .Payload_Digest_Collision

			buf := make([]u8, raw_n, context.allocator)
			if raw_n > 0 && raw_ptr != nil {
				copy(buf, ([^]u8)(raw_ptr)[:raw_n])
			}
			actual_sha := kv.compute_sha256(buf)
			if actual_sha != exp_dig {
				delete(buf)
				return 0, .Payload_Digest_Collision
			}
			b3 := ps.blake3_hash(buf)

			use_bc0 := (blen > s.cfg.inline_threshold_bytes) && (blen > 0)
			if use_bc0 {
				vkey := fmt.aprintf("legacy-import::payload-%d", pid, allocator = context.allocator)
				append(&vault_inputs, kv.Commit_Input{
					resource_key = vkey,
					vault_id     = "orraea-import",
					kind         = "legacy_payload",
					title        = vkey,
					bytes        = buf,
					digest_alg   = .Sha256,
				})
				append(&vault_pay_idx, len(leg_pays))
				append(&leg_pays, Legacy_Pay{
					payload_id  = pid,
					sha256      = actual_sha,
					blake3_root = b3,
					byte_length = blen,
					mode        = .BC0_FastCDC if blen > s.cfg.cdc_threshold_bytes else .BC0_Raw,
					vault_key   = vkey,
				})
			} else {
				append(&leg_pays, Legacy_Pay{
					payload_id   = pid,
					sha256       = actual_sha,
					blake3_root  = b3,
					byte_length  = blen,
					mode         = .Inline,
					inline_bytes = buf,
				})
			}
		}
	}

	vault_locators := make([]kv.Payload_Locator, len(leg_pays), context.allocator)
	defer delete(vault_locators)
	vault_pids := make([]i64, len(leg_pays), context.allocator)
	defer delete(vault_pids)

	if len(vault_inputs) > 0 {
		vrec, verr := kv.vault_commit(s.vault, vault_inputs[:], nil, nil, "legacy-importer", "import-legacy-v5", "Rust SQLite v5 migration")
		if verr != .None do return 0, .Vault_Failure
		defer kv.commit_receipt_destroy(&vrec)

		for k in 0 ..< len(vault_inputs) {
			lp_idx := vault_pay_idx[k]
			vpid := vrec.payload_ids[k]
			loc, found, lerr := kv.vault_lookup_payload_by_id(s.vault, vpid)
			if lerr != .None || !found do return 0, .Vault_Failure
			vault_locators[lp_idx] = loc
			vault_pids[lp_idx] = vpid
		}
	}

	// 2. Copy all 25 tables transactionally via ATTACH DATABASE into s.db
	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return 0, .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok {
		_ = kv.bc1_exec_sql(s.db, "ROLLBACK;")
	}

	// Insert payloads with exact payload_id + BC0 locators
	{
		ins: ^kv.SQLite3_Stmt
		sql: cstring = `
INSERT INTO payload (
	payload_id, digest_algorithm, digest, blake3_root, byte_length,
	storage_mode, bc0_pack_id, bc0_offset, bc0_frame_len,
	bc0_bao_id, bc0_bao_offset, vault_payload_id, bytes
) VALUES (?1, 'sha256', ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12);
`
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return 0, .Sqlite_Failure
		defer kv.sqlite3_finalize(ins)

		for lp, idx in leg_pays {
			kv.sqlite3_reset(ins)
			kv.sqlite3_clear_bindings(ins)
			dig := lp.sha256
			b3 := lp.blake3_root
			loc := vault_locators[idx]
			kv.sqlite3_bind_int64(ins, 1, c.int64_t(lp.payload_id))
			kv.bc1_bind_blob(ins, 2, dig[:])
			kv.bc1_bind_blob(ins, 3, b3[:])
			kv.sqlite3_bind_int64(ins, 4, c.int64_t(lp.byte_length))
			kv.sqlite3_bind_int(ins, 5, c.int(lp.mode))
			kv.sqlite3_bind_int64(ins, 6, c.int64_t(loc.pack_id))
			kv.sqlite3_bind_int64(ins, 7, c.int64_t(loc.pack_offset))
			kv.sqlite3_bind_int64(ins, 8, c.int64_t(loc.frame_length))
			kv.sqlite3_bind_int64(ins, 9, c.int64_t(loc.bao_id))
			kv.sqlite3_bind_int64(ins, 10, c.int64_t(loc.bao_offset))
			kv.sqlite3_bind_int64(ins, 11, c.int64_t(vault_pids[idx]))
			if lp.mode == .Inline {
				kv.bc1_bind_blob(ins, 12, lp.inline_bytes)
			} else {
				kv.sqlite3_bind_null(ins, 12)
			}
			if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return 0, .Sqlite_Failure
		}
	}

	// Copy remaining 24 tables in strict FK dependency order using SQLite statements on leg_db -> s.db
	if kv.bc1_exec_sql(s.db, "PRAGMA defer_foreign_keys = ON;") != .None do return 0, .Sqlite_Failure
	copy_tables := [24]string{
		"commit_log", "resource", "revision", "relation",
		"domain", "principal", "membership_event", "typed_record",
		"memory_relation", "temporal_coordinate", "source_binding",
		"cross_domain_grant_event", "external_reference", "authority_history",
		"legacy_identity", "capsule_index", "capsule_session_binding",
		"representation_generation", "contextual_entry", "numerical_vector_entry",
		"dependency_edge", "maintained_artifact_state", "maintenance_job",
		"functional_execution_receipt",
	}
	for tname in copy_tables {
		if c_err := copy_table_rows(leg_db, s.db, tname); c_err != .None {
			return 0, c_err
		}
	}

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None do return 0, .Sqlite_Failure
	tx_ok = true
	_ = rev_adj_hydrate(s)
	return len(leg_pays), .None
}

@(private)
copy_table_rows :: proc(src_db: ^kv.SQLite3_DB, dst_db: ^kv.SQLite3_DB, table_name: string) -> Memory_Error {
	sel_sql := fmt.aprintf("SELECT * FROM %s;", table_name, allocator = context.allocator)
	defer delete(sel_sql)
	csel := strings.clone_to_cstring(sel_sql, context.allocator)
	defer delete(csel)

	sel: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(src_db, csel, -1, &sel, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(sel)

	// Column count from statement using first step or sqlite3_column_count isn't bound; check sqlite3 PRAGMA table_info!
	col_names := make([dynamic]string, 0, 24, context.allocator)
	defer str_slice_destroy(col_names[:])
	{
		ps_sql := fmt.aprintf("PRAGMA table_info(%s);", table_name, allocator = context.allocator)
		defer delete(ps_sql)
		cps := strings.clone_to_cstring(ps_sql, context.allocator)
		defer delete(cps)
		pst: ^kv.SQLite3_Stmt
		if kv.sqlite3_prepare_v2(src_db, cps, -1, &pst, nil) != kv.SQLITE_OK do return .Sqlite_Failure
		defer kv.sqlite3_finalize(pst)
		for kv.sqlite3_step(pst) == kv.SQLITE_ROW {
			append(&col_names, kv.bc1_col_string(pst, 1, context.allocator))
		}
	}
	ncols := len(col_names)
	if ncols == 0 do return .None

	ib := strings.builder_make(0, 256, context.allocator)
	defer strings.builder_destroy(&ib)
	fmt.sbprintf(&ib, "INSERT INTO %s (", table_name)
	for cn, i in col_names {
		if i > 0 do strings.write_byte(&ib, ',')
		strings.write_string(&ib, cn)
	}
	strings.write_string(&ib, ") VALUES (")
	for i in 0 ..< ncols {
		if i > 0 do strings.write_byte(&ib, ',')
		fmt.sbprintf(&ib, "?%d", i + 1)
	}
	strings.write_string(&ib, ");")
	cins := strings.clone_to_cstring(strings.to_string(ib), context.allocator)
	defer delete(cins)

	ins: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(dst_db, cins, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)

	SQLITE_INTEGER :: 1
	SQLITE_FLOAT   :: 2
	SQLITE_TEXT    :: 3
	SQLITE_BLOB    :: 4
	SQLITE_NULL    :: 5

	for {
		rc := kv.sqlite3_step(sel)
		if rc == kv.SQLITE_DONE do break
		if rc != kv.SQLITE_ROW do return .Sqlite_Failure

		kv.sqlite3_reset(ins)
		kv.sqlite3_clear_bindings(ins)
		for col in 0 ..< ncols {
			ct := kv.sqlite3_column_type(sel, c.int(col))
			idx := c.int(col + 1)
			switch ct {
			case SQLITE_NULL:
				kv.sqlite3_bind_null(ins, idx)
			case SQLITE_INTEGER:
				kv.sqlite3_bind_int64(ins, idx, kv.sqlite3_column_int64(sel, c.int(col)))
			case SQLITE_FLOAT:
				kv.sqlite3_bind_double(ins, idx, kv.sqlite3_column_double(sel, c.int(col)))
			case SQLITE_TEXT:
				n := kv.sqlite3_column_bytes(sel, c.int(col))
				ptr := kv.sqlite3_column_text(sel, c.int(col))
				kv.sqlite3_bind_text(ins, idx, ptr, n, kv.SQLITE_TRANSIENT)
			case SQLITE_BLOB:
				n := kv.sqlite3_column_bytes(sel, c.int(col))
				ptr := kv.sqlite3_column_blob(sel, c.int(col))
				kv.sqlite3_bind_blob(ins, idx, ptr, n, kv.SQLITE_TRANSIENT)
			}
		}
		if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure
	}
	return .None
}
