package mnemosyne_bc01

import "core:fmt"
import "core:os"
import "core:testing"

@(private)
a004_test_dir :: proc(name: string) -> string {
	return fmt.tprintf("G:/mnemosyne-bc01-target/a004-test-%s", name)
}

@(private)
a004_prepare_test_dir :: proc(path: string) -> bool {
	if os.exists(path) {
		if os.remove_all(path) != nil do return false
	}
	return os.make_directory_all(path) == nil
}

@(private)
a004_sample_observation :: proc(seq: u64, root: u8, outcome: u16) -> Cold_H_Record {
	return Cold_H_Record{seq=seq, item_id=u32(seq), kind=OBSERVATION_KIND, root=root, outcome=outcome, tick=seq}
}

@(test)
test_a004_wal_tail_recovery_and_midstream_refusal :: proc(t: ^testing.T) {
	dir := a004_test_dir("wal")
	if !testing.expect(t, a004_prepare_test_dir(dir), "WAL test directory is isolated and empty") do return
	defer os.remove_all(dir)
	path := fmt.tprintf("%s/gen_0000.wal", dir)
	first := a004_sample_observation(0, 1, 1)
	second := a004_sample_observation(1, 0, 0)
	testing.expect(t, wal_append_record(path, 1, first, .Flush_Every_Append), "first WAL frame flushes")
	testing.expect(t, wal_append_record(path, 1, second, .Flush_Every_Append), "second WAL frame flushes")
	torn: [13]u8
	for i in 0..<len(torn) do torn[i] = u8(i+1)
	testing.expect(t, wal_append_bytes(path, torn[:], true), "simulated incomplete tail is durable")
	decoded: [4]Cold_H_Record
	refused := wal_recover_file(path, 1, 0, .Refuse_Torn_Tail, decoded[:])
	testing.expect(t, refused.status == .Wal_Torn_Tail && refused.record_count == 2 && refused.valid_bytes == 2*u64(A004_WAL_FIXED_BYTES+A004_WAL_PAYLOAD_BYTES), "refuse mode reports exact torn tail and committed prefix")
	recovered := wal_recover_file(path, 1, 0, .Recover_Truncate_Tail, decoded[:])
	testing.expect(t, recovered.status == .None && recovered.tail_cut && recovered.record_count == 2, "truncate mode recovers the complete committed prefix")

	mid_path := fmt.tprintf("%s/gen_0001.wal", dir)
	for seq in 0..<3 {
		record := a004_sample_observation(u64(seq), 0, u16(seq&1))
		testing.expect(t, wal_append_record(mid_path, 2, record, .Flush_Every_Append), "midstream fixture frame appends")
	}
	mid_bytes, read_err := os.read_entire_file(mid_path, context.allocator)
	if !testing.expect(t, read_err == nil && len(mid_bytes) == 3*(A004_WAL_FIXED_BYTES+A004_WAL_PAYLOAD_BYTES), "midstream fixture reads exact frames") do return
	defer delete(mid_bytes)
	mid_bytes[28] ~= 1 // Corrupt first frame, with two later valid frames retained.
	write_err := os.write_entire_file(mid_path, mid_bytes)
	if !testing.expect(t, write_err == nil, "corrupt midstream fixture is written") do return
	modes := [2]Recovery_Mode{.Refuse_Torn_Tail, .Recover_Truncate_Tail}
	for mode in modes {
		result := wal_recover_file(mid_path, 2, 0, mode, decoded[:])
		testing.expect(t, result.status == .Wal_Midstream_Corruption, "both recovery modes refuse interior corruption")
	}
}

@(test)
test_a004_new_seal_is_a001_a002_wire_compatible :: proc(t: ^testing.T) {
	dir := a004_test_dir("wire")
	if !testing.expect(t, a004_prepare_test_dir(dir), "wire test directory is isolated and empty") do return
	defer os.remove_all(dir)
	path := fmt.tprintf("%s/gen_0000.cold_H.bin", dir)
	tmp := fmt.tprintf("%s/gen_0000.cold_H.bin.tmp", dir)
	records := [4]Cold_H_Record{
		a004_sample_observation(0, 1, 1),
		a004_sample_observation(1, 0, 0),
		a004_sample_observation(2, 0, 1),
		a004_sample_observation(3, 1, 1),
	}
	checkpoint := Boundary_Checkpoint{through_seq=3, roots=[2]Root_Counts{{successes=1,count=1},{successes=2,count=2}}}
	envelope, status := cold_h_seal_generation(tmp, path, records[:], 1, 0, {}, 1024, checkpoint)
	if !testing.expect(t, status == .Ok, "canonical generation writes, verifies through a002 reader, and renames") do return
	parent := Expected_Gen_Parent{required_tier=.Revision_Capable_Crystal}
	reader, open_status := cold_h_open(path, 2, &parent)
	if !testing.expect(t, open_status == .Ok && reader.envelope.envelope_digest == envelope.envelope_digest, "a002 positional reader opens newly sealed generation") do return
	defer cold_h_close(&reader)
	payload, chunk_status := cold_h_read_chunk(&reader, 0)
	first, first_ok := reader_get_record(payload, 0)
	testing.expect(t, chunk_status == .Ok && first_ok && first.seq == 0, "new generation chunk digest and record payload verify")
	bytes, read_err := os.read_entire_file(path, context.allocator)
	if !testing.expect(t, read_err == nil, "wire image can be read for a001 validator") do return
	defer delete(bytes)
	_, got_envelope, handoff, validate_status := validate_cold_h_wire(bytes, .Revision_Capable_Crystal, 0, {})
	testing.expect(t, validate_status == .Ok && handoff == .Ok && got_envelope.envelope_digest == envelope.envelope_digest, "a001 whole-file validator accepts the exact a009-compatible wire")
}

@(test)
test_a004_active_manifest_torn_temp_and_corruption :: proc(t: ^testing.T) {
	dir := a004_test_dir("manifest")
	if !testing.expect(t, a004_prepare_test_dir(dir), "manifest test directory is isolated and empty") do return
	defer os.remove_all(dir)
	store: Multi_Gen_Store
	if !testing.expect(t, multi_gen_init(&store, dir, 1024, A004_MAX_CACHE_SLOTS) == .None, "empty manifest and active WAL initialize") do return
	multi_gen_destroy(&store)
	active := fmt.tprintf("%s/MANIFEST.active", dir)
	tmp := fmt.tprintf("%s/MANIFEST.active.tmp", dir)
	good, read_err := os.read_entire_file(active, context.allocator)
	if !testing.expect(t, read_err == nil && store_manifest_validate_bytes(good) == .Ok, "active manifest is self-hashed and canonical") do return
	defer delete(good)
	testing.expect(t, os.write_entire_file(tmp, []u8{1,2,3,4}) == nil, "torn manifest temp is staged")
	testing.expect(t, store_manifest_recovery_probe(dir) == .Ok && !os.exists(tmp), "valid active manifest wins over and removes torn temp")
	good[24] ~= 1
	testing.expect(t, os.write_entire_file(active, good) == nil, "active manifest corruption control is written")
	testing.expect(t, store_manifest_recovery_probe(dir) == .Digest_Mismatch, "corrupt active manifest fails closed despite recoverable-temp path")
}
