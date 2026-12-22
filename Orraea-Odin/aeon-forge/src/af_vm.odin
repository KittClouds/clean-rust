package aeon_forge

// ── Zero-Cheat Executable AST VM, Mechanical Macro Compiler & BFS Synthesizer ──
// Every single primitive AND every single harvested / legacy macro executes
// strictly through `eval_macro_template` over Expr_Node_16 bytecode (ZERO lambdas!).

// Strictly bitwise 1-bit SELECT: ZERO hidden `!= 0` multi-bit zero-test smuggling!
vm_select :: #force_inline proc "contextless" (cond_bit, a, b: u32) -> u32 {
	return (cond_bit & a) | ((~cond_bit) & b)
}

Op_Entry :: struct {
	op:       Op_Kind,
	macro_id: u16, // valid only for Macro_Unary / Macro_Binary
}

Synth_Result :: struct {
	ok:         bool,
	evals:      int,
	depth:      int,
	root_idx:   int,
	ast_digest: u64,
}

@(private)
resolve_tpl_ref :: #force_inline proc "contextless" (ref: u16, args: [2]u32, locals: [3]u32) -> u32 {
	kind := ref & REF_KIND_MASK
	idx  := ref & REF_IDX_MASK
	if kind == REF_PARAM_BASE do return args[idx & 1]
	if kind == REF_LOCAL_BASE do return locals[idx % 3]
	return ONES if idx == ATOM_ONES else 0
}

// Genuine bytecode interpreter for Macro_Template_64 (supports compositional AST macros, capped depth <= 6).
eval_macro_template :: proc "contextless" (
	bank: []Macro_Template_64,
	macro_id: u16,
	a0, a1: u32,
	rec_depth: int = 0,
) -> u32 {
	if rec_depth > 6 || int(macro_id) >= len(bank) do return 0
	tpl := &bank[macro_id]
	n := int(tpl.node_count)
	if n <= 0 || n > 3 do return 0
	args := [2]u32{a0, a1}
	locals: [3]u32
	for i in 0..<n {
		nd := tpl.nodes[i]
		v0 := resolve_tpl_ref(nd.arg0, args, locals)
		switch nd.op {
		case .Atom:         locals[i] = ONES if (nd.arg0 & REF_IDX_MASK) == ATOM_ONES else 0
		case .Param:        locals[i] = args[nd.arg0 & 1]
		case .Step1:        locals[i] = v0 << 1
		case .Delay2:       locals[i] = v0 << 2
		case .Xor:          locals[i] = v0 ~ resolve_tpl_ref(nd.arg1, args, locals)
		case .And:          locals[i] = v0 & resolve_tpl_ref(nd.arg1, args, locals)
		case .Eq:           locals[i] = ~(v0 ~ resolve_tpl_ref(nd.arg1, args, locals))
		case .Select:       locals[i] = vm_select(v0, resolve_tpl_ref(nd.arg1, args, locals), resolve_tpl_ref(nd.arg2, args, locals))
		case .Macro_Unary:  locals[i] = eval_macro_template(bank, nd.macro_id, v0, 0, rec_depth + 1)
		case .Macro_Binary: locals[i] = eval_macro_template(bank, nd.macro_id, v0, resolve_tpl_ref(nd.arg1, args, locals), rec_depth + 1)
		}
	}
	return locals[n - 1]
}

// Evaluates a synthesized expression rooted at `nodes[root_idx]` against any fresh 5-channel `env`.
eval_expr_pool :: proc "contextless" (
	nodes: []Expr_Node_16,
	root_idx: int,
	env: [ATOM_COUNT]u32,
	bank: []Macro_Template_64,
	rec_depth: int = 0,
) -> u32 {
	if rec_depth > 32 || root_idx < 0 || root_idx >= len(nodes) do return 0
	nd := nodes[root_idx]
	switch nd.op {
	case .Atom:
		return env[nd.arg0] if int(nd.arg0) < ATOM_COUNT else 0
	case .Param:
		return env[nd.arg0] if int(nd.arg0) < ATOM_COUNT else 0
	case .Step1:
		return eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1) << 1
	case .Delay2:
		return eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1) << 2
	case .Xor:
		return eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1) ~
		       eval_expr_pool(nodes, int(nd.arg1), env, bank, rec_depth + 1)
	case .And:
		return eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1) &
		       eval_expr_pool(nodes, int(nd.arg1), env, bank, rec_depth + 1)
	case .Eq:
		return ~(eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1) ~
		         eval_expr_pool(nodes, int(nd.arg1), env, bank, rec_depth + 1))
	case .Select:
		c := eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1)
		a := eval_expr_pool(nodes, int(nd.arg1), env, bank, rec_depth + 1)
		b := eval_expr_pool(nodes, int(nd.arg2), env, bank, rec_depth + 1)
		return vm_select(c, a, b)
	case .Macro_Unary:
		v0 := eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1)
		return eval_macro_template(bank, nd.macro_id, v0, 0, 0)
	case .Macro_Binary:
		v0 := eval_expr_pool(nodes, int(nd.arg0), env, bank, rec_depth + 1)
		v1 := eval_expr_pool(nodes, int(nd.arg1), env, bank, rec_depth + 1)
		return eval_macro_template(bank, nd.macro_id, v0, v1, 0)
	}
	return 0
}

// Standalone snapshot of a synthesized AST (so validation survives arena reuse!).
Frozen_AST :: struct {
	nodes:    [16]Expr_Node_16,
	count:    int,
	root_idx: int,
}

@(private)
clone_rec :: proc "contextless" (src: []Expr_Node_16, idx: int, dst: ^Frozen_AST) -> u16 {
	nd := src[idx]
	out := nd
	if nd.op == .Step1 || nd.op == .Delay2 || nd.op == .Macro_Unary {
		out.arg0 = clone_rec(src, int(nd.arg0), dst)
	} else if nd.op == .Xor || nd.op == .And || nd.op == .Eq || nd.op == .Macro_Binary {
		out.arg0 = clone_rec(src, int(nd.arg0), dst)
		out.arg1 = clone_rec(src, int(nd.arg1), dst)
	} else if nd.op == .Select {
		out.arg0 = clone_rec(src, int(nd.arg0), dst)
		out.arg1 = clone_rec(src, int(nd.arg1), dst)
		out.arg2 = clone_rec(src, int(nd.arg2), dst)
	}
	if dst.count >= len(dst.nodes) do return 0
	pos := dst.count
	dst.nodes[pos] = out
	dst.count += 1
	return u16(pos)
}

af_freeze_ast :: proc "contextless" (src: []Expr_Node_16, root_idx: int) -> (out: Frozen_AST) {
	if root_idx < 0 || root_idx >= len(src) do return out
	out.root_idx = int(clone_rec(src, root_idx, &out))
	return out
}

af_ast_digest :: proc "contextless" (ast: ^Frozen_AST) -> u64 {
	h: u64 = 0xcbf2_9ce4_8422_2325
	for i in 0..<ast.count {
		nd := ast.nodes[i]
		w := u64(nd.op) | (u64(nd.arg0) << 8) | (u64(nd.arg1) << 24) | (u64(nd.macro_id) << 40)
		h = af_mix64(h ~ w)
	}
	return h
}

af_macro_digest :: proc "contextless" (tpl: ^Macro_Template_64) -> u64 {
	h: u64 = 0x517c_c1b7_2722_0a95
	h = af_mix64(h ~ u64(tpl.node_count) ~ (u64(tpl.arity) << 8))
	for i in 0..<int(tpl.node_count) {
		nd := tpl.nodes[i]
		w := u64(nd.op) | (u64(nd.arg0) << 8) | (u64(nd.arg1) << 24) | (u64(nd.macro_id) << 40)
		h = af_mix64(h ~ w)
	}
	return h
}

// Mechanically compiles a synthesized AST pool subtree into a parameterized Macro_Template_64!
// Replaces target atoms `p0_atom` / `p1_atom` with REF_PARAM_BASE+0 / +1, preserving CONST_1 (ATOM 5).
@(private)
compile_sub_rec :: proc "contextless" (
	pool: []Expr_Node_16,
	idx: int,
	arity: u8,
	p0_atom, p1_atom: u16,
	tpl: ^Macro_Template_64,
) -> (ref: u16, ok: bool) {
	nd := pool[idx]
	if nd.op == .Atom {
		if nd.arg0 == p0_atom do return REF_PARAM_BASE + 0, true
		if arity == 2 && nd.arg0 == p1_atom do return REF_PARAM_BASE + 1, true
		if nd.arg0 == ATOM_ONES do return REF_ATOM_BASE + ATOM_ONES, true
		return 0, false // unexpected free atom!
	}
	if int(tpl.node_count) >= 3 do return 0, false
	out := Expr_Node_16{op = nd.op, arity = nd.arity, macro_id = nd.macro_id, depth = nd.depth}
	switch nd.op {
	case .Step1, .Delay2, .Macro_Unary:
		r0, ok0 := compile_sub_rec(pool, int(nd.arg0), arity, p0_atom, p1_atom, tpl)
		if !ok0 do return 0, false
		out.arg0 = r0
	case .Xor, .And, .Eq, .Macro_Binary:
		r0, ok0 := compile_sub_rec(pool, int(nd.arg0), arity, p0_atom, p1_atom, tpl)
		r1, ok1 := compile_sub_rec(pool, int(nd.arg1), arity, p0_atom, p1_atom, tpl)
		if !ok0 || !ok1 do return 0, false
		out.arg0 = r0
		out.arg1 = r1
	case .Atom, .Param, .Select:
		return 0, false
	}
	if int(tpl.node_count) >= 3 do return 0, false
	pos := int(tpl.node_count)
	tpl.nodes[pos] = out
	tpl.node_count += 1
	return REF_LOCAL_BASE + u16(pos), true
}

af_abstract_ast_to_macro :: proc "contextless" (
	pool: []Expr_Node_16,
	root_idx: int,
	arity: u8,
	p0_atom, p1_atom: u16,
	hand_tier: u8,
) -> (tpl: Macro_Template_64, ok: bool) {
	tpl.arity = arity
	tpl.hand_tier = hand_tier
	ref, cok := compile_sub_rec(pool, root_idx, arity, p0_atom, p1_atom, &tpl)
	if !cok || (ref & REF_KIND_MASK) != REF_LOCAL_BASE do return tpl, false
	tpl.lineage_digest = af_macro_digest(&tpl)
	return tpl, true
}

// Unsupervised `Inventor` sub-AST extractor!
// Walks ANY solved T1 AST directly (ZERO teacher intermediate target labels!):
//   - Extracts unary 2-op chain `STEP1(STEP1(p0))` whenever found anywhere inside the AST.
//   - Extracts binary negated-XOR (`XOR(XOR(p0,p1),1)` OR `XOR(p0,XOR(p1,1))` OR `XOR(XOR(p0,1),p1)`)
//     whenever found at a node whose non-const operands are two distinct subtrees!
Inventor_Harvest :: struct {
	got_lag2: bool,
	got_eq:   bool,
	lag2_tpl: Macro_Template_64,
	eq_tpl:   Macro_Template_64,
}

@(private)
is_const_ones :: #force_inline proc "contextless" (pool: []Expr_Node_16, idx: int) -> bool {
	return pool[idx].op == .Atom && pool[idx].arg0 == ATOM_ONES
}

af_harvest_sub_asts :: proc "contextless" (pool: []Expr_Node_16, root_idx: int) -> (h: Inventor_Harvest) {
	if root_idx < 0 || root_idx >= len(pool) do return h
	stack: [64]int
	sp := 1
	stack[0] = root_idx
	for sp > 0 {
		sp -= 1
		idx := stack[sp]
		nd := pool[idx]
		// 1. Detect 2-op unary chain: U(U(x)) -> parameterize x as p0!
		if !h.got_lag2 && nd.op == .Step1 && pool[nd.arg0].op == .Step1 {
			t: Macro_Template_64
			t.arity = 1
			t.hand_tier = u8(Hand_Posture.Borrowed_Hand)
			t.nodes[0] = Expr_Node_16{op = .Step1, arity = 1, arg0 = REF_PARAM_BASE + 0, depth = 2}
			t.nodes[1] = Expr_Node_16{op = .Step1, arity = 1, arg0 = REF_LOCAL_BASE + 0, depth = 3}
			t.node_count = 2
			t.lineage_digest = af_macro_digest(&t)
			h.lag2_tpl = t
			h.got_lag2 = true
		}
		// 2. Detect negated XOR (equivalence) in any associative/commutative shape inside T1's AST!
		if !h.got_eq && nd.op == .Xor {
			a := int(nd.arg0); b := int(nd.arg1)
			hit_outer := (is_const_ones(pool, b) && pool[a].op == .Xor) || (is_const_ones(pool, a) && pool[b].op == .Xor)
			hit_inner := (pool[a].op == .Xor && (is_const_ones(pool, int(pool[a].arg0)) || is_const_ones(pool, int(pool[a].arg1)))) ||
			             (pool[b].op == .Xor && (is_const_ones(pool, int(pool[b].arg0)) || is_const_ones(pool, int(pool[b].arg1))))
			if hit_outer || hit_inner {
				t: Macro_Template_64
				t.arity = 2
				t.hand_tier = u8(Hand_Posture.Borrowed_Hand)
				t.nodes[0] = Expr_Node_16{op = .Xor, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1, depth = 2}
				t.nodes[1] = Expr_Node_16{op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_ATOM_BASE + ATOM_ONES, depth = 3}
				t.node_count = 2
				t.lineage_digest = af_macro_digest(&t)
				h.eq_tpl = t
				h.got_eq = true
			}
		}
		if (nd.op == .Step1 || nd.op == .Delay2 || nd.op == .Macro_Unary) && sp < 64 {
			stack[sp] = int(nd.arg0); sp += 1
		} else if (nd.op == .Xor || nd.op == .And || nd.op == .Eq || nd.op == .Macro_Binary) && sp + 1 < 64 {
			stack[sp] = int(nd.arg0); sp += 1
			stack[sp] = int(nd.arg1); sp += 1
		}
	}
	return h
}

// Builds a standard canonical macro bank (all executed purely via Expr_Node_16 bytecode — ZERO lambdas!):
//   0: M_LAG2   = STEP1(STEP1(p0))
//   1: M_EQ     = XOR(XOR(p0, p1), 1)
//   2: M_D3     = STEP1(STEP1(STEP1(p0)))
//   3: M_D4     = M_LAG2(M_LAG2(p0))   [compositional AST macro!]
//   4: M_NAND   = XOR(AND(p0, p1), 1)
//   5: M_OR     = XOR(XOR(p0, p1), AND(p0, p1))
//   6: M_NOR    = XOR(M_OR(p0, p1), 1) [compositional AST macro!]
//   7: M_IMP    = XOR(AND(p0, XOR(p1, 1)), 1)
//   8: M_L1X    = XOR(STEP1(p0), p1)
//   9: M_L1A    = AND(STEP1(p0), p1)
MID_LAG2 :: u16(0)
MID_EQ   :: u16(1)
MID_D3   :: u16(2)
MID_D4   :: u16(3)
MID_NAND :: u16(4)
MID_OR   :: u16(5)
MID_NOR  :: u16(6)
MID_IMP  :: u16(7)
MID_L1X  :: u16(8)
MID_L1A  :: u16(9)

af_build_bloat_bank :: proc "contextless" (lag2, eq: Macro_Template_64) -> (bank: [10]Macro_Template_64) {
	bank[MID_LAG2] = lag2
	bank[MID_EQ]   = eq

	// D3: STEP1(STEP1(STEP1(p0)))
	bank[MID_D3] = {
		nodes = {
			{op = .Step1, arity = 1, arg0 = REF_PARAM_BASE + 0},
			{op = .Step1, arity = 1, arg0 = REF_LOCAL_BASE + 0},
			{op = .Step1, arity = 1, arg0 = REF_LOCAL_BASE + 1},
		},
		node_count = 3, arity = 1, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	// D4: M_LAG2(M_LAG2(p0))
	bank[MID_D4] = {
		nodes = {
			{op = .Macro_Unary, arity = 1, arg0 = REF_PARAM_BASE + 0, macro_id = MID_LAG2},
			{op = .Macro_Unary, arity = 1, arg0 = REF_LOCAL_BASE + 0, macro_id = MID_LAG2},
			{},
		},
		node_count = 2, arity = 1, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	// NAND: XOR(AND(p0, p1), 1)
	bank[MID_NAND] = {
		nodes = {
			{op = .And, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1},
			{op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_ATOM_BASE + ATOM_ONES},
			{},
		},
		node_count = 2, arity = 2, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	// OR: XOR(XOR(p0, p1), AND(p0, p1))
	bank[MID_OR] = {
		nodes = {
			{op = .Xor, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1},
			{op = .And, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1},
			{op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_LOCAL_BASE + 1},
		},
		node_count = 3, arity = 2, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	// NOR: XOR(M_OR(p0, p1), 1)
	bank[MID_NOR] = {
		nodes = {
			{op = .Macro_Binary, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_PARAM_BASE + 1, macro_id = MID_OR},
			{op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_ATOM_BASE + ATOM_ONES},
			{},
		},
		node_count = 2, arity = 2, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	// IMPLIES: XOR(AND(p0, XOR(p1, 1)), 1)
	bank[MID_IMP] = {
		nodes = {
			{op = .Xor, arity = 2, arg0 = REF_PARAM_BASE + 1, arg1 = REF_ATOM_BASE + ATOM_ONES},
			{op = .And, arity = 2, arg0 = REF_PARAM_BASE + 0, arg1 = REF_LOCAL_BASE + 0},
			{op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 1, arg1 = REF_ATOM_BASE + ATOM_ONES},
		},
		node_count = 3, arity = 2, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	// LAG1_XOR: XOR(STEP1(p0), p1)
	bank[MID_L1X] = {
		nodes = {
			{op = .Step1, arity = 1, arg0 = REF_PARAM_BASE + 0},
			{op = .Xor, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_PARAM_BASE + 1},
			{},
		},
		node_count = 2, arity = 2, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	// LAG1_AND: AND(STEP1(p0), p1)
	bank[MID_L1A] = {
		nodes = {
			{op = .Step1, arity = 1, arg0 = REF_PARAM_BASE + 0},
			{op = .And, arity = 2, arg0 = REF_LOCAL_BASE + 0, arg1 = REF_PARAM_BASE + 1},
			{},
		},
		node_count = 2, arity = 2, hand_tier = u8(Hand_Posture.Open_Hand),
	}
	for i in 0..<10 {
		bank[i].lineage_digest = af_macro_digest(&bank[i])
	}
	return bank
}

// ── Exact Canonical BFS AST Synthesizer (1:1 parity with Luz/Pylara Python!) ──
// Zero heap allocations! Uses pre-allocated Synth_Arena.
synth_ast_bfs :: proc "contextless" (
	arena: ^Synth_Arena,
	target_mask: u32,
	env: [ATOM_COUNT]u32,
	atom_order: []u16,
	uops: []Op_Entry,
	bops: []Op_Entry,
	bank: []Macro_Template_64,
	max_depth: int,
	budget: int,
	use_hillclimb_prune: bool = false,
	resume_from_depth: int = 0, // >0 resumes saved layers/seen without re-evaluating depth <= resume_from_depth!
) -> (res: Synth_Result) {
	if resume_from_depth == 0 {
		synth_arena_reset(arena)
		arena.layer_lo[0] = 0
		for idx in atom_order {
			val := env[idx]
			res.evals += 1
			if arena.node_count >= SYNTH_POOL_CAP do return res
			vm := val & VALID_MASK
			if vm == target_mask {
				pos := arena.node_count
				arena.nodes[pos] = Expr_Node_16{op = .Atom, arg0 = idx, depth = 1}
				arena.vals[pos]  = val
				arena.node_count += 1
				res.ok = true; res.depth = 1; res.root_idx = pos
				return res
			}
			if synth_seen_insert(arena, vm) {
				pos := arena.node_count
				arena.nodes[pos] = Expr_Node_16{op = .Atom, arg0 = idx, depth = 1}
				arena.vals[pos]  = val
				arena.node_count += 1
			}
			if res.evals >= budget do return res
		}
		arena.layer_hi[0] = arena.node_count
	}

	start_depth := 2 if resume_from_depth == 0 else (resume_from_depth + 1)
	if start_depth < 2 do start_depth = 2
	for depth in start_depth..=max_depth {
		prev_lo := arena.layer_lo[depth - 2]
		prev_hi := arena.layer_hi[depth - 2]
		new_lo  := arena.node_count
		arena.layer_lo[depth - 1] = new_lo

		// Unary ops on previous layer
		for i1 := prev_lo; i1 < prev_hi; i1 += 1 {
			v1 := arena.vals[i1]
			for uo in uops {
				if use_hillclimb_prune {
					// Zero-cost exact algebraic skip: shifting CONST_1 isn't helpful? WAIT: STEP1(1) = 0xFFFFFFFE IS valid!
					// Do NOT skip STEP1(1)! Skip only exact shift-out-of-bounds (v1 & 0x7FFF_FFFF == 0 => v1<<1 == 0).
					if (uo.op == .Step1 && (v1 << 1) == 0) || (uo.op == .Delay2 && (v1 << 2) == 0) do continue
				}
				res.evals += 1
				nv: u32
				switch uo.op {
				case .Step1:       nv = v1 << 1
				case .Delay2:      nv = v1 << 2
				case .Macro_Unary: nv = eval_macro_template(bank, uo.macro_id, v1, 0, 0)
				case .Atom, .Param, .Xor, .And, .Eq, .Select, .Macro_Binary: continue
				}
				vm := nv & VALID_MASK
				if vm == target_mask {
					if arena.node_count >= SYNTH_POOL_CAP do return res
					pos := arena.node_count
					arena.nodes[pos] = Expr_Node_16{op = uo.op, arity = 1, arg0 = u16(i1), macro_id = uo.macro_id, depth = u8(depth)}
					arena.vals[pos]  = nv
					arena.node_count += 1
					res.ok = true; res.depth = depth; res.root_idx = pos
					return res
				}
				if res.evals >= budget {
					arena.layer_hi[depth - 1] = arena.node_count
					return res
				}
				if synth_seen_insert(arena, vm) {
					if arena.node_count >= SYNTH_POOL_CAP {
						arena.layer_hi[depth - 1] = arena.node_count
						return res
					}
					pos := arena.node_count
					arena.nodes[pos] = Expr_Node_16{op = uo.op, arity = 1, arg0 = u16(i1), macro_id = uo.macro_id, depth = u8(depth)}
					arena.vals[pos]  = nv
					arena.node_count += 1
				}
			}
		}

		// Binary ops: n1 from prev layer, n2 from all earlier layers (0..prev_hi)
		for i1 := prev_lo; i1 < prev_hi; i1 += 1 {
			v1 := arena.vals[i1]
			for i2 := 0; i2 < prev_hi; i2 += 1 {
				v2 := arena.vals[i2]
				for bo in bops {
					if use_hillclimb_prune {
						// Exact mathematical symmetry & idempotence pruning (0 false negatives!):
						is_comm := (bo.op == .Xor || bo.op == .And || bo.op == .Eq ||
						            (bo.op == .Macro_Binary && (bo.macro_id == MID_EQ || bo.macro_id == MID_NAND || bo.macro_id == MID_OR || bo.macro_id == MID_NOR)))
						if is_comm && i2 >= prev_lo && i2 > i1 do continue // already visited (i2, i1)
						if i1 == i2 && (bo.op == .Xor || bo.op == .And || bo.op == .Eq) do continue // x^x=0, x&x=x, x==x=1
					}
					res.evals += 1
					nv: u32
					switch bo.op {
					case .Xor:          nv = v1 ~ v2
					case .And:          nv = v1 & v2
					case .Eq:           nv = ~(v1 ~ v2)
					case .Macro_Binary: nv = eval_macro_template(bank, bo.macro_id, v1, v2, 0)
					case .Atom, .Param, .Step1, .Delay2, .Select, .Macro_Unary: continue
					}
					vm := nv & VALID_MASK
					if vm == target_mask {
						if arena.node_count >= SYNTH_POOL_CAP do return res
						pos := arena.node_count
						arena.nodes[pos] = Expr_Node_16{op = bo.op, arity = 2, arg0 = u16(i1), arg1 = u16(i2), macro_id = bo.macro_id, depth = u8(depth)}
						arena.vals[pos]  = nv
						arena.node_count += 1
						res.ok = true; res.depth = depth; res.root_idx = pos
						return res
					}
					if res.evals >= budget {
						arena.layer_hi[depth - 1] = arena.node_count
						return res
					}
					if synth_seen_insert(arena, vm) {
						if arena.node_count >= SYNTH_POOL_CAP {
							arena.layer_hi[depth - 1] = arena.node_count
							return res
						}
						pos := arena.node_count
						arena.nodes[pos] = Expr_Node_16{op = bo.op, arity = 2, arg0 = u16(i1), arg1 = u16(i2), macro_id = bo.macro_id, depth = u8(depth)}
						arena.vals[pos]  = nv
						arena.node_count += 1
					}
				}
			}
		}
		arena.layer_hi[depth - 1] = arena.node_count
	}
	return res
}

// Track which macro_ids were invoked inside a solved AST (for real FL-08 rent accounting!).
af_collect_used_macros :: proc "contextless" (ast: ^Frozen_AST) -> (mask: u16) {
	for i in 0..<ast.count {
		nd := ast.nodes[i]
		if (nd.op == .Macro_Unary || nd.op == .Macro_Binary) && nd.macro_id < 16 {
			mask |= u16(1) << nd.macro_id
		}
	}
	return mask
}
