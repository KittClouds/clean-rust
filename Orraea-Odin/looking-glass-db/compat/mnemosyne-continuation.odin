package mnemosyne_bc01

import "core:mem"

// Supplied by MNEMOSYNE's separately compiled a009_replay organ.
OBSERVATION_KIND :: u8(0)
RETRACTION_KIND :: u8(1)

Rat128 :: struct {
	num: u128,
	den: u128,
}

Rational_Status :: enum u8 {
	Ok,
	Rational_Overflow,
	Zero_Denominator,
}

RAT_ZERO :: Rat128{0, 1}
RAT_ONE  :: Rat128{1, 1}

rat_gcd :: #force_inline proc(a, b: u128) -> u128 {
	x, y := a, b
	for y != 0 {
		x, y = y, x%y
	}
	return x
}

rat_make :: proc(num, den: u128) -> (value: Rat128, status: Rational_Status) {
	if den == 0 do return {}, .Zero_Denominator
	g := rat_gcd(num, den)
	if g == 0 do g = 1
	return Rat128{num/g, den/g}, .Ok
}

rat_add :: proc(a, b: Rat128) -> (value: Rat128, status: Rational_Status) {
	g := rat_gcd(a.den, b.den)
	ax, bx := a.den/g, b.den/g
	if a.num != 0 && bx > max(u128)/a.num do return {}, .Rational_Overflow
	if b.num != 0 && ax > max(u128)/b.num do return {}, .Rational_Overflow
	left, right := a.num*bx, b.num*ax
	if left > max(u128)-right do return {}, .Rational_Overflow
	numerator := left+right
	if ax != 0 && b.den > max(u128)/ax do return {}, .Rational_Overflow
	denominator := ax*b.den
	return rat_make(numerator, denominator)
}

rat_mul :: proc(a, b: Rat128) -> (value: Rat128, status: Rational_Status) {
	g1 := rat_gcd(a.num, b.den)
	g2 := rat_gcd(b.num, a.den)
	an, bd := a.num/g1, b.den/g1
	bn, ad := b.num/g2, a.den/g2
	if an != 0 && bn > max(u128)/an do return {}, .Rational_Overflow
	if ad != 0 && bd > max(u128)/ad do return {}, .Rational_Overflow
	return Rat128{an*bn, ad*bd}, .Ok
}

rat_div :: proc(a, b: Rat128) -> (value: Rat128, status: Rational_Status) {
	if b.num == 0 do return {}, .Zero_Denominator
	return rat_mul(a, Rat128{b.den, b.num})
}

rat_cmp :: proc(a, b: Rat128) -> (order: i8, status: Rational_Status) {
	if a.num == 0 && b.num == 0 do return 0, .Ok
	g1 := rat_gcd(a.num, b.num)
	g2 := rat_gcd(a.den, b.den)
	an, bn := a.num/g1, b.num/g1
	ad, bd := a.den/g2, b.den/g2
	if an != 0 && bd > max(u128)/an do return 0, .Rational_Overflow
	if bn != 0 && ad > max(u128)/bn do return 0, .Rational_Overflow
	left, right := an*bd, bn*ad
	if left < right do return -1, .Ok
	if left > right do return 1, .Ok
	return 0, .Ok
}

rat_equal :: #force_inline proc(a, b: Rat128) -> bool {
	return a.num == b.num && a.den == b.den
}

@(private)
rat_sub_nonnegative :: proc(a, b: Rat128) -> (value: Rat128, status: Rational_Status) {
	order, cmp_status := rat_cmp(a, b)
	if cmp_status != .Ok do return {}, cmp_status
	if order < 0 do return {}, .Rational_Overflow
	g := rat_gcd(a.den, b.den)
	ax, bx := a.den/g, b.den/g
	if a.num != 0 && bx > max(u128)/a.num do return {}, .Rational_Overflow
	if b.num != 0 && ax > max(u128)/b.num do return {}, .Rational_Overflow
	left, right := a.num*bx, b.num*ax
	if ax != 0 && b.den > max(u128)/ax do return {}, .Rational_Overflow
	return rat_make(left-right, ax*b.den)
}

@(private)
latent_transition_z1 :: proc(p_z1: Rat128) -> (Rat128, Rational_Status) {
	p_z0, status := rat_sub_nonnegative(RAT_ONE, p_z1)
	if status != .Ok do return {}, status
	a, step_status := rat_mul(p_z0, Rat128{1, 4})
	if step_status != .Ok do return {}, step_status
	b, b_status := rat_mul(p_z1, Rat128{3, 4})
	if b_status != .Ok do return {}, b_status
	return rat_add(a, b)
}

@(private)
latent_bayes_z1 :: proc(p_z1: Rat128, observation: u8) -> (Rat128, Rational_Status) {
	if observation > 1 do return {}, .Zero_Denominator
	p_z0, status := rat_sub_nonnegative(RAT_ONE, p_z1)
	if status != .Ok do return {}, status
	likelihood_z0, likelihood_z1 := Rat128{1, 4}, Rat128{3, 4}
	if observation == 0 {
		likelihood_z0, likelihood_z1 = Rat128{3, 4}, Rat128{1, 4}
	}
	n0, step_status := rat_mul(p_z0, likelihood_z0)
	if step_status != .Ok do return {}, step_status
	n1, n1_status := rat_mul(p_z1, likelihood_z1)
	if n1_status != .Ok do return {}, n1_status
	total, total_status := rat_add(n0, n1)
	if total_status != .Ok do return {}, total_status
	return rat_div(n1, total)
}

@(private)
latent_next_success :: proc(p_z1: Rat128) -> (Rat128, Rational_Status) {
	next_z1, status := latent_transition_z1(p_z1)
	if status != .Ok do return {}, status
	half, step_status := rat_mul(next_z1, Rat128{1, 2})
	if step_status != .Ok do return {}, step_status
	return rat_add(Rat128{1, 4}, half)
}

@(private)
latent_history_probe :: proc(first, second: i8) -> (p_z1, prediction: Rat128, status: Rational_Status) {
	p := Rat128{1, 2}
	if first >= 0 {
		p, status = latent_bayes_z1(p, u8(first))
		if status != .Ok do return
	}
	p, status = latent_transition_z1(p)
	if status != .Ok do return
	if second >= 0 {
		p, status = latent_bayes_z1(p, u8(second))
		if status != .Ok do return
	}
	p_z1 = p
	prediction, status = latent_next_success(p)
	return
}

Rat128_Retraction_Replay :: struct {
	posterior_z1: Rat128,
	prediction:   Rat128,
	status:       Rational_Status,
}

@(private)
rat128_replay_with_retraction :: proc(history: []i8, retracted_index, suffix_start: int) -> Rat128_Retraction_Replay {
	result: Rat128_Retraction_Replay
	if retracted_index < 0 || retracted_index >= len(history) || suffix_start < 0 || suffix_start > len(history) {
		result.status = .Zero_Denominator
		return result
	}
	p := Rat128{1, 2}
	for i in 0..<suffix_start {
		if i > 0 {
			p, result.status = latent_transition_z1(p)
			if result.status != .Ok do return result
		}
		if i != retracted_index {
			if history[i] < 0 || history[i] > 1 { result.status = .Zero_Denominator; return result }
			p, result.status = latent_bayes_z1(p, u8(history[i]))
			if result.status != .Ok do return result
		}
	}
	for i in suffix_start..<len(history) {
		if i > 0 {
			p, result.status = latent_transition_z1(p)
			if result.status != .Ok do return result
		}
		if i != retracted_index {
			if history[i] < 0 || history[i] > 1 { result.status = .Zero_Denominator; return result }
			p, result.status = latent_bayes_z1(p, u8(history[i]))
			if result.status != .Ok do return result
		}
	}
	result.posterior_z1 = p
	result.prediction, result.status = latent_next_success(p)
	return result
}

Q40_ONE :: u64(1) << 40

Prob_Interval :: struct {
	lo: u64,
	hi: u64,
}

Prob_Status :: enum u8 {
	Ok,
	Invalid_Interval,
	Probability_Overflow,
	Cold_H_Reconstitution_Failed,
}

Prob_Decision :: enum u8 {
	Safe,
	Unsafe,
	Ambiguous_Reconstitute,
}

Q40_ONE_HALF :: Prob_Interval{Q40_ONE/2, Q40_ONE/2}
Q40_RECONSTITUTE_MARGIN :: u64(1) << 30

Q40_Replay_Result :: struct {
	posterior_z1:        Prob_Interval,
	predictive_success: Prob_Interval,
	observations:       u32,
	records_scanned:    u32,
	chunk_reads:        u32,
	sha_checks:         u32,
	status:             Prob_Status,
}

Q40_Stream_Result :: struct {
	observations:             u32,
	retractions:              u32,
	ambiguous_reconstitutions: u32,
	retraction_reconstitutions: u32,
	final_posterior_z1:        Prob_Interval,
	final_predictive_success:  Prob_Interval,
	final_trace_hash:          [32]u8,
	warm_query_allocations:   u64,
	status:                   Prob_Status,
}

@(private)
q40_floor_mul :: #force_inline proc(a, b: u64) -> u64 {
	return u64((u128(a)*u128(b))/u128(Q40_ONE))
}

@(private)
q40_ceil_div :: #force_inline proc(numerator, denominator: u128) -> (u64, bool) {
	if denominator == 0 do return 0, false
	q := numerator/denominator
	if numerator%denominator != 0 do q += 1
	if q > u128(Q40_ONE) do return Q40_ONE, true
	return u64(q), true
}

@(private)
q40_interval_valid :: #force_inline proc(p: Prob_Interval) -> bool {
	return p.lo <= p.hi && p.hi <= Q40_ONE
}

@(private)
q40_mul_positive :: proc(a, b: Prob_Interval) -> (out: Prob_Interval, status: Prob_Status) {
	if !q40_interval_valid(a) || !q40_interval_valid(b) do return {}, .Invalid_Interval
	lo := q40_floor_mul(a.lo, b.lo)
	upper_product := u128(a.hi)*u128(b.hi)
	hi, ok := q40_ceil_div(upper_product, u128(Q40_ONE))
	if !ok do return {}, .Probability_Overflow
	return Prob_Interval{lo, hi}, .Ok
}

@(private)
q40_complement :: #force_inline proc(p: Prob_Interval) -> Prob_Interval {
	return Prob_Interval{Q40_ONE-p.hi, Q40_ONE-p.lo}
}

@(private)
q40_add :: proc(a, b: Prob_Interval) -> (out: Prob_Interval, status: Prob_Status) {
	if !q40_interval_valid(a) || !q40_interval_valid(b) do return {}, .Invalid_Interval
	lo := min(Q40_ONE, a.lo+b.lo)
	hi := min(Q40_ONE, a.hi+b.hi)
	return Prob_Interval{lo, hi}, .Ok
}

@(private)
q40_div_positive :: proc(numerator, denominator: Prob_Interval) -> (out: Prob_Interval, status: Prob_Status) {
	if !q40_interval_valid(numerator) || !q40_interval_valid(denominator) || denominator.lo == 0 {
		return {}, .Invalid_Interval
	}
	lo := u64((u128(numerator.lo)*u128(Q40_ONE))/u128(denominator.hi))
	hi, ok := q40_ceil_div(u128(numerator.hi)*u128(Q40_ONE), u128(denominator.lo))
	if !ok do return {}, .Probability_Overflow
	if hi < lo do return {}, .Invalid_Interval
	return Prob_Interval{lo, hi}, .Ok
}

@(private)
q40_scale_exact :: proc(a: Prob_Interval, numerator, denominator: u64) -> (Prob_Interval, Prob_Status) {
	if !q40_interval_valid(a) || denominator == 0 do return {}, .Invalid_Interval
	lo := u64((u128(a.lo)*u128(numerator))/u128(denominator))
	hi, ok := q40_ceil_div(u128(a.hi)*u128(numerator), u128(denominator))
	if !ok do return {}, .Probability_Overflow
	return Prob_Interval{lo, hi}, .Ok
}

@(private)
q40_transition_z1 :: proc(p_z1: Prob_Interval) -> (Prob_Interval, Prob_Status) {
	if !q40_interval_valid(p_z1) do return {}, .Invalid_Interval
	lo := Q40_ONE/4 + p_z1.lo/2
	hi := Q40_ONE/4 + p_z1.hi/2 + p_z1.hi%2
	return Prob_Interval{lo, hi}, .Ok
}

@(private)
q40_bayes_at :: proc(p_z1, observation: u64, round_up: bool) -> (u64, bool) {
	l0 := Q40_ONE/4
	l1 := 3*Q40_ONE/4
	if observation == 0 { l0, l1 = l1, l0 }
	n0 := u128(Q40_ONE-p_z1)*u128(l0)
	n1 := u128(p_z1)*u128(l1)
	denominator := n0+n1
	numerator := n1*u128(Q40_ONE)
	if round_up do return q40_ceil_div(numerator, denominator)
	return u64(numerator/denominator), true
}

@(private)
q40_bayes_z1 :: proc(p_z1: Prob_Interval, observation: u8) -> (Prob_Interval, Prob_Status) {
	if observation > 1 || !q40_interval_valid(p_z1) do return {}, .Invalid_Interval
	lo, lo_ok := q40_bayes_at(p_z1.lo, u64(observation), false)
	hi, hi_ok := q40_bayes_at(p_z1.hi, u64(observation), true)
	if !lo_ok || !hi_ok || lo > hi do return {}, .Invalid_Interval
	return Prob_Interval{lo, hi}, .Ok
}

@(private)
q40_predictive_success :: proc(p_z1: Prob_Interval) -> (Prob_Interval, Prob_Status) {
	next_z1, status := q40_transition_z1(p_z1)
	if status != .Ok do return {}, status
	lo := Q40_ONE/4 + next_z1.lo/2
	hi := Q40_ONE/4 + next_z1.hi/2 + next_z1.hi%2
	return Prob_Interval{lo, hi}, .Ok
}

@(private)
q40_decide :: proc(p: Prob_Interval, threshold: u64) -> Prob_Decision {
	margin := Q40_RECONSTITUTE_MARGIN
	lower_cut := u64(0)
	if threshold > margin do lower_cut = threshold-margin
	upper_cut := min(Q40_ONE, threshold+margin)
	if p.lo > upper_cut do return .Safe
	if p.hi < lower_cut do return .Unsafe
	return .Ambiguous_Reconstitute
}

@(private)
q40_reconstitute_prefix :: proc(
	reader: ^Cold_H_Reader,
	overlay: ^Retraction_Bitset,
	cursor_exclusive: u64,
) -> Q40_Replay_Result {
	result: Q40_Replay_Result
	if reader == nil || overlay == nil || cursor_exclusive > u64(reader.header.record_count) {
		result.status = .Cold_H_Reconstitution_Failed
		return result
	}
	p := Q40_ONE_HALF
	seen_observation := false
	last_chunk := max(u32)
	payload: []u8
	for seq in 0..<cursor_exclusive {
		chunk_idx, in_range := reader_chunk_for_seq(reader, seq)
		if !in_range { result.status = .Cold_H_Reconstitution_Failed; return result }
		if chunk_idx != last_chunk {
			read_status: Reader_Status
			payload, read_status = cold_h_read_chunk(reader, chunk_idx)
			if read_status != .Ok { result.status = .Cold_H_Reconstitution_Failed; return result }
			last_chunk = chunk_idx
			result.chunk_reads += 1
			result.sha_checks += 1
		}
		entry := reader.chunks[int(chunk_idx)]
		record_index := u32(seq-u64(entry.first_seq))
		record, record_ok := reader_get_record(payload, record_index)
		if !record_ok || record.seq != seq { result.status = .Cold_H_Reconstitution_Failed; return result }
		result.records_scanned += 1
		if record.kind != OBSERVATION_KIND do continue
		if seen_observation {
			transition_status: Prob_Status
			p, transition_status = q40_transition_z1(p)
			if transition_status != .Ok { result.status = transition_status; return result }
		}
		seen_observation = true
		result.observations += 1
		if !overlay_is_retracted(overlay, record.seq) {
			update_status: Prob_Status
			p, update_status = q40_bayes_z1(p, u8(record.outcome&1))
			if update_status != .Ok { result.status = update_status; return result }
		}
	}
	result.posterior_z1 = p
	result.predictive_success, result.status = q40_predictive_success(p)
	return result
}

q40_cold_h_stream_probe :: proc(path: string, cache_slots: u32, force_boundary_at: u32) -> Q40_Stream_Result {
	result: Q40_Stream_Result
	reader, reader_status := cold_h_open(path, cache_slots, nil)
	if reader_status != .Ok { result.status = .Cold_H_Reconstitution_Failed; return result }
	defer cold_h_close(&reader)
	overlay, overlay_ok := overlay_init(u64(reader.header.record_count))
	if !overlay_ok { result.status = .Cold_H_Reconstitution_Failed; return result }
	defer overlay_destroy(&overlay)
	item_to_seq: [2048]u64
	for &seq in item_to_seq do seq = max(u64)
	p := Q40_ONE_HALF
	seen_observation := false
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	old_allocator := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	alloc_before := track.total_allocation_count
	for seq in 0..<u64(reader.header.record_count) {
		chunk_idx, in_range := reader_chunk_for_seq(&reader, seq)
		if !in_range { result.status = .Cold_H_Reconstitution_Failed; break }
		payload, read_status := cold_h_read_chunk(&reader, chunk_idx)
		if read_status != .Ok { result.status = .Cold_H_Reconstitution_Failed; break }
		record, record_ok := reader_get_record(payload, u32(seq-u64(reader.chunks[int(chunk_idx)].first_seq)))
		if !record_ok || record.seq != seq { result.status = .Cold_H_Reconstitution_Failed; break }
		switch record.kind {
		case OBSERVATION_KIND:
			if record.item_id >= u32(len(item_to_seq)) || overlay_observe(&overlay, seq) != .None {
				result.status = .Cold_H_Reconstitution_Failed
				break
			}
			item_to_seq[int(record.item_id)] = seq
			if seen_observation {
				p, result.status = q40_transition_z1(p)
				if result.status != .Ok do break
			}
			seen_observation = true
			p, result.status = q40_bayes_z1(p, u8(record.outcome&1))
			if result.status != .Ok do break
			result.observations += 1
			prediction, prediction_status := q40_predictive_success(p)
			if prediction_status != .Ok { result.status = prediction_status; break }
			threshold := Q40_ONE/2
			if result.observations == force_boundary_at do threshold = prediction.lo
			if q40_decide(prediction, threshold) == .Ambiguous_Reconstitute {
				replay := q40_reconstitute_prefix(&reader, &overlay, seq+1)
				result.ambiguous_reconstitutions += 1
				if replay.status != .Ok { result.status = replay.status; break }
				p = replay.posterior_z1
			}
		case RETRACTION_KIND:
			if record.item_id >= u32(len(item_to_seq)) { result.status = .Cold_H_Reconstitution_Failed; break }
			target_seq := item_to_seq[int(record.item_id)]
			if target_seq == max(u64) || overlay_apply_retraction(&overlay, seq, target_seq) != .None {
				result.status = .Cold_H_Reconstitution_Failed
				break
			}
			result.retractions += 1
			replay := q40_reconstitute_prefix(&reader, &overlay, seq+1)
			result.retraction_reconstitutions += 1
			if replay.status != .Ok { result.status = replay.status; break }
			p = replay.posterior_z1
			seen_observation = replay.observations > 0
		case:
			result.status = .Cold_H_Reconstitution_Failed
		}
		if result.status != .Ok do break
	}
	result.warm_query_allocations = u64(track.total_allocation_count-alloc_before)
	context.allocator = old_allocator
	if result.status != .Ok do return result
	if result.observations != 1000 || result.retractions != 50 {
		result.status = .Cold_H_Reconstitution_Failed
		return result
	}
	full_replay := q40_reconstitute_prefix(&reader, &overlay, u64(reader.header.record_count))
	if full_replay.status != .Ok || !q40_interval_equal(p, full_replay.posterior_z1) {
		result.status = .Cold_H_Reconstitution_Failed
		return result
	}
	result.final_posterior_z1 = full_replay.posterior_z1
	result.final_predictive_success = full_replay.predictive_success
	result.status = .Ok
	return result
}

@(private)
q40_interval_equal :: #force_inline proc(a, b: Prob_Interval) -> bool {
	return a.lo == b.lo && a.hi == b.hi
}

Continuation_Gate_Result :: struct {
	posterior_success_failure_z1: Rat128,
	posterior_failure_success_z1: Rat128,
	prediction_success_failure:  Rat128,
	prediction_failure_success:  Rat128,
	prediction_after_retraction: Rat128,
	viability_flipped:           bool,
	retraction_suffix_parity:    bool,
	overflow_status:             Rational_Status,
	q40:                         Q40_Stream_Result,
	status:                      Rational_Status,
}

run_continuation_gate :: proc(cold_h_path: string) -> Continuation_Gate_Result {
	result: Continuation_Gate_Result
	p1, q1, s1 := latent_history_probe(1, 0)
	p2, q2, s2 := latent_history_probe(0, 1)
	if s1 != .Ok || s2 != .Ok { result.status = .Rational_Overflow; return result }
	result.posterior_success_failure_z1 = p1
	result.posterior_failure_success_z1 = p2
	result.prediction_success_failure = q1
	result.prediction_failure_success = q2
	history := [2]i8{0, 1}
	suffix_replay := rat128_replay_with_retraction(history[:], 1, 1)
	cold_replay := rat128_replay_with_retraction(history[:], 1, 0)
	if suffix_replay.status != .Ok || cold_replay.status != .Ok {
		result.status = .Rational_Overflow
		return result
	}
	result.prediction_after_retraction = suffix_replay.prediction
	result.retraction_suffix_parity = rat_equal(suffix_replay.posterior_z1, cold_replay.posterior_z1) && rat_equal(suffix_replay.prediction, cold_replay.prediction)
	before_order, _ := rat_cmp(q2, Rat128{1, 2})
	after_order, _ := rat_cmp(suffix_replay.prediction, Rat128{1, 2})
	result.viability_flipped = before_order > 0 && after_order < 0
	_, result.overflow_status = rat_mul(Rat128{max(u128), 1}, Rat128{2, 1})
	if !result.viability_flipped || !result.retraction_suffix_parity || result.overflow_status != .Rational_Overflow {
		result.status = .Rational_Overflow
		return result
	}
	result.q40 = q40_cold_h_stream_probe(cold_h_path, 16, 512)
	if result.q40.status != .Ok || result.q40.observations != 1000 || result.q40.retractions != 50 ||
		result.q40.ambiguous_reconstitutions == 0 || result.q40.retraction_reconstitutions != 50 ||
		result.q40.warm_query_allocations != 0 {
		result.status = .Rational_Overflow
		return result
	}
	result.status = .Ok
	return result
}
