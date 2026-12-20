package looking_glass_db

import mn "../../mnemosyne-bc01/src"

// Exact_Rational keeps the continuation posterior separate from viability and
// directed action cost. Numerator and denominator are never converted to f64.
Exact_Rational :: mn.Rat128
Q40_Probability_Interval :: mn.Prob_Interval
Q40_ONE :: mn.Q40_ONE

Continuation_Fiber :: struct {
	cluster_id:     u64,
	posterior:      Exact_Rational,
	probability:    Q40_Probability_Interval,
	history_digest: [32]u8,
	generation:     u64,
}

Viability_State :: enum u8 {
	Unknown,
	Viable,
	Nonviable,
	Contested,
}

Directed_Cost_Window :: struct {
	cost_lower:       u64,
	cost_upper:       u64,
	valid_from_tick:  u64,
	next_change_tick: u64,
	reachable:        bool,
}

// These coordinates are intentionally not reducible to a single score.
Three_Coordinate_State :: struct {
	continuation: Continuation_Fiber,
	viability:    Viability_State,
	directed:     Directed_Cost_Window,
}

Cold_H_Boundary_Status :: enum u8 {
	Invalid_Input,
	Overlay_Not_Ready,
	Candidate_Not_In_Hot_Topk,
	No_Read_Safe,
	No_Read_Unsafe,
	Cold_H_Resolved,
	Cold_H_Failure,
}

Cold_H_Boundary_Result :: struct {
	status:          Cold_H_Boundary_Status,
	item_id:         i32,
	search_rank:     u32,
	groups_skipped:  u32,
	items_skipped:   u32,
	item_skip_ratio: f64,
	reader_calls:    u32,
	record_status:   Cold_H_Record_Status,
}

three_coordinate_valid :: proc(state: Three_Coordinate_State) -> bool {
	if state.continuation.posterior.den == 0 ||
		state.continuation.posterior.num > state.continuation.posterior.den {
		return false
	}
	if state.continuation.probability.lo > state.continuation.probability.hi ||
		state.continuation.probability.hi > Q40_ONE {
		return false
	}
	if state.directed.cost_lower > state.directed.cost_upper do return false
	if state.directed.next_change_tick <= state.directed.valid_from_tick do return false
	return true
}

vantage_contains_tick :: #force_inline proc "contextless" (valid_from, next_change, tick: u64) -> bool {
	return valid_from <= tick && tick < next_change
}
