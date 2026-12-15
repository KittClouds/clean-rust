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
