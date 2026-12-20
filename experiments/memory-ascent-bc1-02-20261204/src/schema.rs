pub const SCHEMA_VERSION: i64 = 1;

pub const CREATE_SCHEMA: &str = r#"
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
    byte_length INTEGER NOT NULL CHECK(byte_length >= 0),
    bytes BLOB NOT NULL,
    UNIQUE(digest_algorithm, digest),
    CHECK(byte_length = length(bytes))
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
"#;

pub const IMMUTABILITY_TRIGGERS: &str = r#"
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
"#;
