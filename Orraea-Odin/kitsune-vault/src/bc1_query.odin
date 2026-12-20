package kitsune_vault

import "core:c"
import "core:sync"

Committed_Revision_Record :: struct {
	commit_id:       i64,
	vault_epoch:     i64,
	commit_seq:      u64,
	resource_id:     i64,
	revision_id:     i64,
	parent_rev_id:   i64,
	payload_id:      i64,
	byte_length:     u64,
	is_current:      bool,
	is_withdrawn:    bool,
	is_utf8_text:    bool,
	acl_mask:        u64,
	vault_id:        string,
	kind:            string,
	resource_key:    string,
	title:           string,
	epistemic_state: string,
	metadata_json:   string,
	locator:         Payload_Locator,
}

committed_revision_records_destroy :: proc(recs: []Committed_Revision_Record, allocator := context.allocator) {
	if recs == nil do return
	for r in recs {
		delete(r.vault_id, allocator)
		delete(r.kind, allocator)
		delete(r.resource_key, allocator)
		delete(r.title, allocator)
		delete(r.epistemic_state, allocator)
		delete(r.metadata_json, allocator)
	}
	delete(recs, allocator)
}

@(private)
bc1_row_to_committed_rev :: proc(stmt: ^SQLite3_Stmt, allocator := context.allocator) -> (Committed_Revision_Record, bool) {
	alg_str := bc1_col_string(stmt, 17, context.allocator)
	defer delete(alg_str)
	alg, alg_ok := digest_alg_from_str(alg_str)
	if !alg_ok do return {}, false

	d_blob, ok_d := bc1_col_blob_32(stmt, 18)
	b3_blob, ok_b3 := bc1_col_blob_32(stmt, 19)
	if !ok_d || !ok_b3 do return {}, false

	rec := Committed_Revision_Record{
		commit_id       = i64(sqlite3_column_int64(stmt, 0)),
		vault_epoch     = i64(sqlite3_column_int64(stmt, 1)),
		commit_seq      = u64(sqlite3_column_int64(stmt, 2)),
		resource_id     = i64(sqlite3_column_int64(stmt, 3)),
		revision_id     = i64(sqlite3_column_int64(stmt, 4)),
		parent_rev_id   = i64(sqlite3_column_int64(stmt, 5)),
		payload_id      = i64(sqlite3_column_int64(stmt, 6)),
		byte_length     = u64(sqlite3_column_int64(stmt, 7)),
		is_current      = sqlite3_column_int(stmt, 8) != 0,
		is_withdrawn    = sqlite3_column_int(stmt, 9) != 0,
		is_utf8_text    = sqlite3_column_int(stmt, 10) != 0,
		acl_mask        = u64(sqlite3_column_int64(stmt, 11)),
		vault_id        = bc1_col_string(stmt, 12, allocator),
		kind            = bc1_col_string(stmt, 13, allocator),
		resource_key    = bc1_col_string(stmt, 14, allocator),
		title           = bc1_col_string(stmt, 15, allocator),
		epistemic_state = bc1_col_string(stmt, 16, allocator),
		metadata_json   = bc1_col_string(stmt, 26, allocator),
		locator = Payload_Locator{
			payload_id   = i64(sqlite3_column_int64(stmt, 6)),
			digest_alg   = alg,
			digest       = d_blob,
			blake3_root  = b3_blob,
			byte_length  = u64(sqlite3_column_int64(stmt, 20)),
			storage_kind = Storage_Kind(sqlite3_column_int(stmt, 21)),
			pack_id      = u32(sqlite3_column_int64(stmt, 22)),
			pack_offset  = u64(sqlite3_column_int64(stmt, 23)),
			frame_length = u64(sqlite3_column_int64(stmt, 24)),
			bao_id       = u32(sqlite3_column_int64(stmt, 25)),
			bao_offset   = u64(sqlite3_column_int64(stmt, 27)),
		},
	}
	return rec, true
}

// Lists all committed revisions with rev.commit_id > since_commit_id in deterministic commit order.
// When current_only is true, filters to revisions that are currently active (res.current_revision_id = rev.revision_id).
vault_list_revisions_since :: proc(
	v: ^Vault,
	since_commit_id: i64,
	current_only: bool = false,
	allocator := context.allocator,
) -> ([]Committed_Revision_Record, Vault_Error) {
	if v == nil || v.db == nil do return nil, .Invalid_Argument
	sync.rw_mutex_shared_guard(&v.rw_lock)

	sql_all: cstring = `
SELECT rev.commit_id, cl.vault_epoch, cl.commit_seq, res.resource_id, rev.revision_id,
       COALESCE(rev.parent_revision_id, 0), rev.payload_id, rev.byte_length,
       CASE WHEN res.current_revision_id = rev.revision_id AND res.is_deleted = 0 THEN 1 ELSE 0 END AS is_curr,
       rev.is_withdrawn, rev.is_utf8_text, rev.acl_mask,
       res.vault_id, res.kind, res.resource_key, res.title, rev.epistemic_status,
       pl.digest_alg, pl.digest, pl.blake3_root, pl.byte_length, pl.storage_kind,
       pl.pack_id, pl.pack_offset, pl.frame_length, pl.bao_id,
       CASE WHEN rev.metadata_json != '{}' THEN rev.metadata_json
            ELSE COALESCE((SELECT r2.metadata_json FROM revision r2
                           WHERE r2.resource_id = res.resource_id AND r2.metadata_json != '{}'
                             AND r2.revision_id <= rev.revision_id
                           ORDER BY r2.revision_id DESC LIMIT 1), rev.metadata_json) END,
       pl.bao_offset
FROM revision rev
JOIN resource res ON res.resource_id = rev.resource_id
JOIN commit_log cl ON cl.commit_id = rev.commit_id
JOIN payload_locator pl ON pl.payload_id = rev.payload_id
WHERE rev.commit_id > ?1 AND res.is_deleted = 0
ORDER BY rev.commit_id ASC, rev.revision_id ASC;
`
	sql_cur: cstring = `
SELECT rev.commit_id, cl.vault_epoch, cl.commit_seq, res.resource_id, rev.revision_id,
       COALESCE(rev.parent_revision_id, 0), rev.payload_id, rev.byte_length,
       1 AS is_curr,
       rev.is_withdrawn, rev.is_utf8_text, rev.acl_mask,
       res.vault_id, res.kind, res.resource_key, res.title, rev.epistemic_status,
       pl.digest_alg, pl.digest, pl.blake3_root, pl.byte_length, pl.storage_kind,
       pl.pack_id, pl.pack_offset, pl.frame_length, pl.bao_id,
       CASE WHEN rev.metadata_json != '{}' THEN rev.metadata_json
            ELSE COALESCE((SELECT r2.metadata_json FROM revision r2
                           WHERE r2.resource_id = res.resource_id AND r2.metadata_json != '{}'
                             AND r2.revision_id <= rev.revision_id
                           ORDER BY r2.revision_id DESC LIMIT 1), rev.metadata_json) END,
       pl.bao_offset
FROM revision rev
JOIN resource res ON res.resource_id = rev.resource_id
JOIN commit_log cl ON cl.commit_id = rev.commit_id
JOIN payload_locator pl ON pl.payload_id = rev.payload_id
WHERE rev.commit_id > ?1 AND res.is_deleted = 0 AND res.current_revision_id = rev.revision_id
ORDER BY rev.commit_id ASC, rev.revision_id ASC;
`
	sql := sql_cur if current_only else sql_all

	stmt: ^SQLite3_Stmt
	if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
		return nil, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	sqlite3_bind_int64(stmt, 1, c.int64_t(since_commit_id))

	out := make([dynamic]Committed_Revision_Record, 0, 32, allocator)
	for {
		rc := sqlite3_step(stmt)
		if rc == SQLITE_DONE do break
		if rc != SQLITE_ROW {
			committed_revision_records_destroy(out[:], allocator)
			return nil, .Sqlite_Step_Failed
		}
		rec, ok := bc1_row_to_committed_rev(stmt, allocator)
		if !ok {
			committed_revision_records_destroy(out[:], allocator)
			return nil, .Sqlite_Step_Failed
		}
		append(&out, rec)
	}
	return out[:], .None
}

// Lists all non-deleted resources at their current revision in deterministic resource_id order.
vault_list_current_resources :: proc(
	v: ^Vault,
	allocator := context.allocator,
) -> ([]Committed_Revision_Record, Vault_Error) {
	if v == nil || v.db == nil do return nil, .Invalid_Argument
	sync.rw_mutex_shared_guard(&v.rw_lock)

	sql: cstring = `
SELECT rev.commit_id, cl.vault_epoch, cl.commit_seq, res.resource_id, rev.revision_id,
       COALESCE(rev.parent_revision_id, 0), rev.payload_id, rev.byte_length,
       1 AS is_curr,
       rev.is_withdrawn, rev.is_utf8_text, rev.acl_mask,
       res.vault_id, res.kind, res.resource_key, res.title, rev.epistemic_status,
       pl.digest_alg, pl.digest, pl.blake3_root, pl.byte_length, pl.storage_kind,
       pl.pack_id, pl.pack_offset, pl.frame_length, pl.bao_id,
       CASE WHEN rev.metadata_json != '{}' THEN rev.metadata_json
            ELSE COALESCE((SELECT r2.metadata_json FROM revision r2
                           WHERE r2.resource_id = res.resource_id AND r2.metadata_json != '{}'
                             AND r2.revision_id <= rev.revision_id
                           ORDER BY r2.revision_id DESC LIMIT 1), rev.metadata_json) END,
       pl.bao_offset
FROM resource res
JOIN revision rev ON rev.revision_id = res.current_revision_id
JOIN commit_log cl ON cl.commit_id = rev.commit_id
JOIN payload_locator pl ON pl.payload_id = rev.payload_id
WHERE res.is_deleted = 0 AND res.current_revision_id IS NOT NULL
ORDER BY res.resource_id ASC;
`
	stmt: ^SQLite3_Stmt
	if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
		return nil, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	out := make([dynamic]Committed_Revision_Record, 0, 64, allocator)
	for {
		rc := sqlite3_step(stmt)
		if rc == SQLITE_DONE do break
		if rc != SQLITE_ROW {
			committed_revision_records_destroy(out[:], allocator)
			return nil, .Sqlite_Step_Failed
		}
		rec, ok := bc1_row_to_committed_rev(stmt, allocator)
		if !ok {
			committed_revision_records_destroy(out[:], allocator)
			return nil, .Sqlite_Step_Failed
		}
		append(&out, rec)
	}
	return out[:], .None
}

vault_lookup_payload_by_id :: proc(v: ^Vault, payload_id: i64) -> (Payload_Locator, bool, Vault_Error) {
	if v == nil || v.db == nil || payload_id <= 0 do return {}, false, .Invalid_Argument
	sync.rw_mutex_shared_guard(&v.rw_lock)

	stmt: ^SQLite3_Stmt
	sql: cstring = `
SELECT payload_id, digest_alg, digest, blake3_root, byte_length, storage_kind,
       pack_id, pack_offset, frame_length, bao_id, bao_offset
FROM payload_locator
WHERE payload_id = ?1
LIMIT 1;
`
	if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
		return {}, false, .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	sqlite3_bind_int64(stmt, 1, c.int64_t(payload_id))
	rc := sqlite3_step(stmt)
	if rc == SQLITE_DONE do return {}, false, .None
	if rc != SQLITE_ROW do return {}, false, .Sqlite_Step_Failed

	alg_str := bc1_col_string(stmt, 1, context.allocator)
	defer delete(alg_str)
	alg, alg_ok := digest_alg_from_str(alg_str)
	if !alg_ok do return {}, false, .Sqlite_Step_Failed

	d_blob, ok_d := bc1_col_blob_32(stmt, 2)
	b3_blob, ok_b3 := bc1_col_blob_32(stmt, 3)
	if !ok_d || !ok_b3 do return {}, false, .Sqlite_Step_Failed

	return Payload_Locator{
		payload_id   = i64(sqlite3_column_int64(stmt, 0)),
		digest_alg   = alg,
		digest       = d_blob,
		blake3_root  = b3_blob,
		byte_length  = u64(sqlite3_column_int64(stmt, 4)),
		storage_kind = Storage_Kind(sqlite3_column_int(stmt, 5)),
		pack_id      = u32(sqlite3_column_int64(stmt, 6)),
		pack_offset  = u64(sqlite3_column_int64(stmt, 7)),
		frame_length = u64(sqlite3_column_int64(stmt, 8)),
		bao_id       = u32(sqlite3_column_int64(stmt, 9)),
		bao_offset   = u64(sqlite3_column_int64(stmt, 10)),
	}, true, .None
}

vault_lookup_resource_current_rev :: proc(v: ^Vault, resource_key: string) -> (i64, i64, bool, Vault_Error) {
	if v == nil || v.db == nil do return 0, 0, false, .Invalid_Argument
	sync.rw_mutex_shared_guard(&v.rw_lock)
	return bc1_lookup_resource_by_key(v.db, resource_key)
}

// Resolves the exact (.kpak pack_id, disk byte offset) storing `logical_byte` of `rev_id`
// (works for both Raw_Frame and FastCDC_Recipe chunks).
vault_find_payload_byte_disk_offset :: proc(
	v: ^Vault,
	rev_id: i64,
	logical_byte: u64,
) -> (pack_id: u32, disk_offset: u64, ok: bool) {
	if v == nil || v.db == nil || rev_id <= 0 do return 0, 0, false
	sync.rw_mutex_shared_guard(&v.rw_lock)

	meta, st := bc1_lookup_revision_meta(v.db, rev_id)
	if st != .Ok || logical_byte >= meta.byte_length do return 0, 0, false

	loc := meta.locator
	if loc.storage_kind == .Raw_Frame {
		return loc.pack_id, loc.pack_offset + FRAME_HEADER_SIZE + logical_byte, true
	}

	recipe_raw, r_err := bc0_read_frame_overlapped(v, loc.pack_id, loc.pack_offset, {}, false, nil, context.allocator)
	if r_err != .None do return 0, 0, false
	defer delete(recipe_raw)

	_, entries, dec_err := bc0_decode_recipe(recipe_raw)
	if dec_err != .None || len(entries) == 0 do return 0, 0, false

	idx := recipe_find_first_chunk(entries, logical_byte)
	if idx < 0 || idx >= len(entries) do return 0, 0, false
	c := entries[idx]
	if logical_byte < c.logical_offset || logical_byte >= c.logical_offset + u64(c.byte_len) {
		return 0, 0, false
	}
	return c.pack_id, c.pack_offset + FRAME_HEADER_SIZE + (logical_byte - c.logical_offset), true
}
