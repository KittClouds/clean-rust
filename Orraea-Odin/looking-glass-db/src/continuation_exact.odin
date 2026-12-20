package looking_glass_db

import mn "../../mnemosyne-bc01/src"

Exact_Root_State :: struct {
	count:     u32,
	successes: u32,
	rate:     mn.Rat128,
	viability: mn.Decision,
}

Exact_Continuation_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Read_Failure,
	Bad_Record,
	Rational_Overflow,
}

Exact_Continuation_Result :: struct {
	roots:                   [2]Exact_Root_State,
	observations:             u32,
	retractions:              u32,
	reconstitutions:          u32,
	full_replay_matches:      bool,
	status:                   Exact_Continuation_Status,
}

@(private)
exact_complement :: proc(value: mn.Rat128) -> (mn.Rat128, bool) {
	if value.den == 0 || value.num > value.den do return {}, false
	return mn.Rat128{value.den-value.num, value.den}, true
}

@(private)
exact_transition :: proc(p_z1: mn.Rat128) -> (mn.Rat128, bool) {
	p_z0, ok := exact_complement(p_z1)
	if !ok do return {}, false
	a, status := mn.rat_mul(p_z0, mn.Rat128{1, 4})
	if status != .Ok do return {}, false
	b, status_b := mn.rat_mul(p_z1, mn.Rat128{3, 4})
	if status_b != .Ok do return {}, false
	out, status_out := mn.rat_add(a, b)
	return out, status_out == .Ok
}

@(private)
exact_observe :: proc(p_z1: mn.Rat128, outcome: u16) -> (mn.Rat128, bool) {
	if outcome > 1 do return {}, false
	p_z0, ok := exact_complement(p_z1)
	if !ok do return {}, false
	l0, l1 := mn.Rat128{1, 4}, mn.Rat128{3, 4}
	if outcome == 0 { l0, l1 = mn.Rat128{3, 4}, mn.Rat128{1, 4} }
	n0, status := mn.rat_mul(p_z0, l0)
	if status != .Ok do return {}, false
	n1, status_n1 := mn.rat_mul(p_z1, l1)
	if status_n1 != .Ok do return {}, false
	denominator, status_den := mn.rat_add(n0, n1)
	if status_den != .Ok do return {}, false
	posterior, status_post := mn.rat_div(n1, denominator)
	return posterior, status_post == .Ok
}

@(private)
exact_predict :: proc(p_z1: mn.Rat128) -> (mn.Rat128, bool) {
	next, ok := exact_transition(p_z1)
	if !ok do return {}, false
	half, status := mn.rat_mul(next, mn.Rat128{1, 2})
	if status != .Ok do return {}, false
	prediction, status_prediction := mn.rat_add(mn.Rat128{1, 4}, half)
	return prediction, status_prediction == .Ok
}

@(private)
exact_root_state :: proc(count, successes: u32) -> (Exact_Root_State, bool) {
	state := Exact_Root_State{count = count, successes = successes, rate = mn.Rat128{0, 1}, viability = .Unknown}
	if count == 0 do return state, successes == 0
	if successes > count do return {}, false
	rate, status := mn.rat_make(u128(successes), u128(count))
	if status != .Ok do return {}, false
	state.rate = rate
	state.viability = mn.summary_exact_decision(successes, count)
	return state, true
}

@(private)
exact_root_states_equal :: #force_inline proc(a, b: [2]Exact_Root_State) -> bool {
	for i in 0..=1 {
		if a[i].count != b[i].count || a[i].successes != b[i].successes ||
			!mn.rat_equal(a[i].rate, b[i].rate) || a[i].viability != b[i].viability {
			return false
		}
	}
	return true
}

// Replays an immutable Cold-H prefix through the MNEMOSYNE bitset overlay.
// The resulting Rat128 rates and viability decisions come from exact active
// counts, matching the a009 full-history oracle rather than a Q40 approximation.
cold_h_exact_replay_prefix :: proc(session: ^Cold_H_Session, cursor_exclusive: u64) -> Exact_Continuation_Result {
	result := Exact_Continuation_Result{status = .Invalid_Input}
	if session == nil || !session.is_open || cursor_exclusive > u64(session.reader.header.record_count) do return result
	if cold_h_sync_overlay(session, cursor_exclusive) != .Ok {
		result.status = .Read_Failure
		return result
	}
	for seq in u64(0)..<cursor_exclusive {
		record, read_status := cold_h_session_read_seq(session, seq)
		if read_status != .Ok {
			result.status = .Read_Failure
			return result
		}
		if record.kind == mn.RETRACTION_KIND do continue
		if record.kind != mn.OBSERVATION_KIND || record.outcome > 1 || record.root > 1 {
			result.status = .Bad_Record
			return result
		}
		if !mn.overlay_is_retracted(&session.overlay, seq) {
			root := int(record.root)
			result.roots[root].count += 1
			result.roots[root].successes += u32(record.outcome)
		}
		result.observations += 1
	}
	for root in 0..=1 {
		state, ok := exact_root_state(result.roots[root].count, result.roots[root].successes)
		if !ok {
			result.status = .Rational_Overflow
			return result
		}
		result.roots[root] = state
	}
	result.status = .Ok
	return result
}

// Consumes append-only observations and retractions. Each retraction rebuilds
// both root summaries from the verified Cold-H prefix and checks exact parity.
cold_h_exact_stream :: proc(session: ^Cold_H_Session) -> Exact_Continuation_Result {
	result := Exact_Continuation_Result{status = .Invalid_Input}
	if session == nil || !session.is_open do return result
	mn.overlay_reset(&session.overlay)
	for &seq in session.last_observation do seq = max(u64)
	session.overlay_ready = false
	counts: [2]u32
	successes: [2]u32
	for seq in u64(0)..<u64(session.reader.header.record_count) {
		record, read_status := cold_h_session_read_seq(session, seq)
		if read_status != .Ok {
			result.status = .Read_Failure
			return result
		}
		if record.seq != seq || record.tick != seq || record.item_id >= u32(len(session.last_observation)) {
			result.status = .Bad_Record
			return result
		}
		switch record.kind {
		case mn.OBSERVATION_KIND:
			if record.root > 1 || record.outcome > 1 ||
				(session.last_observation[int(record.item_id)] != max(u64) &&
					!mn.overlay_is_retracted(&session.overlay, session.last_observation[int(record.item_id)])) ||
				mn.overlay_observe(&session.overlay, seq) != .None {
				result.status = .Bad_Record
				return result
			}
			session.last_observation[int(record.item_id)] = seq
			root := int(record.root)
			counts[root] += 1
			successes[root] += u32(record.outcome)
			result.observations += 1
		case mn.RETRACTION_KIND:
			if record.root != 255 || record.outcome != 0 {
				result.status = .Bad_Record
				return result
			}
			target_seq := session.last_observation[int(record.item_id)]
			if target_seq == max(u64) {
				result.status = .Bad_Record
				return result
			}
			target, target_status := cold_h_session_read_seq(session, target_seq)
			if target_status != .Ok || target.kind != mn.OBSERVATION_KIND || target.item_id != record.item_id || target.seq >= seq {
				result.status = .Bad_Record
				return result
			}
			was_retracted := mn.overlay_is_retracted(&session.overlay, target_seq)
			if mn.overlay_apply_retraction(&session.overlay, seq, target_seq) != .None {
				result.status = .Bad_Record
				return result
			}
			if !was_retracted {
				root := int(target.root)
				if counts[root] == 0 || successes[root] < u32(target.outcome) {
					result.status = .Bad_Record
					return result
				}
				counts[root] -= 1
				successes[root] -= u32(target.outcome)
			}
			result.retractions += 1
			result.reconstitutions += 1
			prefix := cold_h_exact_replay_prefix(session, seq+1)
			if prefix.status != .Ok {
				result.status = prefix.status
				return result
			}
			current: [2]Exact_Root_State
			for root in 0..=1 {
				ok: bool
				current[root], ok = exact_root_state(counts[root], successes[root])
				if !ok { result.status = .Rational_Overflow; return result }
			}
			if !exact_root_states_equal(current, prefix.roots) {
				result.status = .Bad_Record
				return result
			}
		case:
			result.status = .Bad_Record
			return result
		}
	}
	current: [2]Exact_Root_State
	for root in 0..=1 {
		ok: bool
		current[root], ok = exact_root_state(counts[root], successes[root])
		if !ok { result.status = .Rational_Overflow; return result }
	}
	final := cold_h_exact_replay_prefix(session, u64(session.reader.header.record_count))
	if final.status != .Ok {
		result.status = final.status
		return result
	}
	result.full_replay_matches = exact_root_states_equal(current, final.roots)
	result.roots = final.roots
	if !result.full_replay_matches {
		result.status = .Bad_Record
		return result
	}
	result.status = .Ok
	return result
}
