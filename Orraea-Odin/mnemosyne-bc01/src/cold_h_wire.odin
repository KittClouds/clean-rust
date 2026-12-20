package mnemosyne_bc01

import "core:crypto/sha2"
import cbwa "../../cbwa-v2/src"

FILE_MAGIC :: [8]u8{'M', 'N', 'E', 'M', 'H', '0', '0', '9'}
CHUNK_MAGIC :: [8]u8{'M', 'N', 'C', 'H', '0', '0', '9', '0'}
INDEX_MAGIC :: [8]u8{'M', 'N', 'I', 'X', '0', '0', '9', '0'}
ENVELOPE_MAGIC :: [8]u8{'C', 'B', 'W', 'A', 'G', 'E', 'N', 'V'}

WIRE_VERSION :: u32(1)
FILE_HEADER_BYTES :: 144
ENVELOPE_BYTES :: 160
CHUNK_HEADER_BYTES :: 64
INDEX_HEADER_BYTES :: 64
RECORD_BYTES :: u32(24)
INDEX_DIGEST_BYTES :: u64(32)

File_Header :: struct {
	file_total_bytes:   u64,
	index_offset:       u64,
	payload_chunk_cap:  u32,
	record_count:       u32,
	chunk_count:        u32,
	chunk_root_digest:  [32]u8,
	envelope_digest:    [32]u8,
	header_digest:      [32]u8,
}

// The on-disk layout is deliberately encoded field-by-field. No Odin struct
// padding participates in the wire digest.

Cold_H_Status :: enum u8 {
	Ok,
	Header_Too_Short,
	Bad_Magic,
	Unsupported_Version,
	Noncanonical_Header,
	Header_Digest_Mismatch,
	Trailing_Or_Truncated_File,
	Layout_Overflow,
	Index_Extent_Mismatch,
	Index_Header_Mismatch,
	Chunk_Root_Mismatch,
	Chunk_Header_Mismatch,
	Chunk_Digest_Mismatch,
	Envelope_Malformed,
	Envelope_Digest_Mismatch,
	Envelope_Root_Mismatch,
	Envelope_Handoff_Rejected,
}

Action_Radius_Status :: enum u8 {
	Ok,
	Invalid_Radius,
	Mission_Cap_Exceeded,
}

@(private)
sha256_bytes :: proc(bytes: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, digest[:])
	return
}

@(private)
sha256_two :: proc(first, second: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(first) > 0 do sha2.update(&ctx, first)
	if len(second) > 0 do sha2.update(&ctx, second)
	sha2.final(&ctx, digest[:])
	return
}

@(private)
put_u32_le :: #force_inline proc(bytes: []u8, offset: int, value: u32) {
	for i in 0..<4 do bytes[offset+i] = u8(value >> uint(i*8))
}

@(private)
put_u64_le :: #force_inline proc(bytes: []u8, offset: int, value: u64) {
	for i in 0..<8 do bytes[offset+i] = u8(value >> uint(i*8))
}

@(private)
get_u32_le :: #force_inline proc(bytes: []u8, offset: int) -> u32 {
	value: u32 = 0
	for i in 0..<4 do value |= u32(bytes[offset+i]) << uint(i*8)
	return value
}

@(private)
get_u64_le :: #force_inline proc(bytes: []u8, offset: int) -> u64 {
	value: u64 = 0
	for i in 0..<8 do value |= u64(bytes[offset+i]) << uint(i*8)
	return value
}

@(private)
all_zero :: #force_inline proc(bytes: []u8) -> bool {
	acc: u8 = 0
	for byte in bytes do acc |= byte
	return acc == 0
}

@(private)
checked_add_u64 :: #force_inline proc(a, b: u64) -> (value: u64, ok: bool) {
	if a > max(u64)-b do return 0, false
	return a+b, true
}

@(private)
checked_mul_u64 :: #force_inline proc(a, b: u64) -> (value: u64, ok: bool) {
	if a != 0 && b > max(u64)/a do return 0, false
	return a*b, true
}

// Keep the cross-generation action boundary on cbwa's native radius type and
// order. Time advancement is delegated to cbwa-v2.5 as well.
resolve_action_radius :: proc(
	committed_tick, now_tick: u64,
	base, mission_cap: cbwa.Irreversibility_Radius,
) -> (effective: cbwa.Irreversibility_Radius, status: Action_Radius_Status) {
	if !cbwa.radius_valid(base) || !cbwa.radius_valid(mission_cap) do return {}, .Invalid_Radius
	effective = cbwa.radius_at_tick(committed_tick, now_tick, base)
	if !cbwa.radius_leq(effective, mission_cap) do return effective, .Mission_Cap_Exceeded
	return effective, .Ok
}

@(private)
serialize_header_without_digest :: proc(header: ^File_Header) -> (bytes: [FILE_HEADER_BYTES]u8) {
	for &byte in bytes do byte = 0
	file_magic := FILE_MAGIC
	copy(bytes[0:8], file_magic[:])
	put_u32_le(bytes[:], 8, WIRE_VERSION)
	put_u32_le(bytes[:], 12, header.payload_chunk_cap)
	put_u32_le(bytes[:], 16, RECORD_BYTES)
	put_u32_le(bytes[:], 20, header.record_count)
	put_u32_le(bytes[:], 24, header.chunk_count)
	put_u32_le(bytes[:], 28, 0) // reserved flags
	put_u64_le(bytes[:], 32, header.index_offset)
	put_u64_le(bytes[:], 40, header.file_total_bytes)
	copy(bytes[48:80], header.chunk_root_digest[:])
	copy(bytes[80:112], header.envelope_digest[:])
	// 112..144 is canonical zero while computing the header digest.
	return
}

encode_file_header :: proc(header: ^File_Header) -> (bytes: [FILE_HEADER_BYTES]u8) {
	bytes = serialize_header_without_digest(header)
	header.header_digest = sha256_bytes(bytes[:])
	copy(bytes[112:144], header.header_digest[:])
	return
}

encode_sealed_envelope :: proc(envelope: ^cbwa.Sealed_Gen_Envelope) -> (bytes: [ENVELOPE_BYTES]u8) {
	for &byte in bytes do byte = 0
	envelope_magic := ENVELOPE_MAGIC
	copy(bytes[0:8], envelope_magic[:])
	put_u32_le(bytes[:], 8, envelope.abi_version)
	put_u64_le(bytes[:], 12, envelope.gen_id)
	put_u64_le(bytes[:], 20, envelope.parent_gen_id)
	copy(bytes[28:60], envelope.parent_envelope_digest[:])
	bytes[60] = u8(envelope.contract_tier)
	put_u32_le(bytes[:], 64, envelope.capability_loss_mask)
	put_u64_le(bytes[:], 68, envelope.continuation_err_bound_micro)
	put_u64_le(bytes[:], 76, envelope.event_count)
	put_u32_le(bytes[:], 84, envelope.max_causal_height)
	put_u32_le(bytes[:], 88, envelope.live_root_count)
	put_u32_le(bytes[:], 92, envelope.active_law_count)
	copy(bytes[96:128], envelope.frontier_summary_digest[:])
	copy(bytes[128:160], envelope.cold_archive_digest[:])
	return
}

@(private)
decode_file_header :: proc(bytes: []u8) -> (header: File_Header, status: Cold_H_Status) {
	if len(bytes) < FILE_HEADER_BYTES do return {}, .Header_Too_Short
	file_magic := FILE_MAGIC
	if !equal_bytes(bytes[0:8], file_magic[:]) do return {}, .Bad_Magic
	if get_u32_le(bytes, 8) != WIRE_VERSION do return {}, .Unsupported_Version
	if get_u32_le(bytes, 16) != RECORD_BYTES || get_u32_le(bytes, 28) != 0 {
		return {}, .Noncanonical_Header
	}
	header.payload_chunk_cap = get_u32_le(bytes, 12)
	header.record_count = get_u32_le(bytes, 20)
	header.chunk_count = get_u32_le(bytes, 24)
	header.index_offset = get_u64_le(bytes, 32)
	header.file_total_bytes = get_u64_le(bytes, 40)
	copy(header.chunk_root_digest[:], bytes[48:80])
	copy(header.envelope_digest[:], bytes[80:112])
	copy(header.header_digest[:], bytes[112:144])
	canonical := [FILE_HEADER_BYTES]u8{}
	copy(canonical[:], bytes[:FILE_HEADER_BYTES])
	for i in 112..<144 do canonical[i] = 0
	if sha256_bytes(canonical[:]) != header.header_digest do return {}, .Header_Digest_Mismatch
	return header, .Ok
}

@(private)
equal_bytes :: #force_inline proc(a, b: []u8) -> bool {
	if len(a) != len(b) do return false
	for i in 0..<len(a) do if a[i] != b[i] do return false
	return true
}

@(private)
decode_envelope :: proc(bytes: []u8) -> (envelope: cbwa.Sealed_Gen_Envelope, ok: bool) {
	if len(bytes) != ENVELOPE_BYTES do return {}, false
	envelope_magic := ENVELOPE_MAGIC
	if !equal_bytes(bytes[0:8], envelope_magic[:]) do return {}, false
	if !all_zero(bytes[61:64]) do return {}, false
	envelope.abi_version = get_u32_le(bytes, 8)
	envelope.gen_id = get_u64_le(bytes, 12)
	envelope.parent_gen_id = get_u64_le(bytes, 20)
	copy(envelope.parent_envelope_digest[:], bytes[28:60])
	envelope.contract_tier = cbwa.Continuation_Equiv_Tier(bytes[60])
	envelope.capability_loss_mask = get_u32_le(bytes, 64)
	envelope.continuation_err_bound_micro = get_u64_le(bytes, 68)
	envelope.event_count = get_u64_le(bytes, 76)
	envelope.max_causal_height = get_u32_le(bytes, 84)
	envelope.live_root_count = get_u32_le(bytes, 88)
	envelope.active_law_count = get_u32_le(bytes, 92)
	copy(envelope.frontier_summary_digest[:], bytes[96:128])
	copy(envelope.cold_archive_digest[:], bytes[128:160])
	envelope.envelope_digest = cbwa.compute_envelope_digest(&envelope)
	return envelope, true
}

// Validate the complete immutable file image. Chunk payloads are checked here
// so a successful result is a whole-file integrity receipt, not only an index
// open. A later selective disk reader may reuse the same checks per requested
// chunk while retaining this header/index preflight.
validate_cold_h_wire :: proc(
	file: []u8,
	required_tier: cbwa.Continuation_Equiv_Tier,
	active_parent_gen_id: u64,
	active_parent_digest: [32]u8,
) -> (header: File_Header, envelope: cbwa.Sealed_Gen_Envelope, handoff: cbwa.Handoff_Verdict, status: Cold_H_Status) {
	var_header, header_status := decode_file_header(file)
	if header_status != .Ok do return {}, {}, .Invalid_Contract, header_status
	header = var_header
	if header.file_total_bytes != u64(len(file)) do return header, {}, .Invalid_Contract, .Trailing_Or_Truncated_File
	if header.payload_chunk_cap < RECORD_BYTES do return header, {}, .Invalid_Contract, .Noncanonical_Header

	file_minimum, ok := checked_add_u64(FILE_HEADER_BYTES+ENVELOPE_BYTES, INDEX_HEADER_BYTES)
	if !ok do return header, {}, .Invalid_Contract, .Layout_Overflow
	if header.file_total_bytes < file_minimum do return header, {}, .Invalid_Contract, .Index_Extent_Mismatch

	records_per_chunk := max(u64(1), u64(header.payload_chunk_cap/RECORD_BYTES))
	expected_chunks := u64(header.record_count)/records_per_chunk
	if u64(header.record_count)%records_per_chunk != 0 do expected_chunks += 1
	if expected_chunks != u64(header.chunk_count) do return header, {}, .Invalid_Contract, .Index_Extent_Mismatch
	table_bytes, mul_ok := checked_mul_u64(u64(header.chunk_count), INDEX_DIGEST_BYTES)
	if !mul_ok || table_bytes > u64(max(u32)) do return header, {}, .Invalid_Contract, .Layout_Overflow
	minimum_chunk_bytes, min_ok := checked_mul_u64(u64(header.chunk_count), CHUNK_HEADER_BYTES+u64(RECORD_BYTES))
	if !min_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
	minimum_file_bytes, min_file_ok := checked_add_u64(FILE_HEADER_BYTES+ENVELOPE_BYTES, minimum_chunk_bytes)
	if !min_file_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
	minimum_file_bytes, min_file_ok = checked_add_u64(minimum_file_bytes, INDEX_HEADER_BYTES+table_bytes)
	if !min_file_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
	if minimum_file_bytes > header.file_total_bytes do return header, {}, .Invalid_Contract, .Index_Extent_Mismatch

	index_offset := u64(FILE_HEADER_BYTES+ENVELOPE_BYTES)
	first_record: u64 = 0
	for _ in 0..<header.chunk_count {
		count := min(records_per_chunk, u64(header.record_count)-first_record)
		payload_bytes, payload_mul_ok := checked_mul_u64(count, u64(RECORD_BYTES))
		if !payload_mul_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
		chunk_bytes, add_ok := checked_add_u64(CHUNK_HEADER_BYTES, payload_bytes)
		if !add_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
		index_offset, add_ok = checked_add_u64(index_offset, chunk_bytes)
		if !add_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
		first_record += count
	}
	if first_record != u64(header.record_count) || index_offset != header.index_offset {
		return header, {}, .Invalid_Contract, .Index_Extent_Mismatch
	}
	index_end, add_ok := checked_add_u64(header.index_offset, INDEX_HEADER_BYTES)
	if !add_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
	index_end, add_ok = checked_add_u64(index_end, table_bytes)
	if !add_ok do return header, {}, .Invalid_Contract, .Layout_Overflow
	if index_end != header.file_total_bytes do return header, {}, .Invalid_Contract, .Index_Extent_Mismatch

	index_start := int(header.index_offset)
	index_header := file[index_start:index_start+INDEX_HEADER_BYTES]
	index_magic := INDEX_MAGIC
	if !equal_bytes(index_header[0:8], index_magic[:]) ||
		get_u32_le(index_header, 8) != header.chunk_count ||
		get_u32_le(index_header, 12) != u32(table_bytes) ||
		!equal_bytes(index_header[16:48], header.chunk_root_digest[:]) ||
		!all_zero(index_header[48:64]) {
		return header, {}, .Invalid_Contract, .Index_Header_Mismatch
	}
	table_start := index_start+INDEX_HEADER_BYTES
	table := file[table_start:int(index_end)]
	if sha256_bytes(table) != header.chunk_root_digest do return header, {}, .Invalid_Contract, .Chunk_Root_Mismatch

	chunk_offset := u64(FILE_HEADER_BYTES+ENVELOPE_BYTES)
	first_record = 0
	for chunk_index in 0..<header.chunk_count {
		count := min(records_per_chunk, u64(header.record_count)-first_record)
		payload_bytes := count*u64(RECORD_BYTES)
		chunk_start := int(chunk_offset)
		chunk_header := file[chunk_start:chunk_start+CHUNK_HEADER_BYTES]
		payload_start := chunk_start+CHUNK_HEADER_BYTES
		payload_end := payload_start+int(payload_bytes)
		payload := file[payload_start:payload_end]
		chunk_magic := CHUNK_MAGIC
		if !equal_bytes(chunk_header[0:8], chunk_magic[:]) ||
			get_u32_le(chunk_header, 8) != chunk_index ||
			get_u32_le(chunk_header, 12) != u32(count) ||
			get_u32_le(chunk_header, 16) != u32(payload_bytes) ||
			get_u32_le(chunk_header, 20) != 0 || !all_zero(chunk_header[56:64]) {
			return header, {}, .Invalid_Contract, .Chunk_Header_Mismatch
		}
		digest_offset := int(chunk_index)*int(INDEX_DIGEST_BYTES)
		indexed_digest := table[digest_offset:digest_offset+32]
		stored_digest := chunk_header[24:56]
		if !equal_bytes(stored_digest, indexed_digest) do return header, {}, .Invalid_Contract, .Chunk_Digest_Mismatch
		expected_digest: [32]u8
		copy(expected_digest[:], indexed_digest)
		if sha256_two(chunk_header[0:24], payload) != expected_digest {
			return header, {}, .Invalid_Contract, .Chunk_Digest_Mismatch
		}
		chunk_offset += u64(CHUNK_HEADER_BYTES)+payload_bytes
		first_record += count
	}
	if chunk_offset != header.index_offset do return header, {}, .Invalid_Contract, .Index_Extent_Mismatch

	envelope_bytes := file[FILE_HEADER_BYTES:FILE_HEADER_BYTES+ENVELOPE_BYTES]
	var_env, env_ok := decode_envelope(envelope_bytes)
	if !env_ok do return header, {}, .Invalid_Contract, .Envelope_Malformed
	envelope = var_env
	if envelope.envelope_digest != header.envelope_digest do return header, envelope, .Invalid_Contract, .Envelope_Digest_Mismatch
	if envelope.cold_archive_digest != header.chunk_root_digest do return header, envelope, .Invalid_Contract, .Envelope_Root_Mismatch
	handoff = cbwa.verify_gen_chain_handoff(&envelope, required_tier, active_parent_gen_id, active_parent_digest)
	if handoff != .Ok do return header, envelope, handoff, .Envelope_Handoff_Rejected
	return header, envelope, handoff, .Ok
}
