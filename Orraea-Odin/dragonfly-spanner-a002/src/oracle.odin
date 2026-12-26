package dragonfly_spanner_a002

import "core:mem"

// ── Independent Reference Oracle (Layer 1 DN-00 + Layer 2 Sub-Turing) ────────

Oracle_Step :: struct {
	pos:       u32,
	reg_bound: u8,
	regs:      [MAX_EQ_REGS]u32,
	caps:      [CAPTURE_SLOTS]Eval_Cap,
}

@(private)
oracle_bytes :: proc(tokens: []Token, start, end, reg_end: u32) -> (u32, u32) {
	if start < end {
		return tokens[start].start, tokens[end - 1].end
	}
	if start < reg_end {
		s := tokens[start].start
		return s, s
	}
	e := tokens[start - 1].end
	return e, e
}

@(private)
oracle_push_unique :: proc(list: ^[dynamic]Oracle_Step, st: Oracle_Step) {
	for existing in list {
		if existing == st do return
	}
	append(list, st)
}

@(private)
oracle_step_gap :: proc(
	in_st: []Oracle_Step,
	min_c, max_c: u32,
	forb: u64,
	reg: Region,
	tokens: []Token,
	out: ^[dynamic]Oracle_Step,
) {
	for st in in_st {
		if min_c == 0 do oracle_push_unique(out, st)
		cur := st.pos
		for k in u32(1) ..= max_c {
			if cur >= reg.end do break
			if forb != 0 && (tokens[cur].classes & forb) != 0 do break
			cur += 1
			if k >= min_c {
				s2 := st
				s2.pos = cur
				oracle_push_unique(out, s2)
			}
		}
	}
}

@(private)
oracle_is_balanced :: proc(
	tokens: []Token,
	s, e: u32,
	cfg: Scope_Config,
) -> bool {
	if !cfg.enabled do return false
	open_bit := u64(1) << cfg.open_class
	close_bit := u64(1) << cfg.close_class
	d: i32 = 0
	for k in s ..< e {
		cls := tokens[k].classes
		is_o := (cls & open_bit) != 0
		is_c := (cls & close_bit) != 0
		if is_o && !is_c {
			d += 1
		} else if is_c && !is_o {
			d -= 1
			if d < 0 do return false
		}
	}
	return d == 0
}

@(private)
oracle_derive :: proc(
	arena: ^Pattern_Arena,
	pat_id: Pat_Id,
	in_st: []Oracle_Step,
	reg: Region,
	tokens: []Token,
	scope_cfg: Scope_Config,
	alloc: mem.Allocator,
) -> [dynamic]Oracle_Step {
	out := make([dynamic]Oracle_Step, 0, len(in_st) + 4, alloc)
	n := arena.nodes[pat_id]

	switch n.kind {
	case .Literal:
		for st in in_st {
			if st.pos < reg.end && tokens[st.pos].id == n.u32_arg {
				s2 := st
				s2.pos += 1
				oracle_push_unique(&out, s2)
			}
		}
	case .Class:
		bit := u64(1) << n.u8_arg
		for st in in_st {
			if st.pos < reg.end && (tokens[st.pos].classes & bit) != 0 {
				s2 := st
				s2.pos += 1
				oracle_push_unique(&out, s2)
			}
		}
	case .Any:
		for st in in_st {
			if st.pos < reg.end {
				s2 := st
				s2.pos += 1
				oracle_push_unique(&out, s2)
			}
		}
	case .Boundary:
		for st in in_st {
			ok := (st.pos == reg.first) if n.boundary == .Region_Start else (st.pos == reg.end)
			if ok do oracle_push_unique(&out, st)
		}
	case .Gap:
		oracle_step_gap(in_st, n.min_cnt, n.max_cnt, 0, reg, tokens, &out)
	case .Gap_Without:
		oracle_step_gap(in_st, n.min_cnt, n.max_cnt, n.forbidden_classes, reg, tokens, &out)
	case .Balanced_Skip:
		for st in in_st {
			max_e := min(reg.end, st.pos + n.max_cnt)
			for e := st.pos + n.min_cnt; e <= max_e; e += 1 {
				if e == st.pos || oracle_is_balanced(tokens, st.pos, e, scope_cfg) {
					s2 := st
					s2.pos = e
					oracle_push_unique(&out, s2)
				}
			}
		}
	case .Same_Scope:
		for st in in_st {
			one := [1]Oracle_Step{st}
			sub := oracle_derive(arena, n.child_a, one[:], reg, tokens, scope_cfg, alloc)
			for s2 in sub {
				if s2.pos == st.pos || oracle_is_balanced(tokens, st.pos, s2.pos, scope_cfg) {
					oracle_push_unique(&out, s2)
				}
			}
			delete(sub)
		}
	case .Bind:
		for st in in_st {
			if st.pos >= reg.end do continue
			bid := tokens[st.pos].id
			one := [1]Oracle_Step{st}
			sub := oracle_derive(arena, n.child_a, one[:], reg, tokens, scope_cfg, alloc)
			for s2 in sub {
				s3 := s2
				s3.reg_bound |= u8(1) << n.u8_arg
				s3.regs[n.u8_arg] = bid
				oracle_push_unique(&out, s3)
			}
			delete(sub)
		}
	case .Eq:
		mask := u8(1) << n.u8_arg
		for st in in_st {
			if (st.reg_bound & mask) != 0 && st.pos < reg.end && tokens[st.pos].id == st.regs[n.u8_arg] {
				s2 := st
				s2.pos += 1
				oracle_push_unique(&out, s2)
			}
		}
	case .Neq:
		mask := u8(1) << n.u8_arg
		for st in in_st {
			if (st.reg_bound & mask) != 0 && st.pos < reg.end && tokens[st.pos].id != st.regs[n.u8_arg] {
				s2 := st
				s2.pos += 1
				oracle_push_unique(&out, s2)
			}
		}
	case .Optional:
		for st in in_st do oracle_push_unique(&out, st)
		sub := oracle_derive(arena, n.child_a, in_st, reg, tokens, scope_cfg, alloc)
		for s2 in sub do oracle_push_unique(&out, s2)
		delete(sub)
	case .Capture:
		for st in in_st {
			one := [1]Oracle_Step{st}
			sub := oracle_derive(arena, n.child_a, one[:], reg, tokens, scope_cfg, alloc)
			for s2 in sub {
				s3 := s2
				s3.caps[n.u8_arg] = Eval_Cap{has_val = true, start = st.pos, end = s3.pos}
				oracle_push_unique(&out, s3)
			}
			delete(sub)
		}
	case .Seq:
		cur := make([dynamic]Oracle_Step, len(in_st), alloc)
		copy(cur[:], in_st)
		for k in 0 ..< n.items_len {
			cid := arena.lists[n.items_off + k]
			nxt := oracle_derive(arena, cid, cur[:], reg, tokens, scope_cfg, alloc)
			delete(cur)
			cur = nxt
			if len(cur) == 0 do break
		}
		for st in cur do oracle_push_unique(&out, st)
		delete(cur)
	case .Alt:
		for k in 0 ..< n.items_len {
			cid := arena.lists[n.items_off + k]
			sub := oracle_derive(arena, cid, in_st, reg, tokens, scope_cfg, alloc)
			for st in sub do oracle_push_unique(&out, st)
			delete(sub)
		}
	case .Repeat:
		cur := make([dynamic]Oracle_Step, len(in_st), alloc)
		copy(cur[:], in_st)
		if n.min_cnt == 0 {
			for st in cur do oracle_push_unique(&out, st)
		}
		for rep in u32(1) ..= n.max_cnt {
			nxt := oracle_derive(arena, n.child_a, cur[:], reg, tokens, scope_cfg, alloc)
			delete(cur)
			cur = nxt
			if len(cur) == 0 do break
			if rep >= n.min_cnt {
				for st in cur do oracle_push_unique(&out, st)
			}
		}
		delete(cur)
	case .Unordered:
		// Perm 1: A -> gap -> B
		a1 := oracle_derive(arena, n.child_a, in_st, reg, tokens, scope_cfg, alloc)
		g1 := make([dynamic]Oracle_Step, 0, alloc)
		oracle_step_gap(a1[:], 0, n.max_cnt, n.forbidden_classes, reg, tokens, &g1)
		b1 := oracle_derive(arena, n.child_b, g1[:], reg, tokens, scope_cfg, alloc)
		for st in b1 do oracle_push_unique(&out, st)
		delete(a1); delete(g1); delete(b1)

		// Perm 2: B -> gap -> A
		b2 := oracle_derive(arena, n.child_b, in_st, reg, tokens, scope_cfg, alloc)
		g2 := make([dynamic]Oracle_Step, 0, alloc)
		oracle_step_gap(b2[:], 0, n.max_cnt, n.forbidden_classes, reg, tokens, &g2)
		a2 := oracle_derive(arena, n.child_a, g2[:], reg, tokens, scope_cfg, alloc)
		for st in a2 do oracle_push_unique(&out, st)
		delete(b2); delete(g2); delete(a2)
	case .Not_Contains:
		for st in in_st {
			one := [1]Oracle_Step{st}
			sub := oracle_derive(arena, n.child_a, one[:], reg, tokens, scope_cfg, alloc)
			for s2 in sub {
				sub_reg := Region{first = st.pos, end = s2.pos}
				found_forb := false
				for fs in sub_reg.first ..< sub_reg.end {
					f_one := [1]Oracle_Step{Oracle_Step{pos = fs}}
					f_res := oracle_derive(arena, n.child_b, f_one[:], sub_reg, tokens, scope_cfg, alloc)
					for f_end in f_res {
						if f_end.pos > fs {
							found_forb = true
							break
						}
					}
					delete(f_res)
					if found_forb do break
				}
				if !found_forb {
					oracle_push_unique(&out, s2)
				}
			}
			delete(sub)
		}
	}

	return out
}

@(private)
rule_max_slot :: proc(arena: ^Pattern_Arena, pat_id: Pat_Id) -> u8 {
	n := arena.nodes[pat_id]
	switch n.kind {
	case .Capture:
		sub := rule_max_slot(arena, n.child_a)
		return max(n.u8_arg + 1, sub)
	case .Optional, .Repeat, .Same_Scope, .Bind, .Not_Contains:
		return rule_max_slot(arena, n.child_a)
	case .Unordered:
		return max(rule_max_slot(arena, n.child_a), rule_max_slot(arena, n.child_b))
	case .Seq, .Alt:
		m: u8 = 0
		for i in 0 ..< n.items_len {
			m = max(m, rule_max_slot(arena, arena.lists[n.items_off + i]))
		}
		return m
	case .Literal, .Class, .Any, .Boundary, .Gap, .Gap_Without, .Balanced_Skip, .Eq, .Neq:
		return 0
	}
	return 0
}

oracle_scan :: proc(
	rules: []Rule,
	arena: ^Pattern_Arena,
	input: ^Prepared_Input,
	scope_cfg: Scope_Config = {},
	limits: Scan_Limits = DEFAULT_SCAN_LIMITS,
	out: ^Matches,
) -> Scan_Error {
	verr := validate_input(input, limits)
	if verr.status != .Ok do return verr

	matches_clear(out)
	out.normalization = input.normalization
	out.generation = input.generation

	temp := context.temp_allocator

	for r in rules {
		slots := rule_max_slot(arena, r.pattern)
		for reg, r_idx in input.regions {
			for s in reg.first ..< reg.end {
				init := [1]Oracle_Step{Oracle_Step{pos = s}}
				res := oracle_derive(arena, r.pattern, init[:], reg, input.tokens, scope_cfg, temp)
				for st in res {
					if st.pos <= s do continue
					caps: [CAPTURE_SLOTS]Capture_Span
					for sl in 0 ..< int(slots) {
						ec := st.caps[sl]
						if ec.has_val {
							bs, be := oracle_bytes(input.tokens, ec.start, ec.end, reg.end)
							caps[sl] = Capture_Span{
								has_value   = true,
								token_start = ec.start,
								token_end   = ec.end,
								byte_start  = bs,
								byte_end    = be,
							}
						}
					}
					// Deduplicate
					dup := false
					for rec in out.records {
						if rec.rule == r.id && rec.token_start == s && rec.token_end == st.pos {
							rcaps := out.spans[rec.cap_offset : rec.cap_offset + rec.cap_len]
							if len(rcaps) == int(slots) {
								eq := true
								for sl in 0 ..< int(slots) {
									if rcaps[sl] != caps[sl] {
										eq = false
										break
									}
								}
								if eq {
									dup = true
									break
								}
							}
						}
					}
					if !dup {
						off := u32(len(out.spans))
						for sl in 0 ..< int(slots) {
							append(&out.spans, caps[sl])
						}
						append(&out.records, Match_Record{
							rule        = r.id,
							region      = u32(r_idx),
							token_start = s,
							token_end   = st.pos,
							byte_start  = input.tokens[s].start,
							byte_end    = input.tokens[st.pos - 1].end,
							cap_offset  = off,
							cap_len     = u32(slots),
						})
					}
				}
				delete(res)
			}
		}
	}

	matches_finish(out)
	return Scan_Error{status = .Ok}
}
