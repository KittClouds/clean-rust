package bionic_quant

import "core:c"
import "core:slice"
import "core:sync"
import "core:time"
import kit "../../kitsune-vault/src"
import ps "../../pharos-substrate/src"

Pending_Item_Input :: struct {
	vpath:      string,
	sym_id:     u64,
	e1_text:    string,
	file_id:    u32,
	acl_mask:   u64,
	generation: u64,
}

Pending_Item :: struct {
	queue_id:    i64,
	vpath:       string,
	sym_id:      u64,
	e1_text:     string,
	file_id:     u32,
	acl_mask:    u64,
	generation:  u64,
	text_blake3: [32]u8,
	updated_ns:  i64,
}

Live_Symbol_Check_Proc :: #type proc(
	vpath: string,
	sym_id: u64,
	generation: u64,
	text_blake3: [32]u8,
	user_data: rawptr,
) -> bool

Pending_Flush_Batch_Proc :: #type proc(
	items: []Pending_Item,
	user_data: rawptr,
) -> (committed_count: int, ok: bool)

Pending_Embed_Batch_Proc :: #type proc(
	items: []Pending_Item,
	out_vectors: []f32,
	user_data: rawptr,
) -> (embedded_count: int, ok: bool)

pending_items_destroy :: proc(items: []Pending_Item, allocator := context.allocator) {
	if items == nil do return
	for item in items {
		delete(item.vpath, allocator)
		delete(item.e1_text, allocator)
	}
	delete(items, allocator)
}

pending_queue_init :: proc(v: ^kit.Vault) -> kit.Vault_Error {
	if v == nil || v.db == nil do return .Invalid_Argument
	sync.rw_mutex_guard(&v.rw_lock)
	return pending_queue_init_locked(v.db)
}

@(private)
pending_queue_init_locked :: proc(db: ^kit.SQLite3_DB) -> kit.Vault_Error {
	schema_sql: cstring = `
CREATE TABLE IF NOT EXISTS bq_pending_queue (
	queue_id    INTEGER PRIMARY KEY AUTOINCREMENT,
	vpath       TEXT NOT NULL,
	sym_id      INTEGER NOT NULL,
	e1_text     TEXT NOT NULL,
	file_id     INTEGER NOT NULL DEFAULT 0,
	acl_mask    INTEGER NOT NULL DEFAULT 0,
	generation  INTEGER NOT NULL DEFAULT 0,
	text_blake3 BLOB NOT NULL,
	updated_ns  INTEGER NOT NULL,
	UNIQUE(vpath, sym_id)
);
CREATE INDEX IF NOT EXISTS idx_bq_pending_order ON bq_pending_queue(queue_id);
CREATE INDEX IF NOT EXISTS idx_bq_pending_vpath ON bq_pending_queue(vpath, sym_id);
`
	return kit.bc1_exec_sql(db, schema_sql)
}

pending_queue_enqueue :: proc(v: ^kit.Vault, items: []Pending_Item_Input) -> kit.Vault_Error {
	if v == nil || v.db == nil do return .Invalid_Argument
	if len(items) == 0 do return .None

	sync.rw_mutex_guard(&v.rw_lock)
	if err := pending_queue_init_locked(v.db); err != .None do return err
	if err := kit.bc1_exec_sql(v.db, "BEGIN IMMEDIATE;"); err != .None do return err

	sql: cstring = `
INSERT OR REPLACE INTO bq_pending_queue (
	vpath, sym_id, e1_text, file_id, acl_mask, generation, text_blake3, updated_ns
) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8);
`
	stmt: ^kit.SQLite3_Stmt
	if kit.sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != kit.SQLITE_OK {
		_ = kit.bc1_exec_sql(v.db, "ROLLBACK;")
		return .Sqlite_Exec_Failed
	}
	defer kit.sqlite3_finalize(stmt)

	now_ns := i64(time.to_unix_nanoseconds(time.now()))
	for item, idx in items {
		digest := ps.blake3_hash(transmute([]u8)item.e1_text)
		kit.sqlite3_reset(stmt)
		kit.sqlite3_clear_bindings(stmt)
		kit.bc1_bind_text(stmt, 1, item.vpath)
		kit.sqlite3_bind_int64(stmt, 2, c.int64_t(cast(i64)item.sym_id))
		kit.bc1_bind_text(stmt, 3, item.e1_text)
		kit.sqlite3_bind_int64(stmt, 4, c.int64_t(item.file_id))
		kit.sqlite3_bind_int64(stmt, 5, c.int64_t(cast(i64)item.acl_mask))
		kit.sqlite3_bind_int64(stmt, 6, c.int64_t(cast(i64)item.generation))
		kit.bc1_bind_blob(stmt, 7, digest[:])
		kit.sqlite3_bind_int64(stmt, 8, c.int64_t(now_ns + i64(idx)))

		if kit.sqlite3_step(stmt) != kit.SQLITE_DONE {
			_ = kit.bc1_exec_sql(v.db, "ROLLBACK;")
			return .Sqlite_Step_Failed
		}
	}
	return kit.bc1_exec_sql(v.db, "COMMIT;")
}

pending_queue_count :: proc(v: ^kit.Vault) -> (i64, kit.Vault_Error) {
	if v == nil || v.db == nil do return 0, .Invalid_Argument
	sync.rw_mutex_shared_guard(&v.rw_lock)
	stmt: ^kit.SQLite3_Stmt
	if kit.sqlite3_prepare_v2(v.db, "SELECT COUNT(*) FROM bq_pending_queue;", -1, &stmt, nil) != kit.SQLITE_OK {
		return 0, .Sqlite_Exec_Failed
	}
	defer kit.sqlite3_finalize(stmt)
	if kit.sqlite3_step(stmt) != kit.SQLITE_ROW do return 0, .Sqlite_Step_Failed
	return i64(kit.sqlite3_column_int64(stmt, 0)), .None
}

pending_queue_peek :: proc(
	v: ^kit.Vault,
	limit: int,
	allocator := context.allocator,
) -> ([]Pending_Item, kit.Vault_Error) {
	if v == nil || v.db == nil || limit <= 0 do return nil, .Invalid_Argument
	sync.rw_mutex_shared_guard(&v.rw_lock)
	return pending_queue_peek_locked(v.db, limit, allocator)
}

@(private)
pending_queue_peek_locked :: proc(
	db: ^kit.SQLite3_DB,
	limit: int,
	allocator := context.allocator,
) -> ([]Pending_Item, kit.Vault_Error) {
	sql: cstring = `
SELECT queue_id, vpath, sym_id, e1_text, file_id, acl_mask, generation, text_blake3, updated_ns
FROM bq_pending_queue
ORDER BY queue_id ASC
LIMIT ?1;
`
	stmt: ^kit.SQLite3_Stmt
	if kit.sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != kit.SQLITE_OK {
		return nil, .Sqlite_Exec_Failed
	}
	defer kit.sqlite3_finalize(stmt)
	kit.sqlite3_bind_int64(stmt, 1, c.int64_t(limit))

	out := make([dynamic]Pending_Item, 0, min(limit, 64), allocator)
	for {
		rc := kit.sqlite3_step(stmt)
		if rc == kit.SQLITE_DONE do break
		if rc != kit.SQLITE_ROW {
			pending_items_destroy(out[:], allocator)
			return nil, .Sqlite_Step_Failed
		}
		dig, ok_dig := kit.bc1_col_blob_32(stmt, 7)
		if !ok_dig {
			pending_items_destroy(out[:], allocator)
			return nil, .Sqlite_Step_Failed
		}
		append(&out, Pending_Item{
			queue_id    = i64(kit.sqlite3_column_int64(stmt, 0)),
			vpath       = kit.bc1_col_string(stmt, 1, allocator),
			sym_id      = cast(u64)i64(kit.sqlite3_column_int64(stmt, 2)),
			e1_text     = kit.bc1_col_string(stmt, 3, allocator),
			file_id     = u32(kit.sqlite3_column_int64(stmt, 4)),
			acl_mask    = cast(u64)i64(kit.sqlite3_column_int64(stmt, 5)),
			generation  = cast(u64)i64(kit.sqlite3_column_int64(stmt, 6)),
			text_blake3 = dig,
			updated_ns  = i64(kit.sqlite3_column_int64(stmt, 8)),
		})
	}
	return out[:], .None
}

@(private)
pending_queue_delete_ids_locked :: proc(db: ^kit.SQLite3_DB, ids: []i64) -> kit.Vault_Error {
	if len(ids) == 0 do return .None
	if err := kit.bc1_exec_sql(db, "BEGIN IMMEDIATE;"); err != .None do return err
	stmt: ^kit.SQLite3_Stmt
	if kit.sqlite3_prepare_v2(db, "DELETE FROM bq_pending_queue WHERE queue_id = ?1;", -1, &stmt, nil) != kit.SQLITE_OK {
		_ = kit.bc1_exec_sql(db, "ROLLBACK;")
		return .Sqlite_Exec_Failed
	}
	defer kit.sqlite3_finalize(stmt)

	for id in ids {
		kit.sqlite3_reset(stmt)
		kit.sqlite3_bind_int64(stmt, 1, c.int64_t(id))
		if kit.sqlite3_step(stmt) != kit.SQLITE_DONE {
			_ = kit.bc1_exec_sql(db, "ROLLBACK;")
			return .Sqlite_Step_Failed
		}
	}
	return kit.bc1_exec_sql(db, "COMMIT;")
}

// Prunes superseded or deleted symbols from bq_pending_queue before recovery.
reconcile_pending_against_live :: proc(
	v: ^kit.Vault,
	is_live: Live_Symbol_Check_Proc,
	user_data: rawptr = nil,
) -> (pruned: int, err: kit.Vault_Error) {
	if v == nil || v.db == nil || is_live == nil do return 0, .Invalid_Argument

	sync.rw_mutex_guard(&v.rw_lock)
	if init_err := pending_queue_init_locked(v.db); init_err != .None do return 0, init_err

	sql: cstring = "SELECT queue_id, vpath, sym_id, generation, text_blake3 FROM bq_pending_queue ORDER BY queue_id ASC;"
	stmt: ^kit.SQLite3_Stmt
	if kit.sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != kit.SQLITE_OK {
		return 0, .Sqlite_Exec_Failed
	}

	stale_ids := make([dynamic]i64, 0, 32, context.temp_allocator)
	for {
		rc := kit.sqlite3_step(stmt)
		if rc == kit.SQLITE_DONE do break
		if rc != kit.SQLITE_ROW {
			kit.sqlite3_finalize(stmt)
			return 0, .Sqlite_Step_Failed
		}
		qid := i64(kit.sqlite3_column_int64(stmt, 0))
		vpath := kit.bc1_col_string(stmt, 1, context.temp_allocator)
		sym_id := cast(u64)i64(kit.sqlite3_column_int64(stmt, 2))
		gen := cast(u64)i64(kit.sqlite3_column_int64(stmt, 3))
		dig, ok_dig := kit.bc1_col_blob_32(stmt, 4)
		if !ok_dig || !is_live(vpath, sym_id, gen, dig, user_data) {
			append(&stale_ids, qid)
		}
	}
	kit.sqlite3_finalize(stmt)

	if len(stale_ids) == 0 do return 0, .None
	if del_err := pending_queue_delete_ids_locked(v.db, stale_ids[:]); del_err != .None {
		return 0, del_err
	}
	return len(stale_ids), .None
}

// Generic batched drain from bq_pending_queue. Releases Vault rw_lock during the
// caller callback, then atomically deletes the committed prefix.
flush_pending :: proc(
	v: ^kit.Vault,
	batch_size: int,
	handler: Pending_Flush_Batch_Proc,
	user_data: rawptr = nil,
) -> (drained: int, err: kit.Vault_Error) {
	if v == nil || v.db == nil || handler == nil || batch_size <= 0 do return 0, .Invalid_Argument

	for {
		items: []Pending_Item
		{
			sync.rw_mutex_shared_guard(&v.rw_lock)
			peek_items, peek_err := pending_queue_peek_locked(v.db, batch_size, context.allocator)
			if peek_err != .None do return drained, peek_err
			items = peek_items
		}
		defer pending_items_destroy(items, context.allocator)
		if len(items) == 0 do break

		committed_count, ok := handler(items, user_data)
		if committed_count < 0 do committed_count = 0
		if committed_count > len(items) do committed_count = len(items)

		if committed_count > 0 {
			ids := make([]i64, committed_count, context.temp_allocator)
			for i in 0..<committed_count {
				ids[i] = items[i].queue_id
			}
			sync.rw_mutex_guard(&v.rw_lock)
			if del_err := pending_queue_delete_ids_locked(v.db, ids); del_err != .None {
				return drained, del_err
			}
			drained += committed_count
		}
		if !ok || committed_count < len(items) do break
	}
	return drained, .None
}

// End-to-end recovery drain: embeds queued items in batches, commits exact f32
// vectors to BC0 Vault, resolves locators, upserts file partitions into the CoW
// directory, and removes committed items from BC1 SQLite.
flush_pending_to_vault_and_directory :: proc(
	v: ^kit.Vault,
	dir: ^Cow_Directory,
	config_sha256: string,
	space_id_hex: string,
	arm: string,
	role: string,
	operation_prefix: string,
	batch_size: int,
	embed_fn: Pending_Embed_Batch_Proc,
	user_data: rawptr = nil,
) -> (drained: int, err: kit.Vault_Error) {
	if v == nil || dir == nil || embed_fn == nil || batch_size <= 0 do return 0, .Invalid_Argument
	capped := min(batch_size, EXACT_COMMIT_MAX_ROWS)
	batch_seq := 0

	for {
		items: []Pending_Item
		{
			sync.rw_mutex_shared_guard(&v.rw_lock)
			peek_items, peek_err := pending_queue_peek_locked(v.db, capped, context.allocator)
			if peek_err != .None do return drained, peek_err
			items = peek_items
		}
		defer pending_items_destroy(items, context.allocator)
		if len(items) == 0 do break

		vectors := make([]f32, len(items)*DIMENSION, context.allocator)
		defer delete(vectors)

		embedded_count, embed_ok := embed_fn(items, vectors, user_data)
		if embedded_count < 0 do embedded_count = 0
		if embedded_count > len(items) do embedded_count = len(items)
		if embedded_count == 0 do break

		keys := make([][32]u8, embedded_count, context.temp_allocator)
		for i in 0..<embedded_count {
			keys[i] = vector_cache_key(items[i].e1_text, config_sha256, space_id_hex, DIMENSION, arm, role)
		}

		op_id_buf: [128]u8
		op_id := format_op_id(op_id_buf[:], operation_prefix, items[0].queue_id, batch_seq)
		batch_seq += 1

		receipt, commit_err := vault_commit_exact_batch(v, keys, vectors[:embedded_count*DIMENSION], op_id)
		if commit_err != .None do return drained, commit_err
		defer exact_commit_receipt_destroy(&receipt)

		locators := make([]Exact_Locator, embedded_count, context.temp_allocator)
		written, loc_status := vault_build_exact_locator_table(v, receipt.revision_ids, locators)
		if loc_status != .Ok || written != embedded_count do return drained, .Not_Found

		// Group committed items by file_id in deterministic order for CoW directory upsert.
		by_file := make(map[u32][dynamic]int, 16, context.temp_allocator)
		file_order := make([dynamic]u32, 0, 16, context.temp_allocator)
		for i in 0..<embedded_count {
			fid := items[i].file_id
			if !(fid in by_file) {
				by_file[fid] = make([dynamic]int, 0, 4, context.temp_allocator)
				append(&file_order, fid)
			}
			append(&by_file[fid], i)
		}
		slice.sort(file_order[:])
		for fid, f_idx in file_order {
			idxs := by_file[fid]
			rows := make([]Directory_Row_Input, len(idxs), context.temp_allocator)
			for src_idx, r_idx in idxs {
				rows[r_idx] = Directory_Row_Input{
					symbol_id   = items[src_idx].sym_id,
					acl_mask    = items[src_idx].acl_mask,
					vector      = vectors[src_idx*DIMENSION : (src_idx+1)*DIMENSION],
					locator     = locators[src_idx],
					has_locator = true,
				}
			}
			publish := (f_idx == len(file_order) - 1)
			_, up_ok := cow_upsert_file(dir, fid, rows, publish)
			if !up_ok do return drained, .Invalid_Argument
		}

		ids := make([]i64, embedded_count, context.temp_allocator)
		for i in 0..<embedded_count {
			ids[i] = items[i].queue_id
		}
		{
			sync.rw_mutex_guard(&v.rw_lock)
			if del_err := pending_queue_delete_ids_locked(v.db, ids); del_err != .None {
				return drained, del_err
			}
		}
		drained += embedded_count
		if !embed_ok || embedded_count < len(items) do break
	}
	return drained, .None
}

@(private)
format_op_id :: proc(buf: []u8, prefix: string, qid: i64, seq: int) -> string {
	pos := 0
	n := min(len(prefix), len(buf)-32)
	if n > 0 {
		copy(buf[:n], transmute([]u8)prefix[:n])
		pos = n
	}
	buf[pos] = '-'; pos += 1
	pos += write_i64_dec(buf[pos:], qid)
	buf[pos] = '-'; pos += 1
	pos += write_i64_dec(buf[pos:], i64(seq))
	return string(buf[:pos])
}

@(private)
write_i64_dec :: proc(buf: []u8, val: i64) -> int {
	if val == 0 {
		buf[0] = '0'
		return 1
	}
	v := u64(val)
	neg := val < 0
	if neg do v = u64(-val)
	tmp: [24]u8
	t := 0
	for v > 0 {
		tmp[t] = '0' + u8(v % 10)
		v /= 10
		t += 1
	}
	pos := 0
	if neg {
		buf[pos] = '-'
		pos += 1
	}
	for i := t - 1; i >= 0; i -= 1 {
		buf[pos] = tmp[i]
		pos += 1
	}
	return pos
}
