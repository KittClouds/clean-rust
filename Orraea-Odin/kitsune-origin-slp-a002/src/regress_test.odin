package kitsune_origin_slp_a002

import "core:slice"
import "core:testing"
import kitsune "kitsune_a002:."

// Tests for the Kitsune defects that reached this package through Lazy_sFT.

// ---- random pipelines with a table for each stage as the independent reference ----

@(private = "file") LETTERS :: 6 // 'a' ..= 'f'
@(private = "file") Stage_Map :: [LETTERS]struct { n: int, out: [3]rune }

// A total one-state stage: each letter range is copied, shifted, dropped or replaced, sometimes with a fixed letter first.
@(private = "file")
random_stage :: proc(u: ^kitsune.Universe, rng: ^Test_Rng, m: ^Stage_Map) -> kitsune.Expr_Id {
	atoms: [LETTERS]kitsune.Expr_Id
	na, lo := 0, 0
	for lo < LETTERS {
		hi := lo + int(trng(rng) % u64(LETTERS - lo))
		kind := trng(rng) % 5
		delta := int(trng(rng) % u64(LETTERS - hi + lo)) - lo
		word := [2]rune{'a' + rune(trng(rng) % LETTERS), 'a' + rune(trng(rng) % LETTERS)}
		first := [1]rune{'a' + rune(trng(rng) % LETTERS)}
		prefixed := trng(rng) % 3 == 0
		f: kitsune.Output_Fn
		switch kind {
		case 0: f = {kind = .Drop}
		case 1: f = {kind = .Offset, delta = i32(delta)}
		case 2: f = kitsune.intern_const_out(u, word[:])
		case: f = {kind = .Echo}
		}
		for x in lo ..= hi {
			e := &m[x]
			e^ = {}
			if prefixed { e.out[0] = first[0]; e.n = 1 }
			switch kind {
			case 0:
			case 1: e.out[e.n] = 'a' + rune(x + delta); e.n += 1
			case 2: e.out[e.n] = word[0]; e.out[e.n + 1] = word[1]; e.n += 2
			case: e.out[e.n] = 'a' + rune(x); e.n += 1
			}
		}
		atoms[na] = kitsune.expr_atom(u, kitsune.pred_range('a' + rune(lo), 'a' + rune(hi)), f)
		if prefixed { atoms[na] = kitsune.expr_concat(u, kitsune.expr_eps(u, kitsune.intern_const_out(u, first[:])), atoms[na]) }
		na += 1
		lo = hi + 1
	}
	return kitsune.expr_star(u, kitsune.expr_union(u, ..atoms[:na]))
}

// One to four stages composed in a random order. The last one adds "fe" at the end of the text.
@(private = "file")
random_pipeline :: proc(u: ^kitsune.Universe, rng: ^Test_Rng, maps: ^[4]Stage_Map) -> (root: kitsune.Expr_Id, n: int) {
	n = 1 + int(trng(rng) % 4)
	parts: [4]kitsune.Expr_Id
	for i in 0 ..< n { parts[i] = random_stage(u, rng, &maps[i]) }
	tail := [2]rune{'f', 'e'}
	parts[n - 1] = kitsune.expr_concat(u, parts[n - 1], kitsune.expr_eps(u, kitsune.intern_const_out(u, tail[:])))
	for left := n; left > 1; left -= 1 {
		at := int(trng(rng) % u64(left - 1))
		parts[at] = kitsune.expr_compose(u, parts[at], parts[at + 1])
		for i in at + 1 ..< left - 1 { parts[i] = parts[i + 1] }
	}
	return parts[0], n
}

@(private = "file")
apply_stages :: proc(maps: []Stage_Map, r: rune, out: ^[dynamic]rune) {
	if len(maps) == 0 { append(out, r); return }
	e := maps[0][int(r - 'a')]
	for i in 0 ..< e.n { apply_stages(maps[1:], e.out[i], out) }
}

@(private = "file")
transduce_text :: proc(t: ^testing.T, u: ^kitsune.Universe, root: kitsune.Expr_Id, input: []rune) -> ([]rune, bool) {
	g := kitsune.lazy_sft_init(u, root)
	defer kitsune.lazy_sft_destroy(&g)
	in_dag, out_dag := slp_dag_init(), slp_dag_init()
	defer { slp_dag_destroy(&in_dag); slp_dag_destroy(&out_dag) }
	node, _ := slp_from_runes(&in_dag, input)
	out, ok, _ := slp_transduce_lazy(u, &g, &in_dag, node, &out_dag)
	if !ok { return nil, false }
	return slp_decompress_all(&out_dag, out)
}

@(test)
test_a002_known_defects :: proc(t: ^testing.T) {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	echo := kitsune.Output_Fn{kind = .Echo}
	check :: proc(t: ^testing.T, u: ^kitsune.Universe, root: kitsune.Expr_Id, input, want: []rune, loc := #caller_location) {
		got, ok := transduce_text(t, u, root, input)
		defer delete(got)
		testing.expectf(t, ok && slice.equal(got, want), "got %v %v, want %v", got, ok, want, loc = loc)
	}
	pre := kitsune.expr_concat(&u, kitsune.expr_eps(&u, kitsune.intern_const_out(&u, {'x'})), kitsune.expr_atom(&u, kitsune.pred_range('a', 'b'), echo))
	check(t, &u, pre, {'b'}, {'x', 'b'})
	ab := kitsune.expr_atom(&u, kitsune.pred_range('a', 'b'), echo)
	up := kitsune.expr_atom(&u, kitsune.pred_range('a', 'b'), kitsune.Output_Fn{kind = .Offset, delta = 2})
	last := kitsune.expr_union(&u, kitsune.expr_atom(&u, kitsune.pred_single('c'), kitsune.intern_const_out(&u, {'x'})), kitsune.expr_atom(&u, kitsune.pred_single('d'), kitsune.intern_const_out(&u, {'z'})))
	check(t, &u, kitsune.expr_compose(&u, kitsune.expr_compose(&u, ab, up), last), {'b'}, {'z'})
}

@(test)
test_a002_more_than_64_letters :: proc(t: ^testing.T) {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	e := kitsune.EXPR_EPS
	input, want: [200]rune
	for i := 199; i >= 0; i -= 1 {
		input[i] = rune(40 + i * 3)
		want[i] = input[i] + 1
		e = kitsune.expr_concat(&u, kitsune.expr_atom(&u, kitsune.pred_single(input[i]), kitsune.Output_Fn{kind = .Offset, delta = 1}), e)
	}
	got, ok := transduce_text(t, &u, e, input[:])
	defer delete(got)
	testing.expect(t, ok && slice.equal(got, want[:]))
}

@(test)
test_a002_random_pipelines_and_origins :: proc(t: ^testing.T) {
	rng := Test_Rng{s = 0xa002_0021_1234_5678}
	checked, big, mixed := 0, 0, 0
	for ci in 0 ..< 4000 {
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)
		maps: [4]Stage_Map
		root, n := random_pipeline(&u, &rng, &maps)
		g := kitsune.lazy_sft_init(&u, root)
		defer kitsune.lazy_sft_destroy(&g)
		in_dag, out_dag := slp_dag_init(), slp_dag_init()
		defer { slp_dag_destroy(&in_dag); slp_dag_destroy(&out_dag) }
		buf: [40]rune
		len0 := 1 + int(trng(&rng) % 40)
		for &r in buf[:len0] { r = 'a' + rune(trng(&rng) % LETTERS) }
		node, _ := slp_from_runes(&in_dag, buf[:len0])
		for _ in 0 ..< trng(&rng) % 3 { node, _ = slp_concat(&in_dag, node, node) }
		text, _ := slp_decompress_all(&in_dag, node)
		defer delete(text)

		want := make([dynamic]Origin_Atom, context.temp_allocator)
		step := make([dynamic]rune, context.temp_allocator)
		for r, i in text {
			clear(&step)
			apply_stages(maps[:n], r, &step)
			big += 1 if len(step) > SLP_LEAF_MAX else 0
			for ch in step { append(&want, Origin_Atom{ch = ch, origin_pos = u32(i)}) }
		}
		append(&want, Origin_Atom{ch = 'f', origin_pos = ORIGIN_EOF}, Origin_Atom{ch = 'e', origin_pos = ORIGIN_EOF})

		out, ok, err := slp_transduce_lazy(&u, &g, &in_dag, node, &out_dag)
		testing.expectf(t, ok && err == .None && out_dag.nodes[out].expanded_len == u64(len(want)) && out_dag.nodes[out].in_span_len == u64(len(text)), "case %d: ok=%v err=%v", ci, ok, err)
		if t.error_count > 0 { return }
		for a, i in want {
			ch, pos, found := slp_resolve_origin(&out_dag, out, u64(i))
			testing.expectf(t, found && ch == a.ch && pos == u64(a.origin_pos), "case %d output %d: got %v from %d, want %v from %d", ci, i, ch, pos, a.ch, a.origin_pos)
			if t.error_count > 0 { return }
			checked += 1
		}
		for tr in g.delta { if tr.out_kind == .Template { mixed += 1; break } }
		free_all(context.temp_allocator)
	}
	testing.expectf(t, checked > 100_000 && big > 500 && mixed > 200, "weak test: outputs=%d long=%d mixed=%d", checked, big, mixed)
}

// More than 64 different edge predicates: compared with running both machines on every letter.
@(test)
test_a002_equivalence_with_many_predicates :: proc(t: ^testing.T) {
	N :: 150
	build :: proc(change: int) -> Origin_NFT {
		m := Origin_NFT{num_states = 1}
		m.start_states = slice.clone([]u32{0})
		m.accept_mask = slice.clone([]bool{true})
		m.out_ops = slice.clone([]Out_Op{{kind = .Echo_Input}, {kind = .Shift_Const, delta = 1}})
		m.edges = make([]Origin_Edge, N)
		for &e, i in m.edges { e = {pred = kitsune.pred_range(rune(i * 4), rune(i * 4 + 2)), out_op_id = 1 if i == change else 0} }
		return m
	}
	base, same, other := build(-1), build(-1), build(N - 3)
	defer { origin_nft_destroy(&base); origin_nft_destroy(&same); origin_nft_destroy(&other) }
	st, cx := origin_nft_equiv(&base, &same)
	testing.expect_value(t, st, Origin_Equiv_Status.Equivalent)
	origin_counterexample_destroy(&cx)
	st, cx = origin_nft_equiv(&base, &other)
	defer origin_counterexample_destroy(&cx)
	testing.expect_value(t, st, Origin_Equiv_Status.Not_Equivalent)
	testing.expect(t, len(cx.input_witness) == 1 && cx.input_witness[0] / 4 == N - 3)
	fs, fcx := verify_origin_functional(&other)
	testing.expect_value(t, fs, Origin_Func_Status.Functional)
	origin_counterexample_destroy(&fcx)
}
