package mnemosyne_bc01

import "core:fmt"
import "core:os"
import "core:testing"
import cbwa "../../cbwa-v2/src"

A009_FIXTURE_BASE :: "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H"
A002_TAMPER_BASE  :: "G:/mnemosyne-bc01-target"

@(private)
a009_fixture_path :: proc(cap: u32) -> string {
	switch cap {
	case 64: return A009_FIXTURE_BASE + "/layout-64B/cold_H.bin"
	case 256: return A009_FIXTURE_BASE + "/layout-256B/cold_H.bin"
	case 1024: return A009_FIXTURE_BASE + "/layout-1024B/cold_H.bin"
	case 4096: return A009_FIXTURE_BASE + "/layout-4096B/cold_H.bin"
	}
	return ""
}

@(private)
hex_digit :: proc(v: u8) -> u8 {
	if v < 10 do return u8('0')+v
	return u8('a')+(v-10)
}

@(private)
digest_matches_hex :: proc(digest: [32]u8, expected: string) -> bool {
	if len(expected) != 64 do return false
	for i in 0..<32 {
		if hex_digit(digest[i] >> 4) != expected[i*2] || hex_digit(digest[i]&0x0f) != expected[i*2+1] {
			return false
		}
	}
	return true
}

@(test)
test_a002_reader_open_is_metadata_only_for_all_a009_caps :: proc(t: ^testing.T) {
	caps := [4]u32{64, 256, 1024, 4096}
	for cap in caps {
		path := a009_fixture_path(cap)
		reader, status := cold_h_open(path, 0, nil)
		if !testing.expect(t, status == .Ok, "a009 cold-H metadata open succeeds") do continue
		expected_chunks := reader.header.chunk_count
		expected_open := u64(FILE_HEADER_BYTES+ENVELOPE_BYTES+INDEX_HEADER_BYTES) + u64(expected_chunks)*INDEX_DIGEST_BYTES
		testing.expect(t, reader.telemetry.open_read_bytes == expected_open, "open reads header, envelope and EOF index only")
		testing.expect(t, reader.telemetry.open_sha_checks == 3, "header, envelope and index roots are checked at open")
		testing.expect(t, reader.telemetry.query_read_bytes == 0 && reader.telemetry.query_sha_checks == 0, "open reads no chunk payload")
		testing.expect(t, reader.header.payload_chunk_cap == cap, "payload cap matches a009 filename and manifest")
		parent := Expected_Gen_Parent{
			required_tier = .Revision_Capable_Crystal,
			active_parent_gen_id = reader.envelope.parent_gen_id,
			active_parent_digest = reader.envelope.parent_envelope_digest,
		}
		cold_h_close(&reader)
		handed, handoff_status := cold_h_open(path, 0, &parent)
		testing.expect(t, handoff_status == .Ok, "selective reader can validate optional native a007 parent handoff")
		cold_h_close(&handed)
	}
}

@(test)
test_a002_live_a009_parity_all_four_caps :: proc(t: ^testing.T) {
	paths := [4]string{
		a009_fixture_path(64),
		a009_fixture_path(256),
		a009_fixture_path(1024),
		a009_fixture_path(4096),
	}
	expected_router_bytes := [4]u64{8_525_360, 4_687_152, 4_151_952, 4_852_208}
	expected_router_sha := [4]u64{75_969, 15_409, 3_875, 1_177}
	expected_open_bytes := [4]u64{17_168, 3_728, 1_168, 592}
	expected_oracle_bytes := [4]u64{29_361_168, 16_054_928, 13_885_712, 14_775_968}
	expected_oracle_sha := [4]u64{262_003, 52_803, 12_955, 3_592}
	for i in 0..<4 {
		result := run_a009_layout(paths[i], 0)
		testing.expect(t, result.status == .None, "a009 layout replay completes without wire or sequence errors")
		testing.expect(t, result.query_count == 1000 && result.decision_parity_queries == 1000, "all 1,000 observer decisions match exact replay")
		testing.expect(t, result.append_only_retractions == 50, "all durable retraction records are consumed")
		testing.expect(t, result.router_reconstitutions == 423, "frozen a009 interval triggers exactly 423 reconstitutions")
		testing.expect(t, result.router_fast_safe == 317 && result.router_fast_unsafe == 260, "frozen a009 fast decisions match expected split")
		testing.expect(t, result.router_bytes_initial == expected_open_bytes[i], "router open bytes match a009 table")
		testing.expect(t, result.router_bytes_total == expected_router_bytes[i], "router file-API bytes match a009 table")
		testing.expect(t, result.router_sha_checks == expected_router_sha[i], "router SHA checks match a009 table")
		testing.expect(t, result.oracle_bytes_total == expected_oracle_bytes[i], "full replay oracle byte count matches a009")
		testing.expect(t, result.oracle_sha_checks == expected_oracle_sha[i], "full replay oracle SHA count matches a009")
		testing.expect(t, digest_matches_hex(result.decision_trace_sha256, "37d2c3b6312eaf4d5fd3e0b2c1569a874eff7081cafb7a0777dd254a5cca4fc2"), "decision trace matches frozen a009 oracle digest")
		testing.expect(t, result.warm_query_allocations == 0, "all selective query and reconstitution paths allocate zero times")
	}
}

@(test)
test_a002_bitemporal_retractions_are_idempotent_and_typed :: proc(t: ^testing.T) {
	overlay, ok := overlay_init(1000)
	if !testing.expect(t, ok, "retraction bitset initializes to fixed record capacity") do return
	defer overlay_destroy(&overlay)
	testing.expect(t, overlay_observe(&overlay, 100) == .None, "observation enters the visible causal prefix")
	testing.expect(t, overlay_apply_retraction(&overlay, 100, 100) == .Invalid_Retraction_Target, "self-retraction is rejected")
	testing.expect(t, overlay_apply_retraction(&overlay, 99, 100) == .Invalid_Retraction_Target, "forward retraction is rejected")
	testing.expect(t, overlay_apply_retraction(&overlay, 101, 99) == .Invalid_Retraction_Kind, "retraction of a non-observation is rejected")
	testing.expect(t, overlay_apply_retraction(&overlay, 101, 100) == .None, "valid prior observation can be retracted")
	testing.expect(t, overlay_apply_retraction(&overlay, 102, 100) == .None, "repeating a retraction is idempotent")
	testing.expect(t, overlay_is_retracted(&overlay, 100), "retraction bit remains set after duplicate marker")
	cursor_500, err500 := overlay_cursor_exclusive(500, 1000)
	cursor_800, err800 := overlay_cursor_exclusive(800, 1000)
	testing.expect(t, err500 == .None && cursor_500 == 501 && 800 >= cursor_500, "seq 800 is outside the prefix visible at cursor 500")
	testing.expect(t, err800 == .None && cursor_800 == 801 && 800 < cursor_800, "seq 800 is visible at inclusive cursor 800")
	_, bad_cursor := overlay_cursor_exclusive(1000, 1000)
	testing.expect(t, bad_cursor == .Cursor_Out_Of_Range, "cursor cannot exceed durable history")
}

@(private)
make_a007_contract :: proc(gen_id: u64, history_digest: [32]u8) -> cbwa.Continuation_Contract {
	return cbwa.Continuation_Contract{
		gen_id = gen_id,
		contract_tier = .Revision_Capable_Crystal,
		capability_loss_mask = 0,
		continuation_err_bound_micro = 0,
		event_count = gen_id*10,
		max_causal_height = u32(gen_id*10),
		live_root_count = 2,
		active_law_count = 3,
		model_summary_digest = history_digest,
		proof_frontier_digest = history_digest,
		generation_state_digest = history_digest,
		declared_menu_digest = history_digest,
		cold_history_digest = history_digest,
	}
}

@(test)
test_a002_native_a007_three_generation_handoff_and_refusals :: proc(t: ^testing.T) {
	seed := [4]u8{'a', '0', '0', '7'}
	hash := sha256_bytes(seed[:])
	g0, v0 := cbwa.seal_generation_envelope(make_a007_contract(1, hash), 0, {})
	g1, v1 := cbwa.seal_generation_envelope(make_a007_contract(2, hash), g0.gen_id, g0.envelope_digest)
	g2, v2 := cbwa.seal_generation_envelope(make_a007_contract(3, hash), g1.gen_id, g1.envelope_digest)
	testing.expect(t, v0 == .Ok && v1 == .Ok && v2 == .Ok, "native cbwa seals the three-generation fixture chain")
	testing.expect(t, cbwa.verify_gen_chain_handoff(&g2, .Revision_Capable_Crystal, g1.gen_id, g1.envelope_digest) == .Ok, "native a007 verifier accepts exact parent handoff")
	testing.expect(t, cbwa.verify_gen_chain_handoff(&g2, .Revision_Capable_Crystal, g1.gen_id, {}) == .Broken_Gen_Chain, "native a007 verifier rejects broken parent digest")

	downgrade_contract := make_a007_contract(4, hash)
	downgrade_contract.contract_tier = .Read_Only_Summary
	downgrade_contract.capability_loss_mask = cbwa.CAP_LOSS_ALL
	downgrade, downgrade_seal := cbwa.seal_generation_envelope(downgrade_contract, g2.gen_id, g2.envelope_digest)
	testing.expect(t, downgrade_seal == .Ok, "native a007 seals explicit summary-tier downgrade")
	testing.expect(t, cbwa.verify_gen_chain_handoff(&downgrade, .Revision_Capable_Crystal, g2.gen_id, g2.envelope_digest) == .Capability_Insufficient, "native a007 rejects a tier downgrade")

	missing_h := g2
	missing_h.cold_archive_digest = {}
	missing_h.envelope_digest = cbwa.compute_envelope_digest(&missing_h)
	testing.expect(t, cbwa.verify_gen_chain_handoff(&missing_h, .Revision_Capable_Crystal, g1.gen_id, g1.envelope_digest) == .Missing_Cold_Crystal_Digest, "native a007 rejects a zero cold-history digest")
}

@(test)
test_a002_cache_equivalence_and_warm_zero_alloc :: proc(t: ^testing.T) {
	caps := [2]u32{1024, 4096}
	slots_set := [4]u32{0, 4, 16, 32}
	for cap in caps {
		baseline: [32]u8
		previous_bytes := max(u64)
		previous_sha := max(u64)
		for slots in slots_set {
			result := run_a009_layout(a009_fixture_path(cap), slots)
			testing.expect(t, result.status == .None && result.decision_parity_queries == 1000, "cached reader preserves all exact decisions")
			testing.expect(t, result.warm_query_allocations == 0, "cache mode has zero warm query allocations")
			if slots == 0 {
				testing.expect(t, result.cache_hits == 0, "disabled cache has no hits")
				testing.expect(t, result.cache_misses == result.router_sha_checks-3, "every uncached query read is verified once")
			} else {
				testing.expect(t, result.cache_hits > 0, "enabled cache serves at least one verified chunk from memory")
			}
			if slots == 0 {
				baseline = result.decision_trace_sha256
			} else {
				testing.expect(t, result.decision_trace_sha256 == baseline, "cache sizes preserve the same decision trace")
			}
			testing.expect(t, result.router_bytes_total <= previous_bytes, "increasing LRU slots never increases router file-API bytes")
			testing.expect(t, result.router_sha_checks <= previous_sha, "increasing LRU slots never increases router hash checks")
			previous_bytes = result.router_bytes_total
			previous_sha = result.router_sha_checks
		}
	}
}

@(private)
tamper_attempt :: proc(t: ^testing.T, base, path: string, mutation_offset: int, append_byte: bool, chunk_probe: bool) {
	if os.exists(path) {
		testing.expect(t, false, "tamper destination is absent before use")
		return
	}
	base_bytes, read_err := os.read_entire_file(base, context.allocator)
	if !testing.expect(t, read_err == nil && len(base_bytes) > 100, "tamper fixture is readable") do return
	defer delete(base_bytes)
	mutated := base_bytes
	if append_byte {
		grown := make([]u8, len(base_bytes)+1, context.allocator)
		copy(grown[:len(base_bytes)], base_bytes)
		grown[len(base_bytes)] = 0xA5
		mutated = grown
		defer delete(grown)
	} else if mutation_offset >= 0 && mutation_offset < len(mutated) {
		mutated[mutation_offset] ~= 1
	}
	write_err := os.write_entire_file(path, mutated)
	if !testing.expect(t, write_err == nil, "corrupt copy is written only under G target") do return
	reader, status := cold_h_open(path, 0, nil)
	if chunk_probe && status == .Ok {
		_, status = cold_h_read_chunk(&reader, 0)
	}
	if reader.handle != nil do cold_h_close(&reader)
	testing.expect(t, status != .Ok, "tampered cold-H data fails closed")
	remove_err := os.remove(path)
	testing.expect(t, remove_err == nil, "corrupt temp file deletes immediately after failed validation")
}

@(test)
test_a002_tamper_fail_closed_and_windows_handle_cleanup :: proc(t: ^testing.T) {
	// Header, envelope and index-table corruption fail at open. Chunk-header and
	// payload corruption are detected on first requested chunk, by design.
	caps := [2]u32{1024, 4096}
	for cap in caps {
		path := a009_fixture_path(cap)
		reader, status := cold_h_open(path, 0, nil)
		if !testing.expect(t, status == .Ok, "read offsets for isolated tamper probes") do continue
		index_offset := int(reader.header.index_offset)
		cold_h_close(&reader)
		prefix := fmt.tprintf("%s/tamper-%d-", A002_TAMPER_BASE, cap)
		base := a009_fixture_path(cap)
		tamper_attempt(t, base, fmt.tprintf("%sheader.bin", prefix), 48, false, false)
		tamper_attempt(t, base, fmt.tprintf("%senvelope.bin", prefix), FILE_HEADER_BYTES+96, false, false)
		tamper_attempt(t, base, fmt.tprintf("%schunk-header.bin", prefix), FILE_HEADER_BYTES+ENVELOPE_BYTES+8, false, true)
		tamper_attempt(t, base, fmt.tprintf("%schunk-payload.bin", prefix), FILE_HEADER_BYTES+ENVELOPE_BYTES+CHUNK_HEADER_BYTES, false, true)
		tamper_attempt(t, base, fmt.tprintf("%sindex.bin", prefix), index_offset+INDEX_HEADER_BYTES, false, false)
		tamper_attempt(t, base, fmt.tprintf("%stail.bin", prefix), -1, true, false)
	}
}
