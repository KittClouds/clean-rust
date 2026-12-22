package dragonfly_spanner

import "core:math/bits"

// ── Input Validation (exact DN-00 contract) ──────────────────────────────────

validate_input :: proc(input: ^Prepared_Input, limits: Scan_Limits) -> Scan_Error {
	count := len(input.tokens)
	if count > limits.max_input_tokens || u64(count) > u64(max(u32)) {
		return Scan_Error{
			status = .Too_Many_Tokens,
			value  = count,
			limit  = limits.max_input_tokens,
		}
	}

	prev_end: u32 = 0
	for tok, idx in input.tokens {
		if tok.start > tok.end {
			return Scan_Error{
				status = .Invalid_Token,
				index  = idx,
			}
		}
		if idx > 0 && tok.start < prev_end {
			return Scan_Error{
				status = .Tokens_Out_Of_Order,
				index  = idx,
			}
		}
		prev_end = tok.end
	}

	expected_first: u32 = 0
	for reg, idx in input.regions {
		if reg.first != expected_first || reg.end <= reg.first {
			return Scan_Error{
				status = .Regions_Not_Partition,
				index  = idx,
			}
		}
		expected_first = reg.end
	}
	if expected_first != u32(count) {
		return Scan_Error{
			status = .Regions_Not_Partition,
			index  = len(input.regions),
		}
	}

	return Scan_Error{status = .Ok}
}

// ── Capture Byte Mapping (exact DN-00 oracle.rs semantics) ────────────────────

@(private)
capture_bytes :: #force_inline proc "contextless" (
	tokens: []Token,
	start: u32,
	end: u32,
	region_end: u32,
) -> (u32, u32) {
	if start < end {
		return tokens[start].start, tokens[end - 1].end
	}
	if start < region_end {
		s := tokens[start].start
		return s, s
	}
	e := tokens[start - 1].end
	return e, e
}

// ── VPA Region Prepass (O(N), 0 steady-state allocs) ─────────────────────────

@(private)
depth_delta :: #force_inline proc "contextless" (classes: u64, cfg: Scope_Config) -> i32 {
	open_bit := u64(1) << cfg.open_class
	close_bit := u64(1) << cfg.close_class
	is_o := (classes & open_bit) != 0
	is_c := (classes & close_bit) != 0
	if is_o && !is_c do return 1
	if is_c && !is_o do return -1
	return 0
}

@(private)
run_vpa_prepass :: proc(sc: ^Scratch, input: ^Prepared_Input, cfg: Scope_Config) {
	n := len(input.tokens)
	resize(&sc.scope_depth, n)
	resize(&sc.match_close, n)
	open_bit := u64(1) << cfg.open_class
	close_bit := u64(1) << cfg.close_class

	for reg in input.regions {
		clear(&sc.vpa_stack)
		d: i32 = 0
		for i in reg.first ..< reg.end {
			sc.scope_depth[i] = d
			sc.match_close[i] = UNSET_POS
			cls := input.tokens[i].classes
			is_o := (cls & open_bit) != 0
			is_c := (cls & close_bit) != 0
			if is_o && !is_c {
				append(&sc.vpa_stack, i)
				d += 1
			} else if is_c && !is_o {
				if len(sc.vpa_stack) > 0 {
					oi := pop(&sc.vpa_stack)
					sc.match_close[oi] = i
				}
				d -= 1
			}
		}
	}
}

// ── Runtime Deduplication (Sliding Ring + Stamp Overflow, 0 steady-state allocs) ─

@(private)
hash_cap_spans :: #force_inline proc "contextless" (spans: []Capture_Span) -> u64 {
	h: u64 = 0xcbf29ce484222325
	for c in spans {
		v: u64 = 1 if c.has_value else 0
		v |= (u64(c.token_start) << 1) | (u64(c.token_end) << 33)
		h ~= v
		h *= 0x100000001b3
	}
	return h
}

@(private)
hash_dedup_key :: #force_inline proc "contextless" (k: Dedup_Key) -> u64 {
	h := u64(k.rule_idx) * 0x9e3779b97f4a7c15
	h ~= (u64(k.token_start) << 32) | u64(k.token_end)
	h *= 0xbf58476d1ce4e5b9
	h ~= k.cap_hash
	h ~= h >> 30
	return h
}

@(private)
dedup_check_and_mark :: proc(
	sc: ^Scratch,
	rule_idx: u32,
	tok_start: u32,
	tok_end: u32,
	caps: []Capture_Span,
	cur_a: u32,
	out: ^Matches,
) -> bool {
	k := Dedup_Key{
		rule_idx    = rule_idx,
		token_start = tok_start,
		token_end   = tok_end,
		cap_hash    = hash_cap_spans(caps),
	}
	h := hash_dedup_key(k)
	stamp := sc.seen_stamp
	idx := u32(h) & DEDUP_RING_MASK
	first_free := -1

	for probe in 0 ..< 32 {
		slot := &sc.dedup_ring[(idx + u32(probe)) & DEDUP_RING_MASK]
		if slot.stamp != stamp {
			if first_free < 0 {
				first_free = int((idx + u32(probe)) & DEDUP_RING_MASK)
			}
			sc.dedup_ring[first_free] = Dedup_Entry{key = k, stamp = stamp}
			return true
		}
		if slot.key == k {
			if len(caps) == 0 do return false
			start_chk := max(0, len(out.records) - 64)
			for r_i := len(out.records) - 1; r_i >= start_chk; r_i -= 1 {
				rec := out.records[r_i]
				if rec.rule == k.rule_idx && rec.token_start == tok_start && rec.token_end == tok_end {
					rec_caps := out.spans[rec.cap_offset : rec.cap_offset + rec.cap_len]
					if len(rec_caps) == len(caps) {
						eq := true
						for s in 0 ..< len(caps) {
							if rec_caps[s] != caps[s] {
								eq = false
								break
							}
						}
						if eq do return false
					}
				}
			}
			// Also check overflow or earlier records in case > 64 matches happened in window
			for rec in out.records[:start_chk] {
				if rec.rule == k.rule_idx && rec.token_start == tok_start && rec.token_end == tok_end {
					rec_caps := out.spans[rec.cap_offset : rec.cap_offset + rec.cap_len]
					if len(rec_caps) == len(caps) {
						eq := true
						for s in 0 ..< len(caps) {
							if rec_caps[s] != caps[s] {
								eq = false
								break
							}
						}
						if eq do return false
					}
				}
			}
			continue
		}
		if first_free < 0 && slot.key.token_end <= cur_a {
			first_free = int((idx + u32(probe)) & DEDUP_RING_MASK)
		}
	}

	if first_free >= 0 {
		sc.dedup_ring[first_free] = Dedup_Entry{key = k, stamp = stamp}
		return true
	}

	prev_s, ok := sc.seen_caps[k]
	if ok && prev_s == stamp {
		if len(caps) == 0 do return false
		for rec in out.records {
			if rec.rule == k.rule_idx && rec.token_start == tok_start && rec.token_end == tok_end {
				rec_caps := out.spans[rec.cap_offset : rec.cap_offset + rec.cap_len]
				if len(rec_caps) == len(caps) {
					eq := true
					for s in 0 ..< len(caps) {
						if rec_caps[s] != caps[s] {
							eq = false
							break
						}
					}
					if eq do return false
				}
			}
		}
	}
	sc.seen_caps[k] = stamp
	return true
}

@(private)
emit_match :: proc(
	sc: ^Scratch,
	out: ^Matches,
	cr: ^Compiled_Rule,
	region_idx: u32,
	tokens: []Token,
	tok_start: u32,
	tok_end: u32,
	caps: []Capture_Span,
	cur_a: u32,
	need_dedup: bool,
	limits: Scan_Limits,
) -> bool {
	if need_dedup {
		if !dedup_check_and_mark(sc, cr.id, tok_start, tok_end, caps, cur_a, out) {
			return true
		}
	}
	if len(out.records) >= limits.max_matches {
		out.status = Status{kind = .Incomplete, reason = .Matches}
		return false
	}

	cap_off := u32(len(out.spans))
	for c in caps {
		append(&out.spans, c)
	}
	bstart := tokens[tok_start].start
	bend := tokens[tok_end - 1].end
	append(&out.records, Match_Record{
		rule        = cr.id,
		region      = region_idx,
		token_start = tok_start,
		token_end   = tok_end,
		byte_start  = bstart,
		byte_end    = bend,
		cap_offset  = cap_off,
		cap_len     = u32(len(caps)),
	})
	return true
}

// ── Fast Mask Computation (<= 64 positions, no boundaries/eq/vpa) ────────────

@(private)
token_match_mask :: #force_inline proc "contextless" (
	cr: ^Compiled_Rule,
	tok: Token,
	cand_mask: u64,
) -> u64 {
	ok := cand_mask & cr.any_pos_mask
	cls := tok.classes
	for cls != 0 {
		bit := bits.trailing_zeros(cls)
		cls &= cls - 1
		ok |= cand_mask & cr.class_pos_mask[bit]
	}
	rem := cand_mask & ~ok
	for rem != 0 {
		p := bits.trailing_zeros(rem)
		rem &= rem - 1
		gp := cr.positions[p]
		if gp.kind == .Literal && gp.literal_id == tok.id {
			ok |= u64(1) << u32(p)
		}
	}
	return ok
}

// ── Tier 0: Capture-Free Glushkov Execution (slots == 0 && fast_mask_ready) ──

@(private)
run_rule_capture_free :: proc(
	sc: ^Scratch,
	cr: ^Compiled_Rule,
	region_idx: u32,
	reg: Region,
	tokens: []Token,
	anchor_idx: u32,
	out: ^Matches,
	work: ^u64,
	limits: Scan_Limits,
) -> bool {
	if cr.anchor.max_left_tokens == 0 {
		s := anchor_idx
		win_hi := min(reg.end, s + 1 + u32(cr.anchor.max_right_tokens))
		active := token_match_mask(cr, tokens[s], cr.first_mask)
		if active == 0 do return true

		if (active & cr.last_mask) != 0 {
			if !emit_match(sc, out, cr, region_idx, tokens, s, s + 1, nil, anchor_idx, false, limits) {
				return false
			}
		}

		for t := s + 1; t < win_hi; t += 1 {
			next_cand: u64 = 0
			tmp := active
			for tmp != 0 {
				p := bits.trailing_zeros(tmp)
				tmp &= tmp - 1
				next_cand |= cr.follow[p]
			}
			work^ += 1
			if work^ > limits.max_work {
				out.status = Status{kind = .Incomplete, reason = .Work}
				return false
			}
			active = token_match_mask(cr, tokens[t], next_cand)
			if active == 0 do break
			if (active & cr.last_mask) != 0 {
				if !emit_match(sc, out, cr, region_idx, tokens, s, t + 1, nil, anchor_idx, false, limits) {
					return false
				}
			}
		}
		return true
	}

	win_lo := reg.first
	if anchor_idx > reg.first + u32(cr.anchor.max_left_tokens) {
		win_lo = anchor_idx - u32(cr.anchor.max_left_tokens)
	}
	win_hi := min(reg.end, anchor_idx + 1 + u32(cr.anchor.max_right_tokens))

	rev := token_match_mask(cr, tokens[anchor_idx], cr.anchor.anchor_pos_mask)
	if rev == 0 do return true

	starts_mask: u64 = 0
	if cr.anchor.min_left_tokens == 0 && (rev & cr.first_mask) != 0 {
		starts_mask |= 1
	}

	dist: u32 = 1
	for t := i64(anchor_idx) - 1; t >= i64(win_lo); t -= 1 {
		prev_cand: u64 = 0
		tmp := rev
		for tmp != 0 {
			p := bits.trailing_zeros(tmp)
			tmp &= tmp - 1
			prev_cand |= cr.follow_rev[p]
		}
		work^ += 1
		if work^ > limits.max_work {
			out.status = Status{kind = .Incomplete, reason = .Work}
			return false
		}
		rev = token_match_mask(cr, tokens[t], prev_cand)
		if rev == 0 do break
		if dist >= u32(cr.anchor.min_left_tokens) && (rev & cr.first_mask) != 0 {
			starts_mask |= u64(1) << dist
		}
		dist += 1
	}
	if starts_mask == 0 do return true

	need_dedup := cr.anchor.left_can_hit_anchor

	for starts_mask != 0 {
		d := 63 - bits.leading_zeros(starts_mask)
		starts_mask &= ~(u64(1) << u32(d))
		s := anchor_idx - u32(d)

		active := token_match_mask(cr, tokens[s], cr.first_mask)
		if active == 0 do continue
		if s == anchor_idx && (active & cr.last_mask) != 0 {
			if !emit_match(sc, out, cr, region_idx, tokens, s, s + 1, nil, anchor_idx, need_dedup, limits) {
				return false
			}
		}
		for t := s + 1; t < win_hi; t += 1 {
			next_cand: u64 = 0
			tmp := active
			for tmp != 0 {
				p := bits.trailing_zeros(tmp)
				tmp &= tmp - 1
				next_cand |= cr.follow[p]
			}
			work^ += 1
			if work^ > limits.max_work {
				out.status = Status{kind = .Incomplete, reason = .Work}
				return false
			}
			active = token_match_mask(cr, tokens[t], next_cand)
			if active == 0 do break
			if t >= anchor_idx && (active & cr.last_mask) != 0 {
				if !emit_match(sc, out, cr, region_idx, tokens, s, t + 1, nil, anchor_idx, need_dedup, limits) {
					return false
				}
			}
		}
	}
	return true
}

// ── Tier 1: Constant-Delay Forward-Record + Backward-Pruned Capture-DAG ──────

@(private)
dag_enumerate_paths :: proc(
	sc: ^Scratch,
	cr: ^Compiled_Rule,
	region_idx: u32,
	reg_end: u32,
	tokens: []Token,
	s: u32,
	end_off: u32,
	anchor_idx: u32,
	need_dedup: bool,
	step: u32,
	prev_pos: u16,
	cur_caps: ^[CAPTURE_SLOTS]Capture_Span,
	out: ^Matches,
	work: ^u64,
	limits: Scan_Limits,
) -> bool {
	work^ += 1
	if work^ > limits.max_work {
		out.status = Status{kind = .Incomplete, reason = .Work}
		return false
	}

	cand := sc.back_masks[step]
	if prev_pos != max(u16) {
		cand &= cr.follow[prev_pos]
	}

	tok_idx := s + step
	for cand != 0 {
		p := u16(bits.trailing_zeros(cand))
		cand &= cand - 1

		next_caps := cur_caps^
		gp := cr.positions[p]
		for slot in 0 ..< int(cr.slots) {
			inst := gp.cap_inst_ids[slot]
			if inst != 0 {
				prev_inst: u16 = 0
				if prev_pos != max(u16) {
					prev_inst = cr.positions[prev_pos].cap_inst_ids[slot]
				}
				if prev_inst != inst {
					next_caps[slot] = Capture_Span{
						has_value   = true,
						token_start = tok_idx,
						token_end   = tok_idx + 1,
					}
				} else {
					next_caps[slot].token_end = tok_idx + 1
				}
			}
		}

		if step == end_off {
			for slot in 0 ..< int(cr.slots) {
				if next_caps[slot].has_value {
					bs, be := capture_bytes(tokens, next_caps[slot].token_start, next_caps[slot].token_end, reg_end)
					next_caps[slot].byte_start = bs
					next_caps[slot].byte_end = be
				}
			}
			if !emit_match(
				sc,
				out,
				cr,
				region_idx,
				tokens,
				s,
				s + end_off + 1,
				next_caps[:cr.slots],
				anchor_idx,
				need_dedup,
				limits,
			) {
				return false
			}
		} else {
			if !dag_enumerate_paths(
				sc,
				cr,
				region_idx,
				reg_end,
				tokens,
				s,
				end_off,
				anchor_idx,
				need_dedup,
				step + 1,
				p,
				&next_caps,
				out,
				work,
				limits,
			) {
				return false
			}
		}
	}
	return true
}

@(private)
run_rule_capture_dag :: proc(
	sc: ^Scratch,
	cr: ^Compiled_Rule,
	region_idx: u32,
	reg: Region,
	tokens: []Token,
	anchor_idx: u32,
	out: ^Matches,
	work: ^u64,
	limits: Scan_Limits,
) -> bool {
	win_lo := reg.first
	if anchor_idx > reg.first + u32(cr.anchor.max_left_tokens) {
		win_lo = anchor_idx - u32(cr.anchor.max_left_tokens)
	}
	win_hi := min(reg.end, anchor_idx + 1 + u32(cr.anchor.max_right_tokens))

	starts_mask: u64 = 0
	if cr.anchor.max_left_tokens == 0 {
		starts_mask = 1
	} else {
		rev := token_match_mask(cr, tokens[anchor_idx], cr.anchor.anchor_pos_mask)
		if rev == 0 do return true
		if cr.anchor.min_left_tokens == 0 && (rev & cr.first_mask) != 0 {
			starts_mask |= 1
		}
		dist: u32 = 1
		for t := i64(anchor_idx) - 1; t >= i64(win_lo); t -= 1 {
			prev_cand: u64 = 0
			tmp := rev
			for tmp != 0 {
				p := bits.trailing_zeros(tmp)
				tmp &= tmp - 1
				prev_cand |= cr.follow_rev[p]
			}
			work^ += 1
			if work^ > limits.max_work {
				out.status = Status{kind = .Incomplete, reason = .Work}
				return false
			}
			rev = token_match_mask(cr, tokens[t], prev_cand)
			if rev == 0 do break
			if dist >= u32(cr.anchor.min_left_tokens) && (rev & cr.first_mask) != 0 {
				starts_mask |= u64(1) << dist
			}
			dist += 1
		}
		if starts_mask == 0 do return true
	}

	need_dedup := cr.anchor.left_can_hit_anchor || cr.slots > 0

	for starts_mask != 0 {
		d := 63 - bits.leading_zeros(starts_mask)
		starts_mask &= ~(u64(1) << u32(d))
		s := anchor_idx - u32(d)

		max_len := int(win_hi - s)
		resize(&sc.fwd_masks, max_len)
		resize(&sc.back_masks, max_len)

		active := token_match_mask(cr, tokens[s], cr.first_mask)
		if active == 0 do continue
		sc.fwd_masks[0] = active
		fwd_count := 1

		for t := s + 1; t < win_hi; t += 1 {
			next_cand: u64 = 0
			tmp := active
			for tmp != 0 {
				p := bits.trailing_zeros(tmp)
				tmp &= tmp - 1
				next_cand |= cr.follow[p]
			}
			work^ += 1
			if work^ > limits.max_work {
				out.status = Status{kind = .Incomplete, reason = .Work}
				return false
			}
			active = token_match_mask(cr, tokens[t], next_cand)
			if active == 0 do break
			sc.fwd_masks[fwd_count] = active
			fwd_count += 1
		}

		min_end_off := int(anchor_idx - s)
		for end_off := min_end_off; end_off < fwd_count; end_off += 1 {
			valid := sc.fwd_masks[end_off] & cr.last_mask
			if valid == 0 do continue
			sc.back_masks[end_off] = valid
			for k := end_off; k >= 1; k -= 1 {
				prev_cand: u64 = 0
				tmp := valid
				for tmp != 0 {
					p := bits.trailing_zeros(tmp)
					tmp &= tmp - 1
					prev_cand |= cr.follow_rev[p]
				}
				valid = sc.fwd_masks[k - 1] & prev_cand
				sc.back_masks[k - 1] = valid
			}
			if sc.back_masks[0] == 0 do continue
			init_caps: [CAPTURE_SLOTS]Capture_Span
			if !dag_enumerate_paths(
				sc,
				cr,
				region_idx,
				reg.end,
				tokens,
				s,
				u32(end_off),
				anchor_idx,
				need_dedup,
				0,
				max(u16),
				&init_caps,
				out,
				work,
				limits,
			) {
				return false
			}
		}
	}
	return true
}

// ── Tier 2: Exact Local Window AST Evaluator (Layer 2 + Empty Caps + Wide) ───

@(private)
eval_push_unique :: proc(
	sc: ^Scratch,
	start_idx: int,
	st: Eval_State,
	limits: Scan_Limits,
	out: ^Matches,
) -> bool {
	for i := start_idx; i < len(sc.eval_nest); i += 1 {
		if sc.eval_nest[i] == st do return true
	}
	if len(sc.eval_nest) - start_idx >= limits.max_active {
		out.status = Status{kind = .Incomplete, reason = .Active_Configurations}
		return false
	}
	append(&sc.eval_nest, st)
	return true
}

@(private)
eval_merge_into :: proc(
	sc: ^Scratch,
	out_off: int,
	acc_len: ^int,
	src_off: int,
	src_len: int,
	limits: Scan_Limits,
	out: ^Matches,
) -> bool {
	for j in 0 ..< src_len {
		st := sc.eval_nest[src_off + j]
		dup := false
		for m in 0 ..< acc_len^ {
			if sc.eval_nest[out_off + m] == st {
				dup = true
				break
			}
		}
		if !dup {
			if acc_len^ >= limits.max_active {
				out.status = Status{kind = .Incomplete, reason = .Active_Configurations}
				return false
			}
			sc.eval_nest[out_off + acc_len^] = st
			acc_len^ += 1
		}
	}
	return true
}

@(private)
eval_subspan_contains :: proc(
	sc: ^Scratch,
	arena: ^Pattern_Arena,
	pat_id: Pat_Id,
	sub_reg: Region,
	tokens: []Token,
	scope_cfg: Scope_Config,
	work: ^u64,
	limits: Scan_Limits,
	out: ^Matches,
) -> (bool, bool) {
	saved_nest := len(sc.eval_nest)
	defer resize(&sc.eval_nest, saved_nest)

	for s in sub_reg.first ..< sub_reg.end {
		resize(&sc.eval_nest, saved_nest)
		in_idx := len(sc.eval_nest)
		append(&sc.eval_nest, Eval_State{pos = s})
		out_off, out_len, ok := eval_pat_states(
			sc,
			arena,
			pat_id,
			in_idx,
			1,
			sub_reg,
			tokens,
			scope_cfg,
			work,
			limits,
			out,
		)
		if !ok do return false, false
		for i in 0 ..< out_len {
			if sc.eval_nest[out_off + i].pos > s {
				return true, true
			}
		}
	}
	return false, true
}

@(private)
eval_gap_step :: proc(
	sc: ^Scratch,
	in_off: int,
	in_len: int,
	out_off: int,
	min_c: u32,
	max_c: u32,
	forb: u64,
	reg: Region,
	tokens: []Token,
	limits: Scan_Limits,
	out: ^Matches,
) -> bool {
	for i in 0 ..< in_len {
		st := sc.eval_nest[in_off + i]
		if min_c == 0 {
			if !eval_push_unique(sc, out_off, st, limits, out) do return false
		}
		cur_p := st.pos
		for k in u32(1) ..= max_c {
			if cur_p >= reg.end do break
			if forb != 0 && (tokens[cur_p].classes & forb) != 0 do break
			cur_p += 1
			if k >= min_c {
				st2 := st
				st2.pos = cur_p
				if !eval_push_unique(sc, out_off, st2, limits, out) do return false
			}
		}
	}
	return true
}

@(private)
eval_pat_states :: proc(
	sc: ^Scratch,
	arena: ^Pattern_Arena,
	pat_id: Pat_Id,
	in_off: int,
	in_len: int,
	reg: Region,
	tokens: []Token,
	scope_cfg: Scope_Config,
	work: ^u64,
	limits: Scan_Limits,
	out: ^Matches,
) -> (int, int, bool) {
	work^ += 1
	if work^ > limits.max_work {
		out.status = Status{kind = .Incomplete, reason = .Work}
		return 0, 0, false
	}

	out_off := len(sc.eval_nest)
	n := arena.nodes[pat_id]

	switch n.kind {
	case .Literal:
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			if st.pos < reg.end && tokens[st.pos].id == n.u32_arg {
				st.pos += 1
				if !eval_push_unique(sc, out_off, st, limits, out) do return 0, 0, false
			}
		}
	case .Class:
		bit := u64(1) << n.u8_arg
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			if st.pos < reg.end && (tokens[st.pos].classes & bit) != 0 {
				st.pos += 1
				if !eval_push_unique(sc, out_off, st, limits, out) do return 0, 0, false
			}
		}
	case .Any:
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			if st.pos < reg.end {
				st.pos += 1
				if !eval_push_unique(sc, out_off, st, limits, out) do return 0, 0, false
			}
		}
	case .Boundary:
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			ok_b := (st.pos == reg.first) if n.boundary == .Region_Start else (st.pos == reg.end)
			if ok_b {
				if !eval_push_unique(sc, out_off, st, limits, out) do return 0, 0, false
			}
		}
	case .Gap, .Gap_Without:
		forb := n.forbidden_classes if n.kind == .Gap_Without else u64(0)
		if !eval_gap_step(sc, in_off, in_len, out_off, n.min_cnt, n.max_cnt, forb, reg, tokens, limits, out) {
			return 0, 0, false
		}
	case .Balanced_Skip:
		open_bit := u64(1) << scope_cfg.open_class
		close_bit := u64(1) << scope_cfg.close_class
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			if n.min_cnt == 0 {
				if !eval_push_unique(sc, out_off, st, limits, out) do return 0, 0, false
			}
			start_p := st.pos
			if start_p >= reg.end do continue
			cur := start_p
			for cur < reg.end && cur - start_p < n.max_cnt {
				cls := tokens[cur].classes
				is_o := (cls & open_bit) != 0
				is_c := (cls & close_bit) != 0
				if is_c && !is_o {
					break
				}
				if is_o && !is_c {
					mc := sc.match_close[cur]
					if mc == UNSET_POS || mc >= reg.end do break
					next_cur := mc + 1
					if next_cur - start_p > n.max_cnt do break
					cur = next_cur
				} else {
					cur += 1
				}
				if cur - start_p >= n.min_cnt {
					st2 := st
					st2.pos = cur
					if !eval_push_unique(sc, out_off, st2, limits, out) do return 0, 0, false
				}
			}
		}
	case .Same_Scope:
		acc_len := 0
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			s_pos := st.pos
			if s_pos >= reg.end do continue
			start_d := sc.scope_depth[s_pos]

			sub_in := len(sc.eval_nest)
			append(&sc.eval_nest, st)
			sub_off, sub_len, ok := eval_pat_states(
				sc,
				arena,
				n.child_a,
				sub_in,
				1,
				reg,
				tokens,
				scope_cfg,
				work,
				limits,
				out,
			)
			if !ok do return 0, 0, false
			for j in 0 ..< sub_len {
				ost := sc.eval_nest[sub_off + j]
				ok_sc := false
				if ost.pos == s_pos {
					ok_sc = true
				} else {
					valid_scope := true
					for k in s_pos ..< ost.pos {
						if sc.scope_depth[k] < start_d {
							valid_scope = false
							break
						}
					}
					if valid_scope {
						last_idx := ost.pos - 1
						end_d := sc.scope_depth[last_idx] + depth_delta(tokens[last_idx].classes, scope_cfg)
						if end_d == start_d {
							ok_sc = true
						}
					}
				}
				if ok_sc {
					dup := false
					for m in 0 ..< acc_len {
						if sc.eval_nest[out_off + m] == ost {
							dup = true
							break
						}
					}
					if !dup {
						if acc_len >= limits.max_active {
							out.status = Status{kind = .Incomplete, reason = .Active_Configurations}
							return 0, 0, false
						}
						sc.eval_nest[out_off + acc_len] = ost
						acc_len += 1
					}
				}
			}
			resize(&sc.eval_nest, out_off + acc_len)
		}
	case .Bind:
		acc_len := 0
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			if st.pos >= reg.end do continue
			bound_id := tokens[st.pos].id

			sub_in := len(sc.eval_nest)
			append(&sc.eval_nest, st)
			sub_off, sub_len, ok := eval_pat_states(
				sc,
				arena,
				n.child_a,
				sub_in,
				1,
				reg,
				tokens,
				scope_cfg,
				work,
				limits,
				out,
			)
			if !ok do return 0, 0, false
			for j in 0 ..< sub_len {
				ost := sc.eval_nest[sub_off + j]
				ost.reg_bound |= u8(1) << n.u8_arg
				ost.regs[n.u8_arg] = bound_id
				dup := false
				for m in 0 ..< acc_len {
					if sc.eval_nest[out_off + m] == ost {
						dup = true
						break
					}
				}
				if !dup {
					if acc_len >= limits.max_active {
						out.status = Status{kind = .Incomplete, reason = .Active_Configurations}
						return 0, 0, false
					}
					sc.eval_nest[out_off + acc_len] = ost
					acc_len += 1
				}
			}
			resize(&sc.eval_nest, out_off + acc_len)
		}
	case .Eq:
		mask := u8(1) << n.u8_arg
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			if (st.reg_bound & mask) != 0 && st.pos < reg.end && tokens[st.pos].id == st.regs[n.u8_arg] {
				st.pos += 1
				if !eval_push_unique(sc, out_off, st, limits, out) do return 0, 0, false
			}
		}
	case .Neq:
		mask := u8(1) << n.u8_arg
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			if (st.reg_bound & mask) != 0 && st.pos < reg.end && tokens[st.pos].id != st.regs[n.u8_arg] {
				st.pos += 1
				if !eval_push_unique(sc, out_off, st, limits, out) do return 0, 0, false
			}
		}
	case .Optional:
		for i in 0 ..< in_len {
			if !eval_push_unique(sc, out_off, sc.eval_nest[in_off + i], limits, out) do return 0, 0, false
		}
		acc_len := len(sc.eval_nest) - out_off
		sub_off, sub_len, ok := eval_pat_states(sc, arena, n.child_a, in_off, in_len, reg, tokens, scope_cfg, work, limits, out)
		if !ok do return 0, 0, false
		if !eval_merge_into(sc, out_off, &acc_len, sub_off, sub_len, limits, out) do return 0, 0, false
		resize(&sc.eval_nest, out_off + acc_len)
	case .Capture:
		acc_len := 0
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			s_pos := st.pos
			sub_in := len(sc.eval_nest)
			append(&sc.eval_nest, st)
			sub_off, sub_len, ok := eval_pat_states(
				sc,
				arena,
				n.child_a,
				sub_in,
				1,
				reg,
				tokens,
				scope_cfg,
				work,
				limits,
				out,
			)
			if !ok do return 0, 0, false
			for j in 0 ..< sub_len {
				ost := sc.eval_nest[sub_off + j]
				ost.caps[n.u8_arg] = Eval_Cap{has_val = true, start = s_pos, end = ost.pos}
				dup := false
				for m in 0 ..< acc_len {
					if sc.eval_nest[out_off + m] == ost {
						dup = true
						break
					}
				}
				if !dup {
					if acc_len >= limits.max_active {
						out.status = Status{kind = .Incomplete, reason = .Active_Configurations}
						return 0, 0, false
					}
					sc.eval_nest[out_off + acc_len] = ost
					acc_len += 1
				}
			}
			resize(&sc.eval_nest, out_off + acc_len)
		}
	case .Seq:
		if n.items_len == 0 {
			for i in 0 ..< in_len {
				if !eval_push_unique(sc, out_off, sc.eval_nest[in_off + i], limits, out) do return 0, 0, false
			}
		} else {
			cur_off := in_off
			cur_len := in_len
			for k in 0 ..< n.items_len {
				cid := arena.lists[n.items_off + k]
				next_off, next_len, ok := eval_pat_states(sc, arena, cid, cur_off, cur_len, reg, tokens, scope_cfg, work, limits, out)
				if !ok do return 0, 0, false
				cur_off = next_off
				cur_len = next_len
				if cur_len == 0 do break
			}
			for j in 0 ..< cur_len {
				sc.eval_nest[out_off + j] = sc.eval_nest[cur_off + j]
			}
			resize(&sc.eval_nest, out_off + cur_len)
		}
	case .Alt:
		acc_len := 0
		for k in 0 ..< n.items_len {
			cid := arena.lists[n.items_off + k]
			b_off, b_len, ok := eval_pat_states(sc, arena, cid, in_off, in_len, reg, tokens, scope_cfg, work, limits, out)
			if !ok do return 0, 0, false
			if !eval_merge_into(sc, out_off, &acc_len, b_off, b_len, limits, out) do return 0, 0, false
			resize(&sc.eval_nest, out_off + acc_len)
		}
	case .Repeat:
		Layer :: struct {
			off: int,
			len: int,
		}
		layers: [65]Layer
		acc_len := 0
		if n.min_cnt == 0 {
			for i in 0 ..< in_len {
				if !eval_push_unique(sc, out_off, sc.eval_nest[in_off + i], limits, out) do return 0, 0, false
			}
			acc_len = len(sc.eval_nest) - out_off
		}
		cur_off := in_off
		cur_len := in_len
		num_layers := 1
		for _ in u32(1) ..= n.max_cnt {
			next_off, next_len, ok := eval_pat_states(sc, arena, n.child_a, cur_off, cur_len, reg, tokens, scope_cfg, work, limits, out)
			if !ok do return 0, 0, false
			if next_len == 0 do break
			layers[num_layers] = Layer{off = next_off, len = next_len}
			num_layers += 1
			cur_off = next_off
			cur_len = next_len
		}
		start_rep := max(1, int(n.min_cnt))
		for rep := start_rep; rep < num_layers; rep += 1 {
			if !eval_merge_into(sc, out_off, &acc_len, layers[rep].off, layers[rep].len, limits, out) do return 0, 0, false
		}
		resize(&sc.eval_nest, out_off + acc_len)
	case .Unordered:
		// Perm 1: child_a -> gap_without(0, max_cnt, forb) -> child_b
		a1_off, a1_len, ok1 := eval_pat_states(sc, arena, n.child_a, in_off, in_len, reg, tokens, scope_cfg, work, limits, out)
		if !ok1 do return 0, 0, false
		g1_off := len(sc.eval_nest)
		if !eval_gap_step(sc, a1_off, a1_len, g1_off, 0, n.max_cnt, n.forbidden_classes, reg, tokens, limits, out) {
			return 0, 0, false
		}
		g1_len := len(sc.eval_nest) - g1_off
		b1_off, b1_len, ok2 := eval_pat_states(sc, arena, n.child_b, g1_off, g1_len, reg, tokens, scope_cfg, work, limits, out)
		if !ok2 do return 0, 0, false
		acc_len := 0
		if !eval_merge_into(sc, out_off, &acc_len, b1_off, b1_len, limits, out) do return 0, 0, false
		resize(&sc.eval_nest, out_off + acc_len)

		// Perm 2: child_b -> gap_without(0, max_cnt, forb) -> child_a
		b2_off, b2_len, ok3 := eval_pat_states(sc, arena, n.child_b, in_off, in_len, reg, tokens, scope_cfg, work, limits, out)
		if !ok3 do return 0, 0, false
		g2_off := len(sc.eval_nest)
		if !eval_gap_step(sc, b2_off, b2_len, g2_off, 0, n.max_cnt, n.forbidden_classes, reg, tokens, limits, out) {
			return 0, 0, false
		}
		g2_len := len(sc.eval_nest) - g2_off
		a2_off, a2_len, ok4 := eval_pat_states(sc, arena, n.child_a, g2_off, g2_len, reg, tokens, scope_cfg, work, limits, out)
		if !ok4 do return 0, 0, false
		if !eval_merge_into(sc, out_off, &acc_len, a2_off, a2_len, limits, out) do return 0, 0, false
		resize(&sc.eval_nest, out_off + acc_len)
	case .Not_Contains:
		acc_len := 0
		for i in 0 ..< in_len {
			st := sc.eval_nest[in_off + i]
			sub_in := len(sc.eval_nest)
			append(&sc.eval_nest, st)
			sub_off, sub_len, ok := eval_pat_states(
				sc,
				arena,
				n.child_a,
				sub_in,
				1,
				reg,
				tokens,
				scope_cfg,
				work,
				limits,
				out,
			)
			if !ok do return 0, 0, false
			for j in 0 ..< sub_len {
				ost := sc.eval_nest[sub_off + j]
				has_forb, ok_f := eval_subspan_contains(
					sc,
					arena,
					n.child_b,
					Region{first = st.pos, end = ost.pos},
					tokens,
					scope_cfg,
					work,
					limits,
					out,
				)
				if !ok_f do return 0, 0, false
				if !has_forb {
					dup := false
					for m in 0 ..< acc_len {
						if sc.eval_nest[out_off + m] == ost {
							dup = true
							break
						}
					}
					if !dup {
						if acc_len >= limits.max_active {
							out.status = Status{kind = .Incomplete, reason = .Active_Configurations}
							return 0, 0, false
						}
						sc.eval_nest[out_off + acc_len] = ost
						acc_len += 1
					}
				}
			}
			resize(&sc.eval_nest, out_off + acc_len)
		}
	}

	return out_off, len(sc.eval_nest) - out_off, true
}

@(private)
run_rule_aux_eval :: proc(
	sc: ^Scratch,
	prog: ^Program,
	cr: ^Compiled_Rule,
	region_idx: u32,
	reg: Region,
	tokens: []Token,
	anchor_idx: u32,
	out: ^Matches,
	work: ^u64,
	limits: Scan_Limits,
) -> bool {
	if anchor_idx < reg.first + u32(cr.anchor.min_left_tokens) do return true

	win_lo := reg.first
	if anchor_idx > reg.first + u32(cr.anchor.max_left_tokens) {
		win_lo = anchor_idx - u32(cr.anchor.max_left_tokens)
	}
	max_s := anchor_idx - u32(cr.anchor.min_left_tokens)
	if cr.anchor.kind == .Generic {
		win_lo = anchor_idx
		max_s = anchor_idx
	}

	need_dedup := cr.anchor.kind != .Generic || cr.slots > 0
	arena := &cr.aux_arena

	for s := win_lo; s <= max_s; s += 1 {
		clear(&sc.eval_nest)
		append(&sc.eval_nest, Eval_State{pos = s})
		res_off, res_len, ok := eval_pat_states(
			sc,
			arena,
			cr.aux_root,
			0,
			1,
			reg,
			tokens,
			prog.scope_cfg,
			work,
			limits,
			out,
		)
		if !ok do return false

		for i in 0 ..< res_len {
			st := sc.eval_nest[res_off + i]
			if st.pos <= s do continue
			if st.pos < anchor_idx + 1 do continue

			caps: [CAPTURE_SLOTS]Capture_Span
			for slot in 0 ..< int(cr.slots) {
				ec := st.caps[slot]
				if ec.has_val {
					bs, be := capture_bytes(tokens, ec.start, ec.end, reg.end)
					caps[slot] = Capture_Span{
						has_value   = true,
						token_start = ec.start,
						token_end   = ec.end,
						byte_start  = bs,
						byte_end    = be,
					}
				}
			}
			if !emit_match(
				sc,
				out,
				cr,
				region_idx,
				tokens,
				s,
				st.pos,
				caps[:cr.slots],
				anchor_idx,
				need_dedup,
				limits,
			) {
				return false
			}
		}
	}
	return true
}

// ── Unified Dispatch ─────────────────────────────────────────────────────────

@(private)
dispatch_rule :: #force_inline proc(
	sc: ^Scratch,
	prog: ^Program,
	rule_idx: u32,
	region_idx: u32,
	reg: Region,
	tokens: []Token,
	anchor_idx: u32,
	out: ^Matches,
	work: ^u64,
	limits: Scan_Limits,
) -> bool {
	cr := &prog.rules[rule_idx]
	if len(cr.aux_arena.nodes) > 0 {
		return run_rule_aux_eval(sc, prog, cr, region_idx, reg, tokens, anchor_idx, out, work, limits)
	}
	if cr.slots == 0 && cr.fast_mask_ready {
		return run_rule_capture_free(sc, cr, region_idx, reg, tokens, anchor_idx, out, work, limits)
	}
	return run_rule_capture_dag(sc, cr, region_idx, reg, tokens, anchor_idx, out, work, limits)
}

// ── Exact DN-00 Zero-Alloc Sort (token_start, token_end, rule, captures) ─────

@(private)
cap_less :: #force_inline proc "contextless" (a, b: Capture_Span) -> (cmp: i32) {
	if a.has_value != b.has_value {
		return -1 if !a.has_value else 1
	}
	if !a.has_value do return 0
	if a.token_start != b.token_start do return -1 if a.token_start < b.token_start else 1
	if a.token_end != b.token_end do return -1 if a.token_end < b.token_end else 1
	if a.byte_start != b.byte_start do return -1 if a.byte_start < b.byte_start else 1
	if a.byte_end != b.byte_end do return -1 if a.byte_end < b.byte_end else 1
	return 0
}

@(private)
record_less :: #force_inline proc "contextless" (a, b: Match_Record, spans: []Capture_Span) -> bool {
	if a.token_start != b.token_start do return a.token_start < b.token_start
	if a.token_end != b.token_end do return a.token_end < b.token_end
	if a.rule != b.rule do return a.rule < b.rule
	n := min(a.cap_len, b.cap_len)
	sa := spans[a.cap_offset : a.cap_offset + a.cap_len]
	sb := spans[b.cap_offset : b.cap_offset + b.cap_len]
	for i in 0 ..< n {
		c := cap_less(sa[i], sb[i])
		if c != 0 do return c < 0
	}
	return a.cap_len < b.cap_len
}

@(private)
insertion_sort_records :: proc "contextless" (recs: []Match_Record, spans: []Capture_Span) {
	for i := 1; i < len(recs); i += 1 {
		key := recs[i]
		j := i - 1
		for j >= 0 && record_less(key, recs[j], spans) {
			recs[j + 1] = recs[j]
			j -= 1
		}
		recs[j + 1] = key
	}
}

@(private)
quicksort_records :: proc "contextless" (recs: []Match_Record, spans: []Capture_Span, depth_limit: int) {
	if len(recs) <= 24 {
		insertion_sort_records(recs, spans)
		return
	}
	if depth_limit <= 0 {
		// In-place heapsort fallback on adversarial pivot
		n := len(recs)
		for start := n / 2 - 1; start >= 0; start -= 1 {
			sift_down_records(recs, spans, start, n)
		}
		for end := n - 1; end > 0; end -= 1 {
			recs[0], recs[end] = recs[end], recs[0]
			sift_down_records(recs, spans, 0, end)
		}
		return
	}

	mid := len(recs) / 2
	if record_less(recs[mid], recs[0], spans) do recs[0], recs[mid] = recs[mid], recs[0]
	if record_less(recs[len(recs) - 1], recs[0], spans) do recs[0], recs[len(recs) - 1] = recs[len(recs) - 1], recs[0]
	if record_less(recs[len(recs) - 1], recs[mid], spans) do recs[mid], recs[len(recs) - 1] = recs[len(recs) - 1], recs[mid]

	pivot := recs[mid]
	i := 0
	j := len(recs) - 1
	for {
		for record_less(recs[i], pivot, spans) do i += 1
		for record_less(pivot, recs[j], spans) do j -= 1
		if i >= j do break
		recs[i], recs[j] = recs[j], recs[i]
		i += 1
		j -= 1
	}
	if j + 1 > 1 {
		quicksort_records(recs[:j + 1], spans, depth_limit - 1)
	}
	if len(recs) - (j + 1) > 1 {
		quicksort_records(recs[j + 1:], spans, depth_limit - 1)
	}
}

@(private)
sift_down_records :: proc "contextless" (recs: []Match_Record, spans: []Capture_Span, start, end: int) {
	root := start
	for root * 2 + 1 < end {
		child := root * 2 + 1
		if child + 1 < end && record_less(recs[child], recs[child + 1], spans) {
			child += 1
		}
		if record_less(recs[root], recs[child], spans) {
			recs[root], recs[child] = recs[child], recs[root]
			root = child
		} else {
			return
		}
	}
}

matches_finish :: proc "contextless" (out: ^Matches) {
	if len(out.records) > 1 {
		quicksort_records(out.records[:], out.spans[:], 64)
	}
}

// ── Public Scan Entrypoint ───────────────────────────────────────────────────

scan :: proc(
	prog: ^Program,
	input: ^Prepared_Input,
	sc: ^Scratch,
	out: ^Matches,
	limits: Scan_Limits = DEFAULT_SCAN_LIMITS,
) -> Scan_Error {
	verr := validate_input(input, limits)
	if verr.status != .Ok {
		return verr
	}

	matches_clear(out)
	out.normalization = input.normalization
	out.generation = input.generation

	if len(prog.rules) == 0 || len(input.tokens) == 0 {
		return Scan_Error{status = .Ok}
	}

	sc.seen_stamp += 1
	if sc.seen_stamp == 0 {
		for &slot in sc.dedup_ring {
			slot.stamp = 0
		}
		clear(&sc.seen_caps)
		sc.seen_stamp = 1
	}

	if prog.uses_vpa {
		run_vpa_prepass(sc, input, prog.scope_cfg)
	}

	tokens := input.tokens
	work: u64 = 0
	has_lits := len(prog.lit_table) > 0
	lit_mask := prog.lit_table_mask
	act_cls_mask := prog.active_cls_mask
	has_gen := len(prog.generic_rules) > 0

	outer: for reg, r_idx in input.regions {
		for a := reg.first; a < reg.end; a += 1 {
			tok := tokens[a]

			if has_lits {
				h := hash_u32(tok.id) & lit_mask
				for {
					b := prog.lit_table[h]
					if !b.valid do break
					if b.key == tok.id {
						rule_ids := prog.lit_rule_pool[b.rules_off : b.rules_off + b.rules_len]
						for ridx in rule_ids {
							if !dispatch_rule(sc, prog, ridx, u32(r_idx), reg, tokens, a, out, &work, limits) {
								break outer
							}
						}
						break
					}
					h = (h + 1) & lit_mask
				}
			}

			cls := tok.classes & act_cls_mask
			for cls != 0 {
				bit := bits.trailing_zeros(cls)
				cls &= cls - 1
				for ridx in prog.class_dispatch[bit] {
					if !dispatch_rule(sc, prog, ridx, u32(r_idx), reg, tokens, a, out, &work, limits) {
						break outer
					}
				}
			}

			if has_gen {
				for ridx in prog.generic_rules {
					if !dispatch_rule(sc, prog, ridx, u32(r_idx), reg, tokens, a, out, &work, limits) {
						break outer
					}
				}
			}
		}
	}

	matches_finish(out)
	return Scan_Error{status = .Ok}
}
