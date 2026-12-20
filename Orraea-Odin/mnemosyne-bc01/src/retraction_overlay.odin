package mnemosyne_bc01

Replay_Error :: enum u8 {
	None,
	Wire_Failure,
	Invalid_Retraction_Target,
	Invalid_Retraction_Kind,
	Sequence_Out_Of_Order,
	Cursor_Out_Of_Range,
	Duplicate_Observation,
}

Cold_H_Record :: struct {
	seq:     u64,
	item_id: u32,
	kind:    u8,
	root:    u8,
	outcome: u16,
	tick:    u64,
}

Retraction_Bitset :: struct {
	max_seq:  u64,
	obs_bits: []u64,
	ret_bits: []u64,
}

overlay_init :: proc(max_seq: u64) -> (overlay: Retraction_Bitset, ok: bool) {
	if max_seq > u64(max(int)-63) do return {}, false
	word_count := int((max_seq+63)/64)
	if word_count > 0 {
		overlay.obs_bits = make([]u64, word_count, context.allocator)
		overlay.ret_bits = make([]u64, word_count, context.allocator)
	}
	overlay.max_seq = max_seq
	return overlay, true
}

overlay_destroy :: proc(overlay: ^Retraction_Bitset) {
	if overlay == nil do return
	if len(overlay.obs_bits) > 0 do delete(overlay.obs_bits)
	if len(overlay.ret_bits) > 0 do delete(overlay.ret_bits)
	overlay^ = {}
}

overlay_reset :: proc(overlay: ^Retraction_Bitset) {
	if overlay == nil do return
	for &word in overlay.obs_bits do word = 0
	for &word in overlay.ret_bits do word = 0
}

@(private)
overlay_bit_test :: proc(words: []u64, seq: u64) -> bool {
	word := int(seq >> 6)
	if word < 0 || word >= len(words) do return false
	return (words[word] & (u64(1) << (seq & 63))) != 0
}

@(private)
overlay_bit_set :: proc(words: []u64, seq: u64) -> bool {
	word := int(seq >> 6)
	if word < 0 || word >= len(words) do return false
	words[word] |= u64(1) << (seq & 63)
	return true
}

overlay_observe :: proc(overlay: ^Retraction_Bitset, seq: u64) -> Replay_Error {
	if overlay == nil || seq >= overlay.max_seq do return .Cursor_Out_Of_Range
	if overlay_bit_test(overlay.obs_bits, seq) do return .Duplicate_Observation
	if !overlay_bit_set(overlay.obs_bits, seq) do return .Cursor_Out_Of_Range
	return .None
}

// Retraction state is indexed by immutable observation sequence. Reapplying
// the same marker leaves the overlay unchanged; future observations cannot be
// retracted and only sequences previously admitted as observations are legal.
overlay_apply_retraction :: proc(
	overlay: ^Retraction_Bitset,
	record_seq, target_seq: u64,
) -> Replay_Error {
	if overlay == nil || record_seq >= overlay.max_seq || target_seq >= overlay.max_seq {
		return .Cursor_Out_Of_Range
	}
	if target_seq >= record_seq do return .Invalid_Retraction_Target
	if !overlay_bit_test(overlay.obs_bits, target_seq) do return .Invalid_Retraction_Kind
	if overlay_bit_test(overlay.ret_bits, target_seq) do return .None
	if !overlay_bit_set(overlay.ret_bits, target_seq) do return .Cursor_Out_Of_Range
	return .None
}

overlay_is_retracted :: proc(overlay: ^Retraction_Bitset, seq: u64) -> bool {
	if overlay == nil || seq >= overlay.max_seq do return false
	return overlay_bit_test(overlay.ret_bits, seq)
}

// A cursor is inclusive. Callers must not expose records with seq > cursor;
// the exclusive end passed to the chunk walker is cursor + 1, saturating.
overlay_cursor_exclusive :: proc(cursor_inclusive: u64, record_count: u64) -> (u64, Replay_Error) {
	if record_count == 0 || cursor_inclusive >= record_count do return 0, .Cursor_Out_Of_Range
	return cursor_inclusive+1, .None
}

Summary_Interval :: struct {
	count: u32,
	lo:    u32,
	hi:    u32,
}

Decision :: enum u8 {
	Unknown,
	Safe,
	Unsafe,
	Reconstitute,
}

BIN_WIDTH :: u32(8)

@(private)
quantize_summary :: proc(count, lo, hi: u32) -> (u32, u32) {
	if count == 0 do return 0, 0
	clamped_lo := min(count, lo)
	clamped_hi := max(clamped_lo, min(count, hi))
	lower := (clamped_lo/BIN_WIDTH)*BIN_WIDTH
	upper := min(count, ((clamped_hi/BIN_WIDTH)+1)*BIN_WIDTH-1)
	return lower, upper
}

summary_update :: proc(state: Summary_Interval, outcome: u16, add: bool) -> Summary_Interval {
	count, lo, hi := state.count, state.lo, state.hi
	if add {
		count += 1
		lo += u32(outcome)
		hi += u32(outcome)
	} else {
		if count == 0 do return state
		count -= 1
		if outcome != 0 {
			if lo > 0 do lo -= 1
			if hi > 0 do hi -= 1
		}
	}
	lower, upper := quantize_summary(count, lo, hi)
	return Summary_Interval{count, lower, upper}
}

summary_margin_decision :: proc(state: Summary_Interval) -> Decision {
	if state.count == 0 do return .Unknown
	if 2*(u64(state.lo)+1) >= u64(state.count)+2 do return .Safe
	if 2*(u64(state.hi)+1) < u64(state.count)+2 do return .Unsafe
	return .Reconstitute
}

summary_exact_decision :: proc(successes, count: u32) -> Decision {
	if count == 0 do return .Unknown
	if 2*(u64(successes)+1) >= u64(count)+2 do return .Safe
	return .Unsafe
}
