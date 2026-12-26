package dragonfly_spanner_a002

import "core:slice"

// ── Internal Expanded AST (post-unroll, pre-Glushkov) ────────────────────────

@(private)
Exp_Kind :: enum u8 {
	Empty,
	Pos,
	Seq,
	Alt,
}

@(private)
Exp_Node :: struct {
	kind:     Exp_Kind,
	pos_idx:  u16,
	children: []u32,
	nullable: bool,
	first:    []u16,
	last:     []u16,
}

@(private)
Compile_Analysis :: struct {
	min_tokens:        u32,
	max_tokens:        u32,
	slots_used_mask:   u8,
	max_slot_plus_1:   u8,
	has_empty_cap:     bool,
	has_ambig_caps:    bool,
	uses_vpa:          bool,
	uses_eq_regs:      bool,
	uses_same_scope:   bool,
	has_not_contains:  bool,
	cap_count_by_slot: [CAPTURE_SLOTS]u16,
}

// ── Validation & Static Analysis ─────────────────────────────────────────────

@(private)
analyze_pat :: proc(
	arena: ^Pattern_Arena,
	rule_id: u32,
	pat_id: Pat_Id,
	depth: u32,
	in_capture: bool,
	limits: Compile_Limits,
	scope_cfg: Scope_Config,
	out_est_pos: ^u32,
) -> (Compile_Analysis, Compile_Error) {
	if depth > limits.max_depth {
		return {}, Compile_Error{status = .Pattern_Too_Deep, rule = rule_id, value = u64(depth), limit = u64(limits.max_depth)}
	}
	if int(pat_id) >= len(arena.nodes) {
		return {}, Compile_Error{status = .Invalid_Pattern, rule = rule_id, value = u64(pat_id)}
	}

	node := &arena.nodes[pat_id]
	res := Compile_Analysis{}

	switch node.kind {
	case .Literal:
		res.min_tokens = 1
		res.max_tokens = 1
		out_est_pos^ += 1
	case .Class:
		if int(node.u8_arg) >= CLASS_IDS {
			return {}, Compile_Error{status = .Class_Out_Of_Range, rule = rule_id, value = u64(node.u8_arg), limit = CLASS_IDS}
		}
		res.min_tokens = 1
		res.max_tokens = 1
		out_est_pos^ += 1
	case .Any:
		res.min_tokens = 1
		res.max_tokens = 1
		out_est_pos^ += 1
	case .Boundary:
		res.min_tokens = 0
		res.max_tokens = 0
	case .Gap:
		if node.min_cnt > node.max_cnt {
			return {}, Compile_Error{status = .Inverted_Bounds, rule = rule_id, value = u64(node.min_cnt), limit = u64(node.max_cnt)}
		}
		if node.max_cnt > limits.max_repetition {
			return {}, Compile_Error{status = .Repetition_Too_Large, rule = rule_id, value = u64(node.max_cnt), limit = u64(limits.max_repetition)}
		}
		res.min_tokens = node.min_cnt
		res.max_tokens = node.max_cnt
		out_est_pos^ += node.max_cnt
	case .Gap_Without:
		if node.min_cnt > node.max_cnt {
			return {}, Compile_Error{status = .Inverted_Bounds, rule = rule_id, value = u64(node.min_cnt), limit = u64(node.max_cnt)}
		}
		if node.max_cnt > limits.max_repetition {
			return {}, Compile_Error{status = .Repetition_Too_Large, rule = rule_id, value = u64(node.max_cnt), limit = u64(limits.max_repetition)}
		}
		res.min_tokens = node.min_cnt
		res.max_tokens = node.max_cnt
		out_est_pos^ += node.max_cnt
	case .Balanced_Skip:
		if !scope_cfg.enabled {
			return {}, Compile_Error{status = .Invalid_Pattern, rule = rule_id}
		}
		if node.min_cnt > node.max_cnt {
			return {}, Compile_Error{status = .Inverted_Bounds, rule = rule_id, value = u64(node.min_cnt), limit = u64(node.max_cnt)}
		}
		if node.max_cnt > limits.max_match_tokens {
			return {}, Compile_Error{status = .Match_Too_Long, rule = rule_id, value = u64(node.max_cnt), limit = u64(limits.max_match_tokens)}
		}
		res.min_tokens = node.min_cnt
		res.max_tokens = node.max_cnt
		res.uses_vpa = true
		out_est_pos^ += 1
	case .Same_Scope:
		if !scope_cfg.enabled {
			return {}, Compile_Error{status = .Invalid_Pattern, rule = rule_id}
		}
		sub_an, err := analyze_pat(arena, rule_id, node.child_a, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
		if err.status != .Ok {
			return {}, err
		}
		res = sub_an
		res.uses_vpa = true
		res.uses_same_scope = true
	case .Bind:
		if int(node.u8_arg) >= MAX_EQ_REGS {
			return {}, Compile_Error{status = .Reg_Out_Of_Range, rule = rule_id, value = u64(node.u8_arg), limit = MAX_EQ_REGS}
		}
		sub_an, err := analyze_pat(arena, rule_id, node.child_a, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
		if err.status != .Ok {
			return {}, err
		}
		if sub_an.min_tokens != 1 || sub_an.max_tokens != 1 {
			return {}, Compile_Error{status = .Invalid_Pattern, rule = rule_id}
		}
		res = sub_an
		res.uses_eq_regs = true
	case .Eq, .Neq:
		if int(node.u8_arg) >= MAX_EQ_REGS {
			return {}, Compile_Error{status = .Reg_Out_Of_Range, rule = rule_id, value = u64(node.u8_arg), limit = MAX_EQ_REGS}
		}
		res.min_tokens = 1
		res.max_tokens = 1
		res.uses_eq_regs = true
		out_est_pos^ += 1
	case .Optional:
		sub_an, err := analyze_pat(arena, rule_id, node.child_a, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
		if err.status != .Ok {
			return {}, err
		}
		res = sub_an
		res.min_tokens = 0
	case .Repeat:
		if node.min_cnt > node.max_cnt {
			return {}, Compile_Error{status = .Inverted_Bounds, rule = rule_id, value = u64(node.min_cnt), limit = u64(node.max_cnt)}
		}
		if node.max_cnt > limits.max_repetition {
			return {}, Compile_Error{status = .Repetition_Too_Large, rule = rule_id, value = u64(node.max_cnt), limit = u64(limits.max_repetition)}
		}
		sub_est: u32 = 0
		sub_an, err := analyze_pat(arena, rule_id, node.child_a, depth + 1, in_capture, limits, scope_cfg, &sub_est)
		if err.status != .Ok {
			return {}, err
		}
		if sub_an.min_tokens == 0 && sub_an.slots_used_mask != 0 && node.max_cnt > 0 {
			res.has_empty_cap = true
		}
		if out_est_pos^ + sub_est * node.max_cnt > u32(limits.max_instructions) {
			return {}, Compile_Error{status = .Program_Too_Large, rule = rule_id}
		}
		out_est_pos^ += sub_est * node.max_cnt

		min_prod := u64(sub_an.min_tokens) * u64(node.min_cnt)
		max_prod := u64(sub_an.max_tokens) * u64(node.max_cnt)
		if max_prod > u64(limits.max_match_tokens) {
			return {}, Compile_Error{status = .Match_Too_Long, rule = rule_id, value = max_prod, limit = u64(limits.max_match_tokens)}
		}
		res.min_tokens = u32(min_prod)
		res.max_tokens = u32(max_prod)
		res.slots_used_mask = sub_an.slots_used_mask
		res.max_slot_plus_1 = sub_an.max_slot_plus_1
		res.has_empty_cap |= sub_an.has_empty_cap
		res.has_ambig_caps |= sub_an.has_ambig_caps
		res.uses_vpa = sub_an.uses_vpa
		res.uses_eq_regs = sub_an.uses_eq_regs
		res.uses_same_scope = sub_an.uses_same_scope
		res.has_not_contains = sub_an.has_not_contains
		for s in 0 ..< CAPTURE_SLOTS {
			c := u32(sub_an.cap_count_by_slot[s]) * node.max_cnt
			if c > 1 {
				res.has_ambig_caps = true
			}
			res.cap_count_by_slot[s] = u16(min(c, 65535))
		}
	case .Capture:
		if int(node.u8_arg) >= CAPTURE_SLOTS {
			return {}, Compile_Error{status = .Capture_Out_Of_Range, rule = rule_id, value = u64(node.u8_arg), limit = CAPTURE_SLOTS}
		}
		if in_capture {
			return {}, Compile_Error{status = .Nested_Capture, rule = rule_id, value = u64(node.u8_arg)}
		}
		sub_an, err := analyze_pat(arena, rule_id, node.child_a, depth + 1, true, limits, scope_cfg, out_est_pos)
		if err.status != .Ok {
			return {}, err
		}
		res = sub_an
		res.slots_used_mask |= u8(1) << node.u8_arg
		if node.u8_arg + 1 > res.max_slot_plus_1 {
			res.max_slot_plus_1 = node.u8_arg + 1
		}
		if sub_an.min_tokens == 0 {
			res.has_empty_cap = true
		}
		res.cap_count_by_slot[node.u8_arg] += 1
		if res.cap_count_by_slot[node.u8_arg] > 1 {
			res.has_ambig_caps = true
		}
	case .Seq:
		if int(node.items_off + node.items_len) > len(arena.lists) {
			return {}, Compile_Error{status = .Invalid_Pattern, rule = rule_id}
		}
		// Note: Rust allows Empty Seq matching 0 tokens (nullable unless inside non-nullable context),
		// Wait: check if items_len == 0 -> min=0, max=0.
		for i in 0 ..< node.items_len {
			cid := arena.lists[node.items_off + i]
			sub_an, err := analyze_pat(arena, rule_id, cid, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
			if err.status != .Ok {
				return {}, err
			}
			if u64(res.max_tokens) + u64(sub_an.max_tokens) > u64(limits.max_match_tokens) {
				return {}, Compile_Error{
					status = .Match_Too_Long,
					rule   = rule_id,
					value  = u64(res.max_tokens) + u64(sub_an.max_tokens),
					limit  = u64(limits.max_match_tokens),
				}
			}
			res.min_tokens += sub_an.min_tokens
			res.max_tokens += sub_an.max_tokens
			res.slots_used_mask |= sub_an.slots_used_mask
			res.max_slot_plus_1 = max(res.max_slot_plus_1, sub_an.max_slot_plus_1)
			res.has_empty_cap |= sub_an.has_empty_cap
			res.has_ambig_caps |= sub_an.has_ambig_caps
			res.uses_vpa |= sub_an.uses_vpa
			res.uses_eq_regs |= sub_an.uses_eq_regs
			res.uses_same_scope |= sub_an.uses_same_scope
			res.has_not_contains |= sub_an.has_not_contains
			for s in 0 ..< CAPTURE_SLOTS {
				total_s := u32(res.cap_count_by_slot[s]) + u32(sub_an.cap_count_by_slot[s])
				if total_s > 1 {
					res.has_ambig_caps = true
				}
				res.cap_count_by_slot[s] = u16(min(total_s, 65535))
			}
		}
	case .Alt:
		if node.items_len == 0 {
			return {}, Compile_Error{status = .Empty_Alternation, rule = rule_id}
		}
		if int(node.items_off + node.items_len) > len(arena.lists) {
			return {}, Compile_Error{status = .Invalid_Pattern, rule = rule_id}
		}
		res.min_tokens = max(u32)
		res.max_tokens = 0
		for i in 0 ..< node.items_len {
			cid := arena.lists[node.items_off + i]
			sub_an, err := analyze_pat(arena, rule_id, cid, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
			if err.status != .Ok {
				return {}, err
			}
			res.min_tokens = min(res.min_tokens, sub_an.min_tokens)
			res.max_tokens = max(res.max_tokens, sub_an.max_tokens)
			res.slots_used_mask |= sub_an.slots_used_mask
			res.max_slot_plus_1 = max(res.max_slot_plus_1, sub_an.max_slot_plus_1)
			res.has_empty_cap |= sub_an.has_empty_cap
			res.has_ambig_caps |= sub_an.has_ambig_caps
			res.uses_vpa |= sub_an.uses_vpa
			res.uses_eq_regs |= sub_an.uses_eq_regs
			res.uses_same_scope |= sub_an.uses_same_scope
			res.has_not_contains |= sub_an.has_not_contains
			for s in 0 ..< CAPTURE_SLOTS {
				res.cap_count_by_slot[s] = max(res.cap_count_by_slot[s], sub_an.cap_count_by_slot[s])
			}
		}
		if res.slots_used_mask != 0 && node.items_len > 1 {
			res.has_ambig_caps = true
		}
	case .Unordered:
		if node.max_cnt > limits.max_repetition {
			return {}, Compile_Error{status = .Repetition_Too_Large, rule = rule_id, value = u64(node.max_cnt), limit = u64(limits.max_repetition)}
		}
		a_an, erra := analyze_pat(arena, rule_id, node.child_a, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
		if erra.status != .Ok do return {}, erra
		b_an, errb := analyze_pat(arena, rule_id, node.child_b, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
		if errb.status != .Ok do return {}, errb
		out_est_pos^ += node.max_cnt * 2 + a_an.max_tokens + b_an.max_tokens
		tot_max := u64(a_an.max_tokens) + u64(b_an.max_tokens) + u64(node.max_cnt)
		if tot_max > u64(limits.max_match_tokens) {
			return {}, Compile_Error{status = .Match_Too_Long, rule = rule_id, value = tot_max, limit = u64(limits.max_match_tokens)}
		}
		res.min_tokens = a_an.min_tokens + b_an.min_tokens
		res.max_tokens = u32(tot_max)
		res.slots_used_mask = a_an.slots_used_mask | b_an.slots_used_mask
		res.max_slot_plus_1 = max(a_an.max_slot_plus_1, b_an.max_slot_plus_1)
		res.has_empty_cap = a_an.has_empty_cap || b_an.has_empty_cap
		res.has_ambig_caps = res.slots_used_mask != 0
		res.uses_vpa = a_an.uses_vpa || b_an.uses_vpa
		res.uses_eq_regs = a_an.uses_eq_regs || b_an.uses_eq_regs
		res.uses_same_scope = a_an.uses_same_scope || b_an.uses_same_scope
		res.has_not_contains = a_an.has_not_contains || b_an.has_not_contains
		for s in 0 ..< CAPTURE_SLOTS {
			res.cap_count_by_slot[s] = a_an.cap_count_by_slot[s] + b_an.cap_count_by_slot[s]
		}
	case .Not_Contains:
		body_an, err := analyze_pat(arena, rule_id, node.child_a, depth + 1, in_capture, limits, scope_cfg, out_est_pos)
		if err.status != .Ok {
			return {}, err
		}
		forb_est: u32 = 0
		forb_an, ferr := analyze_pat(arena, rule_id, node.child_b, depth + 1, false, limits, scope_cfg, &forb_est)
		if ferr.status != .Ok {
			return {}, ferr
		}
		if forb_an.min_tokens == 0 {
			return {}, Compile_Error{status = .Nullable_Rule, rule = rule_id}
		}
		res = body_an
		res.has_not_contains = true
	}

	if res.max_tokens > limits.max_match_tokens {
		return {}, Compile_Error{status = .Match_Too_Long, rule = rule_id, value = u64(res.max_tokens), limit = u64(limits.max_match_tokens)}
	}
	return res, Compile_Error{status = .Ok}
}

// ── Deep-clone a pattern subtree into rule's aux_arena ──────────────────────

@(private)
clone_pat_to_aux :: proc(src: ^Pattern_Arena, id: Pat_Id, dst: ^Pattern_Arena) -> Pat_Id {
	n := src.nodes[id]
	switch n.kind {
	case .Literal:
		return pat_literal(dst, n.u32_arg)
	case .Class:
		return pat_class(dst, n.u8_arg)
	case .Any:
		return pat_any(dst)
	case .Boundary:
		return pat_boundary(dst, n.boundary)
	case .Gap:
		return pat_gap(dst, n.min_cnt, n.max_cnt)
	case .Gap_Without:
		return pat_gap_without(dst, n.min_cnt, n.max_cnt, n.forbidden_classes)
	case .Balanced_Skip:
		return pat_balanced_skip(dst, n.min_cnt, n.max_cnt)
	case .Same_Scope:
		return pat_same_scope(dst, clone_pat_to_aux(src, n.child_a, dst))
	case .Bind:
		return pat_bind(dst, n.u8_arg, clone_pat_to_aux(src, n.child_a, dst))
	case .Eq:
		return pat_eq(dst, n.u8_arg)
	case .Neq:
		return pat_neq(dst, n.u8_arg)
	case .Optional:
		return pat_optional(dst, clone_pat_to_aux(src, n.child_a, dst))
	case .Repeat:
		return pat_repeat(dst, clone_pat_to_aux(src, n.child_a, dst), n.min_cnt, n.max_cnt)
	case .Capture:
		return pat_capture(dst, n.u8_arg, clone_pat_to_aux(src, n.child_a, dst))
	case .Seq:
		cids := make([]Pat_Id, n.items_len, context.temp_allocator)
		for i in 0 ..< n.items_len {
			cids[i] = clone_pat_to_aux(src, src.lists[n.items_off + i], dst)
		}
		return pat_seq(dst, cids)
	case .Alt:
		cids := make([]Pat_Id, n.items_len, context.temp_allocator)
		for i in 0 ..< n.items_len {
			cids[i] = clone_pat_to_aux(src, src.lists[n.items_off + i], dst)
		}
		return pat_alt(dst, cids)
	case .Unordered:
		ca := clone_pat_to_aux(src, n.child_a, dst)
		cb := clone_pat_to_aux(src, n.child_b, dst)
		return pat_unordered(dst, ca, cb, n.max_cnt, n.forbidden_classes)
	case .Not_Contains:
		ca := clone_pat_to_aux(src, n.child_a, dst)
		cb := clone_pat_to_aux(src, n.child_b, dst)
		return pat_not_contains(dst, ca, cb)
	}
	return 0
}

// ── Unrolling to Exp_Node & Glushkov Positions ──────────────────────────────

@(private)
Exp_Builder :: struct {
	nodes:             [dynamic]Exp_Node,
	positions:         [dynamic]Glushkov_Pos,
	next_cap_inst:     [CAPTURE_SLOTS]u16,
	rule_id:           u32,
	max_instructions:  int,
	total_inst_budget: ^int,
}

@(private)
eb_add_pos :: proc(eb: ^Exp_Builder, p: Glushkov_Pos) -> (u16, Compile_Error) {
	if eb.total_inst_budget^ + 1 > eb.max_instructions {
		return 0, Compile_Error{status = .Program_Too_Large, rule = eb.rule_id}
	}
	if len(eb.positions) >= GLUSHKOV_WIDE_CAP {
		return 0, Compile_Error{status = .Program_Too_Large, rule = eb.rule_id}
	}
	idx := u16(len(eb.positions))
	append(&eb.positions, p)
	eb.total_inst_budget^ += 1
	return idx, Compile_Error{status = .Ok}
}

@(private)
eb_add_node :: proc(eb: ^Exp_Builder, n: Exp_Node) -> u32 {
	idx := u32(len(eb.nodes))
	append(&eb.nodes, n)
	return idx
}

@(private)
unroll_gap_any :: proc(
	eb: ^Exp_Builder,
	min_c: u32,
	max_c: u32,
	forbidden: u64,
	cap_insts: [CAPTURE_SLOTS]u16,
) -> (u32, Compile_Error) {
	if max_c == 0 {
		return eb_add_node(eb, Exp_Node{kind = .Empty, nullable = true}), Compile_Error{status = .Ok}
	}
	alloc := context.temp_allocator
	children := make([dynamic]u32, 0, max_c, alloc)
	for i in 0 ..< max_c {
		idx, err := eb_add_pos(eb, Glushkov_Pos{
			kind              = .Any,
			forbidden_classes = forbidden,
			cap_inst_ids      = cap_insts,
		})
		if err.status != .Ok do return 0, err
		pnode := eb_add_node(eb, Exp_Node{kind = .Pos, pos_idx = idx})
		if i < min_c {
			append(&children, pnode)
		} else {
			opt_ch := make([]u32, 1, alloc)
			opt_ch[0] = pnode
			onode := eb_add_node(eb, Exp_Node{kind = .Alt, children = opt_ch, nullable = true})
			append(&children, onode)
		}
	}
	return eb_add_node(eb, Exp_Node{kind = .Seq, children = children[:]}), Compile_Error{status = .Ok}
}

@(private)
unroll_pat :: proc(
	eb: ^Exp_Builder,
	arena: ^Pattern_Arena,
	pat_id: Pat_Id,
	cap_insts: [CAPTURE_SLOTS]u16,
) -> (u32, Compile_Error) {
	alloc := context.temp_allocator
	n := arena.nodes[pat_id]
	switch n.kind {
	case .Literal:
		idx, err := eb_add_pos(eb, Glushkov_Pos{
			kind         = .Literal,
			literal_id   = n.u32_arg,
			cap_inst_ids = cap_insts,
		})
		if err.status != .Ok do return 0, err
		return eb_add_node(eb, Exp_Node{kind = .Pos, pos_idx = idx}), Compile_Error{status = .Ok}

	case .Class:
		idx, err := eb_add_pos(eb, Glushkov_Pos{
			kind         = .Class,
			class_id     = n.u8_arg,
			cap_inst_ids = cap_insts,
		})
		if err.status != .Ok do return 0, err
		return eb_add_node(eb, Exp_Node{kind = .Pos, pos_idx = idx}), Compile_Error{status = .Ok}

	case .Any:
		idx, err := eb_add_pos(eb, Glushkov_Pos{
			kind         = .Any,
			cap_inst_ids = cap_insts,
		})
		if err.status != .Ok do return 0, err
		return eb_add_node(eb, Exp_Node{kind = .Pos, pos_idx = idx}), Compile_Error{status = .Ok}

	case .Boundary:
		// Boundaries handled exactly via aux AST evaluator when present
		return eb_add_node(eb, Exp_Node{kind = .Empty, nullable = true}), Compile_Error{status = .Ok}

	case .Gap:
		return unroll_gap_any(eb, n.min_cnt, n.max_cnt, 0, cap_insts)

	case .Gap_Without:
		return unroll_gap_any(eb, n.min_cnt, n.max_cnt, n.forbidden_classes, cap_insts)

	case .Balanced_Skip:
		idx, err := eb_add_pos(eb, Glushkov_Pos{
			kind           = .Balanced_Jump,
			min_bal_tokens = u16(n.min_cnt),
			max_bal_tokens = u16(n.max_cnt),
			cap_inst_ids   = cap_insts,
		})
		if err.status != .Ok do return 0, err
		pnode := eb_add_node(eb, Exp_Node{kind = .Pos, pos_idx = idx})
		if n.min_cnt == 0 {
			opt_ch := make([]u32, 1, alloc)
			opt_ch[0] = pnode
			return eb_add_node(eb, Exp_Node{kind = .Alt, children = opt_ch, nullable = true}), Compile_Error{status = .Ok}
		}
		return pnode, Compile_Error{status = .Ok}

	case .Same_Scope:
		return unroll_pat(eb, arena, n.child_a, cap_insts)

	case .Bind:
		sub_node, err := unroll_pat(eb, arena, n.child_a, cap_insts)
		if err.status != .Ok do return 0, err
		if eb.nodes[sub_node].kind == .Pos {
			p := &eb.positions[eb.nodes[sub_node].pos_idx]
			p.eq_reg_op = .Bind
			p.eq_reg_idx = n.u8_arg
		}
		return sub_node, Compile_Error{status = .Ok}

	case .Eq, .Neq:
		op: Eq_Reg_Op = .Eq if n.kind == .Eq else .Neq
		idx, err := eb_add_pos(eb, Glushkov_Pos{
			kind         = .Any,
			eq_reg_op    = op,
			eq_reg_idx   = n.u8_arg,
			cap_inst_ids = cap_insts,
		})
		if err.status != .Ok do return 0, err
		return eb_add_node(eb, Exp_Node{kind = .Pos, pos_idx = idx}), Compile_Error{status = .Ok}

	case .Optional:
		sub, err := unroll_pat(eb, arena, n.child_a, cap_insts)
		if err.status != .Ok do return 0, err
		ch := make([]u32, 1, alloc)
		ch[0] = sub
		return eb_add_node(eb, Exp_Node{kind = .Alt, children = ch, nullable = true}), Compile_Error{status = .Ok}

	case .Repeat:
		if n.max_cnt == 0 {
			return eb_add_node(eb, Exp_Node{kind = .Empty, nullable = true}), Compile_Error{status = .Ok}
		}
		children := make([dynamic]u32, 0, n.max_cnt, alloc)
		for i in 0 ..< n.max_cnt {
			sub, err := unroll_pat(eb, arena, n.child_a, cap_insts)
			if err.status != .Ok do return 0, err
			if i < n.min_cnt {
				append(&children, sub)
			} else {
				opt_ch := make([]u32, 1, alloc)
				opt_ch[0] = sub
				onode := eb_add_node(eb, Exp_Node{kind = .Alt, children = opt_ch, nullable = true})
				append(&children, onode)
			}
		}
		return eb_add_node(eb, Exp_Node{kind = .Seq, children = children[:]}), Compile_Error{status = .Ok}

	case .Capture:
		new_insts := cap_insts
		eb.next_cap_inst[n.u8_arg] += 1
		new_insts[n.u8_arg] = eb.next_cap_inst[n.u8_arg]
		return unroll_pat(eb, arena, n.child_a, new_insts)

	case .Seq:
		if n.items_len == 0 {
			return eb_add_node(eb, Exp_Node{kind = .Empty, nullable = true}), Compile_Error{status = .Ok}
		}
		children := make([]u32, n.items_len, alloc)
		for i in 0 ..< n.items_len {
			sub, err := unroll_pat(eb, arena, arena.lists[n.items_off + i], cap_insts)
			if err.status != .Ok do return 0, err
			children[i] = sub
		}
		return eb_add_node(eb, Exp_Node{kind = .Seq, children = children}), Compile_Error{status = .Ok}

	case .Alt:
		children := make([]u32, n.items_len, alloc)
		for i in 0 ..< n.items_len {
			sub, err := unroll_pat(eb, arena, arena.lists[n.items_off + i], cap_insts)
			if err.status != .Ok do return 0, err
			children[i] = sub
		}
		return eb_add_node(eb, Exp_Node{kind = .Alt, children = children}), Compile_Error{status = .Ok}

	case .Unordered:
		// Binary unordered(A, B, max_gap, forbidden_classes) -> Alt([Seq(A, gap, B), Seq(B, gap, A)])
		a1, err1 := unroll_pat(eb, arena, n.child_a, cap_insts)
		if err1.status != .Ok do return 0, err1
		g1, errg1 := unroll_gap_any(eb, 0, n.max_cnt, n.forbidden_classes, cap_insts)
		if errg1.status != .Ok do return 0, errg1
		b1, err2 := unroll_pat(eb, arena, n.child_b, cap_insts)
		if err2.status != .Ok do return 0, err2

		b2, err3 := unroll_pat(eb, arena, n.child_b, cap_insts)
		if err3.status != .Ok do return 0, err3
		g2, errg2 := unroll_gap_any(eb, 0, n.max_cnt, n.forbidden_classes, cap_insts)
		if errg2.status != .Ok do return 0, errg2
		a2, err4 := unroll_pat(eb, arena, n.child_a, cap_insts)
		if err4.status != .Ok do return 0, err4

		s1_ch := make([]u32, 3, alloc)
		s1_ch[0] = a1; s1_ch[1] = g1; s1_ch[2] = b1
		s1 := eb_add_node(eb, Exp_Node{kind = .Seq, children = s1_ch})

		s2_ch := make([]u32, 3, alloc)
		s2_ch[0] = b2; s2_ch[1] = g2; s2_ch[2] = a2
		s2 := eb_add_node(eb, Exp_Node{kind = .Seq, children = s2_ch})

		alt_ch := make([]u32, 2, alloc)
		alt_ch[0] = s1; alt_ch[1] = s2
		return eb_add_node(eb, Exp_Node{kind = .Alt, children = alt_ch}), Compile_Error{status = .Ok}

	case .Not_Contains:
		return unroll_pat(eb, arena, n.child_a, cap_insts)
	}
	return 0, Compile_Error{status = .Ok}
}

// ── Boundary / Empty-Cap / Auxiliary Eval Detection ──────────────────────────

@(private)
check_needs_aux :: proc(arena: ^Pattern_Arena, pat_id: Pat_Id) -> bool {
	n := arena.nodes[pat_id]
	switch n.kind {
	case .Boundary, .Balanced_Skip, .Same_Scope, .Bind, .Eq, .Neq, .Gap_Without:
		return true
	case .Optional, .Repeat, .Capture:
		return check_needs_aux(arena, n.child_a)
	case .Unordered:
		if n.forbidden_classes != 0 do return true
		return check_needs_aux(arena, n.child_a) || check_needs_aux(arena, n.child_b)
	case .Not_Contains:
		return check_needs_aux(arena, n.child_a)
	case .Seq, .Alt:
		for i in 0 ..< n.items_len {
			if check_needs_aux(arena, arena.lists[n.items_off + i]) {
				return true
			}
		}
	case .Literal, .Class, .Any, .Gap:
		return false
	}
	return false
}

// ── Glushkov Nullable / First / Last / Follow Computation ────────────────────

@(private)
compute_glushkov_sets :: proc(
	eb: ^Exp_Builder,
	node_id: u32,
	follow_sets: [][dynamic]u16,
) {
	alloc := context.temp_allocator
	n := &eb.nodes[node_id]
	switch n.kind {
	case .Empty:
		n.nullable = true
	case .Pos:
		n.nullable = false
		n.first = make([]u16, 1, alloc)
		n.first[0] = n.pos_idx
		n.last = make([]u16, 1, alloc)
		n.last[0] = n.pos_idx
	case .Alt:
		fset := make([dynamic]u16, alloc)
		lset := make([dynamic]u16, alloc)
		for cid in n.children {
			compute_glushkov_sets(eb, cid, follow_sets)
			cn := &eb.nodes[cid]
			if cn.nullable {
				n.nullable = true
			}
			for p in cn.first do append(&fset, p)
			for p in cn.last do append(&lset, p)
		}
		n.first = fset[:]
		n.last = lset[:]
	case .Seq:
		for cid in n.children {
			compute_glushkov_sets(eb, cid, follow_sets)
		}
		all_null := true
		for cid in n.children {
			if !eb.nodes[cid].nullable {
				all_null = false
				break
			}
		}
		n.nullable = all_null

		fset := make([dynamic]u16, alloc)
		for cid in n.children {
			cn := &eb.nodes[cid]
			for p in cn.first do append(&fset, p)
			if !cn.nullable do break
		}
		n.first = fset[:]

		lset := make([dynamic]u16, alloc)
		for i := len(n.children) - 1; i >= 0; i -= 1 {
			cn := &eb.nodes[n.children[i]]
			for p in cn.last do append(&lset, p)
			if !cn.nullable do break
		}
		n.last = lset[:]

		for i in 0 ..< len(n.children) {
			ci := &eb.nodes[n.children[i]]
			if len(ci.last) == 0 do continue
			for j in (i + 1) ..< len(n.children) {
				cj := &eb.nodes[n.children[j]]
				for p in ci.last {
					for q in cj.first {
						append(&follow_sets[p], q)
					}
				}
				if !cj.nullable do break
			}
		}
	}
}

// ── Mandatory Anchor Selection (Exact AST Set Intersection) ──────────────────

@(private)
Anchor_Cand :: struct {
	is_lit:     bool,
	literal_id: u32,
	class_id:   u8,
	min_left:   u32,
	max_left:   u32,
	min_right:  u32,
	max_right:  u32,
}

@(private)
pat_min_max :: proc(arena: ^Pattern_Arena, id: Pat_Id) -> (u32, u32) {
	n := arena.nodes[id]
	switch n.kind {
	case .Literal, .Class, .Any, .Eq, .Neq:
		return 1, 1
	case .Boundary:
		return 0, 0
	case .Gap, .Gap_Without, .Balanced_Skip:
		return n.min_cnt, n.max_cnt
	case .Optional:
		_, mx := pat_min_max(arena, n.child_a)
		return 0, mx
	case .Repeat:
		mn, mx := pat_min_max(arena, n.child_a)
		return mn * n.min_cnt, mx * n.max_cnt
	case .Capture, .Same_Scope, .Bind, .Not_Contains:
		return pat_min_max(arena, n.child_a)
	case .Seq:
		smn, smx: u32
		for i in 0 ..< n.items_len {
			cmn, cmx := pat_min_max(arena, arena.lists[n.items_off + i])
			smn += cmn
			smx += cmx
		}
		return smn, smx
	case .Unordered:
		amn, amx := pat_min_max(arena, n.child_a)
		bmn, bmx := pat_min_max(arena, n.child_b)
		return amn + bmn, amx + bmx + n.max_cnt
	case .Alt:
		amn := max(u32)
		amx: u32 = 0
		for i in 0 ..< n.items_len {
			cmn, cmx := pat_min_max(arena, arena.lists[n.items_off + i])
			amn = min(amn, cmn)
			amx = max(amx, cmx)
		}
		return amn, amx
	}
	return 0, 0
}

@(private)
find_mandatory_anchors :: proc(
	arena: ^Pattern_Arena,
	pat_id: Pat_Id,
) -> [dynamic]Anchor_Cand {
	alloc := context.temp_allocator
	out := make([dynamic]Anchor_Cand, alloc)
	n := arena.nodes[pat_id]
	switch n.kind {
	case .Literal:
		append(&out, Anchor_Cand{is_lit = true, literal_id = n.u32_arg})
	case .Class:
		append(&out, Anchor_Cand{is_lit = false, class_id = n.u8_arg})
	case .Any, .Boundary, .Gap, .Gap_Without, .Balanced_Skip, .Optional, .Eq, .Neq:
		// Not mandatory single literal/class
	case .Capture, .Same_Scope, .Bind, .Not_Contains:
		sub := find_mandatory_anchors(arena, n.child_a)
		for c in sub do append(&out, c)
	case .Repeat:
		if n.min_cnt >= 1 {
			sub := find_mandatory_anchors(arena, n.child_a)
			_, mx_b := pat_min_max(arena, n.child_a)
			for c in sub {
				c2 := c
				c2.max_left += (n.max_cnt - 1) * mx_b
				c2.max_right += (n.max_cnt - 1) * mx_b
				append(&out, c2)
			}
		}
	case .Seq:
		k := int(n.items_len)
		cmins := make([]u32, k, alloc)
		cmaxs := make([]u32, k, alloc)
		total_min, total_max: u32
		for i in 0 ..< k {
			cmins[i], cmaxs[i] = pat_min_max(arena, arena.lists[n.items_off + u32(i)])
			total_min += cmins[i]
			total_max += cmaxs[i]
		}
		pref_min, pref_max: u32
		for i in 0 ..< k {
			suf_min := total_min - pref_min - cmins[i]
			suf_max := total_max - pref_max - cmaxs[i]
			sub := find_mandatory_anchors(arena, arena.lists[n.items_off + u32(i)])
			for c in sub {
				c2 := c
				c2.min_left += pref_min
				c2.max_left += pref_max
				c2.min_right += suf_min
				c2.max_right += suf_max
				append(&out, c2)
			}
			pref_min += cmins[i]
			pref_max += cmaxs[i]
		}
	case .Unordered:
		amn, amx := pat_min_max(arena, n.child_a)
		bmn, bmx := pat_min_max(arena, n.child_b)
		_ = amn; _ = bmn
		sub_a := find_mandatory_anchors(arena, n.child_a)
		for c in sub_a {
			c2 := c
			c2.max_left += bmx + n.max_cnt
			c2.max_right += bmx + n.max_cnt
			append(&out, c2)
		}
		sub_b := find_mandatory_anchors(arena, n.child_b)
		for c in sub_b {
			c2 := c
			c2.max_left += amx + n.max_cnt
			c2.max_right += amx + n.max_cnt
			append(&out, c2)
		}
	case .Alt:
		if n.items_len == 0 do return out
		b0 := find_mandatory_anchors(arena, arena.lists[n.items_off])
		if len(b0) == 0 do return out
		for cand in b0 {
			ok_all := true
			min_l := cand.min_left
			max_l := cand.max_left
			min_r := cand.min_right
			max_r := cand.max_right
			for j in 1 ..< n.items_len {
				bj := find_mandatory_anchors(arena, arena.lists[n.items_off + j])
				found_j := false
				for cj in bj {
					if cj.is_lit == cand.is_lit &&
					   ((cj.is_lit && cj.literal_id == cand.literal_id) ||
					    (!cj.is_lit && cj.class_id == cand.class_id)) {
						found_j = true
						min_l = min(min_l, cj.min_left)
						max_l = max(max_l, cj.max_left)
						min_r = min(min_r, cj.min_right)
						max_r = max(max_r, cj.max_right)
					}
				}
				if !found_j {
					ok_all = false
					break
				}
			}
			if ok_all {
				c2 := cand
				c2.min_left = min_l
				c2.max_left = max_l
				c2.min_right = min_r
				c2.max_right = max_r
				append(&out, c2)
			}
		}
	}
	return out
}

@(private)
select_anchor :: proc(
	arena: ^Pattern_Arena,
	pat_id: Pat_Id,
	min_tokens: u32,
	max_tokens: u32,
	positions: []Glushkov_Pos,
) -> Anchor_Spec {
	cands := find_mandatory_anchors(arena, pat_id)
	if len(cands) > 0 {
		best := cands[0]
		best_score: i64 = -1_000_000_000
		for c in cands {
			s: i64 = 10_000 if c.is_lit else 1_000
			s -= i64(c.max_left + c.max_right) * 8
			s -= i64(c.max_left)
			if s > best_score {
				best_score = s
				best = c
			}
		}

		spec := Anchor_Spec{
			min_left_tokens  = u16(best.min_left),
			max_left_tokens  = u16(best.max_left),
			min_right_tokens = u16(best.min_right),
			max_right_tokens = u16(best.max_right),
		}
		if best.is_lit {
			spec.kind = .Mandatory_Literal
			spec.anchor_literals[0] = best.literal_id
			spec.anchor_literal_cnt = 1
			// Determine which positions can align with the anchor token and whether any earlier position can also hit this literal
			mask: u64 = 0
			for i in 0 ..< min(len(positions), 64) {
				p := positions[i]
				if (p.kind == .Literal && p.literal_id == best.literal_id) ||
				   p.kind == .Class ||
				   p.kind == .Any {
					mask |= u64(1) << u32(i)
				}
			}
			spec.anchor_pos_mask = mask
			spec.left_can_hit_anchor = best.max_left > 0
		} else {
			spec.kind = .Mandatory_Class
			spec.anchor_class_mask = u64(1) << best.class_id
			mask: u64 = 0
			for i in 0 ..< min(len(positions), 64) {
				_ = i
				mask |= u64(1) << u32(i)
			}
			spec.anchor_pos_mask = mask
			spec.left_can_hit_anchor = best.max_left > 0
		}
		return spec
	}

	return Anchor_Spec{
		kind                = .Generic,
		min_left_tokens     = 0,
		max_left_tokens     = 0,
		min_right_tokens    = u16(min_tokens > 0 ? min_tokens - 1 : 0),
		max_right_tokens    = u16(max_tokens > 0 ? max_tokens - 1 : 0),
		left_can_hit_anchor = true,
	}
}

// ── Public Compile API ───────────────────────────────────────────────────────

compile_program :: proc(
	rules: []Rule,
	arena: ^Pattern_Arena,
	limits: Compile_Limits = DEFAULT_COMPILE_LIMITS,
	scope_cfg: Scope_Config = {},
) -> (Program, Compile_Error) {
	if len(rules) == 0 {
		return {}, Compile_Error{status = .Ok}
	}
	if len(rules) > limits.max_rules {
		return {}, Compile_Error{
			status = .Too_Many_Rules,
			rule   = rules[limits.max_rules].id,
			value  = u64(len(rules)),
			limit  = u64(limits.max_rules),
		}
	}

	// Check duplicate rule IDs
	seen_ids := make(map[u32]struct{}, len(rules), context.temp_allocator)
	for r in rules {
		if r.id in seen_ids {
			return {}, Compile_Error{status = .Duplicate_Rule, rule = r.id}
		}
		seen_ids[r.id] = {}
	}

	prog := Program{
		scope_cfg = scope_cfg,
	}
	rules_out := make([]Compiled_Rule, len(rules))
	aux_list := make([dynamic]Compiled_Rule, 0, 4)
	total_inst_budget := 0

	lit_pairs := make([dynamic][2]u32, 0, len(rules), context.temp_allocator)
	cls_rules: [CLASS_IDS][dynamic]u32
	for c in 0 ..< CLASS_IDS {
		cls_rules[c] = make([dynamic]u32, 0, 4, context.temp_allocator)
	}
	gen_rules := make([dynamic]u32, 0, 8, context.temp_allocator)

	cleanup_err :: proc(rules_out: []Compiled_Rule, count: int, aux_list: ^[dynamic]Compiled_Rule) {
		for i in 0 ..< count {
			compiled_rule_destroy(&rules_out[i])
		}
		delete(rules_out)
		for &nc in aux_list {
			compiled_rule_destroy(&nc)
		}
		delete(aux_list^)
	}

	for r, r_idx in rules {
		est_pos: u32 = 0
		an, err := analyze_pat(arena, r.id, r.pattern, 0, false, limits, scope_cfg, &est_pos)
		if err.status != .Ok {
			cleanup_err(rules_out, r_idx, &aux_list)
			return {}, err
		}
		if an.min_tokens == 0 {
			cleanup_err(rules_out, r_idx, &aux_list)
			return {}, Compile_Error{status = .Nullable_Rule, rule = r.id}
		}

		cr, cerr := compile_single_rule(
			r.id,
			r.pattern,
			arena,
			an,
			limits,
			scope_cfg,
			&total_inst_budget,
			&aux_list,
		)
		if cerr.status != .Ok {
			cleanup_err(rules_out, r_idx, &aux_list)
			return {}, cerr
		}
		rules_out[r_idx] = cr
		if cr.uses_vpa {
			prog.uses_vpa = true
		}
		if cr.max_tokens > prog.max_rule_tokens {
			prog.max_rule_tokens = cr.max_tokens
		}
		prog.total_positions += int(cr.pos_count)

		switch cr.anchor.kind {
		case .Mandatory_Literal:
			append(&lit_pairs, [2]u32{cr.anchor.anchor_literals[0], u32(r_idx)})
		case .Mandatory_Class:
			cid := intrinsics_ctz64(cr.anchor.anchor_class_mask)
			append(&cls_rules[cid], u32(r_idx))
		case .Generic:
			append(&gen_rules, u32(r_idx))
		}
	}

	prog.rules = rules_out
	prog.aux_rules = aux_list[:]

	if len(lit_pairs) > 0 {
		slice.sort_by(lit_pairs[:], proc(a, b: [2]u32) -> bool {
			if a[0] != b[0] do return a[0] < b[0]
			return a[1] < b[1]
		})
		unique_lits := 1
		for i in 1 ..< len(lit_pairs) {
			if lit_pairs[i][0] != lit_pairs[i - 1][0] do unique_lits += 1
		}
		cap_pow2 := 8
		for cap_pow2 < unique_lits * 2 {
			cap_pow2 *= 2
		}
		prog.lit_table = make([]Lit_Bucket, cap_pow2)
		prog.lit_table_mask = u32(cap_pow2 - 1)
		prog.lit_rule_pool = make([]u32, len(lit_pairs))

		pool_pos: u32 = 0
		i := 0
		for i < len(lit_pairs) {
			lit_id := lit_pairs[i][0]
			start := pool_pos
			for i < len(lit_pairs) && lit_pairs[i][0] == lit_id {
				prog.lit_rule_pool[pool_pos] = lit_pairs[i][1]
				pool_pos += 1
				i += 1
			}
			cnt := pool_pos - start
			h := hash_u32(lit_id) & prog.lit_table_mask
			for prog.lit_table[h].valid {
				h = (h + 1) & prog.lit_table_mask
			}
			prog.lit_table[h] = Lit_Bucket{
				key       = lit_id,
				valid     = true,
				rules_off = start,
				rules_len = cnt,
			}
		}
	}

	for c in 0 ..< CLASS_IDS {
		if len(cls_rules[c]) > 0 {
			prog.active_cls_mask |= u64(1) << u32(c)
			arr := make([]u32, len(cls_rules[c]))
			copy(arr, cls_rules[c][:])
			prog.class_dispatch[c] = arr
		}
	}

	if len(gen_rules) > 0 {
		arr := make([]u32, len(gen_rules))
		copy(arr, gen_rules[:])
		prog.generic_rules = arr
	}

	return prog, Compile_Error{status = .Ok}
}

@(private)
compile_single_rule :: proc(
	rule_id: u32,
	pat_id: Pat_Id,
	arena: ^Pattern_Arena,
	an: Compile_Analysis,
	limits: Compile_Limits,
	scope_cfg: Scope_Config,
	total_inst_budget: ^int,
	aux_list: ^[dynamic]Compiled_Rule,
) -> (Compiled_Rule, Compile_Error) {
	temp_alloc := context.temp_allocator
	eb := Exp_Builder{
		nodes             = make([dynamic]Exp_Node, 0, 32, temp_alloc),
		positions         = make([dynamic]Glushkov_Pos, 0, 32, temp_alloc),
		rule_id           = rule_id,
		max_instructions  = limits.max_instructions,
		total_inst_budget = total_inst_budget,
	}

	root_exp, err := unroll_pat(&eb, arena, pat_id, {})
	if err.status != .Ok {
		return {}, err
	}

	pos_count := len(eb.positions)
	follow_sets := make([][dynamic]u16, pos_count, temp_alloc)
	for i in 0 ..< pos_count {
		follow_sets[i] = make([dynamic]u16, 0, 4, temp_alloc)
	}
	compute_glushkov_sets(&eb, root_exp, follow_sets)

	positions_out := make([]Glushkov_Pos, pos_count)
	copy(positions_out, eb.positions[:])

	cr := Compiled_Rule{
		id               = rule_id,
		slots            = an.max_slot_plus_1,
		pos_count        = u16(pos_count),
		min_tokens       = u16(an.min_tokens),
		max_tokens       = u16(an.max_tokens),
		uses_vpa         = an.uses_vpa,
		uses_eq_regs     = an.uses_eq_regs,
		uses_same_scope  = an.uses_same_scope,
		has_not_contains = an.has_not_contains,
		has_empty_cap    = an.has_empty_cap,
		positions        = positions_out,
		not_contains_idx = -1,
	}

	cr.anchor = select_anchor(arena, pat_id, an.min_tokens, an.max_tokens, positions_out)

	if pos_count <= 64 {
		for p in eb.nodes[root_exp].first {
			cr.first_mask |= u64(1) << u32(p)
		}
		for p in eb.nodes[root_exp].last {
			cr.last_mask |= u64(1) << u32(p)
		}
		cr.follow = make([]u64, pos_count)
		cr.follow_rev = make([]u64, pos_count)
		cr.cap_groups = build_cap_groups(cr.positions)
		for p in 0 ..< pos_count {
			fmask: u64 = 0
			for q in follow_sets[p] {
				fmask |= u64(1) << u32(q)
				cr.follow_rev[q] |= u64(1) << u32(p)
			}
			cr.follow[p] = fmask
		}

		all_simple := !an.uses_vpa && !an.uses_eq_regs && !an.uses_same_scope && !check_needs_aux(arena, pat_id)
		if all_simple {
			can_mask := true
			for gp in positions_out {
				if gp.forbidden_classes != 0 {
					can_mask = false
					break
				}
			}
			if can_mask {
				cr.fast_mask_ready = true
				for i in 0 ..< pos_count {
					gp := positions_out[i]
					bit := u64(1) << u32(i)
					if gp.kind == .Class {
						cr.class_pos_mask[gp.class_id] |= bit
					} else if gp.kind == .Any {
						cr.any_pos_mask |= bit
					}
				}
			}
		}
	} else {
		stride := (pos_count + 63) / 64
		cr.wide_stride = u16(stride)
		cr.wide_first = make([]u64, stride)
		cr.wide_last = make([]u64, stride)
		cr.wide_follow = make([]u64, pos_count * stride)
		cr.wide_follow_rev = make([]u64, pos_count * stride)
		for p in eb.nodes[root_exp].first {
			cr.wide_first[p / 64] |= u64(1) << u32(p % 64)
		}
		for p in eb.nodes[root_exp].last {
			cr.wide_last[p / 64] |= u64(1) << u32(p % 64)
		}
		for p in 0 ..< pos_count {
			for q in follow_sets[p] {
				cr.wide_follow[p * stride + int(q / 64)] |= u64(1) << u32(q % 64)
				cr.wide_follow_rev[int(q) * stride + (p / 64)] |= u64(1) << u32(p % 64)
			}
		}
	}

	needs_aux := an.has_empty_cap || an.has_not_contains || an.uses_vpa || an.uses_eq_regs || an.uses_same_scope || check_needs_aux(arena, pat_id) || pos_count > 64 || !cr.fast_mask_ready
	if needs_aux {
		cr.aux_arena = pat_arena_init()
		cr.aux_root = clone_pat_to_aux(arena, pat_id, &cr.aux_arena)
	}

	if cr.has_not_contains {
		forb_pat, found := find_not_contains_forb(arena, pat_id)
		if found {
			forb_est: u32 = 0
			forb_an, ferr := analyze_pat(arena, rule_id, forb_pat, 0, false, limits, scope_cfg, &forb_est)
			if ferr.status != .Ok {
				compiled_rule_destroy(&cr)
				return {}, ferr
			}
			forb_cr, fcerr := compile_single_rule(
				0,
				forb_pat,
				arena,
				forb_an,
				limits,
				scope_cfg,
				total_inst_budget,
				aux_list,
			)
			if fcerr.status != .Ok {
				compiled_rule_destroy(&cr)
				return {}, fcerr
			}
			cr.not_contains_idx = i32(len(aux_list^))
			append(aux_list, forb_cr)
		}
	}

	return cr, Compile_Error{status = .Ok}
}

@(private)
find_not_contains_forb :: proc(arena: ^Pattern_Arena, id: Pat_Id) -> (Pat_Id, bool) {
	n := arena.nodes[id]
	switch n.kind {
	case .Not_Contains:
		return n.child_b, true
	case .Optional, .Repeat, .Capture, .Same_Scope, .Bind:
		return find_not_contains_forb(arena, n.child_a)
	case .Unordered:
		fid, ok := find_not_contains_forb(arena, n.child_a)
		if ok do return fid, true
		return find_not_contains_forb(arena, n.child_b)
	case .Seq, .Alt:
		for i in 0 ..< n.items_len {
			fid, ok := find_not_contains_forb(arena, arena.lists[n.items_off + i])
			if ok do return fid, true
		}
	case .Literal, .Class, .Any, .Boundary, .Gap, .Gap_Without, .Balanced_Skip, .Eq, .Neq:
		return 0, false
	}
	return 0, false
}

@(private)
hash_u32 :: #force_inline proc "contextless" (x: u32) -> u32 {
	h := x ~ (x >> 16)
	h *= 0x85ebca6b
	h ~= h >> 13
	h *= 0xc2b2ae35
	h ~= h >> 16
	return h
}

@(private)
intrinsics_ctz64 :: #force_inline proc "contextless" (x: u64) -> u32 {
	if x == 0 do return 64
	n: u32 = 0
	v := x
	if (v & 0xFFFFFFFF) == 0 { n += 32; v >>= 32 }
	if (v & 0xFFFF) == 0 { n += 16; v >>= 16 }
	if (v & 0xFF) == 0 { n += 8; v >>= 8 }
	if (v & 0xF) == 0 { n += 4; v >>= 4 }
	if (v & 0x3) == 0 { n += 2; v >>= 2 }
	if (v & 0x1) == 0 { n += 1 }
	return n
}

@(private)
compiled_rule_destroy :: proc(cr: ^Compiled_Rule) {
	if len(cr.follow) > 0 do delete(cr.follow)
	if len(cr.follow_rev) > 0 do delete(cr.follow_rev)
	if len(cr.wide_first) > 0 do delete(cr.wide_first)
	if len(cr.wide_last) > 0 do delete(cr.wide_last)
	if len(cr.wide_follow) > 0 do delete(cr.wide_follow)
	if len(cr.wide_follow_rev) > 0 do delete(cr.wide_follow_rev)
	if len(cr.anchor.anchor_wide_words) > 0 do delete(cr.anchor.anchor_wide_words)
	if len(cr.positions) > 0 do delete(cr.positions)
	if len(cr.cap_groups) > 0 do delete(cr.cap_groups)
	if len(cr.aux_arena.nodes) > 0 do pat_arena_destroy(&cr.aux_arena)
}

program_destroy :: proc(prog: ^Program) {
	if prog == nil do return
	for &cr in prog.rules {
		compiled_rule_destroy(&cr)
	}
	if len(prog.rules) > 0 do delete(prog.rules)
	for &nc in prog.aux_rules {
		compiled_rule_destroy(&nc)
	}
	delete(prog.aux_rules)
	delete(prog.lit_table)
	delete(prog.lit_rule_pool)
	for c in 0 ..< CLASS_IDS {
		delete(prog.class_dispatch[c])
	}
	delete(prog.generic_rules)
	prog^ = {}
}

@(private)
build_cap_groups :: proc(positions: []Glushkov_Pos) -> []Cap_Group {
	groups := make([dynamic]Cap_Group)
	outer: for gp, p in positions {
		bit := u64(1) << u32(p)
		for &g in groups {
			if g.insts == gp.cap_inst_ids {
				g.mask |= bit
				continue outer
			}
		}
		append(&groups, Cap_Group{mask = bit, insts = gp.cap_inst_ids})
	}
	shrink(&groups)
	return groups[:]
}
