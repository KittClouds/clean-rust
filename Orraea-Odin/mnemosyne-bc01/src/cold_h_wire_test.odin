package mnemosyne_bc01

import "core:testing"
import cbwa "../../cbwa-v2/src"

@(private)
make_valid_wire_fixture :: proc() -> (file: []u8, parent_digest: [32]u8) {
	payload: [RECORD_BYTES]u8
	put_u64_le(payload[:], 0, 1)
	put_u32_le(payload[:], 8, 17)
	payload[12] = 0 // observation
	payload[13] = 2 // root
	put_u64_le(payload[:], 16, 1)

	chunk_header: [CHUNK_HEADER_BYTES]u8
	chunk_magic := CHUNK_MAGIC
	copy(chunk_header[0:8], chunk_magic[:])
	put_u32_le(chunk_header[:], 8, 0)
	put_u32_le(chunk_header[:], 12, 1)
	put_u32_le(chunk_header[:], 16, RECORD_BYTES)
	put_u32_le(chunk_header[:], 20, 0)
	chunk_digest := sha256_two(chunk_header[0:24], payload[:])
	copy(chunk_header[24:56], chunk_digest[:])

	table := chunk_digest
	root_digest := sha256_bytes(table[:])
	parent_seed := [4]u8{'p', 'a', 'r', 'e'}
	frontier_seed := [4]u8{'f', 'r', 'o', 'n'}
	parent_digest = sha256_bytes(parent_seed[:])
	frontier_digest := sha256_bytes(frontier_seed[:])
	envelope := cbwa.Sealed_Gen_Envelope{
	abi_version                  = cbwa.CBWA_ABI_V2_5,
	gen_id                       = 9,
	parent_gen_id                = 8,
	parent_envelope_digest       = parent_digest,
	contract_tier                = .Revision_Capable_Crystal,
	capability_loss_mask         = 0,
	continuation_err_bound_micro = 0,
	event_count                  = 1,
	max_causal_height            = 1,
	live_root_count              = 1,
	active_law_count             = 0,
	frontier_summary_digest      = frontier_digest,
	cold_archive_digest          = root_digest,
	}
	envelope.envelope_digest = cbwa.compute_envelope_digest(&envelope)
	envelope_bytes := encode_sealed_envelope(&envelope)

	index_offset := u64(FILE_HEADER_BYTES+ENVELOPE_BYTES+CHUNK_HEADER_BYTES+RECORD_BYTES)
	file_total := index_offset+INDEX_HEADER_BYTES+INDEX_DIGEST_BYTES
	header := File_Header{
	file_total_bytes  = file_total,
	index_offset      = index_offset,
	payload_chunk_cap = 64,
	record_count      = 1,
	chunk_count       = 1,
	chunk_root_digest = root_digest,
	envelope_digest   = envelope.envelope_digest,
	}
	header_bytes := encode_file_header(&header)

	index_header: [INDEX_HEADER_BYTES]u8
	index_magic := INDEX_MAGIC
	copy(index_header[0:8], index_magic[:])
	put_u32_le(index_header[:], 8, 1)
	put_u32_le(index_header[:], 12, u32(INDEX_DIGEST_BYTES))
	copy(index_header[16:48], root_digest[:])

	file = make([]u8, int(file_total))
	copy(file[0:FILE_HEADER_BYTES], header_bytes[:])
	copy(file[FILE_HEADER_BYTES:FILE_HEADER_BYTES+ENVELOPE_BYTES], envelope_bytes[:])
	chunk_start := FILE_HEADER_BYTES+ENVELOPE_BYTES
	copy(file[chunk_start:chunk_start+CHUNK_HEADER_BYTES], chunk_header[:])
	copy(file[chunk_start+CHUNK_HEADER_BYTES:chunk_start+CHUNK_HEADER_BYTES+int(RECORD_BYTES)], payload[:])
	index_start := int(index_offset)
	copy(file[index_start:index_start+INDEX_HEADER_BYTES], index_header[:])
	copy(file[index_start+INDEX_HEADER_BYTES:index_start+INDEX_HEADER_BYTES+32], table[:])
	return
}

@(private)
rewrite_fixture_header :: proc(file: []u8, header_in: File_Header) {
	header := header_in
	encoded := encode_file_header(&header)
	copy(file[0:FILE_HEADER_BYTES], encoded[:])
}

@(test)
test_cold_h_valid_wire_uses_native_a007_contract :: proc(t: ^testing.T) {
	file, parent_digest := make_valid_wire_fixture()
	defer delete(file)
	header, envelope, handoff, status := validate_cold_h_wire(file, .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, status == .Ok, "canonical cold-H wire validates")
	testing.expect(t, handoff == .Ok, "a007 handoff verifier accepts the expected parent")
	testing.expect(t, header.file_total_bytes == u64(len(file)), "header total equals exact file length")
	testing.expect(t, envelope.gen_id == 9 && envelope.parent_gen_id == 8, "native a007 envelope fields survive wire decode")
	testing.expect(t, envelope.envelope_digest == cbwa.compute_envelope_digest(&envelope), "native a007 digest implementation verifies decoded envelope")

	radius := cbwa.Irreversibility_Radius{undo_cost = 1, undo_window_ticks = 5}
	cap := cbwa.Irreversibility_Radius{undo_cost = 2, undo_window_ticks = 3}
	effective, radius_status := resolve_action_radius(10, 12, radius, cap)
	testing.expect(t, radius_status == .Ok && effective.undo_window_ticks == 3, "native a007 radius order and tick semantics are used")
	locked, locked_status := resolve_action_radius(10, 15, radius, cap)
	testing.expect(t, locked_status == .Mission_Cap_Exceeded && locked.undo_window_ticks == 0, "time-elapsed lock-in is checked against native mission cap")
}

@(test)
test_cold_h_exact_file_extent_refuses_truncation_and_trailing_data :: proc(t: ^testing.T) {
	file, parent_digest := make_valid_wire_fixture()
	defer delete(file)
	_, _, _, status_short := validate_cold_h_wire(file[:len(file)-1], .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, status_short == .Trailing_Or_Truncated_File, "one-byte truncation is refused")

	extra := make([]u8, len(file)+1)
	defer delete(extra)
	copy(extra[:len(file)], file)
	_, _, _, status_extra := validate_cold_h_wire(extra[:], .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, status_extra == .Trailing_Or_Truncated_File, "trailing byte is refused")
}

@(test)
test_cold_h_header_digest_binds_declared_geometry :: proc(t: ^testing.T) {
	fields := [7]int{12, 20, 24, 32, 40, 48, 80}
	for field_offset in fields {
		file, parent_digest := make_valid_wire_fixture()
		file[field_offset] = file[field_offset] ~ 1
		_, _, _, status := validate_cold_h_wire(file, .Revision_Capable_Crystal, 8, parent_digest)
		testing.expect(t, status == .Header_Digest_Mismatch, "header SHA binds length, offsets, counts, cap, root and envelope")
		delete(file)
	}
}

@(test)
test_cold_h_index_tail_must_end_at_eof :: proc(t: ^testing.T) {
	file, parent_digest := make_valid_wire_fixture()
	defer delete(file)
	mut_header, status := decode_file_header(file)
	testing.expect(t, status == .Ok, "fixture header decodes")

	extra := make([]u8, len(file)+1)
	defer delete(extra)
	copy(extra[:len(file)], file)
	mut_header.file_total_bytes += 1
	rewrite_fixture_header(extra[:], mut_header)
	_, _, _, trailing_index := validate_cold_h_wire(extra[:], .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, trailing_index == .Index_Extent_Mismatch, "rehash cannot legitimize bytes after the declared index")
}

@(test)
test_cold_h_offset_and_count_arithmetic_fail_before_iteration :: proc(t: ^testing.T) {
	file, parent_digest := make_valid_wire_fixture()
	defer delete(file)
	header, status := decode_file_header(file)
	testing.expect(t, status == .Ok, "fixture header decodes")
	header.index_offset = max(u64)
	rewrite_fixture_header(file, header)
	_, _, _, offset_status := validate_cold_h_wire(file, .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, offset_status == .Index_Extent_Mismatch, "forged huge index offset is rejected")

	header, _ = decode_file_header(file)
	header.payload_chunk_cap = RECORD_BYTES
	header.record_count = 1_000_000
	header.chunk_count = 1_000_000
	rewrite_fixture_header(file, header)
	_, _, _, extent := validate_cold_h_wire(file, .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, extent == .Index_Extent_Mismatch, "impossible chunk extent is rejected before attacker-sized iteration")

	header, _ = decode_file_header(file)
	header.record_count = max(u32)
	header.chunk_count = max(u32)
	rewrite_fixture_header(file, header)
	_, _, _, overflow := validate_cold_h_wire(file, .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, overflow == .Layout_Overflow, "oversized digest table is refused before iteration")
}

@(test)
test_cold_h_index_table_and_payload_are_verified :: proc(t: ^testing.T) {
	file, parent_digest := make_valid_wire_fixture()
	defer delete(file)
	mutated_table := make([]u8, len(file))
	defer delete(mutated_table)
	copy(mutated_table[:], file)
	mutated_table[len(mutated_table)-1] = mutated_table[len(mutated_table)-1] ~ 1
	_, _, _, table_status := validate_cold_h_wire(mutated_table[:], .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, table_status == .Chunk_Root_Mismatch, "index digest table must match committed root")

	mutated_payload := make([]u8, len(file))
	defer delete(mutated_payload)
	copy(mutated_payload[:], file)
	payload_offset := FILE_HEADER_BYTES+ENVELOPE_BYTES+CHUNK_HEADER_BYTES
	mutated_payload[payload_offset] = mutated_payload[payload_offset] ~ 1
	_, _, _, payload_status := validate_cold_h_wire(mutated_payload[:], .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, payload_status == .Chunk_Digest_Mismatch, "chunk payload is checked against sealed digest table")
}

@(test)
test_cold_h_envelope_integrity_and_parent_binding :: proc(t: ^testing.T) {
	file, parent_digest := make_valid_wire_fixture()
	defer delete(file)
	mutated := make([]u8, len(file))
	defer delete(mutated)
	copy(mutated[:], file)
	envelope_offset := FILE_HEADER_BYTES+96
	mutated[envelope_offset] = mutated[envelope_offset] ~ 1
	_, _, _, digest_status := validate_cold_h_wire(mutated[:], .Revision_Capable_Crystal, 8, parent_digest)
	testing.expect(t, digest_status == .Envelope_Digest_Mismatch, "envelope bytes are checked with native a007 digest")

	_, _, handoff, handoff_status := validate_cold_h_wire(file, .Revision_Capable_Crystal, 7, parent_digest)
	testing.expect(t, handoff_status == .Envelope_Handoff_Rejected && handoff == .Broken_Gen_Chain, "wrong active parent is refused by native a007 handoff verifier")
}
