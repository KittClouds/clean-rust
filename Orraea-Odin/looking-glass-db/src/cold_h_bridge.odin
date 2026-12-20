package looking_glass_db

import mn "../../mnemosyne-bc01/src"
import th "../../thist-space/src"

cold_h_continuation_gate :: proc(path: string) -> mn.Continuation_Gate_Result {
	return mn.run_continuation_gate(path)
}

Cold_H_Session_Status :: enum u8 {
	Ok,
	Closed,
	Cursor_Out_Of_Range,
	Bad_Sequence,
	Bad_Record,
	Invalid_Retraction,
	Reader_Failure,
}

Cold_H_Record_Status :: enum u8 {
	Visible_Observation,
	Retracted_Observation,
	Retraction_Marker,
	Out_Of_Vantage,
	Failure,
}

Cold_H_Session :: struct {
	reader:             mn.Cold_H_Reader,
	overlay:            mn.Retraction_Bitset,
	last_observation:   []u64,
	cursor_exclusive:   u64,
	overlay_ready:      bool,
	is_open:            bool,
}

cold_h_session_open :: proc(path: string, cache_slots: u32, parent: ^mn.Expected_Gen_Parent) -> (session: Cold_H_Session, status: mn.Reader_Status) {
	session.reader, status = mn.cold_h_open(path, cache_slots, parent)
	if status != .Ok do return {}, status
	overlay, ok := mn.overlay_init(u64(session.reader.header.record_count))
	if !ok {
		mn.cold_h_close(&session.reader)
		return {}, .Bad_Layout
	}
	session.overlay = overlay
	if session.reader.header.record_count > 0 {
		session.last_observation = make([]u64, int(session.reader.header.record_count), context.allocator)
		for &seq in session.last_observation do seq = max(u64)
	}
	session.is_open = true
	return session, .Ok
}

cold_h_session_close :: proc(session: ^Cold_H_Session) {
	if session == nil do return
	if session.is_open {
		mn.overlay_destroy(&session.overlay)
		mn.cold_h_close(&session.reader)
	}
	if len(session.last_observation) > 0 do delete(session.last_observation)
	session^ = {}
}

@(private)
cold_h_session_read_seq :: proc(session: ^Cold_H_Session, seq: u64) -> (record: mn.Cold_H_Record, status: Cold_H_Session_Status) {
	if session == nil || !session.is_open do return {}, .Closed
	chunk_idx, in_range := mn.reader_chunk_for_seq(&session.reader, seq)
	if !in_range do return {}, .Cursor_Out_Of_Range
	payload, read_status := mn.cold_h_read_chunk(&session.reader, chunk_idx)
	if read_status != .Ok do return {}, .Reader_Failure
	entry := session.reader.chunks[int(chunk_idx)]
	decoded, ok := mn.reader_get_record(payload, u32(seq-u64(entry.first_seq)))
	if !ok do return {}, .Reader_Failure
	record = decoded
	if record.seq != seq do return {}, .Bad_Sequence
	return record, .Ok
}

// Rebuilds the active-retraction overlay for an exact history prefix. The
// MNEMOSYNE reader validates chunk digests on every cache miss; no writes occur.
cold_h_sync_overlay :: proc(session: ^Cold_H_Session, cursor_exclusive: u64) -> Cold_H_Session_Status {
	if session == nil || !session.is_open do return .Closed
	if cursor_exclusive > u64(session.reader.header.record_count) do return .Cursor_Out_Of_Range
	if session.overlay_ready && session.cursor_exclusive == cursor_exclusive do return .Ok
	mn.overlay_reset(&session.overlay)
	session.overlay_ready = false
	for &seq in session.last_observation do seq = max(u64)
	for seq in u64(0)..<cursor_exclusive {
		record, read_status := cold_h_session_read_seq(session, seq)
		if read_status != .Ok do return read_status
		if record.item_id >= u32(len(session.last_observation)) do return .Bad_Record
		switch record.kind {
		case mn.OBSERVATION_KIND:
			if record.root > 1 || record.outcome > 1 || record.tick != seq do return .Bad_Record
			if mn.overlay_observe(&session.overlay, seq) != .None do return .Bad_Record
			session.last_observation[int(record.item_id)] = seq
		case mn.RETRACTION_KIND:
			if record.root != 255 || record.outcome != 0 || record.tick != seq do return .Bad_Record
			target := session.last_observation[int(record.item_id)]
			if target == max(u64) || mn.overlay_apply_retraction(&session.overlay, seq, target) != .None {
				return .Invalid_Retraction
			}
		case:
			return .Bad_Record
		}
	}
	session.cursor_exclusive = cursor_exclusive
	session.overlay_ready = true
	return .Ok
}

cold_h_read_at_vantage :: proc(session: ^Cold_H_Session, seq, cursor_exclusive: u64) -> (record: mn.Cold_H_Record, result: Cold_H_Record_Status) {
	if session == nil || !session.is_open do return {}, .Failure
	if seq >= cursor_exclusive || cursor_exclusive > u64(session.reader.header.record_count) do return {}, .Out_Of_Vantage
	if cold_h_sync_overlay(session, cursor_exclusive) != .Ok do return {}, .Failure
	decoded, status := cold_h_session_read_seq(session, seq)
	if status != .Ok do return {}, .Failure
	record = decoded
	switch record.kind {
	case mn.RETRACTION_KIND:
		return record, .Retraction_Marker
	case mn.OBSERVATION_KIND:
		if mn.overlay_is_retracted(&session.overlay, seq) do return record, .Retracted_Observation
		return record, .Visible_Observation
	case:
		return {}, .Failure
	}
}

// The Thist Pathfinder result is a hot-RAM candidate source. It never decides
// whether Cold-H may be skipped: MNEMOSYNE's own Q40 interval does that. The
// overlay must already match the requested prefix, preventing an accidental
// full Cold-H scan from being hidden inside a boundary query.
cold_h_boundary_read_for_candidate :: proc(
	session: ^Cold_H_Session,
	hot_search: th.Group_Search_Result,
	search_rank: int,
	seq_by_item: []u64,
	cursor_exclusive: u64,
	prediction: mn.Prob_Interval,
	threshold: u64,
) -> (mn.Cold_H_Record, Cold_H_Boundary_Result) {
	result := Cold_H_Boundary_Result{status = .Invalid_Input, search_rank = u32(max(0, search_rank))}
	if !hot_search.ok || search_rank < 0 || search_rank >= hot_search.count ||
		prediction.lo > prediction.hi || prediction.hi > mn.Q40_ONE || threshold > mn.Q40_ONE {
		return {}, result
	}
	item_id := hot_search.ids[search_rank]
	result.item_id = item_id
	result.groups_skipped = u32(max(0, hot_search.groups_skipped))
	result.items_skipped = u32(max(0, hot_search.items_skipped))
	result.item_skip_ratio = hot_search.item_skip_ratio
	if item_id < 0 || int(item_id) >= len(seq_by_item) {
		return {}, result
	}
	lower_cut := u64(0)
	if threshold > mn.Q40_RECONSTITUTE_MARGIN do lower_cut = threshold - mn.Q40_RECONSTITUTE_MARGIN
	upper_cut := min(mn.Q40_ONE, threshold + mn.Q40_RECONSTITUTE_MARGIN)
	if prediction.lo > upper_cut {
		result.status = .No_Read_Safe
		return {}, result
	}
	if prediction.hi < lower_cut {
		result.status = .No_Read_Unsafe
		return {}, result
	}
	if session == nil || !session.is_open || !session.overlay_ready || session.cursor_exclusive != cursor_exclusive {
		result.status = .Overlay_Not_Ready
		return {}, result
	}
	seq := seq_by_item[int(item_id)]
	if seq >= cursor_exclusive || cursor_exclusive > u64(session.reader.header.record_count) {
		return {}, result
	}
	record, read_status := cold_h_read_at_vantage(session, seq, cursor_exclusive)
	result.reader_calls = 1
	result.record_status = read_status
	if read_status != .Visible_Observation && read_status != .Retracted_Observation {
		result.status = .Cold_H_Failure
		return {}, result
	}
	result.status = .Cold_H_Resolved
	return record, result
}
