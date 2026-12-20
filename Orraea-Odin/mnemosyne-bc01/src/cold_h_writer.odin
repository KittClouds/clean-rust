package mnemosyne_bc01

import "core:crypto/sha2"
import "core:os"
import "core:sys/windows"
import cbwa "../../cbwa-v2/src"

A004_MAX_RECORDS_PER_GEN :: 256
A004_MAX_CHUNKS_PER_GEN :: 128
A004_DEFAULT_CHUNK_CAP :: u32(1024)

Root_Counts :: struct {
	successes: u64,
	count:     u64,
}

Boundary_Checkpoint :: struct {
	through_seq: u64,
	roots:       [2]Root_Counts,
}

Cold_Gen_Build :: struct {
	bytes:    []u8,
	envelope: cbwa.Sealed_Gen_Envelope,
	status:   Cold_H_Status,
}

@(private)
a004_sha256_single :: proc(bytes: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, digest[:])
	return
}

checkpoint_digest :: proc(checkpoint: Boundary_Checkpoint) -> (digest: [32]u8) {
	bytes: [48]u8
	for &b in bytes do b = 0
	a004_put_u64(bytes[:], 0, checkpoint.through_seq)
	for root in 0..<2 {
		a004_put_u64(bytes[:], 8+root*16, checkpoint.roots[root].successes)
		a004_put_u64(bytes[:], 16+root*16, checkpoint.roots[root].count)
	}
	return a004_sha256_single(bytes[:])
}

@(private)
a004_encode_chunk_header :: proc(bytes: []u8, chunk_idx, record_count, payload_len: u32, digest: [32]u8) {
	magic := CHUNK_MAGIC
	copy(bytes[0:8], magic[:])
	a004_put_u32(bytes, 8, chunk_idx)
	a004_put_u32(bytes, 12, record_count)
	a004_put_u32(bytes, 16, payload_len)
	a004_put_u32(bytes, 20, 0)
	d := digest
	copy(bytes[24:56], d[:])
	for i in 56..<64 do bytes[i] = 0
}

// Builds the a009-compatible immutable image. Callers own and delete bytes.
build_cold_gen_image :: proc(
	records: []Cold_H_Record,
	gen_id, parent_gen_id: u64,
	parent_digest: [32]u8,
	payload_cap: u32,
	checkpoint: Boundary_Checkpoint,
) -> Cold_Gen_Build {
	result: Cold_Gen_Build
	parent_root := parent_digest
	if payload_cap < RECORD_BYTES || payload_cap > MAX_SUPPORTED_PAYLOAD_CAP ||
		len(records) > A004_MAX_RECORDS_PER_GEN ||
		gen_id <= parent_gen_id || ((parent_gen_id == 0) != all_zero(parent_root[:])) {
		result.status = .Noncanonical_Header
		return result
	}
	per_chunk := int(payload_cap/RECORD_BYTES)
	chunk_count := 0
	if len(records) > 0 { chunk_count = (len(records)+per_chunk-1)/per_chunk }
	if chunk_count > A004_MAX_CHUNKS_PER_GEN { result.status = .Layout_Overflow; return result }
	table_bytes := chunk_count*32
	index_offset := FILE_HEADER_BYTES+ENVELOPE_BYTES
	for chunk := 0; chunk < chunk_count; chunk += 1 {
		count := min(per_chunk, len(records)-chunk*per_chunk)
		index_offset += CHUNK_HEADER_BYTES+count*int(RECORD_BYTES)
	}
	file_len := index_offset+INDEX_HEADER_BYTES+table_bytes
	image := make([]u8, file_len, context.allocator)
	for &b in image do b = 0
	digests := make([]u8, table_bytes, context.allocator)
	defer delete(digests)
	for chunk := 0; chunk < chunk_count; chunk += 1 {
		first := chunk*per_chunk
		count := min(per_chunk, len(records)-first)
		payload_len := count*int(RECORD_BYTES)
		chunk_offset := FILE_HEADER_BYTES+ENVELOPE_BYTES
		for prior := 0; prior < chunk; prior += 1 {
			prior_count := min(per_chunk, len(records)-prior*per_chunk)
			chunk_offset += CHUNK_HEADER_BYTES+prior_count*int(RECORD_BYTES)
		}
		chunk_header := image[chunk_offset:chunk_offset+CHUNK_HEADER_BYTES]
		chunk_payload := image[chunk_offset+CHUNK_HEADER_BYTES:chunk_offset+CHUNK_HEADER_BYTES+payload_len]
		for row in 0..<count {
			record := records[first+row]
			if record.seq != records[0].seq+u64(first+row) ||
				(record.kind != OBSERVATION_KIND && record.kind != RETRACTION_KIND) {
				delete(image)
				result.status = .Index_Extent_Mismatch
				return result
			}
			if !a004_encode_record(record, chunk_payload[row*int(RECORD_BYTES):(row+1)*int(RECORD_BYTES)]) {
				delete(image)
				result.status = .Index_Extent_Mismatch
				return result
			}
		}
		header_prefix: [24]u8
		for &b in header_prefix do b = 0
		magic := CHUNK_MAGIC
		copy(header_prefix[0:8], magic[:])
		a004_put_u32(header_prefix[:], 8, u32(chunk))
		a004_put_u32(header_prefix[:], 12, u32(count))
		a004_put_u32(header_prefix[:], 16, u32(payload_len))
		digest := a004_sha256_pair(header_prefix[:], chunk_payload)
		a004_encode_chunk_header(chunk_header, u32(chunk), u32(count), u32(payload_len), digest)
		copy(digests[chunk*32:(chunk+1)*32], digest[:])
	}
	root := a004_sha256_single(digests)
	index := image[index_offset:index_offset+INDEX_HEADER_BYTES]
	index_magic := INDEX_MAGIC
	copy(index[0:8], index_magic[:])
	a004_put_u32(index, 8, u32(chunk_count))
	a004_put_u32(index, 12, u32(table_bytes))
	copy(index[16:48], root[:])
	copy(image[index_offset+INDEX_HEADER_BYTES:], digests)

	envelope := cbwa.Sealed_Gen_Envelope{
		abi_version = cbwa.CBWA_ABI_V2_5,
		gen_id = gen_id,
		parent_gen_id = parent_gen_id,
		parent_envelope_digest = parent_digest,
		contract_tier = .Revision_Capable_Crystal,
		capability_loss_mask = 0,
		continuation_err_bound_micro = 0,
		event_count = u64(len(records)),
		max_causal_height = u32(len(records)),
		live_root_count = 2,
		active_law_count = 0,
		frontier_summary_digest = checkpoint_digest(checkpoint),
		cold_archive_digest = root,
	}
	envelope.envelope_digest = cbwa.compute_envelope_digest(&envelope)
	envelope_bytes := encode_sealed_envelope(&envelope)
	copy(image[FILE_HEADER_BYTES:FILE_HEADER_BYTES+ENVELOPE_BYTES], envelope_bytes[:])
	copy(image[FILE_HEADER_BYTES+ENVELOPE_BYTES-1:FILE_HEADER_BYTES+ENVELOPE_BYTES], envelope_bytes[ENVELOPE_BYTES-1:ENVELOPE_BYTES])
	header := File_Header{
		file_total_bytes = u64(file_len),
		index_offset = u64(index_offset),
		payload_chunk_cap = payload_cap,
		record_count = u32(len(records)),
		chunk_count = u32(chunk_count),
		chunk_root_digest = root,
		envelope_digest = envelope.envelope_digest,
	}
	header_bytes := encode_file_header(&header)
	copy(image[0:FILE_HEADER_BYTES], header_bytes[:])
	result.bytes = image
	result.envelope = envelope
	result.status = .Ok
	return result
}

@(private)
a004_path_wide :: proc(path: string, wide: []u16) -> windows.wstring {
	if len(wide) < 2 do return nil
	return windows.utf8_to_wstring_buf(wide, path)
}

write_file_sync :: proc(path: string, bytes: []u8) -> bool {
	wide: [4096]u16
	wpath := a004_path_wide(path, wide[:])
	if wpath == nil do return false
	h := windows.CreateFileW(wpath, windows.GENERIC_WRITE, windows.FILE_SHARE_READ, nil, windows.CREATE_ALWAYS, windows.FILE_ATTRIBUTE_NORMAL, nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return false
	defer windows.CloseHandle(h)
	written: windows.DWORD = 0
	if len(bytes) > 0 && (!windows.WriteFile(h, raw_data(bytes), windows.DWORD(len(bytes)), &written, nil) || int(written) != len(bytes)) do return false
	return bool(windows.FlushFileBuffers(h))
}

rename_write_through :: proc(from, to: string, replace: bool) -> bool {
	from_wide: [4096]u16
	to_wide: [4096]u16
	f := a004_path_wide(from, from_wide[:])
	t := a004_path_wide(to, to_wide[:])
	if f == nil || t == nil do return false
	flags := windows.MOVEFILE_WRITE_THROUGH
	if replace do flags |= windows.MOVEFILE_REPLACE_EXISTING
	return bool(windows.MoveFileExW(f, t, flags))
}

delete_file_if_exists :: proc(path: string) -> bool {
	if !os.exists(path) do return true
	return os.remove(path) == nil
}

cold_h_seal_generation :: proc(
	tmp_path, final_path: string,
	records: []Cold_H_Record,
	gen_id, parent_gen_id: u64,
	parent_digest: [32]u8,
	payload_cap: u32,
	checkpoint: Boundary_Checkpoint,
) -> (envelope: cbwa.Sealed_Gen_Envelope, status: Cold_H_Status) {
	built := build_cold_gen_image(records, gen_id, parent_gen_id, parent_digest, payload_cap, checkpoint)
	if built.status != .Ok do return {}, built.status
	defer delete(built.bytes)
	if !write_file_sync(tmp_path, built.bytes) do return {}, .Index_Extent_Mismatch
	parent := Expected_Gen_Parent{
		required_tier = .Revision_Capable_Crystal,
		active_parent_gen_id = parent_gen_id,
		active_parent_digest = parent_digest,
	}
	reader, reader_status := cold_h_open(tmp_path, 0, &parent)
	if reader_status != .Ok do return {}, .Envelope_Handoff_Rejected
	cold_h_close(&reader)
	if !rename_write_through(tmp_path, final_path, false) do return {}, .Index_Extent_Mismatch
	return built.envelope, .Ok
}
