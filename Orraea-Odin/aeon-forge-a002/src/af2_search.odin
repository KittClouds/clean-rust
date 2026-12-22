package aeon_forge_a002

// ── Zero-Heap Cost/Height Synthesizer (3-Trace Sound Identity + Root-Op Key + Pull-Delay-Up) ──

S_POOL_CAP :: 65536
S_HASH_CAP :: 131072 // power of 2
S_HASH_MSK :: S_HASH_CAP - 1
S_BKT_CAP  :: 52

Search_Node :: struct {
	v0, v1, v2: u32,
	rop:        Op_ID,
	arity:      u8,
	cost:       u16,
	height:     u8,
	p0, p1:     i32,
	atom_idx:   u8,
	next_bkt:   i32,
}

Search_Arena :: struct {
	bank:       [NUM_MACROS]Macro_Template_64,
	pool:       []Search_Node,
	pool_cnt:   int,
	bkt_head:   [S_BKT_CAP]i32,
	bkt_tail:   [S_BKT_CAP]i32,
	// Expanded order list for virtual rank preservation!
	exp_idx:    []i32,
	exp_cnt:    int,
	// Generation-stamped open-addressing hash table keyed by (v0, v1, v2, rop)
	h_v0:       []u32,
	h_v1:       []u32,
	h_v2:       []u32,
	h_rop:      []u8,
	h_cost:     []u16,
	h_stamp:    []u32,
	cur_stamp:  u32,
	// Fresh batch scratch
	batch_idx:  []i32,
}

search_arena_init :: proc(a: ^Search_Arena, alloc := context.allocator) {
	a.bank      = af2_build_macro_bank()
	a.pool      = make([]Search_Node, S_POOL_CAP, alloc)
	a.exp_idx   = make([]i32, S_POOL_CAP, alloc)
	a.batch_idx = make([]i32, S_POOL_CAP, alloc)
	a.h_v0      = make([]u32, S_HASH_CAP, alloc)
	a.h_v1      = make([]u32, S_HASH_CAP, alloc)
	a.h_v2      = make([]u32, S_HASH_CAP, alloc)
	a.h_rop     = make([]u8,  S_HASH_CAP, alloc)
	a.h_cost    = make([]u16, S_HASH_CAP, alloc)
	a.h_stamp   = make([]u32, S_HASH_CAP, alloc)
}

search_arena_destroy :: proc(a: ^Search_Arena, alloc := context.allocator) {
	if len(a.pool) > 0      do delete(a.pool, alloc)
	if len(a.exp_idx) > 0   do delete(a.exp_idx, alloc)
	if len(a.batch_idx) > 0 do delete(a.batch_idx, alloc)
	if len(a.h_v0) > 0      do delete(a.h_v0, alloc)
	if len(a.h_v1) > 0      do delete(a.h_v1, alloc)
	if len(a.h_v2) > 0      do delete(a.h_v2, alloc)
	if len(a.h_rop) > 0     do delete(a.h_rop, alloc)
	if len(a.h_cost) > 0    do delete(a.h_cost, alloc)
	if len(a.h_stamp) > 0   do delete(a.h_stamp, alloc)
	a^ = {}
}

@(private)
s_reset :: #force_inline proc "contextless" (a: ^Search_Arena) {
	a.pool_cnt = 0
	a.exp_cnt  = 0
	for i in 0..<S_BKT_CAP { a.bkt_head[i] = -1; a.bkt_tail[i] = -1 }
	a.cur_stamp += 1
	if a.cur_stamp == 0 {
		for i in 0..<S_HASH_CAP do a.h_stamp[i] = 0
		a.cur_stamp = 1
	}
}

@(private)
s_hash :: #force_inline proc "contextless" (v0, v1, v2: u32, rop: u8) -> int {
	h := af2_mix64((u64(v0) | (u64(v1) << 32)) ~ af2_mix64(u64(v2) | (u64(rop) << 40)))
	return int(h & S_HASH_MSK)
}

@(private)
s_lookup_best :: #force_inline proc "contextless" (a: ^Search_Arena, v0, v1, v2: u32, rop: u8) -> (found: bool, cost: u16) {
	idx := s_hash(v0, v1, v2, rop)
	for {
		if a.h_stamp[idx] != a.cur_stamp do return false, 0
		if a.h_v0[idx] == v0 && a.h_v1[idx] == v1 && a.h_v2[idx] == v2 && a.h_rop[idx] == rop {
			return true, a.h_cost[idx]
		}
		idx = (idx + 1) & S_HASH_MSK
	}
}

@(private)
s_insert_if_better :: #force_inline proc "contextless" (a: ^Search_Arena, v0, v1, v2: u32, rop: u8, c: u16) -> bool {
	idx := s_hash(v0, v1, v2, rop)
	for {
		if a.h_stamp[idx] != a.cur_stamp {
			a.h_stamp[idx] = a.cur_stamp
			a.h_v0[idx] = v0; a.h_v1[idx] = v1; a.h_v2[idx] = v2; a.h_rop[idx] = rop
			a.h_cost[idx] = c
			return true
		}
		if a.h_v0[idx] == v0 && a.h_v1[idx] == v1 && a.h_v2[idx] == v2 && a.h_rop[idx] == rop {
			if c < a.h_cost[idx] {
				a.h_cost[idx] = c
				return true
			}
			return false
		}
		idx = (idx + 1) & S_HASH_MSK
	}
}

@(private)
bkt_push :: #force_inline proc "contextless" (a: ^Search_Arena, c: int, ni: i32) {
	if a.bkt_head[c] < 0 {
		a.bkt_head[c] = ni; a.bkt_tail[c] = ni
	} else {
		a.pool[a.bkt_tail[c]].next_bkt = ni
		a.bkt_tail[c] = ni
	}
}

Search_Cfg :: struct {
	weights:        [NUM_MACROS]u8, // OFF_W (255) checked BEFORE arith!
	w_core:         u16,
	horizon:        int,
	budget:         int,
	height_mode:    bool,
	max_height:     int,
	rank_comm:      bool,
	pull_delay_up:  bool,
	full32_dedup:   bool,
	single_trace:   bool, // true ONLY in DIAG_defective_masked_shift!
	buggy_shift_eq: bool, // true ONLY in DIAG_defective_masked_shift!
	use_edges:      bool,
	edge_deltas:    [10][10]i8, // indexed by Op_ID 0..9 (clamped total op cost >= 1!)
	root_keyed:     bool,
	pop_time_win:   bool, // true for strict minimum-cost dominance proofs!
}

Frozen_AST :: struct {
	nodes: [64]Expr_Node_16,
	count: int,
	root:  int,
}

@(private)
snap_rec :: proc "contextless" (pool: []Search_Node, idx: i32, dst: ^Frozen_AST) -> u16 {
	nd := pool[idx]
	out := Expr_Node_16{op = nd.rop, cost = nd.cost, depth = nd.height}
	if nd.rop == .Atom {
		out.arity = 0; out.arg0 = u16(nd.atom_idx)
	} else if nd.rop == .S1 || nd.rop == .D2 || nd.rop == .D3 {
		out.arity = 1; out.arg0 = snap_rec(pool, nd.p0, dst)
	} else {
		out.arity = 2; out.arg0 = snap_rec(pool, nd.p0, dst); out.arg1 = snap_rec(pool, nd.p1, dst)
	}
	if dst.count >= len(dst.nodes) do return 0
	pos := dst.count
	dst.nodes[pos] = out
	dst.count += 1
	return u16(pos)
}

af2_eval_frozen :: proc "contextless" (ast: ^Frozen_AST, idx: int, env: [ATOM_CNT]u32, bank: []Macro_Template_64, rec: int = 0) -> u32 {
	if rec > 64 || idx < 0 || idx >= ast.count do return 0
	nd := ast.nodes[idx]
	switch nd.op {
	case .Atom: return env[nd.arg0] if int(nd.arg0) < ATOM_CNT else 0
	case .S1:   return af2_eval_frozen(ast, int(nd.arg0), env, bank, rec + 1) << 1
	case .Xor:  return af2_eval_frozen(ast, int(nd.arg0), env, bank, rec + 1) ~ af2_eval_frozen(ast, int(nd.arg1), env, bank, rec + 1)
	case .And:  return af2_eval_frozen(ast, int(nd.arg0), env, bank, rec + 1) & af2_eval_frozen(ast, int(nd.arg1), env, bank, rec + 1)
	case .D2, .L1X, .D3, .Eq, .Nand, .Or:
		a0 := af2_eval_frozen(ast, int(nd.arg0), env, bank, rec + 1)
		a1: u32 = 0
		if nd.arity == 2 do a1 = af2_eval_frozen(ast, int(nd.arg1), env, bank, rec + 1)
		return af2_exec_macro(bank, int(nd.op) - MAC_BASE, a0, a1)
	case .D2_Prim, .Eq_Prim: return 0
	}
	return 0
}

af2_ast_used_mask :: proc "contextless" (ast: ^Frozen_AST) -> (m: u16) {
	for i in 0..<ast.count {
		op := int(ast.nodes[i].op)
		if op >= MAC_BASE && op < MAC_BASE + NUM_MACROS do m |= u16(1) << uint(op - MAC_BASE)
	}
	return m
}

// Structural O(|AST|) match for dormant macro wakeup (nominates a trial, NO automatic credit!).
af2_ast_matches_macro :: proc "contextless" (ast: ^Frozen_AST, mid: int) -> bool {
	target_op := Op_ID(mid + MAC_BASE)
	for i in 0..<ast.count {
		nd := ast.nodes[i]
		#partial switch target_op {
		case .D2:
			if nd.op == .S1 && ast.nodes[nd.arg0].op == .S1 do return true
		case .L1X:
			if nd.op == .Xor && (ast.nodes[nd.arg0].op == .S1 || ast.nodes[nd.arg1].op == .S1) do return true
		case .D3:
			if nd.op == .S1 && ast.nodes[nd.arg0].op == .S1 && ast.nodes[ast.nodes[nd.arg0].arg0].op == .S1 do return true
		case .Eq:
			if nd.op == .Xor {
				a := ast.nodes[nd.arg0]; b := ast.nodes[nd.arg1]
				if (a.op == .Xor && b.op == .Atom && b.arg0 == ATOM_ONES) || (b.op == .Xor && a.op == .Atom && a.arg0 == ATOM_ONES) do return true
			}
		case .Nand:
			if nd.op == .Xor {
				a := ast.nodes[nd.arg0]; b := ast.nodes[nd.arg1]
				if (a.op == .And && b.op == .Atom && b.arg0 == ATOM_ONES) || (b.op == .And && a.op == .Atom && a.arg0 == ATOM_ONES) do return true
			}
		case .Or:
			if nd.op == .Xor {
				a := ast.nodes[nd.arg0]; b := ast.nodes[nd.arg1]
				if (a.op == .Xor && b.op == .And) || (b.op == .Xor && a.op == .And) do return true
			}
		}
	}
	return false
}

Search_Out :: struct {
	ok:       bool,
	vec:      Work_Vec,
	gen_by_m: [NUM_MACROS]u64,
	ins_by_m: [NUM_MACROS]u64,
	ast:      Frozen_AST,
}

@(private)
calc_op_cost :: #force_inline proc "contextless" (cfg: ^Search_Cfg, op, child_op: Op_ID) -> int {
	if cfg.height_mode do return 1
	base := int(cfg.w_core) if (op == .S1 || op == .Xor || op == .And) else int(cfg.weights[int(op) - MAC_BASE])
	if cfg.use_edges && int(op) < 10 && int(child_op) < 10 {
		v := base + int(cfg.edge_deltas[int(op)][int(child_op)])
		return v if v >= 1 else 1
	}
	return base
}

@(private)
is_comm_op :: #force_inline proc "contextless" (op: Op_ID) -> bool {
	return op == .Xor || op == .And || op == .Eq || op == .Nand || op == .Or // NEVER L1X!
}

@(private)
op_ast_count :: #force_inline proc "contextless" (op: Op_ID) -> u64 {
	switch op {
	case .D2, .L1X, .Eq, .Nand: return 2
	case .D3, .Or:              return 3
	case .Atom, .S1, .Xor, .And, .D2_Prim, .Eq_Prim: return 1
	}
	return 1
}

af2_search :: proc "contextless" (a: ^Search_Arena, env: Env3, tgt0, tgt1, tgt2: u32, cfg: ^Search_Cfg) -> (out: Search_Out) {
	if cfg.budget <= 0 do return out
	s_reset(a)
	kmask := ONES if cfg.full32_dedup else VALID_MASK
	h_lim := cfg.max_height if cfg.height_mode else cfg.horizon
	if h_lim >= S_BKT_CAP do h_lim = S_BKT_CAP - 1

	u_ops: [3]Op_ID; u_len := 1; u_ops[0] = .S1
	b_ops: [6]Op_ID; b_len := 2; b_ops[0] = .Xor; b_ops[1] = .And
	for mi in 0..<NUM_MACROS {
		if cfg.weights[mi] == OFF_W do continue
		op := Op_ID(mi + MAC_BASE)
		if a.bank[mi].arity == 1 { u_ops[u_len] = op; u_len += 1 }
		else                     { b_ops[b_len] = op; b_len += 1 }
	}

	try_cand :: #force_inline proc "contextless" (
		a: ^Search_Arena, out: ^Search_Out, cfg: ^Search_Cfg, kmask: u32,
		v0, v1, v2: u32, tgt0, tgt1, tgt2: u32, rop: Op_ID, c: int, h: u8, p0, p1: i32, atom_i: u8,
	) -> int { // 0=cont, 1=win, 2=budget/full
		out.vec.candidate_eval += 1
		out.vec.ast_op += op_ast_count(rop)
		mi := int(rop) - MAC_BASE
		if mi >= 0 && mi < NUM_MACROS do out.gen_by_m[mi] += 1
		win := ((v0 & VALID_MASK) == tgt0) && (cfg.single_trace || (((v1 & VALID_MASK) == tgt1) && ((v2 & VALID_MASK) == tgt2)))
		if win && !cfg.pop_time_win {
			if a.pool_cnt < S_POOL_CAP {
				pos := i32(a.pool_cnt)
				a.pool[pos] = Search_Node{v0 = v0, v1 = v1, v2 = v2, rop = rop, cost = u16(c), height = h, p0 = p0, p1 = p1, atom_idx = atom_i, next_bkt = -1}
				a.pool_cnt += 1
				out.ast.root = int(snap_rec(a.pool[:a.pool_cnt], pos, &out.ast))
			}
			out.ok = true
			return 1
		}
		if int(out.vec.candidate_eval) >= cfg.budget do return 2
		out.vec.lookup += 1
		rk := u8(rop) if cfg.root_keyed else 0
		k1 := (v1 & kmask) if !cfg.single_trace else 0
		k2 := (v2 & kmask) if !cfg.single_trace else 0
		if s_insert_if_better(a, v0 & kmask, k1, k2, rk, u16(c)) {
			if a.pool_cnt >= S_POOL_CAP do return 2
			pos := i32(a.pool_cnt)
			a.pool[pos] = Search_Node{v0 = v0, v1 = v1, v2 = v2, rop = rop, cost = u16(c), height = h, p0 = p0, p1 = p1, atom_idx = atom_i, next_bkt = -1}
			a.pool_cnt += 1
			bkt_push(a, c, pos)
			if mi >= 0 && mi < NUM_MACROS do out.ins_by_m[mi] += 1
		}
		return 0
	}

	// Terminals (cost 0)
	for ai in u8(0)..<ATOM_CNT {
		st := try_cand(a, &out, cfg, kmask, env.w[ai][0], env.w[ai][1], env.w[ai][2], tgt0, tgt1, tgt2, .Atom, 0, 1, -1, -1, ai)
		if st == 1 do return out
		if st == 2 do return out
	}

	for cur_c in 0..=h_lim {
		head := a.bkt_head[cur_c]
		if head < 0 do continue
		b_cnt := 0
		for ni := head; ni >= 0; ni = a.pool[ni].next_bkt {
			nd := &a.pool[ni]
			rk := u8(nd.rop) if cfg.root_keyed else 0
			k1 := (nd.v1 & kmask) if !cfg.single_trace else 0
			k2 := (nd.v2 & kmask) if !cfg.single_trace else 0
			fnd, bc := s_lookup_best(a, nd.v0 & kmask, k1, k2, rk)
			if !fnd || int(bc) != cur_c do continue
			// Pop-time WIN check for exact minimum-cost optimality (closes premature high-cost macro hijack!)
			if cfg.pop_time_win {
				pwin := ((nd.v0 & VALID_MASK) == tgt0) && (cfg.single_trace || (((nd.v1 & VALID_MASK) == tgt1) && ((nd.v2 & VALID_MASK) == tgt2)))
				if pwin {
					out.ast.root = int(snap_rec(a.pool[:a.pool_cnt], ni, &out.ast))
					out.ok = true
					return out
				}
			}
			a.batch_idx[b_cnt] = ni
			b_cnt += 1
		}
		if b_cnt == 0 do continue
		batch_start := a.exp_cnt
		for i in 0..<b_cnt {
			a.exp_idx[a.exp_cnt] = a.batch_idx[i]
			a.exp_cnt += 1
		}

		// Unary ops on newest batch
		for r1 := batch_start; r1 < a.exp_cnt; r1 += 1 {
			p1 := a.exp_idx[r1]
			n1 := a.pool[p1]
			if cfg.height_mode && int(n1.height) >= cfg.max_height do continue
			for ui in 0..<u_len {
				uo := u_ops[ui]
				nc := cur_c + calc_op_cost(cfg, uo, n1.rop)
				if nc > h_lim do continue
				nv0, nv1, nv2: u32
				if uo == .S1 {
					nv0 = n1.v0 << 1; nv1 = n1.v1 << 1; nv2 = n1.v2 << 1
				} else {
					mi := int(uo) - MAC_BASE
					nv0 = af2_exec_macro(a.bank[:], mi, n1.v0, 0)
					nv1 = af2_exec_macro(a.bank[:], mi, n1.v1, 0)
					nv2 = af2_exec_macro(a.bank[:], mi, n1.v2, 0)
				}
				st := try_cand(a, &out, cfg, kmask, nv0, nv1, nv2, tgt0, tgt1, tgt2, uo, nc, n1.height + 1, p1, -1, 0)
				if st == 1 || st == 2 do return out
			}
		}

		// Binary ops: newest_batch x expanded_up_to_now (rank-preserving!)
		prev_hi := a.exp_cnt
		for r1 := batch_start; r1 < prev_hi; r1 += 1 {
			p1 := a.exp_idx[r1]
			n1 := a.pool[p1]
			if cfg.height_mode && int(n1.height) >= cfg.max_height do continue
			for r2 := 0; r2 < prev_hi; r2 += 1 {
				p2 := a.exp_idx[r2]
				n2 := a.pool[p2]
				for bi in 0..<b_len {
					bo := b_ops[bi]
					if cfg.rank_comm && is_comm_op(bo) && r2 >= batch_start && r2 < r1 {
						out.vec.skipped_pair += 1
						continue
					}
					if cfg.pull_delay_up && !cfg.use_edges && n1.rop == .S1 && n2.rop == .S1 && (bo == .Xor || bo == .And || bo == .Or) {
						out.vec.skipped_pair += 1
						continue
					}
					if cfg.buggy_shift_eq && n1.rop == .S1 && n2.rop == .S1 && (bo == .Eq || bo == .Nand) {
						out.vec.skipped_pair += 1
						continue
					}
					nc := (int(max(n1.height, n2.height)) + 1) if cfg.height_mode else (int(n1.cost) + int(n2.cost) + calc_op_cost(cfg, bo, n1.rop))
					if nc > h_lim do continue
					nv0, nv1, nv2: u32
					if bo == .Xor {
						nv0 = n1.v0 ~ n2.v0; nv1 = n1.v1 ~ n2.v1; nv2 = n1.v2 ~ n2.v2
					} else if bo == .And {
						nv0 = n1.v0 & n2.v0; nv1 = n1.v1 & n2.v1; nv2 = n1.v2 & n2.v2
					} else {
						mi := int(bo) - MAC_BASE
						nv0 = af2_exec_macro(a.bank[:], mi, n1.v0, n2.v0)
						nv1 = af2_exec_macro(a.bank[:], mi, n1.v1, n2.v1)
						nv2 = af2_exec_macro(a.bank[:], mi, n1.v2, n2.v2)
					}
					nh := max(n1.height, n2.height) + 1
					st := try_cand(a, &out, cfg, kmask, nv0, nv1, nv2, tgt0, tgt1, tgt2, bo, nc, nh, p1, p2, 0)
					if st == 1 || st == 2 do return out
				}
			}
		}
	}
	return out
}
