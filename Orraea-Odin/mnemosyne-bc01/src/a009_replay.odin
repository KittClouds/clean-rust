package mnemosyne_bc01

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"

OBSERVATION_KIND :: u8(0)
RETRACTION_KIND  :: u8(1)

A009_Query :: struct {
	observation:             Cold_H_Record,
	retraction:              Cold_H_Record,
	has_retraction:           bool,
	cursor_exclusive:         u64,
	retraction_target_seq:    u64,
}

A009_Layout_Result :: struct {
	query_count:                  u32,
	append_only_retractions:      u32,
	decision_parity_queries:      u32,
	router_reconstitutions:       u32,
	router_fast_safe:             u32,
	router_fast_unsafe:           u32,
	router_bytes_initial:         u64,
	router_bytes_retraction:      u64,
	router_bytes_reconstitution:  u64,
	router_bytes_total:           u64,
	router_sha_checks:            u64,
	oracle_bytes_initial:          u64,
	oracle_bytes_replay:           u64,
	oracle_bytes_total:            u64,
	oracle_sha_checks:             u64,
	fixture_ingest_bytes:          u64,
	fixture_ingest_sha_checks:     u64,
	cache_hits:                    u64,
	cache_misses:                  u64,
	decision_trace_sha256:         [32]u8,
	warm_query_allocations:        u64,
	status:                       Replay_Error,
}

Replay_Workspace :: struct {
	active:   []bool,
	roots:    []u8,
	outcomes: []u16,
}

replay_workspace_init :: proc(record_count: u32) -> (workspace: Replay_Workspace, ok: bool) {
	count := int(record_count)
	if count <= 0 do return {}, false
	workspace.active = make([]bool, count, context.allocator)
	workspace.roots = make([]u8, count, context.allocator)
	workspace.outcomes = make([]u16, count, context.allocator)
	return workspace, true
}

replay_workspace_destroy :: proc(workspace: ^Replay_Workspace) {
	if workspace == nil do return
	if len(workspace.active) > 0 do delete(workspace.active)
	if len(workspace.roots) > 0 do delete(workspace.roots)
	if len(workspace.outcomes) > 0 do delete(workspace.outcomes)
	workspace^ = {}
}

@(private)
replay_workspace_reset :: proc(workspace: ^Replay_Workspace) {
	for &value in workspace.active do value = false
	for &value in workspace.roots do value = 0
	for &value in workspace.outcomes do value = 0
}

@(private)
read_seq_record :: proc(reader: ^Cold_H_Reader, seq: u64) -> (record: Cold_H_Record, status: Reader_Status) {
	chunk_idx, in_range := reader_chunk_for_seq(reader, seq)
	if !in_range do return {}, .Bad_Chunk_Index
	payload, read_status := cold_h_read_chunk(reader, chunk_idx)
	if read_status != .Ok do return {}, read_status
	entry := reader.chunks[chunk_idx]
	decoded_record, ok := reader_get_record(payload, u32(seq-u64(entry.first_seq)))
	if !ok do return {}, .Bad_Chunk_Header
	return decoded_record, .Ok
}

@(private)
replay_prefix_exact :: proc(
	reader: ^Cold_H_Reader,
	cursor_exclusive: u64,
	target_root: u8,
	workspace: ^Replay_Workspace,
) -> (successes, count: u32, err: Replay_Error) {
	if reader == nil || cursor_exclusive > u64(reader.header.record_count) do return 0, 0, .Cursor_Out_Of_Range
	replay_workspace_reset(workspace)
	for &entry in reader.chunks {
		if u64(entry.first_seq) >= cursor_exclusive do break
		payload, read_status := cold_h_read_chunk(reader, entry.index)
		if read_status != .Ok do return 0, 0, .Wire_Failure
		for row_idx in 0..<entry.record_count {
			record, record_ok := reader_get_record(payload, row_idx)
			if !record_ok do return 0, 0, .Wire_Failure
			if record.seq >= cursor_exclusive do break
			if record.seq != u64(entry.first_seq)+u64(row_idx) do return 0, 0, .Sequence_Out_Of_Order
			if record.item_id >= u32(len(workspace.active)) do return 0, 0, .Wire_Failure
			item := int(record.item_id)
			switch record.kind {
			case OBSERVATION_KIND:
				if record.root > 1 || record.outcome > 1 || workspace.active[item] do return 0, 0, .Wire_Failure
				workspace.active[item] = true
				workspace.roots[item] = record.root
				workspace.outcomes[item] = record.outcome
			case RETRACTION_KIND:
				if record.root != 255 || record.outcome != 0 || !workspace.active[item] do return 0, 0, .Wire_Failure
				workspace.active[item] = false
			case:
				return 0, 0, .Wire_Failure
			}
		}
	}
	for item in 0..<len(workspace.active) {
		if workspace.active[item] && workspace.roots[item] == target_root {
			count += 1
			successes += u32(workspace.outcomes[item])
		}
	}
	return successes, count, .None
}

@(private)
append_decimal_u64 :: proc(ctx: ^sha2.Context_256, value: u64) {
	buf: [20]u8
	end := len(buf)
	pos := end
	n := value
	if n == 0 {
		pos -= 1
		buf[pos] = '0'
	} else {
		for n > 0 {
			pos -= 1
			buf[pos] = u8('0') + u8(n%10)
			n /= 10
		}
	}
	sha2.update(ctx, buf[pos:end])
}

@(private)
append_trace_line :: proc(
	ctx: ^sha2.Context_256,
	prefix: u32,
	root: u8,
	decision: Decision,
	did_reconstitute: bool,
) {
	append_decimal_u64(ctx, u64(prefix))
	sha2.update(ctx, []u8{':'})
	append_decimal_u64(ctx, u64(root))
	sha2.update(ctx, []u8{':'})
	switch decision {
	case .Safe: sha2.update(ctx, []u8{'S', 'A', 'F', 'E'})
	case .Unsafe: sha2.update(ctx, []u8{'U', 'N', 'S', 'A', 'F', 'E'})
	case .Unknown: sha2.update(ctx, []u8{'U', 'N', 'K', 'N', 'O', 'W', 'N'})
	case .Reconstitute: sha2.update(ctx, []u8{'R', 'E', 'C', 'O', 'N', 'S', 'T', 'I', 'T', 'U', 'T', 'E'})
	}
	sha2.update(ctx, []u8{':'})
	if did_reconstitute {
		sha2.update(ctx, []u8{'1', '\n'})
	} else {
		sha2.update(ctx, []u8{'0', '\n'})
	}
}

@(private)
decode_fixture_records :: proc(path: string) -> (records: []Cold_H_Record, reader: Cold_H_Reader, result: A009_Layout_Result) {
	opened_reader, open_status := cold_h_open(path, 0, nil)
	if open_status != .Ok {
		result.status = .Wire_Failure
		return
	}
	reader = opened_reader
	records = make([]Cold_H_Record, int(reader.header.record_count), context.allocator)
	for &entry in reader.chunks {
		payload, read_status := cold_h_read_chunk(&reader, entry.index)
		if read_status != .Ok {
			result.status = .Wire_Failure
			return
		}
		for row_idx in 0..<entry.record_count {
			record, ok := reader_get_record(payload, row_idx)
			if !ok || record.seq != u64(entry.first_seq)+u64(row_idx) {
				result.status = .Sequence_Out_Of_Order
				return
			}
			records[int(record.seq)] = record
		}
	}
	result.fixture_ingest_bytes = reader.telemetry.query_read_bytes
	result.fixture_ingest_sha_checks = reader.telemetry.query_sha_checks
	return
}

// Runs the frozen a009 schedule against the actual cold_H.bin bytes. The
// initial fixture scan is reported separately; router/oracle counters start
// after the immutable online event sequence has been staged.
run_a009_layout :: proc(path: string, cache_slots: u32) -> A009_Layout_Result {
	result: A009_Layout_Result
	if cache_slots > 4096 {
		result.status = .Wire_Failure
		return result
	}
	records, source_reader, source_result := decode_fixture_records(path)
	result.fixture_ingest_bytes = source_result.fixture_ingest_bytes
	result.fixture_ingest_sha_checks = source_result.fixture_ingest_sha_checks
	if source_result.status != .None {
		result.status = source_result.status
		if len(records) > 0 do delete(records)
		cold_h_close(&source_reader)
		return result
	}
	defer {
		if len(records) > 0 do delete(records)
		cold_h_close(&source_reader)
	}

	queries := make([]A009_Query, int(source_reader.header.record_count), context.allocator)
	defer delete(queries)
	item_seq := make([]u64, int(source_reader.header.record_count), context.allocator)
	defer delete(item_seq)
	for &seq in item_seq do seq = max(u64)
	query_count: u32 = 0
	for i in 0..<len(records) {
		record := records[i]
		if record.seq != u64(i) {
			result.status = .Sequence_Out_Of_Order
			return result
		}
		switch record.kind {
		case OBSERVATION_KIND:
			if record.item_id >= u32(len(item_seq)) || record.root > 1 || record.outcome > 1 || record.tick != record.seq {
				result.status = .Wire_Failure
				return result
			}
			item_seq[int(record.item_id)] = record.seq
			query := A009_Query{observation = record, cursor_exclusive = record.seq+1}
			if i+1 < len(records) && records[i+1].kind == RETRACTION_KIND {
				retract := records[i+1]
				if retract.seq != record.seq+1 || retract.root != 255 || retract.outcome != 0 || retract.tick != retract.seq {
					result.status = .Wire_Failure
					return result
				}
				query.retraction = retract
				query.has_retraction = true
				query.cursor_exclusive = retract.seq+1
				if retract.item_id >= u32(len(item_seq)) || item_seq[int(retract.item_id)] == max(u64) {
					result.status = .Wire_Failure
					return result
				}
				query.retraction_target_seq = item_seq[int(retract.item_id)]
				query_count += 1
			} else {
				query_count += 1
			}
			queries[int(query_count-1)] = query
		case RETRACTION_KIND:
			if record.root != 255 || record.outcome != 0 || record.tick != record.seq {
				result.status = .Wire_Failure
				return result
			}
		case:
			result.status = .Wire_Failure
			return result
		}
	}
	if query_count != 1000 {
		result.status = .Wire_Failure
		return result
	}
	result.query_count = query_count

	router, router_status := cold_h_open(path, cache_slots, nil)
	if router_status != .Ok {
		result.status = .Wire_Failure
		return result
	}
	defer cold_h_close(&router)
	oracle, oracle_status := cold_h_open(path, 0, nil)
	if oracle_status != .Ok {
		result.status = .Wire_Failure
		return result
	}
	defer cold_h_close(&oracle)
	result.router_bytes_initial = router.telemetry.open_read_bytes
	result.oracle_bytes_initial = oracle.telemetry.open_read_bytes
	reader_reset_query_telemetry(&router)
	reader_reset_query_telemetry(&oracle)

	max_item := source_reader.header.record_count
	workspace, workspace_ok := replay_workspace_init(max_item)
	if !workspace_ok {
		result.status = .Wire_Failure
		return result
	}
	defer replay_workspace_destroy(&workspace)
	oracle_workspace, oracle_workspace_ok := replay_workspace_init(max_item)
	if !oracle_workspace_ok {
		result.status = .Wire_Failure
		return result
	}
	defer replay_workspace_destroy(&oracle_workspace)
	overlay, overlay_ok := overlay_init(u64(router.header.record_count))
	if !overlay_ok {
		result.status = .Wire_Failure
		return result
	}
	defer overlay_destroy(&overlay)

	active: [1050]bool
	active_root: [1050]u8
	active_outcome: [1050]u16
	summaries: [2]Summary_Interval
	trace: sha2.Context_256
	sha2.init_256(&trace)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	old_allocator := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	allocs_before := track.total_allocation_count
	for qi in 0..<int(query_count) {
		query := queries[qi]
		obs := query.observation
		item := int(obs.item_id)
		if item >= len(active) || active[item] {
			result.status = .Wire_Failure
			break
		}
		if overlay_observe(&overlay, obs.seq) != .None {
			result.status = .Wire_Failure
			break
		}
		active[item] = true
		active_root[item] = obs.root
		active_outcome[item] = obs.outcome
		summaries[int(obs.root)] = summary_update(summaries[int(obs.root)], obs.outcome, true)

		if query.has_retraction {
			before_bytes := router.telemetry.query_read_bytes
			before_sha := router.telemetry.query_sha_checks
			target, target_status := read_seq_record(&router, query.retraction_target_seq)
			result.router_bytes_retraction += router.telemetry.query_read_bytes-before_bytes
			if target_status != .Ok { result.status = .Wire_Failure; break }
			result.router_sha_checks += router.telemetry.query_sha_checks-before_sha
			ret := query.retraction
			if target.kind != OBSERVATION_KIND || target.item_id != ret.item_id || target.seq != query.retraction_target_seq || target.seq >= ret.seq || !active[int(target.item_id)] {
				result.status = .Wire_Failure
				break
			}
			if overlay_apply_retraction(&overlay, ret.seq, target.seq) != .None { result.status = .Wire_Failure; break }
			active[int(target.item_id)] = false
			summaries[int(target.root)] = summary_update(summaries[int(target.root)], target.outcome, false)
			result.append_only_retractions += 1
		}

		selected := summary_margin_decision(summaries[int(obs.root)])
		did_reconstitute := selected == .Reconstitute || selected == .Unknown
		if selected == .Safe {
			result.router_fast_safe += 1
		} else if selected == .Unsafe {
			result.router_fast_unsafe += 1
		} else {
			result.router_reconstitutions += 1
			before_bytes := router.telemetry.query_read_bytes
			before_sha := router.telemetry.query_sha_checks
			successes, count, replay_err := replay_prefix_exact(&router, query.cursor_exclusive, obs.root, &workspace)
			result.router_bytes_reconstitution += router.telemetry.query_read_bytes-before_bytes
			result.router_sha_checks += router.telemetry.query_sha_checks-before_sha
			if replay_err != .None || count != summaries[int(obs.root)].count {
				result.status = .Wire_Failure
				break
			}
			selected = summary_exact_decision(successes, count)
			lo, hi := quantize_summary(count, successes, successes)
			summaries[int(obs.root)] = Summary_Interval{count, lo, hi}
		}

		before_bytes := oracle.telemetry.query_read_bytes
		before_sha := oracle.telemetry.query_sha_checks
		oracle_successes, oracle_count, oracle_err := replay_prefix_exact(&oracle, query.cursor_exclusive, obs.root, &oracle_workspace)
		result.oracle_bytes_replay += oracle.telemetry.query_read_bytes-before_bytes
		result.oracle_sha_checks += oracle.telemetry.query_sha_checks-before_sha
		if oracle_err != .None || selected != summary_exact_decision(oracle_successes, oracle_count) {
			result.status = .Wire_Failure
			break
		}
		result.decision_parity_queries += 1
		append_trace_line(&trace, u32(qi+1), obs.root, selected, did_reconstitute)
	}
	result.warm_query_allocations = u64(track.total_allocation_count-allocs_before)
	context.allocator = old_allocator
	if result.status != .None {
		fmt.eprintln("a009 replay stopped", result.status, "queries", result.decision_parity_queries, "retractions", result.append_only_retractions, "router bytes", result.router_bytes_retraction, result.router_bytes_reconstitution, "oracle bytes", result.oracle_bytes_replay)
	}
	if result.status == .None && result.decision_parity_queries == query_count {
		sha2.final(&trace, result.decision_trace_sha256[:])
		result.status = .None
	} else if result.status == .None {
		result.status = .Wire_Failure
	}
	result.router_bytes_total = result.router_bytes_initial + result.router_bytes_retraction + result.router_bytes_reconstitution
	result.router_sha_checks += router.telemetry.open_sha_checks
	result.cache_hits = router.telemetry.cache_hits
	result.cache_misses = router.telemetry.cache_misses
	result.oracle_bytes_total = result.oracle_bytes_initial + result.oracle_bytes_replay
	result.oracle_sha_checks += oracle.telemetry.open_sha_checks
	return result
}
