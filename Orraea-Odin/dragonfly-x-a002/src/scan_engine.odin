package dragonfly_x_a002

import "core:mem"

RING_CAP  :: 512
RING_MASK :: RING_CAP - 1

Ring_Entry :: struct {
	end: u32, // 0 = empty slot
	id:  u32,
}

Scratch :: struct {
	dyn_ring:    []Ring_Entry,
	lane_bufs:   [4][dynamic]Match,
	stitch_buf:  [dynamic]Match,
}

scratch_init :: proc() -> Scratch {
	sc: Scratch
	for k in 0..<4 {
		sc.lane_bufs[k] = make([dynamic]Match, 0, 256)
	}
	sc.stitch_buf = make([dynamic]Match, 0, 64)
	return sc
}

scratch_destroy :: proc(sc: ^Scratch) {
	delete(sc.dyn_ring)
	for k in 0..<4 { delete(sc.lane_bufs[k]) }
	delete(sc.stitch_buf)
	sc^ = {}
}

scratch_get_large_ring :: proc(sc: ^Scratch, max_pat_len: int) -> []Ring_Entry {
	need := 512
	for need < max_pat_len + 4 { need <<= 1 }
	if len(sc.dyn_ring) < need {
		delete(sc.dyn_ring)
		sc.dyn_ring = make([]Ring_Entry, need)
	} else {
		mem.zero(raw_data(sc.dyn_ring), len(sc.dyn_ring) * size_of(Ring_Entry))
	}
	return sc.dyn_ring[:need]
}

boundary_ok :: #force_inline proc "contextless" (
	a:        ^Automaton,
	haystack: []u8,
	start:    u32,
	end:      u32,
	rule:     Boundary_Rule,
) -> bool {
	if rule == .None { return true }
	left_ok := true
	if rule == .Left_Word || rule == .Both_Word {
		left_ok = (start == 0) || (a.word_lut[haystack[start - 1]] == 0)
	}
	if !left_ok { return false }
	if rule == .Right_Word || rule == .Both_Word {
		right_ok := (int(end) == len(haystack)) || (a.word_lut[haystack[end]] == 0)
		return right_ok
	}
	return true
}

// Fast overlapping root skip (Teddy AVX2 or 8 KiB L1 Bigram)
root_fast_forward :: #force_inline proc "contextless" (a: ^Automaton, haystack: []u8, pos_in: int) -> int {
	pos := pos_in
	n := len(haystack)
	if a.teddy.active {
		if pos + 33 <= n {
			pos = teddy_skip_root(a, haystack, pos)
		}
		return pos
	}
	if a.use_bigram {
		if a.class_identity {
			for pos + 1 < n {
				idx := (u32(haystack[pos]) << 8) | u32(haystack[pos + 1])
				if (a.bigram_filter[idx >> 6] & (u64(1) << uint(idx & 63))) != 0 { break }
				pos += 1
			}
		} else {
			for pos + 1 < n {
				b0 := a.class_lut[haystack[pos]]
				b1 := a.class_lut[haystack[pos + 1]]
				idx := (u32(b0) << 8) | u32(b1)
				if (a.bigram_filter[idx >> 6] & (u64(1) << uint(idx & 63))) != 0 { break }
				pos += 1
			}
		}
	}
	return pos
}

// Single-lane exact overlapping scan in contract order.
scan_overlapping_single :: proc(
	a:        ^Automaton,
	haystack: []u8,
	budget:   Budget,
	on_match: proc(m: Match, user: rawptr) -> Control,
	user:     rawptr = nil,
) -> (Scan_Report, Scan_Error) {
	if len(haystack) > MAX_INPUT_BYTES { return {}, .Input_Too_Large }
	if a.dense_states == 0 { return {}, .Invalid_Automaton }
	if a.pattern_count == 0 || len(haystack) == 0 {
		return Scan_Report{matches = 0, completion = Completion{kind = .Complete}}, .None
	}

	n := len(haystack)
	state := a.root_state
	matches: u64 = 0
	pos := 0

	emit :: #force_inline proc(
		a:        ^Automaton,
		haystack: []u8,
		start:    u32,
		end:      u32,
		id:       u32,
		rule:     Boundary_Rule,
		budget:   Budget,
		matches:  ^u64,
		on_match: proc(m: Match, user: rawptr) -> Control,
		user:     rawptr,
	) -> (done: bool, rep: Scan_Report) {
		if a.has_boundaries && !boundary_ok(a, haystack, start, end, rule) {
			return false, {}
		}
		if matches^ >= budget.max_matches {
			return true, Scan_Report{matches = matches^, completion = Completion{kind = .Incomplete, reason = .Match_Budget}}
		}
		matches^ += 1
		if on_match(Match{start = start, end = end, id = id}, user) == .Stop {
			return true, Scan_Report{matches = matches^, completion = Completion{kind = .Incomplete, reason = .Cancelled}}
		}
		return false, {}
	}

	for pos < n {
		if state == a.root_state {
			pos = root_fast_forward(a, haystack, pos)
			if pos >= n { break }
		}

		fc := haystack[pos] if a.class_identity else a.class_lut[haystack[pos]]
		ns := ac_step(a, state, fc)
		if ns >= a.tail_base {
			tr := &a.tail_records[ns - a.tail_base]
			matched, j := ac_match_tail(a, tr, haystack, pos)
			if matched {
				pos += int(tr.tail_len)
				end := u32(pos)
				start := end - u32(tr.total_len)
				if stop, rep := emit(a, haystack, start, end, tr.term_id, tr.rule, budget, &matches, on_match, user); stop {
					return rep, .None
				}
				oi := tr.dict_next
				for oi != NONE {
					so := &a.outputs[oi]
					if stop, rep := emit(a, haystack, end - u32(so.head_len), end, so.head_id, so.rule, budget, &matches, on_match, user); stop {
						return rep, .None
					}
					oi = so.dict_next
				}
				state = tr.end_fail
				continue
			} else {
				pos += j
				if pos >= n { break }
				// Strict-O(N) Invariant #4: state at mismatch j>=1 is dense_root[tail[j-1]]!
				prev_b := a.tail_pool[tr.pool_off + u32(j - 1)]
				state = a.dense_rows[prev_b]
				continue
			}
		}

		pos += 1
		state = ns
		oi := ac_out_of(a, state)
		if oi != NONE {
			end := u32(pos)
			for oi != NONE {
				so := &a.outputs[oi]
				if stop, rep := emit(a, haystack, end - u32(so.head_len), end, so.head_id, so.rule, budget, &matches, on_match, user); stop {
					return rep, .None
				}
				oi = so.dict_next
			}
		}
	}

	return Scan_Report{matches = matches, completion = Completion{kind = .Complete}}, .None
}

// Single-lane Zero-Rewind Ring-Buffer leftmost-longest scan (strictly O(N), 0 heap allocs when max_pat_len < 512).
scan_leftmost_single :: proc(
	a:        ^Automaton,
	haystack: []u8,
	sc:       ^Scratch,
	budget:   Budget,
	on_match: proc(m: Match, user: rawptr) -> Control,
	user:     rawptr = nil,
) -> (Scan_Report, Scan_Error) {
	if len(haystack) > MAX_INPUT_BYTES { return {}, .Input_Too_Large }
	if a.dense_states == 0 { return {}, .Invalid_Automaton }
	if a.pattern_count == 0 || len(haystack) == 0 {
		return Scan_Report{matches = 0, completion = Completion{kind = .Complete}}, .None
	}

	stack_ring: [RING_CAP]Ring_Entry
	ring: []Ring_Entry
	if int(a.max_pattern_len) < RING_CAP - 2 {
		ring = stack_ring[:]
	} else {
		assert(sc != nil)
		ring = scratch_get_large_ring(sc, int(a.max_pattern_len))
	}
	ring_mask := u32(len(ring) - 1)

	n := len(haystack)
	state := a.root_state
	matches: u64 = 0
	pos := 0

	has_pending := false
	pending_start: u32 = 0
	max_recorded_start: u32 = 0
	next_allowed_start: u32 = 0

	record_cand :: #force_inline proc(
		a:                  ^Automaton,
		haystack:           []u8,
		ring:               []Ring_Entry,
		ring_mask:          u32,
		start:              u32,
		end:                u32,
		id:                 u32,
		rule:               Boundary_Rule,
		next_allowed_start: u32,
		has_pending:        ^bool,
		pending_start:      ^u32,
		max_recorded_start: ^u32,
	) {
		if start < next_allowed_start { return }
		if a.has_boundaries && !boundary_ok(a, haystack, start, end, rule) { return }
		slot := start & ring_mask
		cur := ring[slot]
		if end > cur.end {
			ring[slot] = Ring_Entry{end = end, id = id}
			if !has_pending^ {
				has_pending^ = true
				pending_start^ = start
				max_recorded_start^ = start
			} else {
				if start < pending_start^ { pending_start^ = start }
				if start > max_recorded_start^ { max_recorded_start^ = start }
			}
		}
	}

	drain_until :: #force_inline proc(
		ring:               []Ring_Entry,
		ring_mask:          u32,
		cutoff:             u32,
		force_all:          bool,
		budget:             Budget,
		matches:            ^u64,
		has_pending:        ^bool,
		pending_start:      ^u32,
		max_recorded_start: ^u32,
		next_allowed_start: ^u32,
		on_match:           proc(m: Match, user: rawptr) -> Control,
		user:               rawptr,
	) -> (done: bool, rep: Scan_Report) {
		for has_pending^ && (force_all || cutoff > pending_start^) {
			s := pending_start^
			e := ring[s & ring_mask]
			if matches^ >= budget.max_matches {
				return true, Scan_Report{matches = matches^, completion = Completion{kind = .Incomplete, reason = .Match_Budget}}
			}
			matches^ += 1
			if on_match(Match{start = s, end = e.end, id = e.id}, user) == .Stop {
				return true, Scan_Report{matches = matches^, completion = Completion{kind = .Incomplete, reason = .Cancelled}}
			}

			// Clear all entries covered by [s ..< e.end) and advance monotonically to next live entry
			clr_end := min(e.end, max_recorded_start^ + 1)
			for x := s; x < clr_end; x += 1 {
				ring[x & ring_mask] = {}
			}
			next_allowed_start^ = e.end

			cur_s := e.end
			found_nxt := false
			limit_s := max_recorded_start^
			for cur_s <= limit_s {
				if ring[cur_s & ring_mask].end != 0 {
					pending_start^ = cur_s
					found_nxt = true
					break
				}
				cur_s += 1
			}
			if !found_nxt {
				has_pending^ = false
				break
			}
		}
		return false, {}
	}

	for pos < n {
		if !has_pending && state == a.root_state {
			pos = root_fast_forward(a, haystack, pos)
			if pos >= n { break }
		}

		fc := haystack[pos] if a.class_identity else a.class_lut[haystack[pos]]
		ns := ac_step(a, state, fc)
		if ns >= a.tail_base {
			tr := &a.tail_records[ns - a.tail_base]
			matched, j := ac_match_tail(a, tr, haystack, pos)
			if matched {
				pos += int(tr.tail_len)
				end := u32(pos)
				record_cand(a, haystack, ring, ring_mask, end - u32(tr.total_len), end, tr.term_id, tr.rule,
					next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
				oi := tr.dict_next
				for oi != NONE {
					so := &a.outputs[oi]
					st_off := end - u32(so.head_len)
					if st_off >= next_allowed_start {
						record_cand(a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
							next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
					}
					oi = so.dict_next
				}
				state = tr.end_fail
				if has_pending {
					cutoff := end - u32(ac_depth_of(a, state))
					if stop, rep := drain_until(ring, ring_mask, cutoff, false, budget, &matches,
						&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, on_match, user); stop {
						return rep, .None
					}
				}
				continue
			} else {
				pos += j
				prev_b := a.tail_pool[tr.pool_off + u32(j - 1)]
				state = a.dense_rows[prev_b]
				if has_pending {
					cutoff := u32(pos) - u32(ac_depth_of(a, state))
					if stop, rep := drain_until(ring, ring_mask, cutoff, false, budget, &matches,
						&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, on_match, user); stop {
						return rep, .None
					}
				}
				if pos >= n { break }
				continue
			}
		}

		pos += 1
		state = ns
		oi := ac_out_of(a, state)
		if oi != NONE {
			end := u32(pos)
			for oi != NONE {
				so := &a.outputs[oi]
				st_off := end - u32(so.head_len)
				if st_off >= next_allowed_start {
					record_cand(a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
						next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
				}
				oi = so.dict_next
			}
		}
		if has_pending {
			cutoff := u32(pos) - u32(ac_depth_of(a, state))
			if stop, rep := drain_until(ring, ring_mask, cutoff, false, budget, &matches,
				&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, on_match, user); stop {
				return rep, .None
			}
		}
	}

	if has_pending {
		if stop, rep := drain_until(ring, ring_mask, max(u32), true, budget, &matches,
			&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, on_match, user); stop {
			return rep, .None
		}
	}

	return Scan_Report{matches = matches, completion = Completion{kind = .Complete}}, .None
}
