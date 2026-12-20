package looking_glass_db

import mn "../../mnemosyne-bc01/src"
import cbwa "../../cbwa-v2/src"
import th "../../thist-space/src"

Bitemporal_Boundary_Status :: enum u8 {
	Invalid_Input,
	Settled_Hot_Viable,
	Settled_Hot_Nonviable,
	Cold_H_Replayed,
	Cold_H_Refused,
	Mixed_Generation_Rejected,
}

Bitemporal_Candidate :: struct {
	item_id:          i32,
	sequence:         u64,
	three_coordinates: Three_Coordinate_State,
	probability:      mn.Prob_Interval,
	threshold:        u64,
	retraction_touched: bool,
	clock:            cbwa.Causal_Clock,
}

Bitemporal_Boundary_Result :: struct {
	status: Bitemporal_Boundary_Status,
	decision: mn.Decision,
	reader_calls: u32,
	observations: u32,
	retractions: u32,
	continuation: Continuation_Fiber,
	viability: Viability_State,
	directed: Directed_Cost_Window,
	missing_distinction_required: bool,
}

// Stage 1 remains entirely hot. Only intervals straddling the decision band,
// or candidates touched by a retraction, reach the authenticated positional
// Cold-H reader and exact Rat128 prefix verifier.
bitemporal_boundary_resolve :: proc(
	session: ^Cold_H_Session,
	hot_search: th.Group_Search_Result,
	search_rank: int,
	seq_by_item: []u64,
	cursor_exclusive: u64,
	candidate: Bitemporal_Candidate,
	other_clocks: []cbwa.Causal_Clock,
) -> Bitemporal_Boundary_Result {
	result := Bitemporal_Boundary_Result{status = .Invalid_Input,decision = .Unknown,continuation = candidate.three_coordinates.continuation,
		viability = candidate.three_coordinates.viability,directed = candidate.three_coordinates.directed}
	if !three_coordinate_valid(candidate.three_coordinates) || candidate.probability.lo > candidate.probability.hi ||
		candidate.probability.hi > mn.Q40_ONE || candidate.threshold > mn.Q40_ONE || candidate.item_id < 0 {
		return result
	}
	for clock in other_clocks {
		if clock.history_generation != candidate.clock.history_generation ||
			(!cbwa.clock_leq(clock,candidate.clock) && !cbwa.clock_leq(candidate.clock,clock)) {
			result.status = .Mixed_Generation_Rejected
			return result
		}
	}
	lower_cut := u64(0)
	if candidate.threshold > mn.Q40_RECONSTITUTE_MARGIN do lower_cut = candidate.threshold-mn.Q40_RECONSTITUTE_MARGIN
	upper_cut := min(mn.Q40_ONE,candidate.threshold+mn.Q40_RECONSTITUTE_MARGIN)
	if !candidate.retraction_touched && candidate.probability.lo > upper_cut {
		result.status = .Settled_Hot_Viable
		result.decision = .Safe
		result.viability = .Viable
		result.missing_distinction_required = false
		return result
	}
	if !candidate.retraction_touched && candidate.probability.hi < lower_cut {
		result.status = .Settled_Hot_Nonviable
		result.decision = .Unsafe
		result.viability = .Nonviable
		result.missing_distinction_required = false
		return result
	}
	if session == nil || !session.is_open || candidate.item_id >= i32(len(seq_by_item)) ||
		search_rank < 0 || search_rank >= hot_search.count || !hot_search.ok || hot_search.ids[search_rank] != candidate.item_id {
		result.status = .Cold_H_Refused
		result.missing_distinction_required = true
		return result
	}
	// A retraction-touched row is deliberately widened to the decision band so
	// the existing MNEMOSYNE reader cannot silently short-circuit its exact read.
	interval := candidate.probability
	if candidate.retraction_touched do interval = mn.Prob_Interval{lo = lower_cut,hi = upper_cut}
	_, boundary := cold_h_boundary_read_for_candidate(session,hot_search,search_rank,seq_by_item,cursor_exclusive,interval,candidate.threshold)
	result.reader_calls = boundary.reader_calls
	if boundary.status != .Cold_H_Resolved {
		result.status = .Cold_H_Refused
		result.missing_distinction_required = true
		return result
	}
	exact := cold_h_exact_replay_prefix(session,cursor_exclusive)
	if exact.status != .Ok {
		result.status = .Cold_H_Refused
		result.missing_distinction_required = true
		return result
	}
	result.observations = exact.observations
	result.retractions = exact.retractions
	if candidate.item_id < i32(len(seq_by_item)) {
		seq := seq_by_item[int(candidate.item_id)]
		if seq < cursor_exclusive {
			record, read_status := cold_h_read_at_vantage(session,seq,cursor_exclusive)
			if read_status == .Visible_Observation || read_status == .Retracted_Observation {
				root := int(record.root)
				if exact.roots[root].count > 0 {
					result.continuation.posterior = Exact_Rational{u128(exact.roots[root].rate.num),u128(exact.roots[root].rate.den)}
					result.continuation.generation = u64(candidate.clock.history_generation)
					q40 := u64(u128(mn.Q40_ONE)*exact.roots[root].rate.num/exact.roots[root].rate.den)
					result.continuation.probability = mn.Prob_Interval{lo = q40,hi = min(mn.Q40_ONE,q40+1)}
				}
			}
		}
	}
	result.status = .Cold_H_Replayed
	result.decision = mn.summary_exact_decision(exact.roots[0].successes,exact.roots[0].count)
	result.viability = .Viable
	if result.decision == .Unsafe do result.viability = .Nonviable
	if result.decision == .Unknown { result.viability = .Contested; result.missing_distinction_required = true }
	return result
}

// Returns false for any raw clock set that crosses history generations or
// contains incomparable causality. It is a source-material guard, not a clock
// merge and not an authority promotion.
bitemporal_clocks_form_single_chain :: proc(clocks: []cbwa.Causal_Clock) -> bool {
	if len(clocks) < 2 do return true
	generation := clocks[0].history_generation
	for i in 1..<len(clocks) {
		if clocks[i].history_generation != generation do return false
		if !cbwa.clock_leq(clocks[i-1],clocks[i]) do return false
	}
	return true
}
