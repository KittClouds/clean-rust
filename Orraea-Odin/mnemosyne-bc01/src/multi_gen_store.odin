package mnemosyne_bc01

import "core:fmt"
import "core:sys/windows"
import cbwa "../../cbwa-v2/src"

A004_MAX_GENERATIONS :: 16
A004_MAX_TOTAL_RECORDS :: 4096
A004_MAX_CACHE_SLOTS :: 8
A004_CACHE_PAYLOAD_CAP :: 4096
A004_MANIFEST_MAGIC :: [8]u8{'M', 'N', 'M', 'A', 'N', '0', '0', '4'}
A004_MANIFEST_HEADER_BYTES :: 64
A004_MANIFEST_GEN_BYTES :: 160
A004_MANIFEST_DIGEST_BYTES :: 32

Store_Error :: enum u8 {
	None,
	Capacity,
	Bad_Sequence,
	Bad_Record,
	Bad_Retraction,
	Io,
	Wire,
	Chain,
	Manifest,
	Wal,
	Boundary,
	Stale_Tick,
}

Retraction_Ref :: struct {
	record_seq: u64,
	target_seq: u64,
}

Shared_Cache_Slot :: struct {
	valid:               bool,
	gen_id:              u64,
	cold_archive_digest: [32]u8,
	chunk_idx:           u32,
	payload_len:         u32,
	lru_stamp:           u64,
	raw_buf:             []u8,
}

Sealed_Gen_Meta :: struct {
	gen_id:           u64,
	first_seq:        u64,
	record_count:     u32,
	file_total_bytes: u64,
	envelope:         cbwa.Sealed_Gen_Envelope,
	entry_state:      Boundary_Checkpoint,
	exit_state:       Boundary_Checkpoint,
	chunk_count:      u32,
	chunks:           [A004_MAX_CHUNKS_PER_GEN]Chunk_Index_Entry,
	retractions:      [A004_MAX_RECORDS_PER_GEN]Retraction_Ref,
	retraction_count: u32,
	handle:           windows.HANDLE,
}

Store_Telemetry :: struct {
	query_chunk_reads: u64,
	query_sha_checks:  u64,
	cache_hits:        u64,
	cache_misses:      u64,
	chunks_by_gen:     [A004_MAX_GENERATIONS]u32,
	last_start_gen:    u32,
	last_start_seq:    u64,
}

Multi_Gen_Store :: struct {
	directory:              string,
	gen_count:              u32,
	active_gen_id:          u64,
	active_first_seq:       u64,
	next_seq:               u64,
	payload_cap:            u32,
	gens:                   [A004_MAX_GENERATIONS]Sealed_Gen_Meta,
	active_entry:           Boundary_Checkpoint,
	active_records:         [A004_MAX_RECORDS_PER_GEN]Cold_H_Record,
	active_count:           u32,
	active_retractions:     [A004_MAX_RECORDS_PER_GEN]Retraction_Ref,
	active_retraction_count: u32,
	read_event:             windows.HANDLE,
	cache:                  [A004_MAX_CACHE_SLOTS]Shared_Cache_Slot,
	cache_storage:          []u8,
	cache_slots:            u32,
	lru_clock:              u64,
	overlay:                Retraction_Bitset,
	replay_active:          [A004_MAX_TOTAL_RECORDS]bool,
	replay_root:            [A004_MAX_TOTAL_RECORDS]u8,
	replay_outcome:         [A004_MAX_TOTAL_RECORDS]u16,
	telemetry:              Store_Telemetry,
	initialized:            bool,
}

Multi_Query_Result :: struct {
	checkpoint:    Boundary_Checkpoint,
	root1_predictive: Rat128,
	start_gen:     u32,
	start_seq:     u64,
	status:        Store_Error,
}

@(private)
store_path :: proc(store: ^Multi_Gen_Store, name: string) -> string {
	return fmt.tprintf("%s\\%s", store.directory, name)
}

@(private)
store_gen_name :: proc(index: u32, suffix: string) -> string {
	return fmt.tprintf("gen_%04d.%s", index, suffix)
}

@(private)
store_read_at :: proc(store: ^Multi_Gen_Store, handle: windows.HANDLE, offset: u64, dst: []u8) -> bool {
	if handle == nil || handle == windows.INVALID_HANDLE_VALUE || store.read_event == nil do return false
	total := 0
	for total < len(dst) {
		ov: windows.OVERLAPPED
		ov.OffsetFull = offset+u64(total)
		ov.hEvent = store.read_event
		windows.ResetEvent(store.read_event)
		read: windows.DWORD
		count := windows.DWORD(min(len(dst)-total, 0x4000_0000))
		ok := windows.ReadFile(handle, raw_data(dst[total:]), count, &read, &ov)
		if !ok {
			if windows.GetLastError() != windows.ERROR_IO_PENDING || !windows.GetOverlappedResult(handle, &ov, &read, windows.TRUE) do return false
		}
		if read == 0 do return false
		total += int(read)
	}
	return true
}

@(private)
store_open_handle :: proc(path: string) -> windows.HANDLE {
	wide: [4096]u16
	wpath := windows.utf8_to_wstring_buf(wide[:], path)
	if wpath == nil do return nil
	return windows.CreateFileW(wpath, windows.GENERIC_READ, windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE|windows.FILE_SHARE_DELETE, nil, windows.OPEN_EXISTING, windows.FILE_FLAG_OVERLAPPED|windows.FILE_FLAG_RANDOM_ACCESS, nil)
}

@(private)
store_lru_tick :: proc(store: ^Multi_Gen_Store) -> u64 {
	if store.lru_clock == max(u64) {
		minimum := max(u64)
		for i in 0..<int(store.cache_slots) {
			if store.cache[i].valid && store.cache[i].lru_stamp < minimum do minimum = store.cache[i].lru_stamp
		}
		if minimum == max(u64) { store.lru_clock = 0 }
		else {
			for i in 0..<int(store.cache_slots) {
				if store.cache[i].valid do store.cache[i].lru_stamp -= minimum
			}
			store.lru_clock -= minimum
		}
	}
	store.lru_clock += 1
	return store.lru_clock
}

@(private)
store_init_resources :: proc(store: ^Multi_Gen_Store, directory: string, payload_cap: u32, cache_slots: u32) -> Store_Error {
	if store == nil || cache_slots > A004_MAX_CACHE_SLOTS || payload_cap < RECORD_BYTES || payload_cap > A004_CACHE_PAYLOAD_CAP do return .Capacity
	store^ = {}
	store.directory = directory
	store.payload_cap = payload_cap
	store.cache_slots = cache_slots
	store.active_gen_id = 1
	store.read_event = windows.CreateEventW(nil, windows.TRUE, windows.FALSE, nil)
	if store.read_event == nil || store.read_event == windows.INVALID_HANDLE_VALUE do return .Io
	chunk_bytes := CHUNK_HEADER_BYTES+int(payload_cap)
	if cache_slots > 0 {
		store.cache_storage = make([]u8, int(cache_slots)*chunk_bytes, context.allocator)
		for i in 0..<int(cache_slots) do store.cache[i].raw_buf = store.cache_storage[i*chunk_bytes:(i+1)*chunk_bytes]
	}
	overlay, ok := overlay_init(A004_MAX_TOTAL_RECORDS)
	if !ok { multi_gen_destroy(store); return .Capacity }
	store.overlay = overlay
	store.initialized = true
	return .None
}

multi_gen_init :: proc(store: ^Multi_Gen_Store, directory: string, payload_cap: u32, cache_slots: u32) -> Store_Error {
	if err := store_init_resources(store, directory, payload_cap, cache_slots); err != .None do return err
	active_wal := store_path(store, store_gen_name(0, "wal"))
	if !write_file_sync(active_wal, {}) { multi_gen_destroy(store); return .Io }
	if !store_write_manifest(store) { multi_gen_destroy(store); return .Manifest }
	return .None
}

multi_gen_destroy :: proc(store: ^Multi_Gen_Store) {
	if store == nil do return
	for i in 0..<int(store.gen_count) {
		if store.gens[i].handle != nil && store.gens[i].handle != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(store.gens[i].handle)
	}
	if store.read_event != nil && store.read_event != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(store.read_event)
	if len(store.cache_storage) > 0 do delete(store.cache_storage)
	overlay_destroy(&store.overlay)
	store^ = {}
}

@(private)
store_load_sealed :: proc(store: ^Multi_Gen_Store, path: string, first_seq: u64, entry_state: Boundary_Checkpoint, expected_parent: Expected_Gen_Parent) -> (meta: Sealed_Gen_Meta, status: Store_Error) {
	parent := expected_parent
	reader, reader_status := cold_h_open(path, 0, &parent)
	if reader_status != .Ok do return {}, .Wire
	defer cold_h_close(&reader)
	if len(reader.chunks) > A004_MAX_CHUNKS_PER_GEN || reader.header.record_count > u32(A004_MAX_RECORDS_PER_GEN) do return {}, .Capacity
	meta.gen_id = reader.envelope.gen_id
	meta.first_seq = first_seq
	meta.record_count = reader.header.record_count
	meta.file_total_bytes = reader.header.file_total_bytes
	meta.envelope = reader.envelope
	meta.entry_state = entry_state
	meta.chunk_count = u32(len(reader.chunks))
	for i in 0..<len(reader.chunks) do meta.chunks[i] = reader.chunks[i]
	meta.handle = store_open_handle(path)
	if meta.handle == nil || meta.handle == windows.INVALID_HANDLE_VALUE do return {}, .Io
	return meta, .None
}

@(private)
store_read_chunk :: proc(store: ^Multi_Gen_Store, gen_idx, chunk_idx: u32) -> (payload: []u8, status: Store_Error) {
	if gen_idx >= store.gen_count || chunk_idx >= store.gens[gen_idx].chunk_count do return nil, .Wire
	gen := &store.gens[gen_idx]
	entry := &gen.chunks[chunk_idx]
	for i in 0..<int(store.cache_slots) {
		slot := &store.cache[i]
		if slot.valid && slot.gen_id == gen.gen_id && slot.cold_archive_digest == gen.envelope.cold_archive_digest && slot.chunk_idx == chunk_idx {
			slot.lru_stamp = store_lru_tick(store)
			store.telemetry.cache_hits += 1
			return slot.raw_buf[CHUNK_HEADER_BYTES:CHUNK_HEADER_BYTES+int(slot.payload_len)], .None
		}
	}
	if store.cache_slots == 0 do return nil, .Capacity
	store.telemetry.cache_misses += 1
	chosen := &store.cache[0]
	for i in 0..<int(store.cache_slots) {
		if !store.cache[i].valid { chosen = &store.cache[i]; break }
		if store.cache[i].lru_stamp < chosen.lru_stamp do chosen = &store.cache[i]
	}
	chosen.valid = false
	read_len := CHUNK_HEADER_BYTES+int(entry.payload_len)
	if read_len > len(chosen.raw_buf) || !store_read_at(store, gen.handle, entry.offset, chosen.raw_buf[:read_len]) do return nil, .Io
	store.telemetry.query_chunk_reads += 1
	store.telemetry.chunks_by_gen[gen_idx] += 1
	store.telemetry.query_sha_checks += 1
	chunk := chosen.raw_buf[:read_len]
	hdr := chunk[:CHUNK_HEADER_BYTES]
	magic := CHUNK_MAGIC
	if !equal_bytes(hdr[0:8], magic[:]) || get_u32_le(hdr, 8) != entry.index ||
		get_u32_le(hdr, 12) != entry.record_count || get_u32_le(hdr, 16) != entry.payload_len ||
		get_u32_le(hdr, 20) != 0 || !equal_bytes(hdr[24:56], entry.digest[:]) || !all_zero(hdr[56:64]) {
		return nil, .Wire
	}
	payload = chunk[CHUNK_HEADER_BYTES:read_len]
	if a004_sha256_pair(hdr[0:24], payload) != entry.digest do return nil, .Wire
	chosen.gen_id = gen.gen_id
	chosen.cold_archive_digest = gen.envelope.cold_archive_digest
	chosen.chunk_idx = chunk_idx
	chosen.payload_len = entry.payload_len
	chosen.lru_stamp = store_lru_tick(store)
	chosen.valid = true
	return payload, .None
}

@(private)
store_record_at :: proc(store: ^Multi_Gen_Store, gen_idx, local_index: u32) -> (record: Cold_H_Record, status: Store_Error) {
	if gen_idx >= store.gen_count || local_index >= store.gens[gen_idx].record_count do return {}, .Wire
	gen := &store.gens[gen_idx]
	for chunk_idx in 0..<gen.chunk_count {
		entry := &gen.chunks[chunk_idx]
		if local_index < entry.first_seq || local_index >= entry.first_seq+entry.record_count do continue
		payload, read_status := store_read_chunk(store, gen_idx, chunk_idx)
		if read_status != .None do return {}, read_status
		decoded, ok := reader_get_record(payload, local_index-entry.first_seq)
		if !ok || decoded.seq != gen.first_seq+u64(local_index) do return {}, .Wire
		return decoded, .None
	}
	return {}, .Wire
}

@(private)
store_record_by_seq :: proc(store: ^Multi_Gen_Store, seq: u64) -> (record: Cold_H_Record, status: Store_Error) {
	if seq >= store.next_seq do return {}, .Bad_Sequence
	if seq >= store.active_first_seq {
		local := seq-store.active_first_seq
		if local >= u64(store.active_count) do return {}, .Bad_Sequence
		record = store.active_records[int(local)]
		if record.seq != seq do return {}, .Wire
		return record, .None
	}
	for i in 0..<int(store.gen_count) {
		gen := &store.gens[i]
		if seq >= gen.first_seq && seq < gen.first_seq+u64(gen.record_count) {
			return store_record_at(store, u32(i), u32(seq-gen.first_seq))
		}
	}
	return {}, .Bad_Sequence
}

@(private)
store_find_boundary :: proc(store: ^Multi_Gen_Store, cursor: u64) -> (start_gen: u32, start_seq: u64, checkpoint: Boundary_Checkpoint, status: Store_Error) {
	total_candidates := int(store.gen_count)+1
	for candidate := total_candidates-1; candidate >= 0; candidate -= 1 {
		seq := store.active_first_seq
		entry_state := store.active_entry
		if candidate < int(store.gen_count) {
			seq = store.gens[candidate].first_seq
			entry_state = store.gens[candidate].entry_state
		}
		if seq > cursor do continue
		crossed := false
		for j := candidate; j < int(store.gen_count) && !crossed; j += 1 {
			gen := &store.gens[j]
			for r in 0..<int(gen.retraction_count) {
				ref := gen.retractions[r]
				if ref.record_seq <= cursor && ref.record_seq >= seq && ref.target_seq < seq { crossed = true; break }
			}
		}
		if !crossed {
			for r in 0..<int(store.active_retraction_count) {
				ref := store.active_retractions[r]
				if ref.record_seq <= cursor && ref.record_seq >= seq && ref.target_seq < seq { crossed = true; break }
			}
		}
		if !crossed do return u32(candidate), seq, entry_state, .None
	}
	return 0, 0, {}, .Boundary
}

@(private)
store_apply_record :: proc(store: ^Multi_Gen_Store, record: Cold_H_Record, start_seq: u64, checkpoint: ^Boundary_Checkpoint) -> Store_Error {
	if record.seq >= A004_MAX_TOTAL_RECORDS do return .Capacity
	idx := int(record.seq)
	if record.kind == OBSERVATION_KIND {
		if record.root > 1 || record.outcome > 1 || record.seq < start_seq do return .Bad_Record
		if overlay_observe(&store.overlay, record.seq) != .None do return .Bad_Record
		store.replay_active[idx] = true
		store.replay_root[idx] = record.root
		store.replay_outcome[idx] = record.outcome
		root := int(record.root)
		checkpoint.roots[root].count += 1
		checkpoint.roots[root].successes += u64(record.outcome)
		return .None
	}
	if record.kind != RETRACTION_KIND || record.tick >= record.seq do return .Bad_Retraction
	if record.tick < start_seq do return .Boundary
	was_retracted := overlay_is_retracted(&store.overlay, record.tick)
	if overlay_apply_retraction(&store.overlay, record.seq, record.tick) != .None do return .Bad_Retraction
	if !was_retracted {
		target := int(record.tick)
		if !store.replay_active[target] do return .Bad_Retraction
		root := int(store.replay_root[target])
		checkpoint.roots[root].count -= 1
		checkpoint.roots[root].successes -= u64(store.replay_outcome[target])
		store.replay_active[target] = false
	}
	return .None
}

multi_gen_query :: proc(store: ^Multi_Gen_Store, cursor: u64) -> Multi_Query_Result {
	result: Multi_Query_Result
	if store == nil || !store.initialized || cursor >= store.next_seq || store.next_seq == 0 { result.status = .Bad_Sequence; return result }
	start_gen, start_seq, checkpoint, boundary_status := store_find_boundary(store, cursor)
	if boundary_status != .None { result.status = boundary_status; return result }
	store.telemetry.last_start_gen = start_gen
	store.telemetry.last_start_seq = start_seq
	for i in 0..<A004_MAX_TOTAL_RECORDS {
		store.replay_active[i] = false
		store.replay_root[i] = 0
		store.replay_outcome[i] = 0
	}
	overlay_reset(&store.overlay)
	for gen_idx in int(start_gen)..<int(store.gen_count) {
		gen := &store.gens[gen_idx]
		for local_idx in 0..<gen.record_count {
			record, status := store_record_at(store, u32(gen_idx), local_idx)
			if status != .None { result.status = status; return result }
			if record.seq > cursor do break
			if err := store_apply_record(store, record, start_seq, &checkpoint); err != .None { result.status = err; return result }
		}
	}
	for local_idx in 0..<store.active_count {
		record := store.active_records[local_idx]
		if record.seq > cursor do break
		if err := store_apply_record(store, record, start_seq, &checkpoint); err != .None { result.status = err; return result }
	}
	checkpoint.through_seq = cursor
	result.checkpoint = checkpoint
	result.start_gen = start_gen
	result.start_seq = start_seq
	if checkpoint.roots[1].count > u64(max(u32)) || checkpoint.roots[1].successes > u64(max(u32)) { result.status = .Capacity; return result }
	pred, rat_status := rat_make(u128(checkpoint.roots[1].successes+1), u128(checkpoint.roots[1].count+2))
	if rat_status != .Ok { result.status = .Bad_Record; return result }
	result.root1_predictive = pred
	result.status = .None
	return result
}

@(private)
store_checkpoint_equal :: proc(a, b: Boundary_Checkpoint) -> bool {
	return a.roots == b.roots
}

store_full_replay_validate :: proc(store: ^Multi_Gen_Store) -> Store_Error {
	if store == nil || !store.initialized do return .Io
	store.active_retraction_count = 0
	for i in 0..<A004_MAX_TOTAL_RECORDS {
		store.replay_active[i] = false
		store.replay_root[i] = 0
		store.replay_outcome[i] = 0
	}
	overlay_reset(&store.overlay)
	checkpoint: Boundary_Checkpoint
	expected_seq: u64 = 0
	for gen_idx in 0..<int(store.gen_count) {
		gen := &store.gens[gen_idx]
		gen.retraction_count = 0
		if !store_checkpoint_equal(checkpoint, gen.entry_state) do return .Manifest
		for local_idx in 0..<gen.record_count {
			record, status := store_record_at(store, u32(gen_idx), local_idx)
			if status != .None || record.seq != expected_seq do return .Wire
			if err := store_apply_record(store, record, 0, &checkpoint); err != .None do return err
			if record.kind == RETRACTION_KIND {
				if gen.retraction_count >= A004_MAX_RECORDS_PER_GEN do return .Capacity
				gen.retractions[gen.retraction_count] = Retraction_Ref{record.seq, record.tick}
				gen.retraction_count += 1
			}
			expected_seq += 1
		}
		if gen.record_count == 0 do return .Manifest
		checkpoint.through_seq = expected_seq-1
		if !store_checkpoint_equal(checkpoint, gen.exit_state) || checkpoint_digest(checkpoint) != gen.envelope.frontier_summary_digest do return .Manifest
	}
	for local_idx in 0..<store.active_count {
		record := store.active_records[local_idx]
		if record.seq != expected_seq do return .Wal
		if err := store_apply_record(store, record, 0, &checkpoint); err != .None do return err
		if record.kind == RETRACTION_KIND {
			if store.active_retraction_count >= A004_MAX_RECORDS_PER_GEN do return .Capacity
			store.active_retractions[store.active_retraction_count] = Retraction_Ref{record.seq, record.tick}
			store.active_retraction_count += 1
		}
		expected_seq += 1
	}
	if expected_seq != store.next_seq do return .Wal
	return .None
}

multi_gen_append :: proc(store: ^Multi_Gen_Store, record: Cold_H_Record, sync_mode: Wal_Sync_Mode) -> Store_Error {
	if store == nil || !store.initialized do return .Io
	if store.gen_count >= A004_MAX_GENERATIONS || store.active_count >= A004_MAX_RECORDS_PER_GEN || store.next_seq >= A004_MAX_TOTAL_RECORDS do return .Capacity
	if record.seq != store.next_seq do return .Bad_Sequence
	if record.kind == OBSERVATION_KIND {
		if record.root > 1 || record.outcome > 1 || record.tick != record.seq do return .Bad_Record
	} else if record.kind == RETRACTION_KIND {
		if record.tick >= record.seq || record.root != 255 || record.outcome != 0 do return .Bad_Retraction
		if store.active_retraction_count >= A004_MAX_RECORDS_PER_GEN do return .Capacity
		target, target_status := store_record_by_seq(store, record.tick)
		if target_status != .None || target.kind != OBSERVATION_KIND do return .Bad_Retraction
	} else { return .Bad_Record }
	wal_path := store_path(store, store_gen_name(store.gen_count, "wal"))
	if !wal_append_record(wal_path, store.active_gen_id, record, sync_mode) do return .Io
	store.active_records[store.active_count] = record
	store.active_count += 1
	if record.kind == RETRACTION_KIND {
		store.active_retractions[store.active_retraction_count] = Retraction_Ref{record.seq, record.tick}
		store.active_retraction_count += 1
	}
	store.next_seq += 1
	return .None
}

multi_gen_seal :: proc(store: ^Multi_Gen_Store) -> Store_Error {
	if store == nil || !store.initialized || store.active_count == 0 || store.gen_count >= A004_MAX_GENERATIONS do return .Capacity
	wal_path := store_path(store, store_gen_name(store.gen_count, "wal"))
	if !wal_flush_file(wal_path) do return .Wal
	query := multi_gen_query(store, store.next_seq-1)
	if query.status != .None do return query.status
	checkpoint := query.checkpoint
	first_seq := store.active_first_seq
	gen_base := store_gen_name(store.gen_count, "cold_H.bin")
	tmp_base := store_gen_name(store.gen_count, "cold_H.bin.tmp")
	final_path := store_path(store, gen_base)
	tmp_path := store_path(store, tmp_base)
	parent_id: u64 = 0
	parent_digest: [32]u8
	if store.gen_count > 0 {
		parent := &store.gens[store.gen_count-1]
		parent_id = parent.gen_id
		parent_digest = parent.envelope.envelope_digest
	}
	envelope, status := cold_h_seal_generation(
		tmp_path, final_path, store.active_records[:int(store.active_count)], store.active_gen_id,
		parent_id, parent_digest, store.payload_cap, checkpoint,
	)
	if status != .Ok do return .Wire
	meta, load_status := store_load_sealed(store, final_path, first_seq, store.active_entry, Expected_Gen_Parent{
		required_tier = .Revision_Capable_Crystal,
		active_parent_gen_id = parent_id,
		active_parent_digest = parent_digest,
	})
	if load_status != .None do return load_status
	meta.record_count = store.active_count
	meta.entry_state = store.active_entry
	meta.exit_state = checkpoint
	meta.envelope = envelope
	meta.retraction_count = store.active_retraction_count
	for i in 0..<int(store.active_retraction_count) do meta.retractions[i] = store.active_retractions[i]
	store.gens[store.gen_count] = meta
	store.gen_count += 1
	store.active_entry = checkpoint
	store.active_first_seq = store.next_seq
	store.active_gen_id += 1
	store.active_count = 0
	store.active_retraction_count = 0
	for i in 0..<int(store.cache_slots) do store.cache[i].valid = false
	if !store_write_manifest(store) do return .Manifest
	sealed_wal_path := store_path(store, store_gen_name(store.gen_count-1, "wal"))
	if !delete_file_if_exists(sealed_wal_path) do return .Io
	new_wal_path := store_path(store, store_gen_name(store.gen_count, "wal"))
	if !write_file_sync(new_wal_path, {}) do return .Io
	return .None
}
