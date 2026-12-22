package mnemosyne_bc01

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:sys/windows"

Store_Manifest_Status :: enum u8 {
	Ok,
	Missing,
	Torn,
	Digest_Mismatch,
	Noncanonical,
	Capacity,
}

@(private)
manifest_hash :: proc(bytes: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, digest[:])
	return
}

@(private)
manifest_write_generation :: proc(dst: []u8, gen: ^Sealed_Gen_Meta) {
	a004_put_u64(dst, 0, gen.gen_id)
	a004_put_u64(dst, 8, gen.first_seq)
	a004_put_u32(dst, 16, gen.record_count)
	a004_put_u32(dst, 20, gen.chunk_count)
	a004_put_u64(dst, 24, gen.file_total_bytes)
	digest := gen.envelope.envelope_digest
	root := gen.envelope.cold_archive_digest
	copy(dst[32:64], digest[:])
	copy(dst[64:96], root[:])
	a004_put_u64(dst, 96, gen.entry_state.roots[0].successes)
	a004_put_u64(dst, 104, gen.entry_state.roots[0].count)
	a004_put_u64(dst, 112, gen.entry_state.roots[1].successes)
	a004_put_u64(dst, 120, gen.entry_state.roots[1].count)
	a004_put_u64(dst, 128, gen.exit_state.roots[0].successes)
	a004_put_u64(dst, 136, gen.exit_state.roots[0].count)
	a004_put_u64(dst, 144, gen.exit_state.roots[1].successes)
	a004_put_u64(dst, 152, gen.exit_state.roots[1].count)
}

@(private)
manifest_encode :: proc(store: ^Multi_Gen_Store) -> []u8 {
	length := A004_MANIFEST_HEADER_BYTES+int(store.gen_count)*A004_MANIFEST_GEN_BYTES+A004_MANIFEST_DIGEST_BYTES
	bytes := make([]u8, length, context.allocator)
	for &b in bytes do b = 0
	magic := A004_MANIFEST_MAGIC
	copy(bytes[0:8], magic[:])
	a004_put_u32(bytes, 8, 1)
	a004_put_u32(bytes, 12, store.gen_count)
	a004_put_u64(bytes, 16, store.active_gen_id)
	a004_put_u64(bytes, 24, store.active_first_seq)
	a004_put_u64(bytes, 32, store.next_seq)
	a004_put_u32(bytes, 40, store.payload_cap)
	for i in 0..<int(store.gen_count) {
		lo := A004_MANIFEST_HEADER_BYTES+i*A004_MANIFEST_GEN_BYTES
		manifest_write_generation(bytes[lo:lo+A004_MANIFEST_GEN_BYTES], &store.gens[i])
	}
	digest := manifest_hash(bytes[:length-A004_MANIFEST_DIGEST_BYTES])
	copy(bytes[length-A004_MANIFEST_DIGEST_BYTES:], digest[:])
	return bytes
}

store_manifest_validate_bytes :: proc(bytes: []u8) -> Store_Manifest_Status {
	if len(bytes) < A004_MANIFEST_HEADER_BYTES+A004_MANIFEST_DIGEST_BYTES do return .Torn
	magic := A004_MANIFEST_MAGIC
	if !equal_bytes(bytes[0:8], magic[:]) || a004_get_u32(bytes, 8) != 1 do return .Noncanonical
	count := a004_get_u32(bytes, 12)
	if count > A004_MAX_GENERATIONS do return .Capacity
	expected := A004_MANIFEST_HEADER_BYTES+int(count)*A004_MANIFEST_GEN_BYTES+A004_MANIFEST_DIGEST_BYTES
	if len(bytes) != expected do return .Torn
	if !all_zero(bytes[44:A004_MANIFEST_HEADER_BYTES]) do return .Noncanonical
	digest := manifest_hash(bytes[:len(bytes)-A004_MANIFEST_DIGEST_BYTES])
	if !equal_bytes(digest[:], bytes[len(bytes)-A004_MANIFEST_DIGEST_BYTES:]) do return .Digest_Mismatch
	seq := u64(0)
	for i in 0..<int(count) {
		lo := A004_MANIFEST_HEADER_BYTES+i*A004_MANIFEST_GEN_BYTES
		row := bytes[lo:lo+A004_MANIFEST_GEN_BYTES]
		if a004_get_u64(row, 8) != seq || a004_get_u32(row, 16) == 0 ||
			a004_get_u32(row, 20) > A004_MAX_CHUNKS_PER_GEN || all_zero(row[32:64]) || all_zero(row[64:96]) {
			return .Noncanonical
		}
		seq += u64(a004_get_u32(row, 16))
	}
	if a004_get_u64(bytes, 24) != seq || a004_get_u64(bytes, 32) < seq do return .Noncanonical
	return .Ok
}

store_write_manifest :: proc(store: ^Multi_Gen_Store) -> bool {
	if store == nil || store.gen_count > A004_MAX_GENERATIONS do return false
	bytes := manifest_encode(store)
	defer delete(bytes)
	manifest := store_path(store, "MANIFEST.active")
	tmp := store_path(store, "MANIFEST.active.tmp")
	if !write_file_sync(tmp, bytes) do return false
	if store_manifest_validate_bytes(bytes) != .Ok do return false
	return rename_write_through(tmp, manifest, true)
}

store_manifest_recovery_probe :: proc(directory: string) -> Store_Manifest_Status {
	active_path := fmt.tprintf("%s\\MANIFEST.active", directory)
	tmp_path := fmt.tprintf("%s\\MANIFEST.active.tmp", directory)
	if !os.exists(active_path) {
		if !os.exists(tmp_path) do return .Missing
		tmp_bytes, err := os.read_entire_file(tmp_path, context.allocator)
		if err != nil do return .Missing
		defer delete(tmp_bytes)
		return store_manifest_validate_bytes(tmp_bytes)
	}
	bytes, err := os.read_entire_file(active_path, context.allocator)
	if err != nil do return .Missing
	defer delete(bytes)
	status := store_manifest_validate_bytes(bytes)
	if status != .Ok do return status
	if os.exists(tmp_path) {
		tmp_bytes, tmp_err := os.read_entire_file(tmp_path, context.allocator)
		if tmp_err == nil {
			defer delete(tmp_bytes)
			// A stale or torn temp is never allowed to replace an intact active manifest.
			_ = os.remove(tmp_path)
		}
	}
	return .Ok
}

@(private)
manifest_decode_checkpoint :: proc(row: []u8, offset: int, through_seq: u64) -> Boundary_Checkpoint {
	checkpoint := Boundary_Checkpoint{through_seq=through_seq}
	checkpoint.roots[0] = Root_Counts{a004_get_u64(row, offset), a004_get_u64(row, offset+8)}
	checkpoint.roots[1] = Root_Counts{a004_get_u64(row, offset+16), a004_get_u64(row, offset+24)}
	return checkpoint
}

@(private)
manifest_scan_gen_retractions :: proc(store: ^Multi_Gen_Store, gen_idx: u32) -> Store_Error {
	gen := &store.gens[gen_idx]
	gen.retraction_count = 0
	for local_idx in 0..<gen.record_count {
		record, status := store_record_at(store, gen_idx, local_idx)
		if status != .None do return status
		if record.kind == RETRACTION_KIND {
			if record.tick >= record.seq || gen.retraction_count >= A004_MAX_RECORDS_PER_GEN do return .Bad_Retraction
			gen.retractions[gen.retraction_count] = Retraction_Ref{record.seq, record.tick}
			gen.retraction_count += 1
		}
	}
	return .None
}

@(private)
manifest_load_sealed_chain :: proc(store: ^Multi_Gen_Store, bytes: []u8) -> Store_Error {
	if store_manifest_validate_bytes(bytes) != .Ok do return .Manifest
	count := a004_get_u32(bytes, 12)
	if a004_get_u32(bytes, 40) != store.payload_cap do return .Manifest
	store.gen_count = 0
	store.active_gen_id = a004_get_u64(bytes, 16)
	store.active_first_seq = a004_get_u64(bytes, 24)
	store.next_seq = a004_get_u64(bytes, 32)
	parent_id: u64 = 0
	parent_digest: [32]u8
	previous_end: u64 = 0
	for i in 0..<int(count) {
		lo := A004_MANIFEST_HEADER_BYTES+i*A004_MANIFEST_GEN_BYTES
		row := bytes[lo:lo+A004_MANIFEST_GEN_BYTES]
		gen_id := a004_get_u64(row, 0)
		first_seq := a004_get_u64(row, 8)
		record_count := a004_get_u32(row, 16)
		chunk_count := a004_get_u32(row, 20)
		file_bytes := a004_get_u64(row, 24)
		entry_through := u64(0)
		if i > 0 do entry_through = first_seq-1
		entry_state := manifest_decode_checkpoint(row, 96, entry_through)
		exit_state := manifest_decode_checkpoint(row, 128, first_seq+u64(record_count)-1)
		if first_seq != previous_end || gen_id != parent_id+1 || record_count == 0 || record_count > A004_MAX_RECORDS_PER_GEN do return .Manifest
		if i > 0 && !store_checkpoint_equal(entry_state, store.gens[i-1].exit_state) do return .Manifest
		path := store_path(store, store_gen_name(u32(i), "cold_H.bin"))
		meta, load_status := store_load_sealed(store, path, first_seq, entry_state, Expected_Gen_Parent{
			required_tier = .Revision_Capable_Crystal,
			active_parent_gen_id = parent_id,
			active_parent_digest = parent_digest,
		})
		if load_status != .None do return load_status
		stored_envelope := row[32:64]
		stored_root := row[64:96]
		if meta.gen_id != gen_id || meta.record_count != record_count || meta.chunk_count != chunk_count ||
			meta.file_total_bytes != file_bytes || !equal_bytes(meta.envelope.envelope_digest[:], stored_envelope) ||
			!equal_bytes(meta.envelope.cold_archive_digest[:], stored_root) {
			windows.CloseHandle(meta.handle)
			return .Manifest
		}
		meta.entry_state = entry_state
		meta.exit_state = exit_state
		if checkpoint_digest(exit_state) != meta.envelope.frontier_summary_digest {
			windows.CloseHandle(meta.handle)
			return .Manifest
		}
		store.gens[i] = meta
		store.gen_count += 1
		if status := manifest_scan_gen_retractions(store, u32(i)); status != .None do return status
		parent_id = meta.gen_id
		parent_digest = meta.envelope.envelope_digest
		previous_end = first_seq+u64(record_count)
	}
	if store.active_first_seq != previous_end || store.next_seq < previous_end || store.active_gen_id != parent_id+1 do return .Manifest
	if count > 0 do store.active_entry = store.gens[count-1].exit_state
	return .None
}

@(private)
manifest_recover_unlisted_seal :: proc(store: ^Multi_Gen_Store) -> Store_Error {
	final_path := store_path(store, store_gen_name(store.gen_count, "cold_H.bin"))
	tmp_path := store_path(store, store_gen_name(store.gen_count, "cold_H.bin.tmp"))
	if !os.exists(final_path) {
		if os.exists(tmp_path) && os.remove(tmp_path) != nil do return .Io
		return .None
	}
	if store.gen_count >= A004_MAX_GENERATIONS do return .Capacity
	wal_path := store_path(store, store_gen_name(store.gen_count, "wal"))
	wal_records: [A004_MAX_RECORDS_PER_GEN]Cold_H_Record
	wal_count: u32 = 0
	if os.exists(wal_path) {
		wal := wal_recover_file(wal_path, store.active_gen_id, store.active_first_seq, .Refuse_Torn_Tail, wal_records[:])
		if wal.status != .None do return .Wal
		wal_count = wal.record_count
	}
	parent_id: u64 = 0
	parent_digest: [32]u8
	if store.gen_count > 0 {
		parent_id = store.gens[store.gen_count-1].gen_id
		parent_digest = store.gens[store.gen_count-1].envelope.envelope_digest
	}
	meta, status := store_load_sealed(store, final_path, store.active_first_seq, store.active_entry, Expected_Gen_Parent{
		required_tier = .Revision_Capable_Crystal,
		active_parent_gen_id = parent_id,
		active_parent_digest = parent_digest,
	})
	if status != .None do return status
	if meta.gen_id != store.active_gen_id || meta.record_count == 0 || store.active_first_seq+u64(meta.record_count) > A004_MAX_TOTAL_RECORDS {
		windows.CloseHandle(meta.handle)
		return .Manifest
	}
	meta.exit_state = {}
	store.gens[store.gen_count] = meta
	store.gen_count += 1
	if wal_count > 0 {
		if wal_count != meta.record_count {
			windows.CloseHandle(meta.handle)
			store.gen_count -= 1
			store.gens[store.gen_count] = {}
			return .Manifest
		}
		for local_idx in 0..<int(wal_count) {
			sealed_record, record_status := store_record_at(store, store.gen_count-1, u32(local_idx))
			if record_status != .None || sealed_record != wal_records[local_idx] {
				windows.CloseHandle(meta.handle)
				store.gen_count -= 1
				store.gens[store.gen_count] = {}
				return .Manifest
			}
		}
	}
	store.active_first_seq += u64(meta.record_count)
	store.next_seq = store.active_first_seq
	if status = manifest_scan_gen_retractions(store, store.gen_count-1); status != .None do return status
	query := multi_gen_query(store, store.next_seq-1)
	if query.status != .None || checkpoint_digest(query.checkpoint) != meta.envelope.frontier_summary_digest do return .Manifest
	store.gens[store.gen_count-1].exit_state = query.checkpoint
	store.active_entry = query.checkpoint
	store.active_gen_id += 1
	if !store_write_manifest(store) do return .Manifest
	old_wal := store_path(store, store_gen_name(store.gen_count-1, "wal"))
	if !delete_file_if_exists(old_wal) do return .Io
	new_wal := store_path(store, store_gen_name(store.gen_count, "wal"))
	if !write_file_sync(new_wal, {}) do return .Io
	if os.exists(tmp_path) do _ = os.remove(tmp_path)
	return .None
}

multi_gen_open_existing :: proc(store: ^Multi_Gen_Store, directory: string, payload_cap: u32, cache_slots: u32, recovery_mode: Recovery_Mode) -> Store_Error {
	if err := store_init_resources(store, directory, payload_cap, cache_slots); err != .None do return err
	active := store_path(store, "MANIFEST.active")
	tmp := store_path(store, "MANIFEST.active.tmp")
	if !os.exists(active) {
		if !os.exists(tmp) { multi_gen_destroy(store); return .Manifest }
		tmp_bytes, tmp_err := os.read_entire_file(tmp, context.allocator)
		if tmp_err != nil { multi_gen_destroy(store); return .Manifest }
		defer delete(tmp_bytes)
		if store_manifest_validate_bytes(tmp_bytes) != .Ok || !rename_write_through(tmp, active, false) { multi_gen_destroy(store); return .Manifest }
	}
	bytes, read_err := os.read_entire_file(active, context.allocator)
	if read_err != nil { multi_gen_destroy(store); return .Manifest }
	defer delete(bytes)
	if store_manifest_recovery_probe(directory) != .Ok { multi_gen_destroy(store); return .Manifest }
	if err := manifest_load_sealed_chain(store, bytes); err != .None { multi_gen_destroy(store); return err }
	if err := manifest_recover_unlisted_seal(store); err != .None { multi_gen_destroy(store); return err }
	for i in 0..<int(store.gen_count) {
		stale := store_path(store, store_gen_name(u32(i), "wal"))
		if os.exists(stale) && !delete_file_if_exists(stale) { multi_gen_destroy(store); return .Io }
	}
	active_wal := store_path(store, store_gen_name(store.gen_count, "wal"))
	if !os.exists(active_wal) && !write_file_sync(active_wal, {}) { multi_gen_destroy(store); return .Io }
	wal := wal_recover_file(active_wal, store.active_gen_id, store.next_seq, recovery_mode, store.active_records[:])
	if wal.status != .None { multi_gen_destroy(store); return .Wal }
	store.active_count = wal.record_count
	store.next_seq += u64(store.active_count)
	store.active_retraction_count = 0
	for i in 0..<int(store.active_count) {
		record := store.active_records[i]
		if record.kind == RETRACTION_KIND {
			if store.active_retraction_count >= A004_MAX_RECORDS_PER_GEN { multi_gen_destroy(store); return .Capacity }
			store.active_retractions[store.active_retraction_count] = Retraction_Ref{record.seq, record.tick}
			store.active_retraction_count += 1
		}
	}
	if err := store_full_replay_validate(store); err != .None { multi_gen_destroy(store); return err }
	store.telemetry = {}
	return .None
}
