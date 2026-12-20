package mnemosyne_bc01

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"

@(private)
a004_retraction_record :: proc(seq, target: u64) -> Cold_H_Record {
	return Cold_H_Record{seq=seq, item_id=u32(seq), kind=RETRACTION_KIND, root=255, outcome=0, tick=target}
}

@(private)
a004_test_observation :: proc(seq: u64) -> Cold_H_Record {
	root: u8 = 0
	outcome: u16 = u16((seq/3)&1)
	if seq >= 10 && seq <= 14 {
		root = 1
		outcome = 1 if seq == 10 || seq == 12 || seq == 14 else 0
	}
	return Cold_H_Record{seq=seq, item_id=u32(seq), kind=OBSERVATION_KIND, root=root, outcome=outcome, tick=seq}
}

@(private)
a004_replay_reference :: proc(records: []Cold_H_Record, cursor: u64) -> Boundary_Checkpoint {
	active: [A004_MAX_TOTAL_RECORDS]bool
	roots: [A004_MAX_TOTAL_RECORDS]u8
	outcomes: [A004_MAX_TOTAL_RECORDS]u16
	for record in records {
		if record.seq > cursor do break
		if record.kind == OBSERVATION_KIND {
			active[int(record.seq)] = true
			roots[int(record.seq)] = record.root
			outcomes[int(record.seq)] = record.outcome
		} else if record.kind == RETRACTION_KIND && record.tick <= cursor {
			active[int(record.tick)] = false
		}
	}
	checkpoint := Boundary_Checkpoint{through_seq=cursor}
	for seq in 0..=int(cursor) {
		if !active[seq] do continue
		root := int(roots[seq])
		checkpoint.roots[root].count += 1
		checkpoint.roots[root].successes += u64(outcomes[seq])
	}
	return checkpoint
}

@(private)
a004_checkpoint_matches :: proc(a, b: Boundary_Checkpoint) -> bool {
	return a.roots == b.roots && a.through_seq == b.through_seq
}

@(private)
a004_store_heap_bytes :: proc(store: ^Multi_Gen_Store) -> int {
	return len(store.cache_storage) + (len(store.overlay.obs_bits)+len(store.overlay.ret_bits))*size_of(u64)
}

@(private)
a004_generation_record :: proc(seq: u64, local: int, gen_index: u32) -> Cold_H_Record {
	if local < 25 || local > 250 || local%25 != 0 do return a004_test_observation(seq)
	target := seq-1
	switch {
	case gen_index == 2 && local == 25:
		target = 10
	case gen_index == 2 && local == 50:
		target = 12
	case gen_index == 2 && local == 75:
		target = u64(gen_index)*u64(A004_MAX_RECORDS_PER_GEN)+10
	case gen_index == 3 && local == 25:
		target = 2*u64(A004_MAX_RECORDS_PER_GEN)+10 // G3 retracts an observation in G2.
	case gen_index == 5 && local == 25:
		target = 5*u64(A004_MAX_RECORDS_PER_GEN)+10 // First retraction of the G5 target.
	case gen_index == 6 && local == 25:
		target = 5*u64(A004_MAX_RECORDS_PER_GEN)+10 // Duplicate cross-generation marker is idempotent.
	case gen_index == 7 && local == 25:
		target = 5*u64(A004_MAX_RECORDS_PER_GEN)+11 // G7 retracts a second observation in G5.
	}
	return a004_retraction_record(seq, target)
}

@(private)
a004_append_generation :: proc(
	store: ^Multi_Gen_Store,
	all_records: ^[A004_MAX_TOTAL_RECORDS]Cold_H_Record,
	start_seq: u64,
	gen_index: u32,
	retraction_count: ^u32,
) -> Store_Error {
	for local in 0..<A004_MAX_RECORDS_PER_GEN {
		seq := start_seq+u64(local)
		record := a004_generation_record(seq, local, gen_index)
		if record.kind == RETRACTION_KIND && retraction_count != nil do retraction_count^ += 1
		if err := multi_gen_append(store, record, .Flush_On_Seal); err != .None do return err
		all_records[int(seq)] = record
	}
	return multi_gen_seal(store)
}

@(test)
test_a004_open_recovery_tail_and_orphan_temp :: proc(t: ^testing.T) {
	dir := a004_test_dir("recovery-tail")
	if !testing.expect(t, a004_prepare_test_dir(dir), "recovery directory is isolated") do return
	defer os.remove_all(dir)
	store: Multi_Gen_Store
	if !testing.expect(t, multi_gen_init(&store, dir, 1024, A004_MAX_CACHE_SLOTS) == .None, "store creates manifest and active WAL") do return
	for seq in 0..<5 {
		record := a004_test_observation(u64(seq))
		if !testing.expect(t, multi_gen_append(&store, record, .Flush_Every_Append) == .None, "durable observation appends") { multi_gen_destroy(&store); return }
	}
	multi_gen_destroy(&store)
	wal_path := fmt.tprintf("%s\\gen_0000.wal", dir)
	tail := [9]u8{0x4d, 0x57, 0x41, 0x4c, 1, 2, 3, 4, 5}
	if !testing.expect(t, wal_append_bytes(wal_path, tail[:], true), "torn tail appended after durable records") do return
	refused: Multi_Gen_Store
	refuse_status := multi_gen_open_existing(&refused, dir, 1024, A004_MAX_CACHE_SLOTS, .Refuse_Torn_Tail)
	testing.expect(t, refuse_status == .Wal, "startup refuses torn active WAL in strict mode")
	if refused.initialized do multi_gen_destroy(&refused)
	recovered: Multi_Gen_Store
	recover_status := multi_gen_open_existing(&recovered, dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail)
	if !testing.expect(t, recover_status == .None && recovered.active_count == 5 && recovered.next_seq == 5, "truncate recovery retains exactly the five committed frames") {
		if recovered.initialized do multi_gen_destroy(&recovered)
		return
	}
	query := multi_gen_query(&recovered, 4)
	ref := a004_replay_reference(recovered.active_records[:int(recovered.active_count)], 4)
	testing.expect(t, query.status == .None && a004_checkpoint_matches(query.checkpoint, ref), "recovered prefix matches cold reference replay")
	multi_gen_destroy(&recovered)

	tmp := fmt.tprintf("%s\\gen_0000.cold_H.bin.tmp", dir)
	testing.expect(t, os.write_entire_file(tmp, []u8{1,2,3,4,5}) == nil, "orphan temporary seal staged")
	cleanup: Multi_Gen_Store
	cleanup_status := multi_gen_open_existing(&cleanup, dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail)
	testing.expect(t, cleanup_status == .None && !os.exists(tmp), "restart removes uncommitted orphan seal without touching active WAL")
	if cleanup.initialized do multi_gen_destroy(&cleanup)
}

@(test)
test_a004_rollover_16_generations_restart_and_suffix_parity :: proc(t: ^testing.T) {
	dir := a004_test_dir("rollover-16")
	if !testing.expect(t, a004_prepare_test_dir(dir), "rollover directory is isolated") do return
	defer os.remove_all(dir)
	records: [A004_MAX_TOTAL_RECORDS]Cold_H_Record
	store: Multi_Gen_Store
	if !testing.expect(t, multi_gen_init(&store, dir, 1024, A004_MAX_CACHE_SLOTS) == .None, "16-generation store initializes with one shared cache") do return
	retractions: u32 = 0
	first_heap := a004_store_heap_bytes(&store)
	for gen in 0..<8 {
		start := u64(gen)*u64(A004_MAX_RECORDS_PER_GEN)
		if err := a004_append_generation(&store, &records, start, u32(gen), &retractions); err != .None {
			testing.expect(t, false, "first eight generations append and seal")
			multi_gen_destroy(&store)
			return
		}
	}
	testing.expect(t, retractions == 80, "first eight generations contain exactly 80 retraction events")
	bad_target := a004_retraction_record(store.next_seq, 3*u64(A004_MAX_RECORDS_PER_GEN)+25)
	testing.expect(t, multi_gen_append(&store, bad_target, .Flush_On_Seal) == .Bad_Retraction,
		"retraction-of-retraction target is rejected before generation capacity is reached")
	multi_gen_destroy(&store)

	if !testing.expect(t, multi_gen_open_existing(&store, dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail) == .None, "restart reconstructs the sealed chain and active frontier") do return
	for gen in 8..<15 {
		start := u64(gen)*u64(A004_MAX_RECORDS_PER_GEN)
		if err := a004_append_generation(&store, &records, start, u32(gen), nil); err != .None {
			testing.expect(t, false, "remaining eight generations append and seal")
			multi_gen_destroy(&store)
			return
		}
	}
	for local in 0..<A004_MAX_RECORDS_PER_GEN {
		seq := u64(15)*u64(A004_MAX_RECORDS_PER_GEN)+u64(local)
		record := a004_generation_record(seq, local, 15)
		if err := multi_gen_append(&store, record, .Flush_On_Seal); err != .None {
			testing.expect(t, false, "G15 active frontier appends all final records")
			multi_gen_destroy(&store)
			return
		}
		records[int(seq)] = record
	}
	testing.expect(t, store.gen_count == 15 && store.next_seq == A004_MAX_TOTAL_RECORDS, "G0 through G14 are sealed while G15 holds the 4096-record frontier")
	testing.expect(t, a004_store_heap_bytes(&store) == first_heap, "cache and replay heap capacity stays constant across all rollovers")
	if err := store_full_replay_validate(&store); !testing.expect(t, err == .None, "complete cold chain reproduces its sealed boundary checkpoints") {
		multi_gen_destroy(&store)
		return
	}

	// The two G2->G0 markers remove two early successes; the predictive value
	// moves from above one half to below one half without reading guessed truth.
	before := multi_gen_query(&store, 536)
	after := multi_gen_query(&store, 562)
	before_order, before_status := rat_cmp(before.root1_predictive, Rat128{1, 2})
	after_order, after_status := rat_cmp(after.root1_predictive, Rat128{1, 2})
	testing.expect(t, before.status == .None && after.status == .None && before_status == .Ok && after_status == .Ok && before_order > 0 && after_order < 0,
		"G2 cross-generation retractions move the exact predictive probability across one half")

	// G7->G5 is the newest crossing marker. Its latest exact boundary is G5;
	// no payload from G0..G4 is needed to answer the query.
	for i in 0..<int(store.cache_slots) do store.cache[i].valid = false
	store.telemetry = {}
	query_cursor := u64(7*A004_MAX_RECORDS_PER_GEN+25)
	query := multi_gen_query(&store, query_cursor)
	reference := a004_replay_reference(records[:], query_cursor)
	old_generation_reads: u32 = 0
	for i in 0..<5 do old_generation_reads += store.telemetry.chunks_by_gen[i]
	testing.expect(t, query.status == .None && a004_checkpoint_matches(query.checkpoint, reference), "G7->G5 suffix result matches full replay")
	testing.expect(t, query.start_gen == 5 && old_generation_reads == 0, "G7->G5 query reconstitutes from G5 without reading G0..G4")

	// The active G15 slice can be answered from its entry checkpoint and WAL
	// records; it must not read any sealed generation for an intra-generation ret.
	for i in 0..<int(store.cache_slots) do store.cache[i].valid = false
	store.telemetry = {}
	intra_cursor := u64(15*A004_MAX_RECORDS_PER_GEN+25)
	intra := multi_gen_query(&store, intra_cursor)
	testing.expect(t, intra.status == .None && intra.start_gen == 15 && store.telemetry.query_chunk_reads == 0,
		"intra-generation retraction uses the active frontier with zero sealed-chunk reads")
	if !testing.expect(t, multi_gen_seal(&store) == .None, "final G15 generation seals after active-frontier query") {
		multi_gen_destroy(&store)
		return
	}
	testing.expect(t, store.gen_count == 16 && store.next_seq == A004_MAX_TOTAL_RECORDS, "G0 through G15 seal exactly 4096 global records")

	// Compare more than fifty bitemporal cursors against independent full replay.
	parity_ok := true
	for cursor := u64(0); cursor < store.next_seq; cursor += 73 {
		got := multi_gen_query(&store, cursor)
		want := a004_replay_reference(records[:], cursor)
		if got.status != .None || !a004_checkpoint_matches(got.checkpoint, want) { parity_ok = false; break }
	}
	testing.expect(t, parity_ok, "57+ bitemporal cursor results match independent full cold replay")

	// An old observation cannot be retracted twice semantically, but duplicate
	// markers remain accepted and do not subtract twice.
	duplicate_query := multi_gen_query(&store, 6*u64(A004_MAX_RECORDS_PER_GEN)+25)
	duplicate_reference := a004_replay_reference(records[:], 6*u64(A004_MAX_RECORDS_PER_GEN)+25)
	testing.expect(t, duplicate_query.status == .None && a004_checkpoint_matches(duplicate_query.checkpoint, duplicate_reference), "duplicate cross-generation retraction is idempotent")

	// Count allocations only after engine/cache initialization. Query-local
	// execution must not grow the allocator map or allocate scratch.
	track: mem.Tracking_Allocator
	old_allocator := context.allocator
	mem.tracking_allocator_init(&track, old_allocator, old_allocator)
	context.allocator = mem.tracking_allocator(&track)
	for i in 0..<32 { _ = multi_gen_query(&store, u64(A004_MAX_TOTAL_RECORDS-1-i)) }
	context.allocator = old_allocator
	testing.expect(t, track.total_allocation_count == 0 && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0,
		"32 warm cross-generation queries allocate zero bytes and perform zero bad frees")
	mem.tracking_allocator_destroy(&track)
	multi_gen_destroy(&store)
	if !testing.expect(t, multi_gen_open_existing(&store, dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail) == .None,
		"full 16-generation manifest reopens at capacity") { return }
	testing.expect(t, store.gen_count == 16 && store_full_replay_validate(&store) == .None,
		"reopened full-capacity chain retains all sealed generations and replay parity")
	multi_gen_destroy(&store)
}

@(test)
test_a004_reopen_completes_post_rename_crash_and_rejects_tamper :: proc(t: ^testing.T) {
	dir := a004_test_dir("post-rename")
	if !testing.expect(t, a004_prepare_test_dir(dir), "post-rename directory is isolated") do return
	defer os.remove_all(dir)
	store: Multi_Gen_Store
	if !testing.expect(t, multi_gen_init(&store, dir, 1024, A004_MAX_CACHE_SLOTS) == .None, "post-rename fixture initializes") do return
	for seq in 0..<A004_MAX_RECORDS_PER_GEN {
		if err := multi_gen_append(&store, a004_test_observation(u64(seq)), .Flush_On_Seal); err != .None {
			testing.expect(t, false, "post-rename fixture records append")
			multi_gen_destroy(&store)
			return
		}
	}
	query := multi_gen_query(&store, A004_MAX_RECORDS_PER_GEN-1)
	final := fmt.tprintf("%s\\gen_0000.cold_H.bin", dir)
	tmp := fmt.tprintf("%s\\gen_0000.cold_H.bin.tmp", dir)
	_, seal_status := cold_h_seal_generation(tmp, final, store.active_records[:int(store.active_count)], store.active_gen_id, 0, {}, store.payload_cap, query.checkpoint)
	if !testing.expect(t, seal_status == .Ok, "crash is staged after final rename but before manifest replacement") { multi_gen_destroy(&store); return }
	multi_gen_destroy(&store)
	if !testing.expect(t, multi_gen_open_existing(&store, dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail) == .None,
		"recovery verifies and idempotently commits valid unlisted final seal") { return }
	testing.expect(t, store.gen_count == 1 && store.next_seq == A004_MAX_RECORDS_PER_GEN && !os.exists(fmt.tprintf("%s\\gen_0000.wal", dir)),
		"recovered seal advances manifest and retires its stale WAL")
	multi_gen_destroy(&store)
	stale_wal := fmt.tprintf("%s\\gen_0000.wal", dir)
	stale_frame: [A004_WAL_FIXED_BYTES+A004_WAL_PAYLOAD_BYTES]u8
	stale_record := a004_test_observation(0)
	stale_len := wal_encode_frame(stale_frame[:], 1, stale_record)
	testing.expect(t, wal_append_bytes(stale_wal, stale_frame[:stale_len], true), "post-manifest stale WAL crash state staged")
	if !testing.expect(t, multi_gen_open_existing(&store, dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail) == .None,
		"startup tolerates and removes an already-committed generation WAL") { return }
	testing.expect(t, store.next_seq == A004_MAX_RECORDS_PER_GEN && !os.exists(stale_wal),
		"post-manifest stale WAL is removed without replaying duplicate sequence IDs")
	multi_gen_destroy(&store)

	bad_dir := a004_test_dir("post-rename-corrupt")
	if !testing.expect(t, a004_prepare_test_dir(bad_dir), "tamper directory is isolated") do return
	defer os.remove_all(bad_dir)
	if !testing.expect(t, multi_gen_init(&store, bad_dir, 1024, A004_MAX_CACHE_SLOTS) == .None, "tamper fixture initializes") do return
	for seq in 0..<4 do _ = multi_gen_append(&store, a004_test_observation(u64(seq)), .Flush_On_Seal)
	tiny_query := multi_gen_query(&store, 3)
	bad_final := fmt.tprintf("%s\\gen_0000.cold_H.bin", bad_dir)
	bad_tmp := fmt.tprintf("%s\\gen_0000.cold_H.bin.tmp", bad_dir)
	_, bad_seal_status := cold_h_seal_generation(bad_tmp, bad_final, store.active_records[:int(store.active_count)], 1, 0, {}, 1024, tiny_query.checkpoint)
	if !testing.expect(t, bad_seal_status == .Ok, "tamper control seal is valid before mutation") { multi_gen_destroy(&store); return }
	multi_gen_destroy(&store)
	bytes, read_err := os.read_entire_file(bad_final, context.allocator)
	if !testing.expect(t, read_err == nil && len(bytes) > 0, "tamper control file opens") { return }
	bytes[len(bytes)-1] ~= 1
	_ = os.write_entire_file(bad_final, bytes)
	delete(bytes)
	tampered: Multi_Gen_Store
	tamper_status := multi_gen_open_existing(&tampered, bad_dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail)
	testing.expect(t, tamper_status != .None, "tampered post-rename seal fails closed")
	if tampered.initialized do multi_gen_destroy(&tampered)

	// A valid but divergent WAL cannot be silently discarded in favor of a
	// different unlisted seal. Both artifacts are individually well-formed.
	diverge_dir := a004_test_dir("post-rename-divergent-wal")
	if !testing.expect(t, a004_prepare_test_dir(diverge_dir), "divergent WAL directory is isolated") do return
	defer os.remove_all(diverge_dir)
	if !testing.expect(t, multi_gen_init(&store, diverge_dir, 1024, A004_MAX_CACHE_SLOTS) == .None, "divergent WAL fixture initializes") do return
	for seq in 0..<4 do _ = multi_gen_append(&store, a004_test_observation(u64(seq)), .Flush_On_Seal)
	diverge_query := multi_gen_query(&store, 3)
	diverge_final := fmt.tprintf("%s\\gen_0000.cold_H.bin", diverge_dir)
	diverge_tmp := fmt.tprintf("%s\\gen_0000.cold_H.bin.tmp", diverge_dir)
	_, diverge_seal_status := cold_h_seal_generation(diverge_tmp, diverge_final, store.active_records[:int(store.active_count)], 1, 0, {}, 1024, diverge_query.checkpoint)
	if !testing.expect(t, diverge_seal_status == .Ok, "divergent control seal is valid before WAL mutation") { multi_gen_destroy(&store); return }
	diverge_wal := fmt.tprintf("%s\\gen_0000.wal", diverge_dir)
	wal_bytes, wal_read_err := os.read_entire_file(diverge_wal, context.allocator)
	if !testing.expect(t, wal_read_err == nil && len(wal_bytes) >= A004_WAL_FIXED_BYTES+A004_WAL_PAYLOAD_BYTES, "valid append WAL is available for a semantic divergence control") {
		if wal_read_err == nil do delete(wal_bytes)
		multi_gen_destroy(&store)
		return
	}
	changed := a004_test_observation(0)
	changed.outcome = 1-changed.outcome
	frame: [A004_WAL_FIXED_BYTES+A004_WAL_PAYLOAD_BYTES]u8
	frame_len := wal_encode_frame(frame[:], 1, changed)
	copy(wal_bytes[:frame_len], frame[:frame_len])
	_ = os.write_entire_file(diverge_wal, wal_bytes)
	delete(wal_bytes)
	multi_gen_destroy(&store)
	diverged: Multi_Gen_Store
	diverge_status := multi_gen_open_existing(&diverged, diverge_dir, 1024, A004_MAX_CACHE_SLOTS, .Recover_Truncate_Tail)
	testing.expect(t, diverge_status == .Manifest, "recovery refuses individually valid but divergent WAL and seal contents")
	if diverged.initialized do multi_gen_destroy(&diverged)
}
