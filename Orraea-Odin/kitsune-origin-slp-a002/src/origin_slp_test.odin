package kitsune_origin_slp_a002

import "core:testing"
import "core:time"
import kitsune "kitsune_a002:."

Test_Rng :: struct { s: u64 }
trng :: proc(r: ^Test_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

// Helper: append string to a literal pool and create a Literal Out_Op
make_lit_op :: proc(pool: ^[dynamic]rune, s: string, rule_id: u16 = 0) -> Out_Op {
	off := u32(len(pool^))
	cnt := u16(0)
	for r in s {
		append(pool, r)
		cnt += 1
	}
	return Out_Op{kind = .Literal, lit_off = off, lit_len = cnt, rule_id = rule_id}
}

make_seq_op :: proc(pool: ^[dynamic]rune, prefix: string, delta: i32 = 0, rule_id: u16 = 0) -> Out_Op {
	off := u32(len(pool^))
	cnt := u16(0)
	for r in prefix {
		append(pool, r)
		cnt += 1
	}
	return Out_Op{kind = .Seq_Pair, lit_off = off, lit_len = cnt, delta = delta, rule_id = rule_id}
}

// Helper to build Gate D2's 4-stage composed Kitsune Lazy_sFT pipeline.
// Drops digits [0-9] (producing multi-byte empty spans!), uppercases [a-z], replaces '_' -> '-' -> '+', ROT13 letters.
build_four_stage_pipeline :: proc(u: ^kitsune.Universe) -> kitsune.Expr_Id {
	t1_lower := kitsune.expr_atom(u, kitsune.pred_range('a', 'z'), kitsune.Output_Fn{kind = .Offset, delta = -32})
	t1_other := kitsune.expr_atom(u, kitsune.pred_from_ranges([]kitsune.Char_Range{{'0', '9'}, {'A', 'Z'}, {'_', '_'}, {' ', ' '}}), kitsune.Output_Fn{kind = .Echo})
	t1 := kitsune.expr_star(u, kitsune.expr_union(u, t1_lower, t1_other))

	t2_dig := kitsune.expr_atom(u, kitsune.pred_range('0', '9'), kitsune.Output_Fn{kind = .Drop})
	t2_keep := kitsune.expr_atom(u, kitsune.pred_from_ranges([]kitsune.Char_Range{{'A', 'Z'}, {'_', '_'}, {' ', ' '}}), kitsune.Output_Fn{kind = .Echo})
	t2 := kitsune.expr_star(u, kitsune.expr_union(u, t2_dig, t2_keep))

	t3_und := kitsune.expr_atom(u, kitsune.pred_single('_'), kitsune.intern_const_out(u, []rune{'-'}))
	t3_am  := kitsune.expr_atom(u, kitsune.pred_range('A', 'M'), kitsune.Output_Fn{kind = .Offset, delta = 13})
	t3_nz  := kitsune.expr_atom(u, kitsune.pred_range('N', 'Z'), kitsune.Output_Fn{kind = .Offset, delta = -13})
	t3_sp  := kitsune.expr_atom(u, kitsune.pred_single(' '), kitsune.Output_Fn{kind = .Echo})
	t3 := kitsune.expr_star(u, kitsune.expr_union(u, t3_und, t3_am, t3_nz, t3_sp))

	t4_dash := kitsune.expr_atom(u, kitsune.pred_single('-'), kitsune.intern_const_out(u, []rune{'+'}))
	t4_rest := kitsune.expr_atom(u, kitsune.pred_from_ranges([]kitsune.Char_Range{{'A', 'Z'}, {' ', ' '}}), kitsune.Output_Fn{kind = .Echo})
	t4 := kitsune.expr_star(u, kitsune.expr_union(u, t4_dash, t4_rest))

	return kitsune.expr_compose(u, kitsune.expr_compose(u, t1, t2), kitsune.expr_compose(u, t3, t4))
}

// Reference flat ground-truth origin stepper for `Lazy_sFT` (walks rune-by-rune tracking origin_pos).
flat_origin_transduce :: proc(
	u:     ^kitsune.Universe,
	g:     ^kitsune.Lazy_sFT,
	input: []rune,
) -> (atoms: []Origin_Atom, ok: bool) {
	out := make([dynamic]Origin_Atom, 0, len(input))
	st := u32(0)
	M := g.num_minterms
	for r, idx in input {
		pos := u32(idx)
		mt := kitsune.lazy_find_minterm(g, r)
		if mt < 0 { delete(out); return nil, false }
		tr := &g.delta[int(st) * M + mt]
		if tr.next_state == kitsune.LAZY_UNCOMPUTED {
			tr = kitsune.lazy_fill_transition(u, g, st, mt)
		}
		if tr.next_state == kitsune.LAZY_DEAD { delete(out); return nil, false }
		switch tr.out_kind {
		case .Drop:
		case .Echo:
			append(&out, Origin_Atom{ch = r, origin_pos = pos})
		case .Offset:
			append(&out, Origin_Atom{ch = rune(i32(r) + tr.delta), origin_pos = pos})
		case .Constant:
			cs := int(tr.const_start)
			for ch in g.const_pool[cs : cs + int(tr.const_len)] {
				append(&out, Origin_Atom{ch = ch, origin_pos = pos})
			}
		case .Template:
			ts := int(tr.const_start)
			for p in g.tmpl_pool[ts : ts + int(tr.const_len)] {
				append(&out, Origin_Atom{ch = rune(i32(r) + p.value) if p.rel else rune(p.value), origin_pos = pos})
			}
		}
		st = tr.next_state
	}
	if !g.state_final[int(st)] { delete(out); return nil, false }
	fl := int(g.state_final_len[int(st)])
	if fl > 0 {
		fs := int(g.state_final_start[int(st)])
		for ch in g.const_pool[fs : fs + fl] {
			append(&out, Origin_Atom{ch = ch, origin_pos = ORIGIN_EOF})
		}
	}
	return out[:], true
}

// ---- Gate D1: #7 Origin-Tagged NFT Correctness & Decidability ----

@(test)
test_gate_d1_same_string_different_origin :: proc(t: ^testing.T) {
	// T1: "ab" -> ("x"@0, "y"@1)
	// T2: "ab" -> (""@0, "xy"@1)
	// Both have identical classical relation {("ab", "xy")}, but different origin semantics!
	p1 := make([dynamic]rune)
	op1_x := make_lit_op(&p1, "x", 1)
	op1_y := make_lit_op(&p1, "y", 2)
	t1 := Origin_NFT{
		num_states   = 3,
		start_states = []u32{0},
		accept_mask  = []bool{false, false, true},
		edges        = []Origin_Edge{
			{from_state = 0, to_state = 1, pred = kitsune.pred_single('a'), out_op_id = 0},
			{from_state = 1, to_state = 2, pred = kitsune.pred_single('b'), out_op_id = 1},
		},
		out_ops  = []Out_Op{op1_x, op1_y},
		lit_pool = p1[:],
	}
	defer {
		for &e in t1.edges { kitsune.pred_destroy(&e.pred) }
		delete(p1)
	}

	p2 := make([dynamic]rune)
	op2_empty := Out_Op{kind = .Empty, rule_id = 3}
	op2_xy := make_lit_op(&p2, "xy", 4)
	t2 := Origin_NFT{
		num_states   = 3,
		start_states = []u32{0},
		accept_mask  = []bool{false, false, true},
		edges        = []Origin_Edge{
			{from_state = 0, to_state = 1, pred = kitsune.pred_single('a'), out_op_id = 0},
			{from_state = 1, to_state = 2, pred = kitsune.pred_single('b'), out_op_id = 1},
		},
		out_ops  = []Out_Op{op2_empty, op2_xy},
		lit_pool = p2[:],
	}
	defer {
		for &e in t2.edges { kitsune.pred_destroy(&e.pred) }
		delete(p2)
	}

	status, cx := origin_nft_equiv(&t1, &t2)
	defer origin_counterexample_destroy(&cx)

	testing.expect_value(t, status, Origin_Equiv_Status.Not_Equivalent)
	testing.expect_value(t, cx.diverge_pos, u32(0))
	testing.expect(t, len(cx.input_witness) == 2 && cx.input_witness[0] == 'a' && cx.input_witness[1] == 'b')
}

@(test)
test_gate_d1_nondet_equiv_positive_and_negative :: proc(t: ^testing.T) {
	// Construct two structurally different nondeterministic overlapping rewrite NFTs over:
	//   - 'A'..'Z' -> Ascii_Lower (T1) vs split {'A' -> Literal("a"), 'B'..'Z' -> Shift_Const(+32)} (T2)
	//   - 'a'..'z' -> nondet Echo OR Ascii_Lower (same semantics!)
	//   - '#'      -> Seq_Pair("tag:", 0) on two nondet paths + dead unreachable branch
	//   - EOF on final states emits '!'
	p1 := make([dynamic]rune)
	t1_ops := [?]Out_Op{
		{kind = .Ascii_Lower, rule_id = 1},            // 0
		{kind = .Echo_Input, rule_id = 2},             // 1
		make_seq_op(&p1, "tag:", 0, 3),                // 2
		make_lit_op(&p1, "!", 4),                      // 3 (EOF)
		make_lit_op(&p1, "DEAD", 5),                   // 4 (dead non-coaccessible)
	}
	// States: 0 (start, accept), 1 (alternate merged mid state, accept), 2 (dead!)
	t1 := Origin_NFT{
		num_states   = 3,
		start_states = []u32{0},
		accept_mask  = []bool{true, true, false},
		eof_out_op   = []u32{3, 3, ORIGIN_NO_EOF_OP},
		edges        = []Origin_Edge{
			{from_state = 0, to_state = 0, pred = kitsune.pred_range('A', 'Z'), out_op_id = 0},
			{from_state = 0, to_state = 1, pred = kitsune.pred_range('a', 'z'), out_op_id = 1},
			{from_state = 1, to_state = 0, pred = kitsune.pred_range('A', 'Z'), out_op_id = 0},
			{from_state = 1, to_state = 1, pred = kitsune.pred_range('a', 'z'), out_op_id = 0}, // Ascii_Lower on [a-z] == Echo!
			{from_state = 0, to_state = 0, pred = kitsune.pred_single('#'),     out_op_id = 2},
			{from_state = 1, to_state = 0, pred = kitsune.pred_single('#'),     out_op_id = 2},
			{from_state = 0, to_state = 2, pred = kitsune.pred_single('~'),     out_op_id = 4}, // Dead branch
		},
		out_ops  = t1_ops[:],
		lit_pool = p1[:],
	}
	defer {
		for &e in t1.edges { kitsune.pred_destroy(&e.pred) }
		delete(p1)
	}

	p2 := make([dynamic]rune)
	t2_ops := [?]Out_Op{
		make_lit_op(&p2, "a", 10),                     // 0 (used on singleton 'A' -> identical to Ascii_Lower!)
		{kind = .Shift_Const, delta = 32, rule_id = 11}, // 1 (used on 'B'..'Z')
		{kind = .Echo_Input, rule_id = 12},            // 2 (on 'a'..'z')
		make_seq_op(&p2, "tag:", 0, 13),               // 3 (on '#')
		make_lit_op(&p2, "!", 14),                     // 4 (EOF)
		make_lit_op(&p2, "Z", 15),                     // 5 (flipped later for negative test)
	}
	// Multiple start states {0, 1}, nondeterministically splitting [a-z] into [a-m] and [m-z]
	t2_edges := [?]Origin_Edge{
		{from_state = 0, to_state = 0, pred = kitsune.pred_single('A'),      out_op_id = 0},
		{from_state = 0, to_state = 1, pred = kitsune.pred_range('B', 'Z'),  out_op_id = 1},
		{from_state = 1, to_state = 1, pred = kitsune.pred_single('A'),      out_op_id = 0},
		{from_state = 1, to_state = 0, pred = kitsune.pred_range('B', 'Z'),  out_op_id = 1},
		{from_state = 0, to_state = 0, pred = kitsune.pred_range('a', 'm'),  out_op_id = 2},
		{from_state = 0, to_state = 1, pred = kitsune.pred_range('m', 'z'),  out_op_id = 2},
		{from_state = 1, to_state = 0, pred = kitsune.pred_range('a', 'z'),  out_op_id = 2},
		{from_state = 0, to_state = 1, pred = kitsune.pred_single('#'),      out_op_id = 3},
		{from_state = 1, to_state = 1, pred = kitsune.pred_single('#'),      out_op_id = 3},
	}
	t2 := Origin_NFT{
		num_states   = 2,
		start_states = []u32{0, 1},
		accept_mask  = []bool{true, true},
		eof_out_op   = []u32{4, 4},
		edges        = t2_edges[:],
		out_ops      = t2_ops[:],
		lit_pool     = p2[:],
	}
	defer {
		for &e in t2.edges { kitsune.pred_destroy(&e.pred) }
		delete(p2)
	}

	// Positive test: full nondeterministic origin equivalence despite structural & symbolic differences!
	status_pos, cx_pos := origin_nft_equiv(&t1, &t2)
	defer origin_counterexample_destroy(&cx_pos)
	testing.expect_value(t, status_pos, Origin_Equiv_Status.Equivalent)

	// Negative test: flip 1 reachable edge ('A' from state 0 emits "Z" instead of "a")!
	t2.edges[0].out_op_id = 5
	status_neg, cx_neg := origin_nft_equiv(&t1, &t2)
	defer origin_counterexample_destroy(&cx_neg)
	testing.expect_value(t, status_neg, Origin_Equiv_Status.Not_Equivalent)

	// Verify actual origin_transduce_all outputs on input_witness genuinely differ!
	tr1 := origin_transduce_all(&t1, cx_neg.input_witness)
	tr2 := origin_transduce_all(&t2, cx_neg.input_witness)
	defer { origin_transduce_all_destroy(tr1); origin_transduce_all_destroy(tr2) }
	testing.expect(t, len(tr1) > 0 && len(tr2) > 0)
	// Confirm trace outputs on witness are not identical
	all_match := len(tr1) == len(tr2)
	if all_match {
		same0 := len(tr1[0]) == len(tr2[0])
		if same0 {
			for i in 0..<len(tr1[0]) {
				if tr1[0][i].ch != tr2[0][i].ch || tr1[0][i].origin_pos != tr2[0][i].origin_pos { same0 = false; break }
			}
		}
		testing.expect(t, !same0)
	}
}

@(test)
test_gate_d1_functionality_prover :: proc(t: ^testing.T) {
	// 1. Unambiguous overlapping-lookahead NFT:
	//    0 --'a'/'1'--> 1 --'b'/'b'--> 3 (accept)
	//    0 --'a'/'2'--> 2 --'c'/'c'--> 3 (accept)
	// Non-deterministic at state 0 on 'a', yet 100% functional because L(1) ∩ L(2) = ∅!
	pf := make([dynamic]rune)
	f_ops := [?]Out_Op{
		make_lit_op(&pf, "1", 1),
		make_lit_op(&pf, "2", 2),
		{kind = .Echo_Input, rule_id = 3},
	}
	t_func := Origin_NFT{
		num_states   = 4,
		start_states = []u32{0},
		accept_mask  = []bool{false, false, false, true},
		edges        = []Origin_Edge{
			{from_state = 0, to_state = 1, pred = kitsune.pred_single('a'), out_op_id = 0},
			{from_state = 0, to_state = 2, pred = kitsune.pred_single('a'), out_op_id = 1},
			{from_state = 1, to_state = 3, pred = kitsune.pred_single('b'), out_op_id = 2},
			{from_state = 2, to_state = 3, pred = kitsune.pred_single('c'), out_op_id = 2},
		},
		out_ops  = f_ops[:],
		lit_pool = pf[:],
	}
	defer {
		for &e in t_func.edges { kitsune.pred_destroy(&e.pred) }
		delete(pf)
	}

	fs, fcx := verify_origin_functional(&t_func)
	defer origin_counterexample_destroy(&fcx)
	testing.expect_value(t, fs, Origin_Func_Status.Functional)

	// 2. Truly ambiguous NFT: both branch 1 and branch 2 also accept shared suffix 'x' -> L(1) ∩ L(2) = {"x"}!
	pa := make([dynamic]rune)
	a_ops := [?]Out_Op{
		make_lit_op(&pa, "1", 1),
		make_lit_op(&pa, "2", 2),
		{kind = .Echo_Input, rule_id = 3},
	}
	t_ambig := Origin_NFT{
		num_states   = 4,
		start_states = []u32{0},
		accept_mask  = []bool{false, false, false, true},
		edges        = []Origin_Edge{
			{from_state = 0, to_state = 1, pred = kitsune.pred_single('a'), out_op_id = 0},
			{from_state = 0, to_state = 2, pred = kitsune.pred_single('a'), out_op_id = 1},
			{from_state = 1, to_state = 3, pred = kitsune.pred_from_ranges([]kitsune.Char_Range{{'b', 'b'}, {'x', 'x'}}), out_op_id = 2},
			{from_state = 2, to_state = 3, pred = kitsune.pred_from_ranges([]kitsune.Char_Range{{'c', 'c'}, {'x', 'x'}}), out_op_id = 2},
		},
		out_ops  = a_ops[:],
		lit_pool = pa[:],
	}
	defer {
		for &e in t_ambig.edges { kitsune.pred_destroy(&e.pred) }
		delete(pa)
	}

	as, acx := verify_origin_functional(&t_ambig)
	defer origin_counterexample_destroy(&acx)
	testing.expect_value(t, as, Origin_Func_Status.Non_Functional)
	all_tr := origin_transduce_all(&t_ambig, acx.input_witness)
	defer origin_transduce_all_destroy(all_tr)
	testing.expectf(t, len(all_tr) >= 2, "expected >= 2 distinct origin traces on ambiguous witness, got %d", len(all_tr))
}

// ---- Gate D2: #8 SLP Zero-Decompression Parity, Origin Resolution & 17 GB Virtual Stress Test ----

@(test)
test_gate_d2_slp_1000_dags_parity_and_dropped_origins :: proc(t: ^testing.T) {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	pipe := build_four_stage_pipeline(&u)
	dfa := kitsune.lazy_sft_init(&u, pipe)
	defer kitsune.lazy_sft_destroy(&dfa)

	alphabet := []rune{'a', 'b', 'm', 'n', 'z', 'A', 'Z', '0', '5', '9', '_', ' '}
	rng := Test_Rng{s = 0xdead_beef_1337_cafe}

	// Test 1,000 random SLP DAGs up to ~200k expanded runes (mixed small random, shared DAG concatenations, and skewed shapes!)
	in_dag := slp_dag_init()
	out_dag := slp_dag_init()
	defer { slp_dag_destroy(&in_dag); slp_dag_destroy(&out_dag) }

	origin_checks := 0
	for trial in 0..<1000 {
		// Reset DAGs periodically to keep memory tiny while preserving lots of node reuse per batch
		if trial % 100 == 0 {
			slp_dag_destroy(&in_dag)
			slp_dag_destroy(&out_dag)
			in_dag = slp_dag_init()
			out_dag = slp_dag_init()
		}

		// Build 3..6 base leaves (always containing runs of digits '0'..'9' that get dropped!)
		parts: [6]u32
		np := 2 + int(trng(&rng) % 5)
		for pi in 0..<np {
			blen := 1 + int(trng(&rng) % 16)
			buf: [16]rune
			for bi in 0..<blen {
				if (trng(&rng) % 4) == 0 {
					buf[bi] = rune('0' + (trng(&rng) % 10)) // Dropped by stage 2!
				} else {
					buf[bi] = alphabet[trng(&rng) % u64(len(alphabet))]
				}
			}
			parts[pi] = slp_make_leaf(&in_dag, buf[:blen])
		}

		cur_root := parts[0]
		for pi in 1..<np {
			cid, err := slp_concat(&in_dag, cur_root, parts[pi])
			testing.expect_value(t, err, SLP_Error.None)
			cur_root = cid
		}
		// Double up to 11 times (~5k..200k runes max, testing compressed sharing!)
		doubles := int(trng(&rng) % 11)
		for _ in 0..<doubles {
			if in_dag.nodes[cur_root].expanded_len > 95_000 { break }
			left := cur_root
			right := parts[int(trng(&rng) % u64(np))] if (trng(&rng) % 3) == 0 else cur_root
			cid, err := slp_concat(&in_dag, left, right)
			testing.expect_value(t, err, SLP_Error.None)
			cur_root = cid
		}

		// 1. Zero-decompression SLP transduction
		out_root, slp_ok, slp_err := slp_transduce_lazy(&u, &dfa, &in_dag, cur_root, &out_dag)
		testing.expect(t, slp_ok && slp_err == .None)

		// 2. Reference full decompression + flat Lazy_sFT transduction
		flat_in, dec_ok := slp_decompress_all(&in_dag, cur_root)
		testing.expect(t, dec_ok)
		ref_atoms, ref_ok := flat_origin_transduce(&u, &dfa, flat_in)
		testing.expect(t, ref_ok)

		ref_runes := make([]rune, len(ref_atoms))
		for a, ai in ref_atoms { ref_runes[ai] = a.ch }

		// 3. Bit-identical output + rolling hash parity
		got_runes, got_ok := slp_decompress_all(&out_dag, out_root)
		testing.expect(t, got_ok && len(got_runes) == len(ref_runes))
		for j in 0..<min(len(got_runes), len(ref_runes)) {
			testing.expect(t, got_runes[j] == ref_runes[j])
		}
		expected_hm, expected_pm := rolling_hash61(ref_runes)
		testing.expect_value(t, out_dag.nodes[out_root].hash_mod, expected_hm)
		testing.expect_value(t, out_dag.nodes[out_root].pow_mod, expected_pm)
		testing.expect_value(t, out_dag.nodes[out_root].in_span_len, in_dag.nodes[cur_root].expanded_len)

		// 4. Sample random output indices (500+ total across trials, specifically verifying boundaries after dropped digits!)
		if len(ref_atoms) > 0 && origin_checks < 600 {
			for k in 0..<3 {
				_ = k
				oidx := trng(&rng) % u64(len(ref_atoms))
				rch, gpos, rok := slp_resolve_origin(&out_dag, out_root, oidx)
				testing.expect(t, rok)
				testing.expect_value(t, rch, ref_atoms[oidx].ch)
				testing.expect_value(t, gpos, u64(ref_atoms[oidx].origin_pos))
				origin_checks += 1
			}
		}

		delete(flat_in)
		delete(ref_atoms)
		delete(ref_runes)
		delete(got_runes)
	}
	testing.expect(t, origin_checks >= 500)
}

@(test)
test_gate_d2_slp_17gb_virtual_and_overflow_and_deep_stack :: proc(t: ^testing.T) {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	pipe := build_four_stage_pipeline(&u)
	dfa := kitsune.lazy_sft_init(&u, pipe)
	defer kitsune.lazy_sft_destroy(&dfa)

	// 1. Build 16-rune structured block containing 3 digits (dropped!) + letters/spaces/'_':
	//    "evt01_ok a9_z bA" -> digits '0','1','9' dropped (13 output chars per 16 input chars!)
	//    Double 31 times -> 16 * 2^31 = 34,359,738,368 (~34.36 GB) virtual input,
	//    producing 13 * 2^31 = 27,917,287,424 (~27.92 GB, well over 2^34 = 17.18 GB!) transformed stream!
	dag := slp_dag_init()
	defer slp_dag_destroy(&dag)
	out_dag := slp_dag_init()
	defer slp_dag_destroy(&out_dag)

	block := []rune{'e', 'v', 't', '0', '1', '_', 'o', 'k', ' ', 'a', '9', '_', 'z', ' ', 'b', 'A'}
	ref_block_atoms, rok := kitsune.lazy_transduce(&u, pipe, block)
	testing.expect(t, rok && len(ref_block_atoms) == 13)
	// Exact local origin positions in block for the 13 surviving chars (digits at idx 3, 4, 10 were dropped!)
	expected_local_org := [13]u64{0, 1, 2, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15}
	defer delete(ref_block_atoms)

	cur := slp_make_leaf(&dag, block)
	for _ in 0..<31 {
		nxt, err := slp_concat(&dag, cur, cur)
		testing.expect_value(t, err, SLP_Error.None)
		cur = nxt
	}
	testing.expect_value(t, dag.nodes[cur].expanded_len, u64(16) << 31)

	stats: SLP_Trans_Stats
	t0 := time.now()
	out_root, ok, err := slp_transduce_lazy(&u, &dfa, &dag, cur, &out_dag, &stats)
	elapsed_ms := time.duration_milliseconds(time.since(t0))

	testing.expect(t, ok && err == .None)
	testing.expectf(t, elapsed_ms < 25.0, "expected <5ms (or generous 25ms debug test ceiling), got %.3fms", elapsed_ms)
	expected_out_len := u64(13) << 31 // 27,917,287,424 runes (> 17.18 GB!)
	testing.expect_value(t, out_dag.nodes[out_root].expanded_len, expected_out_len)
	testing.expect_value(t, out_dag.nodes[out_root].in_span_len, u64(16) << 31)

	// Sample 1,000 random offsets across the entire 27.9 GB output (including near byte 17,000,000,000!)
	rng := Test_Rng{s = 0x7777_8888_9999_aaaa}
	slice_buf: [13]rune
	for i in 0..<1000 {
		off: u64
		if i == 0 {
			off = 17_000_000_000
		} else if i == 1 {
			off = 0
		} else if i == 2 {
			off = expected_out_len - 1
		} else {
			off = trng(&rng) % expected_out_len
		}
		ch, gpos, r_ok := slp_resolve_origin(&out_dag, out_root, off)
		block_idx := off / 13
		in_b := int(off % 13)
		testing.expect(t, r_ok)
		testing.expect_value(t, ch, ref_block_atoms[in_b])
		testing.expect_value(t, gpos, block_idx * 16 + expected_local_org[in_b])

		// Verify multi-rune slice read near 17B boundary
		if off + 13 <= expected_out_len {
			got_n := slp_read_slice(&out_dag, out_root, off, slice_buf[:])
			testing.expect_value(t, got_n, 13)
			for k in 0..<13 {
				testing.expect_value(t, slice_buf[k], ref_block_atoms[(in_b + k) % 13])
			}
		}
	}

	// 2. Overflow refusal test: 65-level doubling DAG (2^65 > max(u64)) must cleanly return .Length_Overflow!
	ov_dag := slp_dag_init()
	defer slp_dag_destroy(&ov_dag)
	ov_node := slp_make_leaf(&ov_dag, []rune{'a'})
	got_overflow := false
	for _ in 0..<65 {
		nxt, oerr := slp_concat(&ov_dag, ov_node, ov_node)
		if oerr == .Length_Overflow {
			got_overflow = true
			break
		}
		ov_node = nxt
	}
	testing.expect(t, got_overflow)

	// 3. Deep skewed DAG (depth 12,000) -> iterative work stack completes with zero stack overflow!
	sk_dag := slp_dag_init()
	defer slp_dag_destroy(&sk_dag)
	sk_out := slp_dag_init()
	defer slp_dag_destroy(&sk_out)
	one_a := slp_make_leaf(&sk_dag, []rune{'a'})
	sk_cur := one_a
	for _ in 0..<12_000 {
		nxt, serr := slp_concat(&sk_dag, sk_cur, one_a)
		testing.expect_value(t, serr, SLP_Error.None)
		sk_cur = nxt
	}
	testing.expect_value(t, sk_dag.nodes[sk_cur].expanded_len, u64(12_001))
	sk_root, sk_ok, sk_err := slp_transduce_lazy(&u, &dfa, &sk_dag, sk_cur, &sk_out)
	testing.expect(t, sk_ok && sk_err == .None)
	testing.expect_value(t, sk_out.nodes[sk_root].expanded_len, u64(12_001))
	ch_end, pos_end, ok_end := slp_resolve_origin(&sk_out, sk_root, 12_000)
	testing.expect(t, ok_end && ch_end == 'N' && pos_end == 12_000) // 'a' -> 'A' -> ROT13 'N'
}
