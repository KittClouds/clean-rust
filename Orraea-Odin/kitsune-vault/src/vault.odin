package kitsune_vault

import "core:c"
import "core:fmt"
import "core:strings"
import "core:sync"
import "core:sys/windows"
import "core:time"
import ps "../../pharos-substrate/src"

// ── Lifecycle: Open, Crash Recovery & Close ──────────────────────────────────

vault_open :: proc(cfg: Vault_Config) -> (^Vault, Vault_Error) {
	if len(cfg.store_root) == 0 do return nil, .Invalid_Argument

	c := cfg
	if c.pack_target_bytes == 0 do c.pack_target_bytes = DEFAULT_PACK_TARGET
	if c.cdc_threshold_bytes == 0 do c.cdc_threshold_bytes = DEFAULT_CDC_THRESHOLD

	root_clean := strings.trim_right(c.store_root, "/\\")
	root_dir := strings.clone(root_clean, context.allocator)
	auth_dir := fmt.aprintf("%s/authority", root_dir, allocator = context.allocator)
	packs_dir := fmt.aprintf("%s/packs", auth_dir, allocator = context.allocator)
	bao_dir := fmt.aprintf("%s/bao", auth_dir, allocator = context.allocator)
	derived_dir := fmt.aprintf("%s/derived", root_dir, allocator = context.allocator)
	db_path := fmt.aprintf("%s/bc1.sqlite", auth_dir, allocator = context.allocator)

	cleanup_paths := proc(a, b, d, e, f, g: string) {
		delete(a); delete(b); delete(d); delete(e); delete(f); delete(g)
	}

	for dir in ([]string{root_dir, auth_dir, packs_dir, bao_dir, derived_dir}) {
		if err := win_ensure_dir(dir); err != .None {
			cleanup_paths(root_dir, auth_dir, packs_dir, bao_dir, derived_dir, db_path)
			return nil, err
		}
	}

	db, state, db_err := bc1_open_and_init(db_path, c.sync_mode)
	if db_err != .None {
		cleanup_paths(root_dir, auth_dir, packs_dir, bao_dir, derived_dir, db_path)
		return nil, db_err
	}

	// Open active pack with deterministic crash recovery (truncate any uncommitted orphan tail to hwm_offset)
	active_pack_path := pack_file_path(packs_dir, state.active_pack_id, context.allocator)
	defer delete(active_pack_path)
	pack_h, pack_alloc, trunc_pack, pack_err := win_open_writable_prealloc(
		active_pack_path,
		state.hwm_offset,
		c.pack_target_bytes,
	)
	if pack_err != .None {
		sqlite3_close_v2(db)
		cleanup_paths(root_dir, auth_dir, packs_dir, bao_dir, derived_dir, db_path)
		return nil, pack_err
	}

	// Open active bao outboard file with deterministic crash recovery (truncate uncommitted tail to bao_hwm_offset)
	active_bao_path := bao_file_path(bao_dir, state.active_bao_id, context.allocator)
	defer delete(active_bao_path)
	bao_h, _, trunc_bao, bao_err := win_open_writable_prealloc(
		active_bao_path,
		state.bao_hwm_offset,
		state.bao_hwm_offset,
	)
	if bao_err != .None {
		win_close_handle(&pack_h)
		sqlite3_close_v2(db)
		cleanup_paths(root_dir, auth_dir, packs_dir, bao_dir, derived_dir, db_path)
		return nil, bao_err
	}

	v := new(Vault, context.allocator)
	v.cfg = c
	v.cfg.store_root = root_dir
	v.root_dir = root_dir
	v.authority_dir = auth_dir
	v.packs_dir = packs_dir
	v.bao_dir = bao_dir
	v.derived_dir = derived_dir
	v.db_path = db_path
	v.db = db
	v.state = state
	v.active_pack_handle = pack_h
	v.active_pack_alloc_bytes = pack_alloc
	v.active_bao_handle = bao_h
	v.pack_readers = make(map[u32]Pack_Reader_Handle, 16, context.allocator)
	v.bao_readers = make(map[u32]windows.HANDLE, 8, context.allocator)
	v.recovery_truncated_pack_bytes = trunc_pack
	v.recovery_truncated_bao_bytes = trunc_bao

	return v, .None
}

vault_close :: proc(v: ^Vault) {
	if v == nil do return

	bc0_close_all_readers(v)
	delete(v.pack_readers)
	delete(v.bao_readers)

	win_close_handle(&v.active_pack_handle)
	win_close_handle(&v.active_bao_handle)

	if v.db != nil {
		sqlite3_close_v2(v.db)
		v.db = nil
	}

	delete(v.root_dir)
	delete(v.authority_dir)
	delete(v.packs_dir)
	delete(v.bao_dir)
	delete(v.derived_dir)
	delete(v.db_path)
	free(v)
}

commit_receipt_destroy :: proc(r: ^Commit_Receipt) {
	delete(r.resource_ids)
	delete(r.revision_ids)
	delete(r.payload_ids)
	r^ = {}
}

// ── Derived Cache Header Binding ─────────────────────────────────────────────

vault_derived_binding :: proc(v: ^Vault) -> Derived_Cache_Binding {
	sync.rw_mutex_shared_guard(&v.rw_lock)
	return Derived_Cache_Binding{
		bc1_commit_id = v.state.latest_commit_id,
		vault_epoch   = v.state.vault_epoch,
	}
}

// ── Internal Staging Types for Write-Before-Point Commit ─────────────────────

@(private)
Pending_Key :: struct {
	alg:    Digest_Alg,
	digest: [32]u8,
}

@(private)
Staged_Input :: struct {
	input_idx:     int,
	digest_alg:    Digest_Alg,
	digest:        [32]u8,
	blake3_root:   [32]u8,
	is_dedup_hit:  bool,
	existing_loc:  Payload_Locator,
	new_loc:       Payload_Locator,
}

@(private)
bc0_ensure_pack_capacity :: proc(
	v: ^Vault,
	needed_frame_bytes: u64,
	cur_pack_id: ^u32,
	cur_pack_off: ^u64,
	cur_pack_handle: ^windows.HANDLE,
	cur_frame_count: ^u32,
	cur_cum_hash: ^[32]u8,
	commit_seq: u64,
	packs_sealed: ^u32,
) -> Vault_Error {
	reserve_footer := FRAME_HEADER_SIZE + size_of(Pack_Seal_Payload)
	if cur_pack_off^ > 0 && (cur_pack_off^ + needed_frame_bytes + reserve_footer > v.cfg.pack_target_bytes) {
		if err := bc0_seal_pack(
			v,
			cur_pack_id^,
			cur_pack_handle,
			cur_pack_off^,
			cur_frame_count^,
			commit_seq,
			cur_cum_hash^,
		); err != .None {
			return err
		}
		packs_sealed^ += 1
		cur_pack_id^ += 1
		cur_pack_off^ = 0
		cur_frame_count^ = 0
		cur_cum_hash^ = {}

		next_path := pack_file_path(v.packs_dir, cur_pack_id^, context.allocator)
		defer delete(next_path)

		prealloc := max(v.cfg.pack_target_bytes, needed_frame_bytes + reserve_footer)
		new_h, new_alloc, _, open_err := win_open_writable_prealloc(next_path, 0, prealloc)
		if open_err != .None do return open_err
		cur_pack_handle^ = new_h
		v.active_pack_alloc_bytes = new_alloc
	} else if cur_pack_off^ + needed_frame_bytes + reserve_footer > v.active_pack_alloc_bytes {
		// Single oversized frame larger than pack_target_bytes on an empty pack
		new_alloc := cur_pack_off^ + needed_frame_bytes + reserve_footer
		if err := win_set_eof(cur_pack_handle^, new_alloc); err != .None {
			return err
		}
		v.active_pack_alloc_bytes = new_alloc
	}
	return .None
}

@(private)
bc0_append_frame_staged :: proc(
	v: ^Vault,
	payload: []u8,
	flags: u32,
	commit_seq: u64,
	payload_b3: [32]u8,
	cur_pack_id: ^u32,
	cur_pack_off: ^u64,
	cur_pack_handle: ^windows.HANDLE,
	cur_frame_count: ^u32,
	cur_cum_hash: ^[32]u8,
	packs_sealed: ^u32,
) -> (pack_id: u32, pack_offset: u64, frame_length: u64, err: Vault_Error) {
	byte_len := u64(len(payload))
	needed := FRAME_HEADER_SIZE + align_up_64(byte_len)

	if cap_err := bc0_ensure_pack_capacity(
		v, needed, cur_pack_id, cur_pack_off, cur_pack_handle,
		cur_frame_count, cur_cum_hash, commit_seq, packs_sealed,
	); cap_err != .None {
		return 0, 0, 0, cap_err
	}

	off := cur_pack_off^
	flen, w_err := bc0_write_frame_at(cur_pack_handle^, off, payload, flags, commit_seq, payload_b3)
	if w_err != .None do return 0, 0, 0, w_err

	// Update rolling pack hash (64-byte compression of prev_cum || payload_b3)
	combo: [64]u8
	pb3 := payload_b3
	copy(combo[:32], cur_cum_hash[:])
	copy(combo[32:], pb3[:])
	cur_cum_hash^ = ps.blake3_hash(combo[:])

	cur_pack_off^ += flen
	cur_frame_count^ += 1
	return cur_pack_id^, off, flen, .None
}

// ── Crash-Safe Write-Before-Point Commit Protocol ────────────────────────────

vault_commit :: proc(
	v: ^Vault,
	inputs: []Commit_Input,
	relations: []Relation_Input = nil,
	dep_edges: []Dependency_Edge_Input = nil,
	actor: string = "system",
	operation_id: string = "",
	summary: string = "",
	allocator := context.allocator,
) -> (Commit_Receipt, Vault_Error) {
	if v == nil || v.db == nil do return {}, .Invalid_Argument

	sync.rw_mutex_guard(&v.rw_lock)

	receipt := Commit_Receipt{
		vault_epoch  = v.state.vault_epoch,
		commit_seq   = v.state.next_commit_seq,
		resource_ids = make([]i64, len(inputs), allocator),
		revision_ids = make([]i64, len(inputs), allocator),
		payload_ids  = make([]i64, len(inputs), allocator),
	}

	staged := make([]Staged_Input, len(inputs), context.allocator)
	defer delete(staged)

	pending_locators := make(map[Pending_Key]Payload_Locator, max(16, len(inputs) * 2), context.allocator)
	defer delete(pending_locators)

	new_locators := make([dynamic]Payload_Locator, 0, max(16, len(inputs) * 2), context.allocator)
	defer delete(new_locators)

	// Working BC0 cursors (committed to v.state ONLY after Step 3 SQLite COMMIT)
	cur_pack_id := v.state.active_pack_id
	cur_pack_off := v.state.hwm_offset
	cur_pack_h := v.active_pack_handle
	cur_frame_count := v.active_pack_frame_count
	cur_cum_hash := v.active_pack_cum_hash
	cur_bao_id := v.state.active_bao_id
	cur_bao_off := v.state.bao_hwm_offset
	commit_seq := v.state.next_commit_seq

	// Helper to roll back BC0 handles/offsets if Step 2 or Step 3 aborts before SQLite COMMIT
	rollback_bc0 := proc(v: ^Vault, cur_pack_id: u32, cur_pack_h: windows.HANDLE) {
		v.active_pack_handle = cur_pack_h
		// Re-truncate active pack/bao if same ID (if rotated, v.state still points to old pack_id)
		if cur_pack_id == v.state.active_pack_id {
			_ = win_set_eof(v.active_pack_handle, v.state.hwm_offset)
			if v.cfg.pack_target_bytes > v.state.hwm_offset {
				_ = win_set_eof(v.active_pack_handle, v.cfg.pack_target_bytes)
				v.active_pack_alloc_bytes = v.cfg.pack_target_bytes
			}
			_ = win_flush(v.active_pack_handle)
		}
		_ = win_set_eof(v.active_bao_handle, v.state.bao_hwm_offset)
		_ = win_flush(v.active_bao_handle)
	}

	// ── Step 1 + Step 2: Dedup lookup & Append to BC0 + FlushFileBuffers ─────
	for inp, idx in inputs {
		receipt.bytes_logical += u64(len(inp.bytes))
		b3_root := ps.blake3_hash(inp.bytes)
		dig := b3_root if inp.digest_alg == .Blake3 else compute_sha256(inp.bytes)

		pkey := Pending_Key{alg = inp.digest_alg, digest = dig}
		if pend_loc, ok_pend := pending_locators[pkey]; ok_pend {
			staged[idx] = Staged_Input{
				input_idx    = idx,
				digest_alg   = inp.digest_alg,
				digest       = dig,
				blake3_root  = b3_root,
				is_dedup_hit = true,
				existing_loc = pend_loc,
			}
			receipt.dedup_hits += 1
			continue
		}

		db_loc, found, db_err := bc1_lookup_payload_locator(v.db, inp.digest_alg, dig)
		if db_err != .None {
			rollback_bc0(v, cur_pack_id, cur_pack_h)
			commit_receipt_destroy(&receipt)
			return {}, db_err
		}
		if found {
			staged[idx] = Staged_Input{
				input_idx    = idx,
				digest_alg   = inp.digest_alg,
				digest       = dig,
				blake3_root  = b3_root,
				is_dedup_hit = true,
				existing_loc = db_loc,
			}
			receipt.dedup_hits += 1
			continue
		}

		// New payload: <= cdc_threshold_bytes -> Raw_Frame (0); > cdc_threshold_bytes -> FastCDC_Recipe (1) + Bao
		if u64(len(inp.bytes)) <= v.cfg.cdc_threshold_bytes {
			flags := FRAME_FLAG_NONE
			if inp.digest_alg == .Sha256 do flags |= FRAME_FLAG_SHA256_AUTH
			pid, poff, flen, w_err := bc0_append_frame_staged(
				v, inp.bytes, flags, commit_seq, b3_root,
				&cur_pack_id, &cur_pack_off, &cur_pack_h, &cur_frame_count, &cur_cum_hash,
				&receipt.packs_sealed,
			)
			if w_err != .None {
				rollback_bc0(v, cur_pack_id, cur_pack_h)
				commit_receipt_destroy(&receipt)
				return {}, w_err
			}
			receipt.bytes_written_pack += flen

			new_loc := Payload_Locator{
				digest_alg   = inp.digest_alg,
				digest       = dig,
				blake3_root  = b3_root,
				byte_length  = u64(len(inp.bytes)),
				storage_kind = .Raw_Frame,
				pack_id      = pid,
				pack_offset  = poff,
				frame_length = flen,
				bao_id       = 0,
				bao_offset   = 0,
			}
			pending_locators[pkey] = new_loc
			append(&new_locators, new_loc)
			staged[idx] = Staged_Input{
				input_idx    = idx,
				digest_alg   = inp.digest_alg,
				digest       = dig,
				blake3_root  = b3_root,
				is_dedup_hit = false,
				new_loc      = new_loc,
			}
		} else {
			// FastCDC chunking + chunk-level dedup
			cdc_chunks := fastcdc_chunk(inp.bytes, context.allocator)
			defer delete(cdc_chunks)

			recipe_entries := make([]Recipe_Chunk_Entry, len(cdc_chunks), context.allocator)
			defer delete(recipe_entries)

			for ch, c_idx in cdc_chunks {
				ch_key := Pending_Key{alg = .Blake3, digest = ch.blake3_32}
				if pend_ch, ok_pch := pending_locators[ch_key]; ok_pch {
					receipt.chunk_dedup_hits += 1
					recipe_entries[c_idx] = Recipe_Chunk_Entry{
						blake3_32      = ch.blake3_32,
						logical_offset = ch.offset,
						byte_len       = ch.length,
						pack_id        = pend_ch.pack_id,
						pack_offset    = pend_ch.pack_offset,
						frame_length   = pend_ch.frame_length,
					}
					continue
				}

				db_ch, ch_found, ch_err := bc1_lookup_payload_locator(v.db, .Blake3, ch.blake3_32)
				if ch_err != .None {
					rollback_bc0(v, cur_pack_id, cur_pack_h)
					commit_receipt_destroy(&receipt)
					return {}, ch_err
				}
				if ch_found {
					receipt.chunk_dedup_hits += 1
					recipe_entries[c_idx] = Recipe_Chunk_Entry{
						blake3_32      = ch.blake3_32,
						logical_offset = ch.offset,
						byte_len       = ch.length,
						pack_id        = db_ch.pack_id,
						pack_offset    = db_ch.pack_offset,
						frame_length   = db_ch.frame_length,
					}
					continue
				}

				ch_slice := inp.bytes[int(ch.offset) : int(ch.offset) + int(ch.length)]
				cpid, cpoff, cflen, cw_err := bc0_append_frame_staged(
					v, ch_slice, FRAME_FLAG_CHUNK, commit_seq, ch.blake3_32,
					&cur_pack_id, &cur_pack_off, &cur_pack_h, &cur_frame_count, &cur_cum_hash,
					&receipt.packs_sealed,
				)
				if cw_err != .None {
					rollback_bc0(v, cur_pack_id, cur_pack_h)
					commit_receipt_destroy(&receipt)
					return {}, cw_err
				}
				receipt.chunk_writes += 1
				receipt.bytes_written_pack += cflen

				ch_loc := Payload_Locator{
					digest_alg   = .Blake3,
					digest       = ch.blake3_32,
					blake3_root  = ch.blake3_32,
					byte_length  = u64(ch.length),
					storage_kind = .Raw_Frame,
					pack_id      = cpid,
					pack_offset  = cpoff,
					frame_length = cflen,
					bao_id       = 0,
					bao_offset   = 0,
				}
				pending_locators[ch_key] = ch_loc
				append(&new_locators, ch_loc)
				recipe_entries[c_idx] = Recipe_Chunk_Entry{
					blake3_32      = ch.blake3_32,
					logical_offset = ch.offset,
					byte_len       = ch.length,
					pack_id        = cpid,
					pack_offset    = cpoff,
					frame_length   = cflen,
				}
			}

			// Encode & append FastCDC recipe frame
			recipe_bytes := bc0_encode_recipe(u64(len(inp.bytes)), b3_root, recipe_entries, context.allocator)
			defer delete(recipe_bytes)
			recipe_b3 := ps.blake3_hash(recipe_bytes)
			r_flags := FRAME_FLAG_RECIPE
			if inp.digest_alg == .Sha256 do r_flags |= FRAME_FLAG_SHA256_AUTH

			rpid, rpoff, rflen, rw_err := bc0_append_frame_staged(
				v, recipe_bytes, r_flags, commit_seq, recipe_b3,
				&cur_pack_id, &cur_pack_off, &cur_pack_h, &cur_frame_count, &cur_cum_hash,
				&receipt.packs_sealed,
			)
			if rw_err != .None {
				rollback_bc0(v, cur_pack_id, cur_pack_h)
				commit_receipt_destroy(&receipt)
				return {}, rw_err
			}
			receipt.bytes_written_pack += rflen

			// Build & append outboard BLAKE3 Bao Merkle tree (1 KiB leaf chunks)
			bao_nodes, bao_root := bao_build_tree(inp.bytes, context.allocator)
			defer if bao_nodes != nil do delete(bao_nodes)
			if bao_root != b3_root {
				rollback_bc0(v, cur_pack_id, cur_pack_h)
				commit_receipt_destroy(&receipt)
				return {}, .Digest_Mismatch
			}

			bao_entry_off := cur_bao_off
			bao_hdr := Bao_Entry_Header{
				magic       = KBAO_MAGIC,
				flags       = 0,
				byte_length = u64(len(inp.bytes)),
			}
			bao_hdr_bytes := (^[size_of(Bao_Entry_Header)]u8)(&bao_hdr)[:]
			if bw_err := win_write_at(v.active_bao_handle, cur_bao_off, bao_hdr_bytes); bw_err != .None {
				rollback_bc0(v, cur_pack_id, cur_pack_h)
				commit_receipt_destroy(&receipt)
				return {}, bw_err
			}
			cur_bao_off += BAO_FILE_HEADER_SIZE
			receipt.bytes_written_bao += BAO_FILE_HEADER_SIZE

			if len(bao_nodes) > 0 {
				nodes_byte_len := len(bao_nodes) * size_of(Bao_Node)
				nodes_bytes := ([^]u8)(raw_data(bao_nodes))[:nodes_byte_len]
				if bw_err2 := win_write_at(v.active_bao_handle, cur_bao_off, nodes_bytes); bw_err2 != .None {
					rollback_bc0(v, cur_pack_id, cur_pack_h)
					commit_receipt_destroy(&receipt)
					return {}, bw_err2
				}
				cur_bao_off += u64(nodes_byte_len)
				receipt.bytes_written_bao += u64(nodes_byte_len)
			}

			new_loc := Payload_Locator{
				digest_alg   = inp.digest_alg,
				digest       = dig,
				blake3_root  = b3_root,
				byte_length  = u64(len(inp.bytes)),
				storage_kind = .FastCDC_Recipe,
				pack_id      = rpid,
				pack_offset  = rpoff,
				frame_length = rflen,
				bao_id       = cur_bao_id,
				bao_offset   = bao_entry_off,
			}
			pending_locators[pkey] = new_loc
			append(&new_locators, new_loc)
			staged[idx] = Staged_Input{
				input_idx    = idx,
				digest_alg   = inp.digest_alg,
				digest       = dig,
				blake3_root  = b3_root,
				is_dedup_hit = false,
				new_loc      = new_loc,
			}
		}
	}

	// Flush pack + bao buffers to OS/disk BEFORE committing SQLite transaction (Write-Before-Point)
	if receipt.bytes_written_pack > 0 {
		if f_err := win_flush(cur_pack_h); f_err != .None {
			rollback_bc0(v, cur_pack_id, cur_pack_h)
			commit_receipt_destroy(&receipt)
			return {}, f_err
		}
	}
	if receipt.bytes_written_bao > 0 {
		if f_err := win_flush(v.active_bao_handle); f_err != .None {
			rollback_bc0(v, cur_pack_id, cur_pack_h)
			commit_receipt_destroy(&receipt)
			return {}, f_err
		}
	}

	// Update active pack handle pointer if rotated during Step 2 (note: if crash injected below,
	// v.state in SQLite is STILL untouched so reopen will recover to old v.state.hwm_offset).
	v.active_pack_handle = cur_pack_h

	if v.inject_crash_before_commit {
		// Deterministic torn-write crash simulation: frames were flushed to BC0,
		// but process died BEFORE Step 3 SQLite COMMIT!
		commit_receipt_destroy(&receipt)
		return {}, .Crash_Injected
	}

	// ── Step 3: Atomic BEGIN IMMEDIATE SQLite Transaction ────────────────────
	if err := bc1_exec_sql(v.db, "BEGIN IMMEDIATE;"); err != .None {
		rollback_bc0(v, cur_pack_id, cur_pack_h)
		commit_receipt_destroy(&receipt)
		return {}, err
	}

	tx_failed := true
	defer if tx_failed {
		_ = bc1_exec_sql(v.db, "ROLLBACK;")
		rollback_bc0(v, cur_pack_id, cur_pack_h)
	}

	// 3a. Insert commit_log
	now_ns := i64(time.to_unix_nanoseconds(time.now()))
	commit_id: i64 = 0
	{
		stmt: ^SQLite3_Stmt
		sql: cstring = "INSERT INTO commit_log (vault_epoch, commit_seq, parent_commit_id, actor, operation_id, created_ns, summary) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7);"
		if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Exec_Failed
		}
		defer sqlite3_finalize(stmt)

		sqlite3_bind_int64(stmt, 1, c.int64_t(v.state.vault_epoch))
		sqlite3_bind_int64(stmt, 2, c.int64_t(commit_seq))
		sqlite3_bind_int64(stmt, 3, c.int64_t(v.state.latest_commit_id))
		bc1_bind_text(stmt, 4, actor)
		bc1_bind_text(stmt, 5, operation_id)
		sqlite3_bind_int64(stmt, 6, c.int64_t(now_ns))
		bc1_bind_text(stmt, 7, summary)

		if sqlite3_step(stmt) != SQLITE_DONE {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Step_Failed
		}
		commit_id = i64(sqlite3_last_insert_rowid(v.db))
	}
	receipt.commit_id = commit_id

	// 3b. Insert new payload_locator rows & map Pending_Key -> payload_id
	inserted_ids := make(map[Pending_Key]i64, max(8, len(new_locators)), context.allocator)
	defer delete(inserted_ids)
	for loc in new_locators {
		pid, p_err := bc1_insert_payload_locator(v.db, loc)
		if p_err != .None {
			commit_receipt_destroy(&receipt)
			return {}, p_err
		}
		inserted_ids[Pending_Key{alg = loc.digest_alg, digest = loc.digest}] = pid
	}

	// 3c. Upsert resources & insert revisions (batch_res_map tracks resource_key -> {resource_id, revision_id})
	Batch_Res :: struct { res_id: i64, rev_id: i64 }
	batch_res_map := make(map[string]Batch_Res, max(8, len(inputs)), context.allocator)
	defer delete(batch_res_map)

	for st, idx in staged {
		inp := inputs[idx]
		payload_id := st.existing_loc.payload_id
		if !st.is_dedup_hit {
			pid, ok_pid := inserted_ids[Pending_Key{alg = st.digest_alg, digest = st.digest}]
			if !ok_pid {
				commit_receipt_destroy(&receipt)
				return {}, .Not_Found
			}
			payload_id = pid
		} else if payload_id == 0 {
			pid, ok_pid := inserted_ids[Pending_Key{alg = st.digest_alg, digest = st.digest}]
			if !ok_pid {
				commit_receipt_destroy(&receipt)
				return {}, .Not_Found
			}
			payload_id = pid
		}

		epistemic := inp.epistemic_state if len(inp.epistemic_state) > 0 else "proposed"
		meta_json := inp.metadata_json if len(inp.metadata_json) > 0 else "{}"
		vault_id := inp.vault_id if len(inp.vault_id) > 0 else "default"
		r_kind := inp.kind if len(inp.kind) > 0 else "document"

		res_id, parent_rev_id, res_found, lk_err := bc1_lookup_resource_by_key(v.db, inp.resource_key)
		if lk_err != .None {
			commit_receipt_destroy(&receipt)
			return {}, lk_err
		}

		if !res_found {
			stmt: ^SQLite3_Stmt
			sql: cstring = `
INSERT INTO resource (
	vault_id, kind, resource_key, title, current_revision_id,
	acl_mask, temporal_start, temporal_end, epistemic_state,
	is_deleted, created_commit_id, updated_commit_id
) VALUES (?1, ?2, ?3, ?4, NULL, ?5, ?6, ?7, ?8, 0, ?9, ?9);
`
			if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Exec_Failed
			}
			bc1_bind_text(stmt, 1, vault_id)
			bc1_bind_text(stmt, 2, r_kind)
			bc1_bind_text(stmt, 3, inp.resource_key)
			bc1_bind_text(stmt, 4, inp.title)
			sqlite3_bind_int64(stmt, 5, c.int64_t(inp.acl_mask))
			sqlite3_bind_int64(stmt, 6, c.int64_t(inp.temporal_start))
			sqlite3_bind_int64(stmt, 7, c.int64_t(inp.temporal_end))
			bc1_bind_text(stmt, 8, epistemic)
			sqlite3_bind_int64(stmt, 9, c.int64_t(commit_id))
			step_rc := sqlite3_step(stmt)
			sqlite3_finalize(stmt)
			if step_rc != SQLITE_DONE {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Step_Failed
			}
			res_id = i64(sqlite3_last_insert_rowid(v.db))
			parent_rev_id = 0
		} else {
			if b_prev, ok_prev := batch_res_map[inp.resource_key]; ok_prev {
				parent_rev_id = b_prev.rev_id
			}
		}

		// Insert revision
		rev_id: i64 = 0
		{
			stmt: ^SQLite3_Stmt
			sql: cstring = `
INSERT INTO revision (
	resource_id, parent_revision_id, commit_id, payload_id, byte_length,
	is_withdrawn, is_utf8_text, valid_from_ns, valid_to_ns,
	epistemic_status, acl_mask, metadata_json
) VALUES (?1, ?2, ?3, ?4, ?5, 0, ?6, ?7, ?8, ?9, ?10, ?11);
`
			if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Exec_Failed
			}
			sqlite3_bind_int64(stmt, 1, c.int64_t(res_id))
			if parent_rev_id > 0 {
				sqlite3_bind_int64(stmt, 2, c.int64_t(parent_rev_id))
			} else {
				sqlite3_bind_null(stmt, 2)
			}
			sqlite3_bind_int64(stmt, 3, c.int64_t(commit_id))
			sqlite3_bind_int64(stmt, 4, c.int64_t(payload_id))
			sqlite3_bind_int64(stmt, 5, c.int64_t(len(inp.bytes)))
			sqlite3_bind_int(stmt, 6, 1 if inp.is_utf8_text else 0)
			sqlite3_bind_int64(stmt, 7, c.int64_t(inp.valid_from_ns))
			sqlite3_bind_int64(stmt, 8, c.int64_t(inp.valid_to_ns))
			bc1_bind_text(stmt, 9, epistemic)
			sqlite3_bind_int64(stmt, 10, c.int64_t(inp.acl_mask))
			bc1_bind_text(stmt, 11, meta_json)

			step_rc := sqlite3_step(stmt)
			sqlite3_finalize(stmt)
			if step_rc != SQLITE_DONE {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Step_Failed
			}
			rev_id = i64(sqlite3_last_insert_rowid(v.db))
		}

		// Point resource.current_revision_id -> rev_id
		{
			stmt: ^SQLite3_Stmt
			sql: cstring = "UPDATE resource SET current_revision_id = ?1, title = ?2, acl_mask = ?3, epistemic_state = ?4, updated_commit_id = ?5 WHERE resource_id = ?6;"
			if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Exec_Failed
			}
			sqlite3_bind_int64(stmt, 1, c.int64_t(rev_id))
			bc1_bind_text(stmt, 2, inp.title)
			sqlite3_bind_int64(stmt, 3, c.int64_t(inp.acl_mask))
			bc1_bind_text(stmt, 4, epistemic)
			sqlite3_bind_int64(stmt, 5, c.int64_t(commit_id))
			sqlite3_bind_int64(stmt, 6, c.int64_t(res_id))
			step_rc := sqlite3_step(stmt)
			sqlite3_finalize(stmt)
			if step_rc != SQLITE_DONE {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Step_Failed
			}
		}

		// Optional Library / Notebook metadata tables
		if len(inp.authority_status) > 0 || len(inp.review_kind) > 0 {
			stmt: ^SQLite3_Stmt
			sql: cstring = `
INSERT OR REPLACE INTO library_record_meta (
	resource_id, record_key, authority_status, retention_class, review_kind,
	acl_mask, temporal_start, temporal_end, epistemic_state
) VALUES (?1, ?2, ?3, 'metadata_only', ?4, ?5, ?6, ?7, ?8);
`
			if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Exec_Failed
			}
			auth_st := inp.authority_status if len(inp.authority_status) > 0 else "proposed"
			rev_k := inp.review_kind if len(inp.review_kind) > 0 else "ai_exploratory"
			sqlite3_bind_int64(stmt, 1, c.int64_t(res_id))
			bc1_bind_text(stmt, 2, inp.resource_key)
			bc1_bind_text(stmt, 3, auth_st)
			bc1_bind_text(stmt, 4, rev_k)
			sqlite3_bind_int64(stmt, 5, c.int64_t(inp.acl_mask))
			sqlite3_bind_int64(stmt, 6, c.int64_t(inp.temporal_start))
			sqlite3_bind_int64(stmt, 7, c.int64_t(inp.temporal_end))
			bc1_bind_text(stmt, 8, epistemic)
			step_rc := sqlite3_step(stmt)
			sqlite3_finalize(stmt)
			if step_rc != SQLITE_DONE {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Step_Failed
			}
		}
		if len(inp.notebook_type) > 0 {
			stmt: ^SQLite3_Stmt
			sql: cstring = `
INSERT OR REPLACE INTO notebook_entry_meta (
	resource_id, local_id, note_type, access_tier,
	acl_mask, temporal_start, temporal_end, epistemic_state
) VALUES (?1, ?2, ?3, 'domain_shared', ?4, ?5, ?6, ?7);
`
			if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Exec_Failed
			}
			sqlite3_bind_int64(stmt, 1, c.int64_t(res_id))
			bc1_bind_text(stmt, 2, inp.resource_key)
			bc1_bind_text(stmt, 3, inp.notebook_type)
			sqlite3_bind_int64(stmt, 4, c.int64_t(inp.acl_mask))
			sqlite3_bind_int64(stmt, 5, c.int64_t(inp.temporal_start))
			sqlite3_bind_int64(stmt, 6, c.int64_t(inp.temporal_end))
			bc1_bind_text(stmt, 7, epistemic)
			step_rc := sqlite3_step(stmt)
			sqlite3_finalize(stmt)
			if step_rc != SQLITE_DONE {
				commit_receipt_destroy(&receipt)
				return {}, .Sqlite_Step_Failed
			}
		}

		batch_res_map[inp.resource_key] = Batch_Res{res_id = res_id, rev_id = rev_id}
		receipt.resource_ids[idx] = res_id
		receipt.revision_ids[idx] = rev_id
		receipt.payload_ids[idx] = payload_id
	}

	// 3d. Insert relation rows (supporting cyclic/forward DEFERRABLE FKs)
	for rel in relations {
		src_res_id: i64 = 0
		dst_res_id: i64 = 0
		if b_s, ok_s := batch_res_map[rel.src_resource_key]; ok_s {
			src_res_id = b_s.res_id
		} else {
			id_s, _, found_s, _ := bc1_lookup_resource_by_key(v.db, rel.src_resource_key)
			if !found_s {
				commit_receipt_destroy(&receipt)
				return {}, .Not_Found
			}
			src_res_id = id_s
		}
		if b_d, ok_d := batch_res_map[rel.dst_resource_key]; ok_d {
			dst_res_id = b_d.res_id
		} else {
			id_d, _, found_d, _ := bc1_lookup_resource_by_key(v.db, rel.dst_resource_key)
			if !found_d {
				commit_receipt_destroy(&receipt)
				return {}, .Not_Found
			}
			dst_res_id = id_d
		}

		stmt: ^SQLite3_Stmt
		sql: cstring = `
INSERT INTO relation (
	src_resource_id, dst_resource_id, relation_kind,
	src_revision_id, dst_revision_id, commit_id, weight,
	acl_mask, temporal_start, temporal_end, epistemic_state, metadata_json
) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12);
`
		if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Exec_Failed
		}
		rel_ep := rel.epistemic_state if len(rel.epistemic_state) > 0 else "proposed"
		rel_mj := rel.metadata_json if len(rel.metadata_json) > 0 else "{}"
		sqlite3_bind_int64(stmt, 1, c.int64_t(src_res_id))
		sqlite3_bind_int64(stmt, 2, c.int64_t(dst_res_id))
		bc1_bind_text(stmt, 3, rel.relation_kind)
		if rel.src_revision_id > 0 {
			sqlite3_bind_int64(stmt, 4, c.int64_t(rel.src_revision_id))
		} else {
			sqlite3_bind_null(stmt, 4)
		}
		if rel.dst_revision_id > 0 {
			sqlite3_bind_int64(stmt, 5, c.int64_t(rel.dst_revision_id))
		} else {
			sqlite3_bind_null(stmt, 5)
		}
		sqlite3_bind_int64(stmt, 6, c.int64_t(commit_id))
		sqlite3_bind_double(stmt, 7, c.double(rel.weight))
		sqlite3_bind_int64(stmt, 8, c.int64_t(rel.acl_mask))
		sqlite3_bind_int64(stmt, 9, c.int64_t(rel.temporal_start))
		sqlite3_bind_int64(stmt, 10, c.int64_t(rel.temporal_end))
		bc1_bind_text(stmt, 11, rel_ep)
		bc1_bind_text(stmt, 12, rel_mj)

		step_rc := sqlite3_step(stmt)
		sqlite3_finalize(stmt)
		if step_rc != SQLITE_DONE {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Constraint_Failed
		}
	}

	// 3e. Insert dependency_edge_record rows
	for edge in dep_edges {
		stmt: ^SQLite3_Stmt
		sql: cstring = "INSERT INTO dependency_edge_record (src_kind, src_id, dst_kind, dst_id, edge_kind, commit_id, metadata_json) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7);"
		if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Exec_Failed
		}
		mj := edge.metadata_json if len(edge.metadata_json) > 0 else "{}"
		bc1_bind_text(stmt, 1, edge.src_kind)
		bc1_bind_text(stmt, 2, edge.src_id)
		bc1_bind_text(stmt, 3, edge.dst_kind)
		bc1_bind_text(stmt, 4, edge.dst_id)
		bc1_bind_text(stmt, 5, edge.edge_kind)
		sqlite3_bind_int64(stmt, 6, c.int64_t(commit_id))
		bc1_bind_text(stmt, 7, mj)

		step_rc := sqlite3_step(stmt)
		sqlite3_finalize(stmt)
		if step_rc != SQLITE_DONE {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Step_Failed
		}
	}

	// 3f. Advance vault_state HWM atomically inside the same TX
	{
		stmt: ^SQLite3_Stmt
		sql: cstring = `
UPDATE vault_state SET
	active_pack_id   = ?1,
	hwm_offset       = ?2,
	latest_commit_id = ?3,
	active_bao_id    = ?4,
	bao_hwm_offset   = ?5,
	next_commit_seq  = ?6
WHERE id = 1;
`
		if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Exec_Failed
		}
		sqlite3_bind_int64(stmt, 1, c.int64_t(cur_pack_id))
		sqlite3_bind_int64(stmt, 2, c.int64_t(cur_pack_off))
		sqlite3_bind_int64(stmt, 3, c.int64_t(commit_id))
		sqlite3_bind_int64(stmt, 4, c.int64_t(cur_bao_id))
		sqlite3_bind_int64(stmt, 5, c.int64_t(cur_bao_off))
		sqlite3_bind_int64(stmt, 6, c.int64_t(commit_seq + 1))

		step_rc := sqlite3_step(stmt)
		sqlite3_finalize(stmt)
		if step_rc != SQLITE_DONE {
			commit_receipt_destroy(&receipt)
			return {}, .Sqlite_Step_Failed
		}
	}

	// 3g. COMMIT (evaluates all DEFERRABLE foreign keys atomically)
	if err := bc1_exec_sql(v.db, "COMMIT;"); err != .None {
		commit_receipt_destroy(&receipt)
		return {}, .Sqlite_Constraint_Failed
	}
	tx_failed = false

	// Commit succeeded: update in-memory state
	v.state.active_pack_id = cur_pack_id
	v.state.hwm_offset = cur_pack_off
	v.state.latest_commit_id = commit_id
	v.state.active_bao_id = cur_bao_id
	v.state.bao_hwm_offset = cur_bao_off
	v.state.next_commit_seq = commit_seq + 1
	v.active_pack_frame_count = cur_frame_count
	v.active_pack_cum_hash = cur_cum_hash

	receipt.active_pack_id = cur_pack_id
	receipt.hwm_offset = cur_pack_off
	return receipt, .None
}

// ── Lazy Verified Excerpt Resolver (Raw Frame + FastCDC + Bao O(log N)) ──────

vault_resolve_excerpt :: proc(
	v: ^Vault,
	rev_id: i64,
	start_byte: u64,
	end_byte: u64,
	policy: ps.Read_Policy = .Require_Current,
	verify_integrity: bool = true,
	session: ^Read_Session = nil,
	allocator := context.allocator,
) -> ([]u8, ps.Resolve_Status) {
	if v == nil || v.db == nil || rev_id <= 0 do return nil, .Unbound
	sync.rw_mutex_shared_guard(&v.rw_lock)

	meta, lk_status := bc1_lookup_revision_meta(v.db, rev_id)
	if lk_status != .Ok do return nil, lk_status

	if meta.is_withdrawn do return nil, .Withdrawn
	if policy == .Require_Current && !meta.is_current {
		return nil, .Stale
	}
	if start_byte > end_byte || end_byte > meta.byte_length {
		return nil, .Out_Of_Bounds
	}

	loc := meta.locator
	if loc.storage_kind == .Raw_Frame {
		full, r_err := bc0_read_frame_overlapped(
			v, loc.pack_id, loc.pack_offset, loc.blake3_root, verify_integrity, session, context.allocator,
		)
		if r_err != .None {
			return nil, .Digest_Mismatch if r_err == .Digest_Mismatch else .Unbound
		}
		defer delete(full)

		if verify_integrity && loc.digest_alg == .Sha256 {
			if compute_sha256(full) != loc.digest {
				return nil, .Digest_Mismatch
			}
		}
		if meta.is_utf8_text {
			if !ps.is_utf8_boundary(full, u32(start_byte)) || !ps.is_utf8_boundary(full, u32(end_byte)) {
				return nil, .Invalid_Utf8_Boundary
			}
		}
		out := make([]u8, int(end_byte - start_byte), allocator)
		copy(out, full[int(start_byte):int(end_byte)])
		return out, .Ok
	}

	// FastCDC Chunk-DAG Recipe + O(log N) Bao Merkle Proof Verification
	recipe_raw, r_err := bc0_read_frame_overlapped(
		v, loc.pack_id, loc.pack_offset, {}, verify_integrity, session, context.allocator,
	)
	if r_err != .None {
		return nil, .Digest_Mismatch if r_err == .Digest_Mismatch else .Unbound
	}
	defer delete(recipe_raw)

	rhdr, entries, dec_err := bc0_decode_recipe(recipe_raw)
	if dec_err != .None || rhdr.total_byte_len != loc.byte_length || rhdr.blake3_root != loc.blake3_root {
		return nil, .Digest_Mismatch
	}

	if start_byte == end_byte {
		return make([]u8, 0, allocator), .Ok
	}

	lo_chunk := start_byte / BAO_LEAF_SIZE
	hi_chunk := (end_byte - 1) / BAO_LEAF_SIZE
	// If checking UTF-8 boundary at end_byte and end_byte aligns on 1024 inside payload, include next byte's chunk
	read_hi_chunk := hi_chunk
	if meta.is_utf8_text && end_byte < loc.byte_length && (end_byte % BAO_LEAF_SIZE) == 0 {
		read_hi_chunk = end_byte / BAO_LEAF_SIZE
	}

	read_start := lo_chunk * BAO_LEAF_SIZE
	read_end := min(loc.byte_length, (read_hi_chunk + 1) * BAO_LEAF_SIZE)
	leaf_buf := make([]u8, int(read_end - read_start), context.allocator)
	defer delete(leaf_buf)

	if span_err := bc0_read_recipe_span(v, entries, read_start, read_end, session, leaf_buf); span_err != .None {
		return nil, .Unbound
	}

	if verify_integrity {
		bao_h, b_err := bc0_get_bao_reader(v, loc.bao_id)
		if b_err != .None do return nil, .Unbound

		// Note: bao_verify_range checks chunks [lo_chunk .. hi_chunk] (or read_hi_chunk)
		bao_leaf_end := min(loc.byte_length, (hi_chunk + 1) * BAO_LEAF_SIZE)
		_, bv_err := bao_verify_range(
			bao_h, session, loc.bao_offset, loc.byte_length, loc.blake3_root,
			start_byte, end_byte, leaf_buf[:int(bao_leaf_end - read_start)],
		)
		if bv_err != .None {
			return nil, .Digest_Mismatch
		}
	}

	if meta.is_utf8_text {
		rel_s := int(start_byte - read_start)
		rel_e := int(end_byte - read_start)
		if (leaf_buf[rel_s] & 0xC0) == 0x80 {
			return nil, .Invalid_Utf8_Boundary
		}
		if end_byte < loc.byte_length && (leaf_buf[rel_e] & 0xC0) == 0x80 {
			return nil, .Invalid_Utf8_Boundary
		}
	}

	out := make([]u8, int(end_byte - start_byte), allocator)
	rel_s := int(start_byte - read_start)
	rel_e := int(end_byte - read_start)
	copy(out, leaf_buf[rel_s:rel_e])
	return out, .Ok
}

vault_read_full :: proc(
	v: ^Vault,
	rev_id: i64,
	policy: ps.Read_Policy = .Require_Current,
	verify_integrity: bool = true,
	session: ^Read_Session = nil,
	allocator := context.allocator,
) -> ([]u8, ps.Resolve_Status) {
	if v == nil || v.db == nil || rev_id <= 0 do return nil, .Unbound
	meta, lk_status := bc1_lookup_revision_meta(v.db, rev_id)
	if lk_status != .Ok do return nil, lk_status
	return vault_resolve_excerpt(v, rev_id, 0, meta.byte_length, policy, verify_integrity, session, allocator)
}

// Reads one current, non-chunked BC0 payload into caller-owned storage without
// allocating a temporary payload slice. This is intended for bounded exact
// rerank reads where each candidate has its own small raw frame.
vault_read_raw_frame_into :: proc(
	v: ^Vault,
	rev_id: i64,
	destination: []u8,
	policy: ps.Read_Policy = .Require_Current,
	verify_integrity: bool = true,
	session: ^Read_Session = nil,
) -> (bytes_read: int, status: ps.Resolve_Status) {
	if v == nil || v.db == nil || rev_id <= 0 do return 0, .Unbound
	sync.rw_mutex_shared_guard(&v.rw_lock)
	meta, lookup_status := bc1_lookup_revision_meta(v.db, rev_id)
	if lookup_status != .Ok do return 0, lookup_status
	if meta.is_withdrawn do return 0, .Withdrawn
	if policy == .Require_Current && !meta.is_current do return 0, .Stale
	return bc0_read_raw_locator_into(v, meta.locator, meta.byte_length, destination, verify_integrity, session)
}

// Resolves the immutable BC0 address for an exact-rerank frame during index
// construction. Store the returned locator in the derived index so query-time
// reranking does not issue a BC1/SQLite lookup for each candidate.
vault_raw_locator_for_revision :: proc(
	v: ^Vault,
	rev_id: i64,
	policy: ps.Read_Policy = .Require_Current,
) -> (locator: Payload_Locator, byte_length: u64, status: ps.Resolve_Status) {
	if v == nil || v.db == nil || rev_id <= 0 do return {}, 0, .Unbound
	sync.rw_mutex_shared_guard(&v.rw_lock)
	meta, lookup_status := bc1_lookup_revision_meta(v.db, rev_id)
	if lookup_status != .Ok do return {}, 0, lookup_status
	if meta.is_withdrawn do return {}, 0, .Withdrawn
	if policy == .Require_Current && !meta.is_current do return {}, 0, .Stale
	if meta.locator.storage_kind != .Raw_Frame do return {}, 0, .Unbound
	return meta.locator, meta.byte_length, .Ok
}

// Direct BC0 read using a previously resolved immutable locator. This is the
// query-time API for a sealed FBTQ01 index: it performs no SQLite lookup.
vault_read_raw_locator_into :: proc(
	v: ^Vault,
	locator: Payload_Locator,
	byte_length: u64,
	destination: []u8,
	verify_integrity: bool = true,
	session: ^Read_Session = nil,
) -> (int, ps.Resolve_Status) {
	if v == nil || v.db == nil do return 0, .Unbound
	sync.rw_mutex_shared_guard(&v.rw_lock)
	return bc0_read_raw_locator_into(v, locator, byte_length, destination, verify_integrity, session)
}

bc0_read_raw_locator_into :: proc(
	v: ^Vault,
	locator: Payload_Locator,
	byte_length: u64,
	destination: []u8,
	verify_integrity: bool,
	session: ^Read_Session,
) -> (int, ps.Resolve_Status) {
	if locator.storage_kind != .Raw_Frame || byte_length > u64(max(int)) do return 0, .Unbound
	byte_count := int(byte_length)
	if len(destination) < byte_count do return 0, .Out_Of_Bounds
	handle, open_err := bc0_get_pack_reader(v, locator.pack_id)
	if open_err != .None do return 0, .Unbound
	header: Pack_Frame_Header
	header_bytes := (^[size_of(Pack_Frame_Header)]u8)(&header)[:]
	if read_err := win_read_positional(handle, session, locator.pack_offset, header_bytes); read_err != .None {
		return 0, .Unbound
	}
	if header.magic != KFRM_MAGIC || header.flags != FRAME_FLAG_NONE || header.byte_len != byte_length {
		return 0, .Digest_Mismatch
	}
	if header.blake3_32 != locator.blake3_root do return 0, .Digest_Mismatch
	if byte_count > 0 {
		if read_err := win_read_positional(handle, session, locator.pack_offset + FRAME_HEADER_SIZE, destination[:byte_count]); read_err != .None {
			return 0, .Unbound
		}
	}
	if verify_integrity {
		actual_b3 := ps.blake3_hash(destination[:byte_count])
		if actual_b3 != header.blake3_32 do return 0, .Digest_Mismatch
		if locator.digest_alg == .Sha256 && compute_sha256(destination[:byte_count]) != locator.digest {
			return 0, .Digest_Mismatch
		}
	}
	return byte_count, .Ok
}

// ── Withdrawal, Maintenance & Epoch Operations ───────────────────────────────

vault_withdraw_revision :: proc(v: ^Vault, rev_id: i64) -> bool {
	if v == nil || v.db == nil || rev_id <= 0 do return false
	sync.rw_mutex_guard(&v.rw_lock)

	if err := bc1_exec_sql(v.db, "BEGIN IMMEDIATE;"); err != .None do return false
	stmt: ^SQLite3_Stmt
	sql: cstring = "UPDATE revision SET is_withdrawn = 1 WHERE revision_id = ?1;"
	if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
		_ = bc1_exec_sql(v.db, "ROLLBACK;")
		return false
	}
	sqlite3_bind_int64(stmt, 1, c.int64_t(rev_id))
	rc := sqlite3_step(stmt)
	sqlite3_finalize(stmt)
	if rc != SQLITE_DONE || sqlite3_changes(v.db) == 0 {
		_ = bc1_exec_sql(v.db, "ROLLBACK;")
		return false
	}
	_ = bc1_exec_sql(v.db, "COMMIT;")
	return true
}

vault_set_maintenance_state :: proc(v: ^Vault, key: string, value_text: string, value_int: i64) -> Vault_Error {
	if v == nil || v.db == nil do return .Invalid_Argument
	sync.rw_mutex_guard(&v.rw_lock)

	now_ns := i64(time.to_unix_nanoseconds(time.now()))
	stmt: ^SQLite3_Stmt
	sql: cstring = "INSERT OR REPLACE INTO maintenance_state (key, value_text, value_int, updated_commit_id, updated_ns) VALUES (?1, ?2, ?3, ?4, ?5);"
	if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
		return .Sqlite_Exec_Failed
	}
	defer sqlite3_finalize(stmt)

	bc1_bind_text(stmt, 1, key)
	bc1_bind_text(stmt, 2, value_text)
	sqlite3_bind_int64(stmt, 3, c.int64_t(value_int))
	sqlite3_bind_int64(stmt, 4, c.int64_t(v.state.latest_commit_id))
	sqlite3_bind_int64(stmt, 5, c.int64_t(now_ns))

	if sqlite3_step(stmt) != SQLITE_DONE do return .Sqlite_Step_Failed
	return .None
}

vault_get_maintenance_state :: proc(v: ^Vault, key: string, allocator := context.allocator) -> (string, i64, bool) {
	if v == nil || v.db == nil do return "", 0, false
	sync.rw_mutex_shared_guard(&v.rw_lock)

	stmt: ^SQLite3_Stmt
	sql: cstring = "SELECT value_text, value_int FROM maintenance_state WHERE key = ?1 LIMIT 1;"
	if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
		return "", 0, false
	}
	defer sqlite3_finalize(stmt)

	bc1_bind_text(stmt, 1, key)
	if sqlite3_step(stmt) != SQLITE_ROW do return "", 0, false
	return bc1_col_string(stmt, 0, allocator), i64(sqlite3_column_int64(stmt, 1)), true
}

vault_bump_epoch :: proc(v: ^Vault) -> (i64, Vault_Error) {
	if v == nil || v.db == nil do return 0, .Invalid_Argument
	sync.rw_mutex_guard(&v.rw_lock)

	if err := bc1_exec_sql(v.db, "BEGIN IMMEDIATE;"); err != .None do return 0, err
	new_epoch := v.state.vault_epoch + 1
	stmt: ^SQLite3_Stmt
	sql: cstring = "UPDATE vault_state SET vault_epoch = ?1 WHERE id = 1;"
	if sqlite3_prepare_v2(v.db, sql, -1, &stmt, nil) != SQLITE_OK {
		_ = bc1_exec_sql(v.db, "ROLLBACK;")
		return 0, .Sqlite_Exec_Failed
	}
	sqlite3_bind_int64(stmt, 1, c.int64_t(new_epoch))
	rc := sqlite3_step(stmt)
	sqlite3_finalize(stmt)
	if rc != SQLITE_DONE {
		_ = bc1_exec_sql(v.db, "ROLLBACK;")
		return 0, .Sqlite_Step_Failed
	}
	if err := bc1_exec_sql(v.db, "COMMIT;"); err != .None {
		_ = bc1_exec_sql(v.db, "ROLLBACK;")
		return 0, err
	}
	v.state.vault_epoch = new_epoch
	return new_epoch, .None
}
