package dragonfly_x_a002

// ---- Spike 3: Single-Core 4-Lane MLP Scanners ----
// Runs 4 independent byte-cursor lanes across the same L3/DRAM automaton in lockstep
// on a single CPU core, overlapping dependent pointer chases via hardware OOO MLP.

// Exact 4-lane overlapping scan over `[0, n)` in exact contract order (zero deduplication).
// Auto-enabled when `len(haystack) >= 4096 && budget == UNLIMITED_BUDGET && !a.has_boundaries` (or with boundaries!).
scan_overlapping_mlp :: proc(
	a:        ^Automaton,
	haystack: []u8,
	sc:       ^Scratch,
	budget:   Budget,
	on_match: proc(m: Match, user: rawptr) -> Control,
	user:     rawptr = nil,
) -> (Scan_Report, Scan_Error) {
	if len(haystack) > MAX_INPUT_BYTES { return {}, .Input_Too_Large }
	if a.dense_states == 0 { return {}, .Invalid_Automaton }
	n := len(haystack)
	if a.pattern_count == 0 || n == 0 {
		return Scan_Report{matches = 0, completion = Completion{kind = .Complete}}, .None
	}
	if n < 4096 || budget.max_matches != max(u64) {
		return scan_overlapping_single(a, haystack, budget, on_match, user)
	}

	assert(sc != nil)
	for k in 0..<4 { clear(&sc.lane_bufs[k]) }

	max_pat := max(1, int(a.max_pattern_len))
	s_bound: [4]int = {0, n / 4, n / 2, (n * 3) / 4}
	e_bound: [4]int = {n / 4, n / 2, (n * 3) / 4, n}
	pos:   [4]int
	state: [4]u32
	for k in 0..<4 {
		pos[k] = max(0, s_bound[k] - (max_pat - 1))
		state[k] = a.root_state
	}

	emit_lane :: #force_inline proc(
		a:        ^Automaton,
		haystack: []u8,
		buf:      ^[dynamic]Match,
		start:    u32,
		end:      u32,
		id:       u32,
		rule:     Boundary_Rule,
	) {
		if a.has_boundaries && !boundary_ok(a, haystack, start, end, rule) { return }
		append(buf, Match{start = start, end = end, id = id})
	}

	// 4-lane lockstep OOO MLP loop
	for pos[0] < e_bound[0] || pos[1] < e_bound[1] || pos[2] < e_bound[2] || pos[3] < e_bound[3] {
		#unroll for k in 0..<4 {
			if pos[k] < e_bound[k] {
				if state[k] == a.root_state {
					// Fast-forward only within [pos[k] .. e_bound[k]) without stepping past s_bound[k]?
					// Note: pos[k] may be in overlap window <= s_bound[k], which is STILL valid since ROOT has 0 active prefixes!
					lim_hay := haystack[:e_bound[k]]
					pos[k] = root_fast_forward(a, lim_hay, pos[k])
					if pos[k] >= e_bound[k] {
						// Reached lane end
						pos[k] = e_bound[k]
					}
				}
				if pos[k] < e_bound[k] {
					fc := haystack[pos[k]] if a.class_identity else a.class_lut[haystack[pos[k]]]
					ns := ac_step(a, state[k], fc)
					if ns >= a.tail_base {
						tr := &a.tail_records[ns - a.tail_base]
						matched, j := ac_match_tail(a, tr, haystack[:e_bound[k]], pos[k])
						if matched {
							pos[k] += int(tr.tail_len)
							if pos[k] > s_bound[k] {
								end := u32(pos[k])
								emit_lane(a, haystack, &sc.lane_bufs[k], end - u32(tr.total_len), end, tr.term_id, tr.rule)
								oi := tr.dict_next
								for oi != NONE {
									so := &a.outputs[oi]
									emit_lane(a, haystack, &sc.lane_bufs[k], end - u32(so.head_len), end, so.head_id, so.rule)
									oi = so.dict_next
								}
							}
							state[k] = tr.end_fail
						} else {
							pos[k] += j
							if pos[k] < e_bound[k] {
								prev_b := a.tail_pool[tr.pool_off + u32(j - 1)]
								state[k] = a.dense_rows[prev_b]
							}
						}
					} else {
						pos[k] += 1
						state[k] = ns
						if pos[k] > s_bound[k] {
							oi := ac_out_of(a, state[k])
							if oi != NONE {
								end := u32(pos[k])
								for oi != NONE {
									so := &a.outputs[oi]
									emit_lane(a, haystack, &sc.lane_bufs[k], end - u32(so.head_len), end, so.head_id, so.rule)
									oi = so.dict_next
								}
							}
						}
					}
				}
			}
		}
	}

	// Deliver lanes 0 -> 1 -> 2 -> 3 in exact contract order
	matches: u64 = 0
	for k in 0..<4 {
		for m in sc.lane_bufs[k] {
			if matches >= budget.max_matches {
				return Scan_Report{matches = matches, completion = Completion{kind = .Incomplete, reason = .Match_Budget}}, .None
			}
			matches += 1
			if on_match(m, user) == .Stop {
				return Scan_Report{matches = matches, completion = Completion{kind = .Incomplete, reason = .Cancelled}}, .None
			}
		}
	}
	return Scan_Report{matches = matches, completion = Completion{kind = .Complete}}, .None
}

// Helper: scans a bounded window [start_pos, end_pos) of `haystack` starting in ROOT using Zero-Rewind Ring-Buffer.
// Uses full `haystack` for boundary checks!
scan_leftmost_window :: proc(
	a:         ^Automaton,
	haystack:  []u8,
	start_pos: int,
	end_pos:   int,
	sc:        ^Scratch,
	out:       ^[dynamic]Match,
) {
	stack_ring: [RING_CAP]Ring_Entry
	ring: []Ring_Entry
	if int(a.max_pattern_len) < RING_CAP - 2 {
		ring = stack_ring[:]
	} else {
		ring = scratch_get_large_ring(sc, int(a.max_pattern_len))
	}
	ring_mask := u32(len(ring) - 1)

	state := a.root_state
	pos := start_pos
	has_pending := false
	pending_start: u32 = 0
	max_recorded_start: u32 = 0
	next_allowed_start := u32(start_pos)

	record :: #force_inline proc(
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

	drain :: #force_inline proc(
		ring:               []Ring_Entry,
		ring_mask:          u32,
		cutoff:             u32,
		force_all:          bool,
		has_pending:        ^bool,
		pending_start:      ^u32,
		max_recorded_start: ^u32,
		next_allowed_start: ^u32,
		out:                ^[dynamic]Match,
	) {
		for has_pending^ && (force_all || cutoff > pending_start^) {
			s := pending_start^
			e := ring[s & ring_mask]
			append(out, Match{start = s, end = e.end, id = e.id})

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
	}

	win_hay := haystack[:end_pos]
	for pos < end_pos {
		if !has_pending && state == a.root_state {
			pos = root_fast_forward(a, win_hay, pos)
			if pos >= end_pos { break }
		}

		fc := haystack[pos] if a.class_identity else a.class_lut[haystack[pos]]
		ns := ac_step(a, state, fc)
		if ns >= a.tail_base {
			tr := &a.tail_records[ns - a.tail_base]
			matched, j := ac_match_tail(a, tr, win_hay, pos)
			if matched {
				pos += int(tr.tail_len)
				end := u32(pos)
				record(a, haystack, ring, ring_mask, end - u32(tr.total_len), end, tr.term_id, tr.rule,
					next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
				oi := tr.dict_next
				for oi != NONE {
					so := &a.outputs[oi]
					st_off := end - u32(so.head_len)
					if st_off >= next_allowed_start {
						record(a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
							next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
					}
					oi = so.dict_next
				}
				state = tr.end_fail
				if has_pending {
					drain(ring, ring_mask, end - u32(ac_depth_of(a, state)), false,
						&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
				}
				continue
			} else {
				pos += j
				prev_b := a.tail_pool[tr.pool_off + u32(j - 1)]
				state = a.dense_rows[prev_b]
				if has_pending {
					drain(ring, ring_mask, u32(pos) - u32(ac_depth_of(a, state)), false,
						&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
				}
				if pos >= end_pos { break }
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
					record(a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
						next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
				}
				oi = so.dict_next
			}
		}
		if has_pending {
			drain(ring, ring_mask, u32(pos) - u32(ac_depth_of(a, state)), false,
				&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
		}
	}
	if has_pending {
		drain(ring, ring_mask, max(u32), true,
			&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
	}
}

// Re-scans from `seam_pos` across `s_k` until exact ROOT synchronization with speculative `lane_k`!
stitch_seam_with_rescan :: proc(
	a:        ^Automaton,
	haystack: []u8,
	seam_pos: int,
	s_k:      int,
	e_k:      int,
	lane_k:   []Match,
	sc:       ^Scratch,
	out:      ^[dynamic]Match,
) {
	stack_ring: [RING_CAP]Ring_Entry
	ring: []Ring_Entry
	if int(a.max_pattern_len) < RING_CAP - 2 {
		ring = stack_ring[:]
	} else {
		ring = scratch_get_large_ring(sc, int(a.max_pattern_len))
	}
	ring_mask := u32(len(ring) - 1)

	state := a.root_state
	pos := seam_pos
	has_pending := false
	pending_start: u32 = 0
	max_recorded_start: u32 = 0
	next_allowed_start := u32(seam_pos)
	lane_idx := 0

	record :: #force_inline proc(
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

	drain :: #force_inline proc(
		ring:               []Ring_Entry,
		ring_mask:          u32,
		cutoff:             u32,
		force_all:          bool,
		has_pending:        ^bool,
		pending_start:      ^u32,
		max_recorded_start: ^u32,
		next_allowed_start: ^u32,
		out:                ^[dynamic]Match,
	) {
		for has_pending^ && (force_all || cutoff > pending_start^) {
			s := pending_start^
			e := ring[s & ring_mask]
			append(out, Match{start = s, end = e.end, id = e.id})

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
	}

	try_sync :: #force_inline proc(
		a:                  ^Automaton,
		pos:                int,
		s_k:                int,
		state:              u32,
		has_pending:        bool,
		next_allowed_start: u32,
		lane_k:             []Match,
		lane_idx:           ^int,
	) -> bool {
		if pos < s_k || has_pending || state != a.root_state { return false }
		upos := u32(pos)
		li := lane_idx^
		for li < len(lane_k) && lane_k[li].end <= upos {
			// Check whether lane_k[li] actually finished strictly <= next_allowed_start
			li += 1
		}
		lane_idx^ = li
		// Synchronized iff lane_k has NO crossing match at pos AND next lane match starts >= upos!
		if (li == len(lane_k) || lane_k[li].start >= upos) && (li == 0 || lane_k[li - 1].end <= upos) {
			return true
		}
		return false
	}

	win_hay := haystack[:e_k]
	for pos < e_k {
		if try_sync(a, pos, s_k, state, has_pending, next_allowed_start, lane_k, &lane_idx) {
			append(out, ..lane_k[lane_idx:])
			return
		}

		if !has_pending && state == a.root_state {
			pos = root_fast_forward(a, win_hay, pos)
			if pos >= e_k { break }
			if try_sync(a, pos, s_k, state, has_pending, next_allowed_start, lane_k, &lane_idx) {
				append(out, ..lane_k[lane_idx:])
				return
			}
		}

		fc := haystack[pos] if a.class_identity else a.class_lut[haystack[pos]]
		ns := ac_step(a, state, fc)
		if ns >= a.tail_base {
			tr := &a.tail_records[ns - a.tail_base]
			matched, j := ac_match_tail(a, tr, win_hay, pos)
			if matched {
				pos += int(tr.tail_len)
				end := u32(pos)
				record(a, haystack, ring, ring_mask, end - u32(tr.total_len), end, tr.term_id, tr.rule,
					next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
				oi := tr.dict_next
				for oi != NONE {
					so := &a.outputs[oi]
					st_off := end - u32(so.head_len)
					if st_off >= next_allowed_start {
						record(a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
							next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
					}
					oi = so.dict_next
				}
				state = tr.end_fail
				if has_pending {
					drain(ring, ring_mask, end - u32(ac_depth_of(a, state)), false,
						&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
				}
				continue
			} else {
				pos += j
				prev_b := a.tail_pool[tr.pool_off + u32(j - 1)]
				state = a.dense_rows[prev_b]
				if has_pending {
					drain(ring, ring_mask, u32(pos) - u32(ac_depth_of(a, state)), false,
						&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
				}
				if pos >= e_k { break }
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
					record(a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
						next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
				}
				oi = so.dict_next
			}
		}
		if has_pending {
			drain(ring, ring_mask, u32(pos) - u32(ac_depth_of(a, state)), false,
				&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
		}
	}
	if has_pending {
		drain(ring, ring_mask, max(u32), true,
			&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, out)
	}
}

// Speculative 4-lane lockstep leftmost-longest scan with exact ROOT re-sync seam stitcher.
// Auto-enabled when len(haystack) >= 4096 and budget == UNLIMITED_BUDGET.
scan_leftmost_mlp :: proc(
	a:        ^Automaton,
	haystack: []u8,
	sc:       ^Scratch,
	budget:   Budget,
	on_match: proc(m: Match, user: rawptr) -> Control,
	user:     rawptr = nil,
) -> (Scan_Report, Scan_Error) {
	if len(haystack) > MAX_INPUT_BYTES { return {}, .Input_Too_Large }
	if a.dense_states == 0 { return {}, .Invalid_Automaton }
	n := len(haystack)
	if a.pattern_count == 0 || n == 0 {
		return Scan_Report{matches = 0, completion = Completion{kind = .Complete}}, .None
	}
	if n < 4096 || budget.max_matches != max(u64) {
		return scan_leftmost_single(a, haystack, sc, budget, on_match, user)
	}

	assert(sc != nil)
	for k in 0..<4 { clear(&sc.lane_bufs[k]) }
	clear(&sc.stitch_buf)

	s_bound: [4]int = {0, n / 4, n / 2, (n * 3) / 4}
	e_bound: [4]int = {n / 4, n / 2, (n * 3) / 4, n}

	if int(a.max_pattern_len) < RING_CAP - 2 {
		// Fast path: 4-lane LOCKSTEP OOO MLP using 4 independent stack rings (16 KiB total in L1d!)
		rings: [4][RING_CAP]Ring_Entry
		ring_mask :: u32(RING_MASK)
		state: [4]u32 = {a.root_state, a.root_state, a.root_state, a.root_state}
		pos:   [4]int = s_bound
		has_p: [4]bool
		p_st:  [4]u32
		max_r: [4]u32
		next_a: [4]u32 = {u32(s_bound[0]), u32(s_bound[1]), u32(s_bound[2]), u32(s_bound[3])}

		rec_l :: #force_inline proc(
			a: ^Automaton, haystack: []u8, ring: []Ring_Entry, ring_mask: u32,
			start, end, id: u32, rule: Boundary_Rule,
			next_a: u32, has_p: ^bool, p_st, max_r: ^u32,
		) {
			if start < next_a { return }
			if a.has_boundaries && !boundary_ok(a, haystack, start, end, rule) { return }
			slot := start & ring_mask
			if end > ring[slot].end {
				ring[slot] = Ring_Entry{end = end, id = id}
				if !has_p^ {
					has_p^ = true
					p_st^ = start
					max_r^ = start
				} else {
					if start < p_st^ { p_st^ = start }
					if start > max_r^ { max_r^ = start }
				}
			}
		}

		drain_l :: #force_inline proc(
			ring: []Ring_Entry, ring_mask: u32, cutoff: u32, force_all: bool,
			has_p: ^bool, p_st, max_r, next_a: ^u32, out: ^[dynamic]Match,
		) {
			for has_p^ && (force_all || cutoff > p_st^) {
				s := p_st^
				e := ring[s & ring_mask]
				append(out, Match{start = s, end = e.end, id = e.id})
				clr_end := min(e.end, max_r^ + 1)
				for x := s; x < clr_end; x += 1 { ring[x & ring_mask] = {} }
				next_a^ = e.end
				cur_s := e.end
				found := false
				lim := max_r^
				for cur_s <= lim {
					if ring[cur_s & ring_mask].end != 0 {
						p_st^ = cur_s
						found = true
						break
					}
					cur_s += 1
				}
				if !found { has_p^ = false; break }
			}
		}

		for pos[0] < e_bound[0] || pos[1] < e_bound[1] || pos[2] < e_bound[2] || pos[3] < e_bound[3] {
			#unroll for k in 0..<4 {
				if pos[k] < e_bound[k] {
					if !has_p[k] && state[k] == a.root_state {
						pos[k] = root_fast_forward(a, haystack[:e_bound[k]], pos[k])
						if pos[k] >= e_bound[k] { pos[k] = e_bound[k] }
					}
					if pos[k] < e_bound[k] {
						fc := haystack[pos[k]] if a.class_identity else a.class_lut[haystack[pos[k]]]
						ns := ac_step(a, state[k], fc)
						if ns >= a.tail_base {
							tr := &a.tail_records[ns - a.tail_base]
							matched, j := ac_match_tail(a, tr, haystack[:e_bound[k]], pos[k])
							if matched {
								pos[k] += int(tr.tail_len)
								end := u32(pos[k])
								rec_l(a, haystack, rings[k][:], ring_mask, end - u32(tr.total_len), end, tr.term_id, tr.rule,
									next_a[k], &has_p[k], &p_st[k], &max_r[k])
								oi := tr.dict_next
								for oi != NONE {
									so := &a.outputs[oi]
									st_off := end - u32(so.head_len)
									if st_off >= next_a[k] {
										rec_l(a, haystack, rings[k][:], ring_mask, st_off, end, so.head_id, so.rule,
											next_a[k], &has_p[k], &p_st[k], &max_r[k])
									}
									oi = so.dict_next
								}
								state[k] = tr.end_fail
							} else {
								pos[k] += j
								prev_b := a.tail_pool[tr.pool_off + u32(j - 1)]
								state[k] = a.dense_rows[prev_b]
							}
							if has_p[k] {
								drain_l(rings[k][:], ring_mask, u32(pos[k]) - u32(ac_depth_of(a, state[k])), false,
									&has_p[k], &p_st[k], &max_r[k], &next_a[k], &sc.lane_bufs[k])
							}
						} else {
							pos[k] += 1
							state[k] = ns
							oi := ac_out_of(a, state[k])
							if oi != NONE {
								end := u32(pos[k])
								for oi != NONE {
									so := &a.outputs[oi]
									st_off := end - u32(so.head_len)
									if st_off >= next_a[k] {
										rec_l(a, haystack, rings[k][:], ring_mask, st_off, end, so.head_id, so.rule,
											next_a[k], &has_p[k], &p_st[k], &max_r[k])
									}
									oi = so.dict_next
								}
							}
							if has_p[k] {
								drain_l(rings[k][:], ring_mask, u32(pos[k]) - u32(ac_depth_of(a, state[k])), false,
									&has_p[k], &p_st[k], &max_r[k], &next_a[k], &sc.lane_bufs[k])
							}
						}
					}
				}
			}
		}
		for k in 0..<4 {
			if has_p[k] {
				drain_l(rings[k][:], ring_mask, max(u32), true, &has_p[k], &p_st[k], &max_r[k], &next_a[k], &sc.lane_bufs[k])
			}
		}
	} else {
		for k in 0..<4 {
			scan_leftmost_window(a, haystack, s_bound[k], e_bound[k], sc, &sc.lane_bufs[k])
		}
	}

	// Stitch lanes 0..3 strictly preserving global leftmost-longest semantics
	append(&sc.stitch_buf, ..sc.lane_bufs[0][:])
	max_pat := int(a.max_pattern_len)

	for k in 1..<4 {
		sk := s_bound[k]
		ek := e_bound[k]
		safe_start_cut := u32(max(0, sk - max_pat))
		for len(sc.stitch_buf) > 0 && sc.stitch_buf[len(sc.stitch_buf) - 1].start >= safe_start_cut {
			pop(&sc.stitch_buf)
		}
		last_end := int(sc.stitch_buf[len(sc.stitch_buf) - 1].end) if len(sc.stitch_buf) > 0 else 0
		seam_pos := max(last_end, sk - max_pat)
		stitch_seam_with_rescan(a, haystack, seam_pos, sk, ek, sc.lane_bufs[k][:], sc, &sc.stitch_buf)
	}

	matches: u64 = 0
	for m in sc.stitch_buf {
		if matches >= budget.max_matches {
			return Scan_Report{matches = matches, completion = Completion{kind = .Incomplete, reason = .Match_Budget}}, .None
		}
		matches += 1
		if on_match(m, user) == .Stop {
			return Scan_Report{matches = matches, completion = Completion{kind = .Incomplete, reason = .Cancelled}}, .None
		}
	}
	return Scan_Report{matches = matches, completion = Completion{kind = .Complete}}, .None
}
