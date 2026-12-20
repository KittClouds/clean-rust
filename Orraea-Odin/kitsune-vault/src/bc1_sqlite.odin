package kitsune_vault

import "core:c"
import "core:fmt"
import "core:mem"
import "core:strings"
import ps "../../pharos-substrate/src"

bc1_bind_text :: proc(stmt: ^SQLite3_Stmt, idx: c.int, s: string) -> c.int {
	if len(s) == 0 {
		return sqlite3_bind_text(stmt, idx, "", 0, SQLITE_STATIC)
	}
	return sqlite3_bind_text(stmt, idx, cstring(raw_data(s)), c.int(len(s)), SQLITE_TRANSIENT)
}

bc1_bind_blob :: proc(stmt: ^SQLite3_Stmt, idx: c.int, b: []u8) -> c.int {
	if len(b) == 0 {
		dummy: u8 = 0
		return sqlite3_bind_blob(stmt, idx, &dummy, 0, SQLITE_TRANSIENT)
	}
	return sqlite3_bind_blob(stmt, idx, raw_data(b), c.int(len(b)), SQLITE_TRANSIENT)
}

bc1_col_blob_32 :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> ([32]u8, bool) {
	out: [32]u8
	n := sqlite3_column_bytes(stmt, col)
	ptr := sqlite3_column_blob(stmt, col)
	if n != 32 || ptr == nil do return out, false
	mem.copy(&out[0], ptr, 32)
	return out, true
}

bc1_col_string :: proc(stmt: ^SQLite3_Stmt, col: c.int, allocator := context.allocator) -> string {
	n := sqlite3_column_bytes(stmt, col)
	if n <= 0 do return strings.clone("", allocator)
	ptr := sqlite3_column_text(stmt, col)
	if ptr == nil do return strings.clone("", allocator)
	bytes := ([^]u8)(ptr)[:int(n)]
	return strings.clone(string(bytes), allocator)
}

bc1_exec_sql :: proc(db: ^SQLite3_DB, sql: cstring) -> Vault_Error {
	errmsg: cstring = nil
	rc := sqlite3_exec(db, sql, nil, nil, &errmsg)
	if errmsg != nil {
		sqlite3_free(rawptr(errmsg))
	}
	if rc != SQLITE_OK {
		return .Sqlite_Exec_Failed
	}
	return .None
}

bc1_open_and_init :: proc(db_path: string, sync_mode: Sync_Mode) -> (^SQLite3_DB, Vault_State, Vault_Error) {
	cpath := strings.clone_to_cstring(db_path, context.allocator)
	defer delete(cpath)

	db: ^SQLite3_DB = nil
	flags := c.int(SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)
	rc := sqlite3_open_v2(cpath, &db, flags, nil)
	if rc != SQLITE_OK || db == nil {
		if db != nil do sqlite3_close_v2(db)
		return nil, {}, .Sqlite_Open_Failed
	}

	if err := bc1_exec_sql(db, "PRAGMA journal_mode=WAL;"); err != .None {
		sqlite3_close_v2(db)
		return nil, {}, err
	}
	sync_sql: cstring = "PRAGMA synchronous=FULL;" if sync_mode == .Full else "PRAGMA synchronous=NORMAL;"
	if err := bc1_exec_sql(db, sync_sql); err != .None {
		sqlite3_close_v2(db)
		return nil, {}, err
	}
	if err := bc1_exec_sql(db, "PRAGMA foreign_keys=ON;"); err != .None {
		sqlite3_close_v2(db)
		return nil, {}, err
	}
	if err := bc1_exec_sql(db, "PRAGMA busy_timeout=5000;"); err != .None {
		sqlite3_close_v2(db)
		return nil, {}, err
	}

	schema_sql: cstring = `
CREATE TABLE IF NOT EXISTS vault_state (
	id               INTEGER PRIMARY KEY CHECK (id = 1),
	active_pack_id   INTEGER NOT NULL,
	hwm_offset       INTEGER NOT NULL,
	vault_epoch      INTEGER NOT NULL,
	latest_commit_id INTEGER NOT NULL,
	active_bao_id    INTEGER NOT NULL,
	bao_hwm_offset   INTEGER NOT NULL,
	next_commit_seq  INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS commit_log (
	commit_id        INTEGER PRIMARY KEY AUTOINCREMENT,
	vault_epoch      INTEGER NOT NULL,
	commit_seq       INTEGER NOT NULL UNIQUE,
	parent_commit_id INTEGER NOT NULL,
	actor            TEXT NOT NULL,
	operation_id     TEXT NOT NULL,
	created_ns       INTEGER NOT NULL,
	summary          TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS payload_locator (
	payload_id   INTEGER PRIMARY KEY AUTOINCREMENT,
	digest_alg   TEXT NOT NULL CHECK (digest_alg IN ('blake3', 'sha256')),
	digest       BLOB NOT NULL,
	blake3_root  BLOB NOT NULL,
	byte_length  INTEGER NOT NULL,
	storage_kind INTEGER NOT NULL CHECK (storage_kind IN (0, 1)),
	pack_id      INTEGER NOT NULL,
	pack_offset  INTEGER NOT NULL,
	frame_length INTEGER NOT NULL,
	bao_id       INTEGER NOT NULL,
	bao_offset   INTEGER NOT NULL,
	UNIQUE(digest_alg, digest)
);

CREATE TABLE IF NOT EXISTS resource (
	resource_id         INTEGER PRIMARY KEY AUTOINCREMENT,
	vault_id            TEXT NOT NULL,
	kind                TEXT NOT NULL,
	resource_key        TEXT NOT NULL UNIQUE,
	title               TEXT NOT NULL,
	current_revision_id INTEGER,
	acl_mask            INTEGER NOT NULL DEFAULT 0,
	temporal_start      INTEGER NOT NULL DEFAULT 0,
	temporal_end        INTEGER NOT NULL DEFAULT 0,
	epistemic_state     TEXT NOT NULL DEFAULT 'proposed',
	is_deleted          INTEGER NOT NULL DEFAULT 0,
	created_commit_id   INTEGER NOT NULL REFERENCES commit_log(commit_id),
	updated_commit_id   INTEGER NOT NULL REFERENCES commit_log(commit_id),
	FOREIGN KEY (current_revision_id) REFERENCES revision(revision_id) DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE IF NOT EXISTS revision (
	revision_id        INTEGER PRIMARY KEY AUTOINCREMENT,
	resource_id        INTEGER NOT NULL,
	parent_revision_id INTEGER,
	commit_id          INTEGER NOT NULL REFERENCES commit_log(commit_id),
	payload_id         INTEGER NOT NULL REFERENCES payload_locator(payload_id),
	byte_length        INTEGER NOT NULL,
	is_withdrawn       INTEGER NOT NULL DEFAULT 0,
	is_utf8_text       INTEGER NOT NULL DEFAULT 1,
	valid_from_ns      INTEGER NOT NULL DEFAULT 0,
	valid_to_ns        INTEGER NOT NULL DEFAULT 0,
	epistemic_status   TEXT NOT NULL DEFAULT 'proposed',
	acl_mask           INTEGER NOT NULL DEFAULT 0,
	metadata_json      TEXT NOT NULL DEFAULT '{}',
	FOREIGN KEY (resource_id) REFERENCES resource(resource_id) DEFERRABLE INITIALLY DEFERRED,
	FOREIGN KEY (parent_revision_id) REFERENCES revision(revision_id) DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE IF NOT EXISTS relation (
	relation_id     INTEGER PRIMARY KEY AUTOINCREMENT,
	src_resource_id INTEGER NOT NULL,
	dst_resource_id INTEGER NOT NULL,
	relation_kind   TEXT NOT NULL,
	src_revision_id INTEGER,
	dst_revision_id INTEGER,
	commit_id       INTEGER NOT NULL REFERENCES commit_log(commit_id),
	weight          REAL NOT NULL DEFAULT 1.0,
	acl_mask        INTEGER NOT NULL DEFAULT 0,
	temporal_start  INTEGER NOT NULL DEFAULT 0,
	temporal_end    INTEGER NOT NULL DEFAULT 0,
	epistemic_state TEXT NOT NULL DEFAULT 'proposed',
	metadata_json   TEXT NOT NULL DEFAULT '{}',
	FOREIGN KEY (src_resource_id) REFERENCES resource(resource_id) DEFERRABLE INITIALLY DEFERRED,
	FOREIGN KEY (dst_resource_id) REFERENCES resource(resource_id) DEFERRABLE INITIALLY DEFERRED,
	FOREIGN KEY (src_revision_id) REFERENCES revision(revision_id) DEFERRABLE INITIALLY DEFERRED,
	FOREIGN KEY (dst_revision_id) REFERENCES revision(revision_id) DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE IF NOT EXISTS dependency_edge_record (
	edge_id       INTEGER PRIMARY KEY AUTOINCREMENT,
	src_kind      TEXT NOT NULL,
	src_id        TEXT NOT NULL,
	dst_kind      TEXT NOT NULL,
	dst_id        TEXT NOT NULL,
	edge_kind     TEXT NOT NULL,
	commit_id     INTEGER NOT NULL REFERENCES commit_log(commit_id),
	metadata_json TEXT NOT NULL DEFAULT '{}'
);

CREATE TABLE IF NOT EXISTS maintenance_state (
	key               TEXT PRIMARY KEY,
	value_text        TEXT NOT NULL DEFAULT '',
	value_int         INTEGER NOT NULL DEFAULT 0,
	updated_commit_id INTEGER NOT NULL,
	updated_ns        INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS foxglove_manuscript_meta (
	resource_id     INTEGER PRIMARY KEY REFERENCES resource(resource_id) ON DELETE CASCADE,
	vault_id        TEXT NOT NULL,
	series_id       TEXT NOT NULL DEFAULT '',
	book_id         TEXT NOT NULL DEFAULT '',
	chapter_id      TEXT NOT NULL DEFAULT '',
	variant_id      TEXT NOT NULL DEFAULT 'main',
	reading_order   REAL NOT NULL DEFAULT 0.0,
	acl_mask        INTEGER NOT NULL DEFAULT 0,
	temporal_start  INTEGER NOT NULL DEFAULT 0,
	temporal_end    INTEGER NOT NULL DEFAULT 0,
	epistemic_state TEXT NOT NULL DEFAULT 'proposed'
);

CREATE TABLE IF NOT EXISTS library_record_meta (
	resource_id      INTEGER PRIMARY KEY REFERENCES resource(resource_id) ON DELETE CASCADE,
	record_key       TEXT NOT NULL,
	authority_status TEXT NOT NULL DEFAULT 'proposed',
	retention_class  TEXT NOT NULL DEFAULT 'metadata_only',
	review_kind      TEXT NOT NULL DEFAULT 'ai_exploratory',
	acl_mask         INTEGER NOT NULL DEFAULT 0,
	temporal_start   INTEGER NOT NULL DEFAULT 0,
	temporal_end     INTEGER NOT NULL DEFAULT 0,
	epistemic_state  TEXT NOT NULL DEFAULT 'proposed'
);

CREATE TABLE IF NOT EXISTS notebook_entry_meta (
	resource_id     INTEGER PRIMARY KEY REFERENCES resource(resource_id) ON DELETE CASCADE,
	local_id        TEXT NOT NULL,
	note_type       TEXT NOT NULL DEFAULT 'observation',
	access_tier     TEXT NOT NULL DEFAULT 'domain_shared',
	acl_mask        INTEGER NOT NULL DEFAULT 0,
	temporal_start  INTEGER NOT NULL DEFAULT 0,
	temporal_end    INTEGER NOT NULL DEFAULT 0,
	epistemic_state TEXT NOT NULL DEFAULT 'proposed'
);

CREATE INDEX IF NOT EXISTS idx_revision_resource ON revision(resource_id);
CREATE INDEX IF NOT EXISTS idx_relation_src ON relation(src_resource_id);
CREATE INDEX IF NOT EXISTS idx_relation_dst ON relation(dst_resource_id);
CREATE INDEX IF NOT EXISTS idx_dep_src ON dependency_edge_record(src_kind, src_id);
CREATE INDEX IF NOT EXISTS idx_resource_vault ON resource(vault_id, kind);
`

	if err := bc1_exec_sql(db, schema_sql); err != .None {
		sqlite3_close_v2(db)
		return nil, {}, err
	}

	// Ensure 1-row vault_state exists
	init_state_sql: cstring = `
INSERT OR IGNORE INTO vault_state (
	id, active_pack_id, hwm_offset, vault_epoch, latest_commit_id,
	active_bao_id, bao_hwm_offset, next_commit_seq
) VALUES (1, 1, 0, 1, 0, 1, 0, 1);
`
	if err := bc1_exec_sql(db, init_state_sql); err != .None {
		sqlite3_close_v2(db)
		return nil, {}, err
	}

	state, st_err := bc1_read_vault_state(db)
	if st_err != .None {
		sqlite3_close_v2(db)
		return nil, {}, st_err
	}

	return db, state, .None
}

bc1_read_vault_state :: proc(db: ^SQLite3_DB) -> (Vault_State, Vault_Error) {
	stmt: ^SQLite3_Stmt
	sql: cstring = "SELECT active_pack_id, hwm_offset, vault_epoch, latest_commit_id, active_bao_id, bao_hwm_offset, next_commit_seq FROM vault_state WHERE id = 1;"
	if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
		return {}, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	if sqlite3_step(stmt) != SQLITE_ROW {
		return {}, .Not_Found
	}

	return Vault_State{
		active_pack_id   = u32(sqlite3_column_int64(stmt, 0)),
		hwm_offset       = u64(sqlite3_column_int64(stmt, 1)),
		vault_epoch      = i64(sqlite3_column_int64(stmt, 2)),
		latest_commit_id = i64(sqlite3_column_int64(stmt, 3)),
		active_bao_id    = u32(sqlite3_column_int64(stmt, 4)),
		bao_hwm_offset   = u64(sqlite3_column_int64(stmt, 5)),
		next_commit_seq  = u64(sqlite3_column_int64(stmt, 6)),
	}, .None
}

bc1_lookup_payload_locator :: proc(
	db: ^SQLite3_DB,
	alg: Digest_Alg,
	digest: [32]u8,
) -> (Payload_Locator, bool, Vault_Error) {
	stmt: ^SQLite3_Stmt
	sql: cstring = `
SELECT payload_id, digest_alg, digest, blake3_root, byte_length, storage_kind,
       pack_id, pack_offset, frame_length, bao_id, bao_offset
FROM payload_locator
WHERE digest_alg = ?1 AND digest = ?2
LIMIT 1;
`
	if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
		return {}, false, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	dig := digest
	bc1_bind_text(stmt, 1, digest_alg_to_str(alg))
	bc1_bind_blob(stmt, 2, dig[:])

	rc := sqlite3_step(stmt)
	if rc == SQLITE_DONE do return {}, false, .None
	if rc != SQLITE_ROW do return {}, false, .Sqlite_Step_Failed

	loc: Payload_Locator
	loc.payload_id = i64(sqlite3_column_int64(stmt, 0))
	loc.digest_alg = alg
	d_blob, ok_d := bc1_col_blob_32(stmt, 2)
	b3_blob, ok_b3 := bc1_col_blob_32(stmt, 3)
	if !ok_d || !ok_b3 do return {}, false, .Sqlite_Step_Failed
	loc.digest = d_blob
	loc.blake3_root = b3_blob
	loc.byte_length = u64(sqlite3_column_int64(stmt, 4))
	loc.storage_kind = Storage_Kind(sqlite3_column_int(stmt, 5))
	loc.pack_id = u32(sqlite3_column_int64(stmt, 6))
	loc.pack_offset = u64(sqlite3_column_int64(stmt, 7))
	loc.frame_length = u64(sqlite3_column_int64(stmt, 8))
	loc.bao_id = u32(sqlite3_column_int64(stmt, 9))
	loc.bao_offset = u64(sqlite3_column_int64(stmt, 10))
	return loc, true, .None
}

bc1_insert_payload_locator :: proc(db: ^SQLite3_DB, loc: Payload_Locator) -> (i64, Vault_Error) {
	stmt: ^SQLite3_Stmt
	sql: cstring = `
INSERT INTO payload_locator (
	digest_alg, digest, blake3_root, byte_length, storage_kind,
	pack_id, pack_offset, frame_length, bao_id, bao_offset
) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10);
`
	if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
		return 0, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	dig := loc.digest
	b3 := loc.blake3_root
	bc1_bind_text(stmt, 1, digest_alg_to_str(loc.digest_alg))
	bc1_bind_blob(stmt, 2, dig[:])
	bc1_bind_blob(stmt, 3, b3[:])
	sqlite3_bind_int64(stmt, 4, c.int64_t(loc.byte_length))
	sqlite3_bind_int(stmt, 5, c.int(loc.storage_kind))
	sqlite3_bind_int64(stmt, 6, c.int64_t(loc.pack_id))
	sqlite3_bind_int64(stmt, 7, c.int64_t(loc.pack_offset))
	sqlite3_bind_int64(stmt, 8, c.int64_t(loc.frame_length))
	sqlite3_bind_int64(stmt, 9, c.int64_t(loc.bao_id))
	sqlite3_bind_int64(stmt, 10, c.int64_t(loc.bao_offset))

	if sqlite3_step(stmt) != SQLITE_DONE {
		return 0, .Sqlite_Constraint_Failed
	}
	return i64(sqlite3_last_insert_rowid(db)), .None
}

bc1_lookup_resource_by_key :: proc(db: ^SQLite3_DB, resource_key: string) -> (i64, i64, bool, Vault_Error) {
	stmt: ^SQLite3_Stmt
	sql: cstring = "SELECT resource_id, COALESCE(current_revision_id, 0) FROM resource WHERE resource_key = ?1 LIMIT 1;"
	if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
		return 0, 0, false, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	bc1_bind_text(stmt, 1, resource_key)
	rc := sqlite3_step(stmt)
	if rc == SQLITE_DONE do return 0, 0, false, .None
	if rc != SQLITE_ROW do return 0, 0, false, .Sqlite_Step_Failed

	return i64(sqlite3_column_int64(stmt, 0)), i64(sqlite3_column_int64(stmt, 1)), true, .None
}

Revision_Read_Meta :: struct {
	revision_id:    i64,
	resource_id:    i64,
	is_current:     bool,
	is_withdrawn:   bool,
	is_utf8_text:   bool,
	byte_length:    u64,
	locator:        Payload_Locator,
}

bc1_lookup_revision_meta :: proc(db: ^SQLite3_DB, rev_id: i64) -> (Revision_Read_Meta, ps.Resolve_Status) {
	stmt: ^SQLite3_Stmt
	sql: cstring = `
SELECT rev.revision_id, rev.resource_id,
       CASE WHEN res.current_revision_id = rev.revision_id AND res.is_deleted = 0 THEN 1 ELSE 0 END AS is_curr,
       rev.is_withdrawn, rev.is_utf8_text,
       pl.payload_id, pl.digest_alg, pl.digest, pl.blake3_root, pl.byte_length,
       pl.storage_kind, pl.pack_id, pl.pack_offset, pl.frame_length, pl.bao_id, pl.bao_offset
FROM revision rev
JOIN resource res ON res.resource_id = rev.resource_id
JOIN payload_locator pl ON pl.payload_id = rev.payload_id
WHERE rev.revision_id = ?1
LIMIT 1;
`
	if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
		return {}, .Unbound
	}
	defer sqlite3_finalize(stmt)

	sqlite3_bind_int64(stmt, 1, c.int64_t(rev_id))
	rc := sqlite3_step(stmt)
	if rc != SQLITE_ROW {
		return {}, .Unbound
	}

	// Compare SQLite's current-row text in place. This lookup feeds bounded
	// exact rerank reads and should not allocate a temporary string per vector.
	alg_text := sqlite3_column_text(stmt, 6)
	alg: Digest_Alg
	if alg_text == "blake3" {
		alg = .Blake3
	} else if alg_text == "sha256" {
		alg = .Sha256
	} else {
		return {}, .Unbound
	}

	d_blob, ok_d := bc1_col_blob_32(stmt, 7)
	b3_blob, ok_b3 := bc1_col_blob_32(stmt, 8)
	if !ok_d || !ok_b3 do return {}, .Unbound

	meta := Revision_Read_Meta{
		revision_id  = i64(sqlite3_column_int64(stmt, 0)),
		resource_id  = i64(sqlite3_column_int64(stmt, 1)),
		is_current   = sqlite3_column_int(stmt, 2) != 0,
		is_withdrawn = sqlite3_column_int(stmt, 3) != 0,
		is_utf8_text = sqlite3_column_int(stmt, 4) != 0,
		byte_length  = u64(sqlite3_column_int64(stmt, 9)),
		locator = Payload_Locator{
			payload_id   = i64(sqlite3_column_int64(stmt, 5)),
			digest_alg   = alg,
			digest       = d_blob,
			blake3_root  = b3_blob,
			byte_length  = u64(sqlite3_column_int64(stmt, 9)),
			storage_kind = Storage_Kind(sqlite3_column_int(stmt, 10)),
			pack_id      = u32(sqlite3_column_int64(stmt, 11)),
			pack_offset  = u64(sqlite3_column_int64(stmt, 12)),
			frame_length = u64(sqlite3_column_int64(stmt, 13)),
			bao_id       = u32(sqlite3_column_int64(stmt, 14)),
			bao_offset   = u64(sqlite3_column_int64(stmt, 15)),
		},
	}
	return meta, .Ok
}

bc1_count_rows :: proc(db: ^SQLite3_DB, table_name: string) -> (i64, Vault_Error) {
	sql := fmt.aprintf("SELECT COUNT(*) FROM %s;", table_name, allocator = context.allocator)
	defer delete(sql)
	csql := strings.clone_to_cstring(sql, context.allocator)
	defer delete(csql)

	stmt: ^SQLite3_Stmt
	if sqlite3_prepare_v2(db, csql, -1, &stmt, nil) != SQLITE_OK {
		return 0, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	if sqlite3_step(stmt) != SQLITE_ROW do return 0, .Sqlite_Step_Failed
	return i64(sqlite3_column_int64(stmt, 0)), .None
}
