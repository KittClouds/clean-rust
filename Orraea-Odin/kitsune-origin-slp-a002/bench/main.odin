package main

import "core:fmt"
import "core:os"
import win "core:sys/windows"
import "core:time"
import kitsune "kitsune_a002:."
import slp "kitsune_origin_slp_a002:."

get_peak_rss_mib :: proc() -> f64 {
	pmc: win.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	if win.GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb) {
		return f64(pmc.PeakWorkingSetSize) / (1024.0 * 1024.0)
	}
	return 0.0
}

Bench_Rng :: struct { s: u64 }
brng :: proc(r: ^Bench_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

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

// Constructs two structurally distinct 32-state nondeterministic symbolic rewrite NFTs with identical origin relations.
// Track layout: 8 ring phases x 4 nondeterministic tracks = 32 states!
make_32_state_nondet_pair :: proc() -> (t1, t2, t2_flip: slp.Origin_NFT) {
	N :: 32
	build_one :: proc(split_symbolic: bool, flip_one: bool) -> slp.Origin_NFT {
		pool := make([dynamic]rune)
		ops := make([dynamic]slp.Out_Op)
		append(&ops, slp.Out_Op{kind = .Ascii_Lower, rule_id = 1}) // 0
		append(&ops, slp.Out_Op{kind = .Echo_Input,  rule_id = 2}) // 1
		append(&ops, slp.Out_Op{kind = .Empty,       rule_id = 3}) // 2
		// 3: Literal("a")
		append(&ops, slp.Out_Op{kind = .Literal, lit_off = u32(len(pool)), lit_len = 1, rule_id = 4})
		append(&pool, 'a')
		// 4: Shift(+32)
		append(&ops, slp.Out_Op{kind = .Shift_Const, delta = 32, rule_id = 5})
		// 5: Seq_Pair("#")
		append(&ops, slp.Out_Op{kind = .Seq_Pair, lit_off = u32(len(pool)), lit_len = 1, delta = 0, rule_id = 6})
		append(&pool, '#')
		// 6: Literal("!") EOF / error flip
		append(&ops, slp.Out_Op{kind = .Literal, lit_off = u32(len(pool)), lit_len = 1, rule_id = 7})
		append(&pool, '!')

		starts := make([]u32, 2 if split_symbolic else 1)
		if split_symbolic {
			starts[0] = 0
			starts[1] = 8
		} else {
			starts[0] = 0
		}
		acc := make([]bool, N)
		eof := make([]u32, N)
		for q in 0..<N {
			// Accept phases where (q % 8) in {0, 4, 7}
			acc[q] = (q % 8 == 0) || (q % 8 == 4) || (q % 8 == 7)
			eof[q] = 6 if acc[q] else slp.ORIGIN_NO_EOF_OP
		}

		edges := make([dynamic]slp.Origin_Edge, 0, N * 4)
		for q in 0..<N {
			phase := q % 8
			nphase := (phase + 1) % 8
			track := (q / 8) % 4
			// Deterministic/nondeterministic transition targets across tracks while preserving exact phase!
			t_a := u32(((track + (1 if split_symbolic else 0)) % 4) * 8 + nphase)
			t_b := u32(((track + 2) % 4) * 8 + nphase)

			if split_symbolic {
				// Split 'A'..'Z' into singleton 'A' (Literal "a") + 'B'..'Z' (Shift +32)
				op_A := u32(6) if (flip_one && q == 19) else u32(3)
				append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_a, pred = kitsune.pred_single('A'), out_op_id = op_A})
				append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_a, pred = kitsune.pred_range('B', 'Z'), out_op_id = 4})
				append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_b, pred = kitsune.pred_range('a', 'm'), out_op_id = 1})
				append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_a, pred = kitsune.pred_range('m', 'z'), out_op_id = 0})
			} else {
				append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_a, pred = kitsune.pred_range('A', 'Z'), out_op_id = 0})
				append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_b, pred = kitsune.pred_range('a', 'z'), out_op_id = 1})
				append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_a, pred = kitsune.pred_range('a', 'z'), out_op_id = 0})
			}
			append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_a, pred = kitsune.pred_range('0', '9'), out_op_id = 2})
			append(&edges, slp.Origin_Edge{from_state = u32(q), to_state = t_b, pred = kitsune.pred_single('_'), out_op_id = 5})
		}

		return slp.Origin_NFT{
			num_states   = N,
			start_states = starts,
			accept_mask  = acc,
			eof_out_op   = eof,
			edges        = edges[:],
			out_ops      = ops[:],
			lit_pool     = pool[:],
		}
	}

	return build_one(false, false), build_one(true, false), build_one(true, true)
}

run_17gb_only :: proc() {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	pipe := build_four_stage_pipeline(&u)
	dfa := kitsune.lazy_sft_init(&u, pipe)
	defer kitsune.lazy_sft_destroy(&dfa)

	// Warm transitions before timing query loop? No, keep lazy fill inside timed zero-decompression call!
	dag := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&dag)
	out_dag := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&out_dag)

	// 16-rune block -> 34 levels would be 2^34 * 16 = 274 GB; wait: 1-rune or 16-rune * 2^30 = 17.18 GB!
	// Even better: build 16-rune block * 2^30 = 17,179,869,184 input bytes AND 34-level height using a 1-rune prefix + 2^30*16, OR 13-output * 2^31 = 27.92 GB!
	// Let's use the 31-doubling 16-rune block (34.36 GB input -> 27.92 GB transformed output) so BOTH input AND output exceed 17.18 GB (2^34)!
	block := []rune{'e', 'v', 't', '0', '1', '_', 'o', 'k', ' ', 'a', '9', '_', 'z', ' ', 'b', 'A'}
	ref_block, rok := kitsune.lazy_transduce(&u, pipe, block)
	assert(rok && len(ref_block) == 13)
	defer delete(ref_block)
	local_org := [13]u64{0, 1, 2, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15}

	cur := slp.slp_make_leaf(&dag, block)
	for _ in 0..<31 {
		nxt, err := slp.slp_concat(&dag, cur, cur)
		assert(err == .None)
		cur = nxt
	}

	stats: slp.SLP_Trans_Stats
	t0 := time.now()
	out_root, ok, err := slp.slp_transduce_lazy(&u, &dfa, &dag, cur, &out_dag, &stats)
	trans_17gb_ms := time.duration_milliseconds(time.since(t0))
	assert(ok && err == .None)

	out_len := out_dag.nodes[out_root].expanded_len
	in_len := dag.nodes[cur].expanded_len

	rng := Bench_Rng{s = 0xabcd_ef01_2345_6789}
	t1 := time.now()
	ok_queries: u64 = 0
	for _ in 0..<10_000 {
		off := brng(&rng) % out_len
		ch, gpos, r_ok := slp.slp_resolve_origin(&out_dag, out_root, off)
		in_b := int(off % 13)
		bidx := off / 13
		if r_ok && ch == ref_block[in_b] && gpos == bidx * 16 + local_org[in_b] {
			ok_queries += 1
		}
	}
	resolve_10k_ms := time.duration_milliseconds(time.since(t1))
	assert(ok_queries == 10_000)

	peak_rss := get_peak_rss_mib()
	fmt.printf(
		`{{"mode":"17gb","in_runes":%d,"out_runes":%d,"in_nodes":%d,"out_nodes":%d,"transduce_ms":%.4f,"resolve_10k_ms":%.4f,"ns_per_resolve":%.1f,"verified_queries":%d,"peak_rss_mib":%.2f}}` + "\n",
		in_len, out_len, len(dag.nodes), len(out_dag.nodes),
		trans_17gb_ms, resolve_10k_ms, (resolve_10k_ms * 1_000_000.0) / 10_000.0, ok_queries, peak_rss,
	)
}

run_equiv_and_100m :: proc() {
	// 1. Gate D3 Benchmark 1: origin_equiv_nondet (32-state nondeterministic symbolic rewrite NFTs)
	t1, t2, t2_flip := make_32_state_nondet_pair()
	defer {
		slp.origin_nft_destroy(&t1)
		slp.origin_nft_destroy(&t2)
		slp.origin_nft_destroy(&t2_flip)
	}

	te0 := time.now()
	s_pos, cx_pos := slp.origin_nft_equiv(&t1, &t2)
	equiv_pos_ms := time.duration_milliseconds(time.since(te0))
	slp.origin_counterexample_destroy(&cx_pos)
	assert(s_pos == .Equivalent)

	te1 := time.now()
	s_neg, cx_neg := slp.origin_nft_equiv(&t1, &t2_flip)
	equiv_neg_ms := time.duration_milliseconds(time.since(te1))
	assert(s_neg == .Not_Equivalent && len(cx_neg.input_witness) > 0)
	slp.origin_counterexample_destroy(&cx_neg)

	// 2. Gate D3 Benchmark 2: slp_transduce_100m (~100 MB compressed ~500x factor vs flat Lazy_sFT scan)
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	pipe := build_four_stage_pipeline(&u)
	dfa := kitsune.lazy_sft_init(&u, pipe)
	defer kitsune.lazy_sft_destroy(&dfa)

	// Build ~10,000-rune unique structured trace (~1,250 DAG nodes = ~100 KB SLP), repeated 10,000x -> 100,000,000 runes (~1000x compression)!
	CHUNK_RUNES :: 10_000
	REPEAT_COUNT :: 10_000 // 10,000 * 10,000 = 100,000,000 runes!
	rng := Bench_Rng{s = 0x1122_3344_5566_7788}
	alphabet := []rune{'a', 'b', 'c', 'm', 'n', 'x', 'z', 'A', 'M', 'Z', '0', '5', '9', '_', ' '}

	base_runes := make([]rune, CHUNK_RUNES)
	defer delete(base_runes)
	for i in 0..<CHUNK_RUNES {
		base_runes[i] = alphabet[brng(&rng) % u64(len(alphabet))]
	}

	dag_100m := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&dag_100m)
	chunk_root, cerr := slp.slp_from_runes(&dag_100m, base_runes)
	assert(cerr == .None)

	// Build exact REPEAT_COUNT = 10,000 concatenation via binary exponentiation
	pow_nodes: [14]u32
	pow_nodes[0] = chunk_root
	for p in 1..<14 {
		pn, pe := slp.slp_concat(&dag_100m, pow_nodes[p - 1], pow_nodes[p - 1])
		assert(pe == .None)
		pow_nodes[p] = pn
	}
	root_100m := slp.SLP_EMPTY
	for bit in 0..<14 {
		if (REPEAT_COUNT & (1 << uint(bit))) != 0 {
			joined, je := slp.slp_concat(&dag_100m, root_100m, pow_nodes[bit])
			assert(je == .None)
			root_100m = joined
		}
	}
	assert(dag_100m.nodes[root_100m].expanded_len == CHUNK_RUNES * REPEAT_COUNT)
	in_100m_nodes := len(dag_100m.nodes)

	out_100m := slp.slp_dag_init()
	defer slp.slp_dag_destroy(&out_100m)

	ts0 := time.now()
	out_root_100m, sok, serr := slp.slp_transduce_lazy(&u, &dfa, &dag_100m, root_100m, &out_100m)
	slp_100m_ms := time.duration_milliseconds(time.since(ts0))
	assert(sok && serr == .None)
	out_100m_nodes := len(out_100m.nodes)
	out_100m_len := out_100m.nodes[out_root_100m].expanded_len
	out_100m_hash := out_100m.nodes[out_root_100m].hash_mod

	// Decompress exact 100M runes and time flat Lazy_sFT scan!
	flat_in := make([]rune, CHUNK_RUNES * REPEAT_COUNT)
	defer delete(flat_in)
	for rep in 0..<REPEAT_COUNT {
		copy(flat_in[rep * CHUNK_RUNES : (rep + 1) * CHUNK_RUNES], base_runes)
	}

	tf0 := time.now()
	flat_out, fok := kitsune.lazy_sft_transduce(&u, &dfa, flat_in)
	flat_100m_ms := time.duration_milliseconds(time.since(tf0))
	assert(fok && u64(len(flat_out)) == out_100m_len)
	defer delete(flat_out)

	flat_hm, _ := slp.rolling_hash61(flat_out)
	assert(flat_hm == out_100m_hash)

	speedup := flat_100m_ms / slp_100m_ms if slp_100m_ms > 0.0 else 0.0
	fmt.printf(
		`{{"mode":"bench","equiv_pos_ms":%.4f,"equiv_neg_ms":%.4f,"slp_100m_ms":%.4f,"flat_100m_ms":%.4f,"speedup_100m":%.2f,"in_100m_nodes":%d,"out_100m_nodes":%d,"out_100m_len":%d,"hash_parity":true}}` + "\n",
		equiv_pos_ms, equiv_neg_ms, slp_100m_ms, flat_100m_ms, speedup,
		in_100m_nodes, out_100m_nodes, out_100m_len,
	)
}

main :: proc() {
	is_17gb := false
	for a in os.args {
		if a == "--mode=17gb" { is_17gb = true }
	}
	if is_17gb {
		run_17gb_only()
	} else {
		run_equiv_and_100m()
	}
}
