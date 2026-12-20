pub const SCHEMA_VERSION: i64 = 1;

pub const CREATE_SCHEMA_SQL: &str = r#"
CREATE TABLE IF NOT EXISTS catalog_meta (
    key TEXT PRIMARY KEY NOT NULL,
    value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS source_roots (
    root_id TEXT PRIMARY KEY NOT NULL,
    root_path TEXT NOT NULL,
    volume_identity TEXT NOT NULL,
    estate TEXT NOT NULL,
    admitted INTEGER NOT NULL CHECK(admitted IN (0, 1)),
    created_unix_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS repositories (
    repository_id TEXT PRIMARY KEY NOT NULL,
    kind TEXT NOT NULL,
    canonical_anchor TEXT NOT NULL,
    display_name TEXT NOT NULL,
    created_unix_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS worktrees (
    worktree_id TEXT PRIMARY KEY NOT NULL,
    repository_id TEXT NOT NULL REFERENCES repositories(repository_id),
    root_id TEXT NOT NULL REFERENCES source_roots(root_id),
    worktree_path TEXT NOT NULL,
    volume_identity TEXT NOT NULL,
    is_linked_worktree INTEGER NOT NULL CHECK(is_linked_worktree IN (0, 1)),
    offline INTEGER NOT NULL DEFAULT 0 CHECK(offline IN (0, 1)),
    last_seen_unix_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS git_refs (
    ref_id TEXT PRIMARY KEY NOT NULL,
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    generation_id INTEGER NOT NULL,
    ref_name TEXT NOT NULL,
    target_oid TEXT NOT NULL,
    is_head INTEGER NOT NULL CHECK(is_head IN (0, 1)),
    detached INTEGER NOT NULL CHECK(detached IN (0, 1))
);
CREATE INDEX IF NOT EXISTS idx_git_refs_wt_gen ON git_refs(worktree_id, generation_id DESC);

CREATE TABLE IF NOT EXISTS generations (
    generation_id INTEGER PRIMARY KEY NOT NULL,
    state TEXT NOT NULL CHECK(state IN ('staging', 'published', 'retired', 'aborted')),
    parent_generation_id INTEGER,
    is_checkpoint INTEGER NOT NULL CHECK(is_checkpoint IN (0, 1)),
    created_unix_ms INTEGER NOT NULL,
    published_unix_ms INTEGER
);

CREATE TABLE IF NOT EXISTS revisions (
    revision_id TEXT PRIMARY KEY NOT NULL,
    repository_id TEXT NOT NULL REFERENCES repositories(repository_id),
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    generation_id INTEGER NOT NULL REFERENCES generations(generation_id),
    branch TEXT,
    detached_head INTEGER NOT NULL CHECK(detached_head IN (0, 1)),
    head_commit TEXT,
    index_digest BLOB,
    working_tree_digest BLOB NOT NULL,
    parent_revision_id TEXT,
    observed_unix_ms INTEGER NOT NULL,
    offline INTEGER NOT NULL DEFAULT 0 CHECK(offline IN (0, 1)),
    changed_bindings INTEGER NOT NULL DEFAULT 0,
    live_count INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_revisions_wt_gen ON revisions(worktree_id, generation_id DESC);

CREATE TABLE IF NOT EXISTS files (
    file_id INTEGER PRIMARY KEY AUTOINCREMENT,
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    first_seen_generation INTEGER NOT NULL,
    current_path TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_files_wt ON files(worktree_id, current_path);

CREATE TABLE IF NOT EXISTS paths (
    path_id INTEGER PRIMARY KEY AUTOINCREMENT,
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    relative_path TEXT NOT NULL,
    UNIQUE(worktree_id, relative_path)
);
CREATE INDEX IF NOT EXISTS idx_paths_lookup ON paths(worktree_id, relative_path);

CREATE TABLE IF NOT EXISTS contents (
    blake3 BLOB PRIMARY KEY NOT NULL,
    sha256 BLOB NOT NULL,
    byte_len INTEGER NOT NULL CHECK(byte_len >= 0),
    storage_kind TEXT NOT NULL CHECK(storage_kind IN ('pack', 'block')),
    pack_id INTEGER NOT NULL,
    offset INTEGER NOT NULL,
    stored_len INTEGER NOT NULL,
    compressed INTEGER NOT NULL CHECK(compressed IN (0, 1)),
    relative_path TEXT NOT NULL,
    created_unix_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS revision_files (
    generation_id INTEGER NOT NULL REFERENCES generations(generation_id),
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    path_id INTEGER NOT NULL REFERENCES paths(path_id),
    file_id INTEGER NOT NULL REFERENCES files(file_id),
    content_blake3 BLOB,
    working_state TEXT NOT NULL,
    op TEXT NOT NULL CHECK(op IN ('upsert', 'delete')),
    PRIMARY KEY(worktree_id, generation_id, path_id)
);
CREATE INDEX IF NOT EXISTS idx_rev_files_point ON revision_files(worktree_id, path_id, generation_id DESC);
CREATE INDEX IF NOT EXISTS idx_rev_files_gen ON revision_files(generation_id, worktree_id);

CREATE TABLE IF NOT EXISTS checkpoint_files (
    checkpoint_gen INTEGER NOT NULL REFERENCES generations(generation_id),
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    path_id INTEGER NOT NULL REFERENCES paths(path_id),
    file_id INTEGER NOT NULL REFERENCES files(file_id),
    content_blake3 BLOB NOT NULL,
    working_state TEXT NOT NULL,
    PRIMARY KEY(worktree_id, checkpoint_gen, path_id)
);
CREATE INDEX IF NOT EXISTS idx_ckpt_point ON checkpoint_files(worktree_id, path_id, checkpoint_gen DESC);

CREATE TABLE IF NOT EXISTS live_files (
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    path_id INTEGER NOT NULL REFERENCES paths(path_id),
    file_id INTEGER NOT NULL REFERENCES files(file_id),
    relative_path TEXT NOT NULL,
    content_blake3 BLOB NOT NULL,
    sha256 BLOB NOT NULL,
    byte_len INTEGER NOT NULL,
    working_state TEXT NOT NULL,
    PRIMARY KEY(worktree_id, path_id)
);
CREATE INDEX IF NOT EXISTS idx_live_files_path ON live_files(worktree_id, relative_path);

CREATE TABLE IF NOT EXISTS file_lineage (
    lineage_id INTEGER PRIMARY KEY AUTOINCREMENT,
    generation_id INTEGER NOT NULL,
    worktree_id TEXT NOT NULL REFERENCES worktrees(worktree_id),
    file_id INTEGER NOT NULL REFERENCES files(file_id),
    kind TEXT NOT NULL CHECK(kind IN ('rename', 'copy', 'ancestry')),
    from_path TEXT NOT NULL,
    to_path TEXT NOT NULL,
    content_blake3 BLOB
);

CREATE TABLE IF NOT EXISTS change_journal (
    seq INTEGER PRIMARY KEY AUTOINCREMENT,
    worktree_id TEXT NOT NULL,
    relative_path TEXT NOT NULL,
    event_kind TEXT NOT NULL,
    observed_unix_ms INTEGER NOT NULL,
    processed_generation INTEGER
);
CREATE INDEX IF NOT EXISTS idx_journal_pending ON change_journal(processed_generation, seq);

CREATE TABLE IF NOT EXISTS access_scopes (
    principal_id TEXT NOT NULL,
    scope_id TEXT NOT NULL,
    tier TEXT NOT NULL,
    permission TEXT NOT NULL CHECK(permission IN ('denied', 'metadata_only', 'read_source', 'read_historical')),
    granted_unix_ms INTEGER NOT NULL,
    revoked_unix_ms INTEGER,
    PRIMARY KEY(principal_id, scope_id)
);

CREATE TABLE IF NOT EXISTS retention_pins (
    pin_id TEXT PRIMARY KEY NOT NULL,
    target_kind TEXT NOT NULL CHECK(target_kind IN ('generation', 'revision', 'content')),
    target_id TEXT NOT NULL,
    reason TEXT NOT NULL,
    created_unix_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS acquisition_receipts (
    receipt_id TEXT PRIMARY KEY NOT NULL,
    generation_id INTEGER NOT NULL,
    worktree_id TEXT NOT NULL,
    mechanism TEXT NOT NULL,
    completeness TEXT NOT NULL,
    files_scanned INTEGER NOT NULL,
    files_changed INTEGER NOT NULL,
    files_deduplicated INTEGER NOT NULL,
    files_excluded INTEGER NOT NULL,
    duration_micros INTEGER NOT NULL,
    detail_json TEXT NOT NULL,
    created_unix_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS downstream_events (
    event_seq INTEGER PRIMARY KEY AUTOINCREMENT,
    generation_id INTEGER NOT NULL,
    worktree_id TEXT,
    event_kind TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    created_unix_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_events_gen ON downstream_events(generation_id, event_seq);

CREATE TABLE IF NOT EXISTS consumer_watermarks (
    consumer_id TEXT PRIMARY KEY NOT NULL,
    last_generation INTEGER NOT NULL,
    last_event_seq INTEGER NOT NULL,
    updated_unix_ms INTEGER NOT NULL
);
"#;
