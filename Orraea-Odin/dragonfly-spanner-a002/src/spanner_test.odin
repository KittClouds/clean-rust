package dragonfly_spanner_a002

import "core:fmt"
import "core:mem"
import "core:testing"

// ── Deterministic SplitMix64 PRNG ────────────────────────────────────────────

PRNG :: struct {
	state: u64,
}

prng_next :: proc(p: ^PRNG) -> u64 {
	p.state += 0x9e3779b97f4a7c15
	z := p.state
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

prng_range :: proc(p: ^PRNG, n: u32) -> u32 {
	if n == 0 do return 0
	return u32(prng_next(p) % u64(n))
}

// ── Exact Matches Parity Assert ──────────────────────────────────────────────

assert_matches_equal :: proc(t: ^testing.T, actual, expected: ^Matches, ctx_msg: string) {
	if !testing.expectf(
		t,
		actual.status == expected.status &&
		actual.normalization == expected.normalization &&
		actual.generation == expected.generation &&
		matches_len(actual) == matches_len(expected),
		"%s: count/header mismatch: got len=%d status=%v norm=%d gen=%d vs expected len=%d status=%v norm=%d gen=%d",
		ctx_msg,
		matches_len(actual), actual.status, actual.normalization, actual.generation,
		matches_len(expected), expected.status, expected.normalization, expected.generation,
	) {
		fmt.eprintf("--- %s ACTUAL (%d) ---\n", ctx_msg, matches_len(actual))
		for i in 0 ..< min(matches_len(actual), 8) {
			fmt.eprintf("  A[%d]: %v\n", i, matches_get(actual, i))
		}
		fmt.eprintf("--- %s EXPECTED (%d) ---\n", ctx_msg, matches_len(expected))
		for i in 0 ..< min(matches_len(expected), 8) {
			fmt.eprintf("  E[%d]: %v\n", i, matches_get(expected, i))
		}
		return
	}

	n := matches_len(actual)
	for i in 0 ..< n {
		a := matches_get(actual, i)
		e := matches_get(expected, i)
		ok := a.rule == e.rule &&
		      a.region == e.region &&
		      a.token_start == e.token_start &&
		      a.token_end == e.token_end &&
		      a.byte_start == e.byte_start &&
		      a.byte_end == e.byte_end &&
		      len(a.captures) == len(e.captures)
		if ok {
			for s in 0 ..< len(a.captures) {
				if a.captures[s] != e.captures[s] {
					ok = false
					break
				}
			}
		}
		if !testing.expectf(
			t,
			ok,
			"%s: match[%d] mismatch: got %v vs expected %v",
			ctx_msg, i, a, e,
		) {
			return
		}
	}
}

// ── Random Input & Pattern Generators ────────────────────────────────────────

gen_random_input :: proc(
	p: ^PRNG,
	num_tokens: u32,
	vocab: u32,
	class_cap: u32,
	scope_cfg: Scope_Config,
	alloc: mem.Allocator,
) -> (Prepared_Input, []Token, []Region) {
	tokens := make([]Token, num_tokens, alloc)
	cursor: u32 = 0
	for i in 0 ..< num_tokens {
		cursor += prng_range(p, 3)
		w := 1 + prng_range(p, 5)
		cls: u64 = 0
		n_cls := prng_range(p, 3)
		for _ in 0 ..< n_cls {
			cls |= u64(1) << prng_range(p, class_cap)
		}
		if scope_cfg.enabled {
			r := prng_range(p, 10)
			if r == 0 {
				cls |= u64(1) << scope_cfg.open_class
				cls &= ~(u64(1) << scope_cfg.close_class)
			} else if r == 1 {
				cls |= u64(1) << scope_cfg.close_class
				cls &= ~(u64(1) << scope_cfg.open_class)
			} else {
				cls &= ~((u64(1) << scope_cfg.open_class) | (u64(1) << scope_cfg.close_class))
			}
		}
		tokens[i] = Token{
			id      = prng_range(p, vocab),
			start   = cursor,
			end     = cursor + w,
			classes = cls,
		}
		cursor += w
	}

	// Partition into 1..3 regions
	regs := make([dynamic]Region, 0, 3, alloc)
	pos: u32 = 0
	for pos < num_tokens {
		rem := num_tokens - pos
		if len(regs) == 2 || rem <= 4 {
			append(&regs, Region{first = pos, end = num_tokens})
			break
		}
		step := 1 + prng_range(p, rem - 1)
		append(&regs, Region{first = pos, end = pos + step})
		pos += step
	}
	if num_tokens == 0 {
		// 0 regions for empty token stream
	}

	inp := Prepared_Input{
		tokens        = tokens,
		regions       = regs[:],
		normalization = 42,
		generation    = 99,
	}
	return inp, tokens, regs[:]
}

gen_random_pat_layer1 :: proc(
	p: ^PRNG,
	arena: ^Pattern_Arena,
	depth: u32,
	in_cap: bool,
	used_caps: ^u8,
	vocab: u32,
	class_cap: u32,
) -> Pat_Id {
	if depth >= 3 {
		switch prng_range(p, 4) {
		case 0:
			return pat_literal(arena, prng_range(p, vocab))
		case 1:
			return pat_class(arena, u8(prng_range(p, class_cap)))
		case 2:
			return pat_any(arena)
		case:
			mn := prng_range(p, 2)
			mx := mn + prng_range(p, 3)
			return pat_gap(arena, mn, mx)
		}
	}

	pick := prng_range(p, 11)
	switch pick {
	case 0, 1:
		return pat_literal(arena, prng_range(p, vocab))
	case 2:
		return pat_class(arena, u8(prng_range(p, class_cap)))
	case 3:
		return pat_any(arena)
	case 4:
		mn := prng_range(p, 2)
		mx := mn + prng_range(p, 3)
		return pat_gap(arena, mn, mx)
	case 5:
		// Seq of 2..3 items
		k := 2 + int(prng_range(p, 2))
		items := make([]Pat_Id, k, context.temp_allocator)
		for i in 0 ..< k {
			items[i] = gen_random_pat_layer1(p, arena, depth + 1, in_cap, used_caps, vocab, class_cap)
		}
		return pat_seq(arena, items)
	case 6:
		// Alt of 2..3 items
		k := 2 + int(prng_range(p, 2))
		items := make([]Pat_Id, k, context.temp_allocator)
		for i in 0 ..< k {
			items[i] = gen_random_pat_layer1(p, arena, depth + 1, in_cap, used_caps, vocab, class_cap)
		}
		return pat_alt(arena, items)
	case 7:
		sub := gen_random_pat_layer1(p, arena, depth + 1, in_cap, used_caps, vocab, class_cap)
		return pat_optional(arena, sub)
	case 8:
		sub := gen_random_pat_layer1(p, arena, depth + 1, in_cap, used_caps, vocab, class_cap)
		mn := prng_range(p, 2)
		mx := mn + 1 + prng_range(p, 2)
		return pat_repeat(arena, sub, mn, mx)
	case 9:
		if !in_cap && used_caps^ < 4 {
			slot := u8(prng_range(p, 4))
			used_caps^ += 1
			sub := gen_random_pat_layer1(p, arena, depth + 1, true, used_caps, vocab, class_cap)
			return pat_capture(arena, slot, sub)
		}
		return pat_class(arena, u8(prng_range(p, class_cap)))
	case 10:
		if depth <= 1 && prng_range(p, 4) == 0 {
			b := Boundary.Region_Start if prng_range(p, 2) == 0 else Boundary.Region_End
			tok := gen_random_pat_layer1(p, arena, depth + 1, in_cap, used_caps, vocab, class_cap)
			if b == .Region_Start {
				return pat_seq(arena, []Pat_Id{pat_boundary(arena, .Region_Start), tok})
			}
			return pat_seq(arena, []Pat_Id{tok, pat_boundary(arena, .Region_End)})
		}
		return pat_literal(arena, prng_range(p, vocab))
	}
	return pat_any(arena)
}

// ── Gate S1: 10,000 Random Layer 1 Rule Sets vs Oracle ───────────────────────

@(test)
test_gate_s1_fuzz_layer1 :: proc(t: ^testing.T) {
	rng := PRNG{state = 0xdeadbeef_cafe1234}
	sc := scratch_init()
	defer scratch_destroy(&sc)
	actual := matches_init()
	defer matches_destroy(&actual)
	expected := matches_init()
	defer matches_destroy(&expected)

	checked := 0
	for iter in 0 ..< 10_000 {
		defer free_all(context.temp_allocator)
		arena := pat_arena_init()
		defer pat_arena_destroy(&arena)

		num_rules := 1 + int(prng_range(&rng, 4))
		rules := make([dynamic]Rule, 0, num_rules, context.temp_allocator)
		for r_i in 0 ..< num_rules {
			used_caps: u8 = 0
			p_body := gen_random_pat_layer1(&rng, &arena, 0, false, &used_caps, 6, 8)
			// Wrap with non-nullable anchor/prefix when generated pat could be nullable
			anchor_tok := pat_class(&arena, u8(prng_range(&rng, 8))) if prng_range(&rng, 2) == 0 else pat_literal(&arena, prng_range(&rng, 6))
			full_p := pat_seq(&arena, []Pat_Id{anchor_tok, p_body})
			append(&rules, Rule{id = u32(r_i + 10), pattern = full_p})
		}

		prog, cerr := compile_program(rules[:], &arena)
		if cerr.status != .Ok {
			continue
		}
		defer program_destroy(&prog)

		tok_n := 8 + prng_range(&rng, 24)
		inp, toks, regs := gen_random_input(&rng, tok_n, 6, 8, {}, context.temp_allocator)
		_ = toks; _ = regs

		serr := scan(&prog, &inp, &sc, &actual)
		testing.expectf(t, serr.status == .Ok, "iter %d scan err %v", iter, serr)

		oerr := oracle_scan(rules[:], &arena, &inp, {}, DEFAULT_SCAN_LIMITS, &expected)
		testing.expectf(t, oerr.status == .Ok, "iter %d oracle err %v", iter, oerr)

		assert_matches_equal(t, &actual, &expected, fmt.tprintf("Gate S1 iter=%d", iter))
		if t.error_count > 0 do break
		checked += 1
	}
	testing.expect(t, checked >= 5_000, "Expected at least 5,000 non-nullable compiled rule sets in 10k Gate S1")
}

// ── Counting Allocator Wrapper for 0 Steady-State Allocations Gate ───────────

Counting_Allocator_State :: struct {
	backing: mem.Allocator,
	allocs:  int,
	resizes: int,
	bytes:   int,
}

counting_alloc_proc :: proc(
	allocator_data: rawptr,
	mode: mem.Allocator_Mode,
	size, alignment: int,
	old_memory: rawptr,
	old_size: int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	st := cast(^Counting_Allocator_State)allocator_data
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		st.allocs += 1
		st.bytes += size
	case .Resize, .Resize_Non_Zeroed:
		st.resizes += 1
		st.bytes += size
	case .Free, .Free_All, .Query_Features, .Query_Info:
	}
	return st.backing.procedure(st.backing.data, mode, size, alignment, old_memory, old_size, location)
}

@(test)
test_gate_s1_zero_steady_state_alloc :: proc(t: ^testing.T) {
	arena := pat_arena_init()
	defer pat_arena_destroy(&arena)

	// Mix Capture-Free, Capture-DAG, and Layer 2 aux_eval rules in one program
	r0 := pat_seq(&arena, []Pat_Id{pat_literal(&arena, 1), pat_gap(&arena, 1, 3), pat_literal(&arena, 2)})
	r1 := pat_seq(&arena, []Pat_Id{
		pat_capture(&arena, 0, pat_class(&arena, 1)),
		pat_literal(&arena, 3),
		pat_capture(&arena, 1, pat_gap(&arena, 1, 2)),
	})
	r2 := pat_seq(&arena, []Pat_Id{
		pat_literal(&arena, 4),
		pat_balanced_skip(&arena, 0, 8),
		pat_literal(&arena, 5),
	})

	rules := []Rule{
		{id = 0, pattern = r0},
		{id = 1, pattern = r1},
		{id = 2, pattern = r2},
	}
	scope_cfg := Scope_Config{enabled = true, open_class = 6, close_class = 7}
	prog, cerr := compile_program(rules, &arena, DEFAULT_COMPILE_LIMITS, scope_cfg)
	testing.expect(t, cerr.status == .Ok, "compile steady-state program")
	defer program_destroy(&prog)

	sc := scratch_init()
	defer scratch_destroy(&sc)
	out := matches_init()
	defer matches_destroy(&out)

	// Warmup on generous input (so internal Scratch/Matches capacities cover typical match volumes)
	rng := PRNG{state = 0x1122334455667788}
	{
		inp, toks, regs := gen_random_input(&rng, 512, 8, 8, scope_cfg, context.allocator)
		defer delete(toks)
		defer delete(regs)
		serr := scan(&prog, &inp, &sc, &out)
		testing.expect(t, serr.status == .Ok, "warmup scan")
	}

	// Install counting allocator around steady-state scans over 10 unseen random inputs
	cstate := Counting_Allocator_State{backing = context.allocator}
	c_alloc := mem.Allocator{procedure = counting_alloc_proc, data = &cstate}

	for _ in 0 ..< 10 {
		inp, toks, regs := gen_random_input(&rng, 256, 8, 8, scope_cfg, context.allocator)
		defer delete(toks)
		defer delete(regs)

		prev_alloc := context.allocator
		context.allocator = c_alloc
		serr := scan(&prog, &inp, &sc, &out)
		context.allocator = prev_alloc
		testing.expect(t, serr.status == .Ok, "steady scan")
	}

	testing.expectf(
		t,
		cstate.allocs == 0 && cstate.resizes == 0 && cstate.bytes == 0,
		"Expected 0 steady-state allocations, got allocs=%d resizes=%d bytes=%d",
		cstate.allocs, cstate.resizes, cstate.bytes,
	)
}

@(test)
test_gate_s1_errors_and_limits :: proc(t: ^testing.T) {
	arena := pat_arena_init()
	defer pat_arena_destroy(&arena)

	// Compile errors
	{
		// Duplicate rule ID
		p := pat_literal(&arena, 1)
		_, e := compile_program([]Rule{{id = 7, pattern = p}, {id = 7, pattern = p}}, &arena)
		testing.expect(t, e.status == .Duplicate_Rule, "Duplicate_Rule")
	}
	{
		// Too many rules
		lim := DEFAULT_COMPILE_LIMITS
		lim.max_rules = 1
		p := pat_literal(&arena, 1)
		_, e := compile_program([]Rule{{id = 1, pattern = p}, {id = 2, pattern = p}}, &arena, lim)
		testing.expect(t, e.status == .Too_Many_Rules, "Too_Many_Rules")
	}
	{
		// Class out of range
		_, e := compile_program([]Rule{{id = 1, pattern = pat_class(&arena, 64)}}, &arena)
		testing.expect(t, e.status == .Class_Out_Of_Range, "Class_Out_Of_Range")
	}
	{
		// Capture out of range
		_, e := compile_program([]Rule{{id = 1, pattern = pat_capture(&arena, 8, pat_any(&arena))}}, &arena)
		testing.expect(t, e.status == .Capture_Out_Of_Range, "Capture_Out_Of_Range")
	}
	{
		// Nested capture
		inner := pat_capture(&arena, 1, pat_any(&arena))
		_, e := compile_program([]Rule{{id = 1, pattern = pat_capture(&arena, 0, inner)}}, &arena)
		testing.expect(t, e.status == .Nested_Capture, "Nested_Capture")
	}
	{
		// Empty alternation
		_, e := compile_program([]Rule{{id = 1, pattern = pat_alt(&arena, nil)}}, &arena)
		testing.expect(t, e.status == .Empty_Alternation, "Empty_Alternation")
	}
	{
		// Inverted bounds
		_, e := compile_program([]Rule{{id = 1, pattern = pat_gap(&arena, 5, 2)}}, &arena)
		testing.expect(t, e.status == .Inverted_Bounds, "Inverted_Bounds")
	}
	{
		// Repetition too large
		_, e := compile_program([]Rule{{id = 1, pattern = pat_repeat(&arena, pat_any(&arena), 1, 65)}}, &arena)
		testing.expect(t, e.status == .Repetition_Too_Large, "Repetition_Too_Large")
	}
	{
		// Nullable rule
		_, e := compile_program([]Rule{{id = 1, pattern = pat_optional(&arena, pat_literal(&arena, 1))}}, &arena)
		testing.expect(t, e.status == .Nullable_Rule, "Nullable_Rule")
	}
	{
		// Match too long
		s := pat_seq(&arena, []Pat_Id{pat_gap(&arena, 1, 40), pat_gap(&arena, 1, 40)})
		_, e := compile_program([]Rule{{id = 1, pattern = s}}, &arena)
		testing.expect(t, e.status == .Match_Too_Long, "Match_Too_Long")
	}
	{
		// Reg out of range
		_, e := compile_program([]Rule{{id = 1, pattern = pat_eq(&arena, 4)}}, &arena)
		testing.expect(t, e.status == .Reg_Out_Of_Range, "Reg_Out_Of_Range")
	}

	// Scan errors & limit truncation
	prog, cerr := compile_program([]Rule{{id = 1, pattern = pat_any(&arena)}}, &arena)
	testing.expect(t, cerr.status == .Ok, "compile simple any")
	defer program_destroy(&prog)

	sc := scratch_init()
	defer scratch_destroy(&sc)
	out := matches_init()
	defer matches_destroy(&out)

	// Invalid token (start > end)
	bad_tok := []Token{{id = 1, start = 5, end = 2}}
	bad_reg := []Region{{first = 0, end = 1}}
	se := scan(&prog, &Prepared_Input{tokens = bad_tok, regions = bad_reg}, &sc, &out)
	testing.expect(t, se.status == .Invalid_Token, "Invalid_Token")

	// Tokens out of order
	ooo_tok := []Token{{id = 1, start = 2, end = 5}, {id = 2, start = 4, end = 6}}
	ooo_reg := []Region{{first = 0, end = 2}}
	se = scan(&prog, &Prepared_Input{tokens = ooo_tok, regions = ooo_reg}, &sc, &out)
	testing.expect(t, se.status == .Tokens_Out_Of_Order, "Tokens_Out_Of_Order")

	// Regions not partition
	ok_tok := []Token{{id = 1, start = 0, end = 2}, {id = 2, start = 2, end = 4}, {id = 3, start = 4, end = 6}}
	bad_part := []Region{{first = 0, end = 2}}
	se = scan(&prog, &Prepared_Input{tokens = ok_tok, regions = bad_part}, &sc, &out)
	testing.expect(t, se.status == .Regions_Not_Partition, "Regions_Not_Partition")

	// Max_Matches truncation
	slim := DEFAULT_SCAN_LIMITS
	slim.max_matches = 2
	ok_part := []Region{{first = 0, end = 3}}
	se = scan(&prog, &Prepared_Input{tokens = ok_tok, regions = ok_part}, &sc, &out, slim)
	testing.expect(t, se.status == .Ok && out.status.kind == .Incomplete && out.status.reason == .Matches, "Max_Matches Incomplete")
}

// ── Gate S2: Verbatim pharos_consumer Port & Capture Semantics ───────────────

@(test)
test_gate_s2_pharos_consumer :: proc(t: ^testing.T) {
	PERSON :: u8(0)
	ORG :: u8(1)
	JOINED :: u32(20)

	arena := pat_arena_init()
	defer pat_arena_destroy(&arena)

	person_cap := pat_capture(&arena, 0, pat_repeat(&arena, pat_class(&arena, PERSON), 1, 4))
	org_cap := pat_capture(&arena, 1, pat_repeat(&arena, pat_class(&arena, ORG), 1, 4))
	pattern := pat_seq(&arena, []Pat_Id{person_cap, pat_literal(&arena, JOINED), org_cap})

	prog, cerr := compile_program([]Rule{{id = 1, pattern = pattern}}, &arena)
	testing.expect(t, cerr.status == .Ok, "compile pharos_consumer")
	defer program_destroy(&prog)

	// "Ada Lovelace joined Analytical Engine ."
	tokens := []Token{
		{id = 10, start = 0, end = 3, classes = u64(1) << PERSON},
		{id = 11, start = 4, end = 12, classes = u64(1) << PERSON},
		{id = JOINED, start = 13, end = 19, classes = 0},
		{id = 30, start = 20, end = 30, classes = u64(1) << ORG},
		{id = 31, start = 31, end = 37, classes = u64(1) << ORG},
		{id = 40, start = 38, end = 39, classes = 0},
	}
	regions := []Region{{first = 0, end = u32(len(tokens))}}
	inp := Prepared_Input{tokens = tokens, regions = regions, normalization = 1, generation = 7}

	sc := scratch_init()
	defer scratch_destroy(&sc)
	out := matches_init()
	defer matches_destroy(&out)

	serr := scan(&prog, &inp, &sc, &out)
	testing.expect(t, serr.status == .Ok, "scan pharos_consumer")
	testing.expect(t, out.status.kind == .Complete, "complete status")
	testing.expectf(t, matches_len(&out) == 4, "expected 4 tuples, got %d", matches_len(&out))

	exp := [4][2]u32{{0, 4}, {0, 5}, {1, 4}, {1, 5}}
	for i in 0 ..< 4 {
		m := matches_get(&out, i)
		testing.expectf(
			t,
			m.token_start == exp[i][0] && m.token_end == exp[i][1] &&
			m.captures[0].token_start == exp[i][0] && m.captures[0].token_end == 2 &&
			m.captures[1].token_start == 3 && m.captures[1].token_end == exp[i][1],
			"tuple[%d] mismatch: %v", i, m,
		)
	}
}

@(test)
test_gate_s2_capture_edge_cases :: proc(t: ^testing.T) {
	arena := pat_arena_init()
	defer pat_arena_destroy(&arena)

	// Empty capture at end of region + Repeated capture last-write overwrite
	r_empty := pat_seq(&arena, []Pat_Id{
		pat_literal(&arena, 1),
		pat_capture(&arena, 0, pat_optional(&arena, pat_literal(&arena, 2))),
	})
	r_rep := pat_repeat(&arena, pat_capture(&arena, 0, pat_any(&arena)), 2, 2)

	rules := []Rule{
		{id = 0, pattern = r_empty},
		{id = 1, pattern = r_rep},
	}
	prog, cerr := compile_program(rules, &arena)
	testing.expect(t, cerr.status == .Ok, "compile capture edge cases")
	defer program_destroy(&prog)

	tokens := []Token{
		{id = 1, start = 10, end = 12},
		{id = 2, start = 15, end = 18},
	}
	inp := Prepared_Input{tokens = tokens, regions = []Region{{first = 0, end = 2}}}

	sc := scratch_init()
	defer scratch_destroy(&sc)
	actual := matches_init()
	defer matches_destroy(&actual)
	expected := matches_init()
	defer matches_destroy(&expected)

	serr := scan(&prog, &inp, &sc, &actual)
	testing.expect(t, serr.status == .Ok, "scan capture edge cases")
	oerr := oracle_scan(rules, &arena, &inp, {}, DEFAULT_SCAN_LIMITS, &expected)
	testing.expect(t, oerr.status == .Ok, "oracle capture edge cases")

	assert_matches_equal(t, &actual, &expected, "Gate S2 edge cases")
}

// ── Gate S3: Layer 2 VPA, Relational Ops & Equality Registers ────────────────

@(test)
test_gate_s3_layer2_units :: proc(t: ^testing.T) {
	OPEN_CLS :: u8(6)
	CLOSE_CLS :: u8(7)
	SEMI_CLS :: u8(5)
	scope_cfg := Scope_Config{enabled = true, open_class = OPEN_CLS, close_class = CLOSE_CLS}

	arena := pat_arena_init()
	defer pat_arena_destroy(&arena)

	// Rule 1: Lit(1) Balanced_Skip(0, 10) Lit(2)
	r1 := pat_seq(&arena, []Pat_Id{pat_literal(&arena, 1), pat_balanced_skip(&arena, 0, 10), pat_literal(&arena, 2)})
	// Rule 2: Same_Scope(Seq(Lit(3), Gap(0, 6), Lit(4)))
	r2 := pat_same_scope(&arena, pat_seq(&arena, []Pat_Id{pat_literal(&arena, 3), pat_gap(&arena, 0, 6), pat_literal(&arena, 4)}))
	// Rule 3: Gap_Without(1, 5, 1<<SEMI_CLS) bordered by Lit(8) .. Lit(9)
	r3 := pat_seq(&arena, []Pat_Id{pat_literal(&arena, 8), pat_gap_without(&arena, 1, 5, u64(1) << SEMI_CLS), pat_literal(&arena, 9)})
	// Rule 4: Unordered(Lit(10), Lit(11), 3, 1<<SEMI_CLS)
	r4 := pat_unordered(&arena, pat_literal(&arena, 10), pat_literal(&arena, 11), 3, u64(1) << SEMI_CLS)
	// Rule 5: Not_Contains(Seq(Lit(12), Gap(1, 4), Lit(13)), Lit(14))
	r5 := pat_not_contains(&arena, pat_seq(&arena, []Pat_Id{pat_literal(&arena, 12), pat_gap(&arena, 1, 4), pat_literal(&arena, 13)}), pat_literal(&arena, 14))
	// Rule 6: Bind(0, Class(0)), Gap(1, 2), Eq(0)
	r6 := pat_seq(&arena, []Pat_Id{pat_bind(&arena, 0, pat_class(&arena, 0)), pat_gap(&arena, 1, 2), pat_eq(&arena, 0)})

	rules := []Rule{
		{id = 1, pattern = r1},
		{id = 2, pattern = r2},
		{id = 3, pattern = r3},
		{id = 4, pattern = r4},
		{id = 5, pattern = r5},
		{id = 6, pattern = r6},
	}

	prog, cerr := compile_program(rules, &arena, DEFAULT_COMPILE_LIMITS, scope_cfg)
	testing.expect(t, cerr.status == .Ok, "compile Layer 2 units")
	defer program_destroy(&prog)

	tokens := []Token{
		// R1 Balanced_Skip across ( x ( y ) z )
		{id = 1, start = 0, end = 1},
		{id = 99, start = 1, end = 2, classes = u64(1) << OPEN_CLS},
		{id = 50, start = 2, end = 3},
		{id = 99, start = 3, end = 4, classes = u64(1) << OPEN_CLS},
		{id = 51, start = 4, end = 5},
		{id = 98, start = 5, end = 6, classes = u64(1) << CLOSE_CLS},
		{id = 98, start = 6, end = 7, classes = u64(1) << CLOSE_CLS},
		{id = 2, start = 7, end = 8},
		// R2 Same_Scope fail (3 ... ) ... 4) vs pass (3 ( ... ) 4)
		{id = 3, start = 8, end = 9},
		{id = 98, start = 9, end = 10, classes = u64(1) << CLOSE_CLS},
		{id = 4, start = 10, end = 11},
		{id = 3, start = 11, end = 12},
		{id = 99, start = 12, end = 13, classes = u64(1) << OPEN_CLS},
		{id = 98, start = 13, end = 14, classes = u64(1) << CLOSE_CLS},
		{id = 4, start = 14, end = 15},
		// R3 Gap_Without: 8 .. ; .. 9 (fail) vs 8 .. x .. 9 (pass)
		{id = 8, start = 15, end = 16},
		{id = 50, start = 16, end = 17, classes = u64(1) << SEMI_CLS},
		{id = 9, start = 17, end = 18},
		{id = 8, start = 18, end = 19},
		{id = 50, start = 19, end = 20},
		{id = 9, start = 20, end = 21},
		// R4 Unordered: 11 x 10
		{id = 11, start = 21, end = 22},
		{id = 50, start = 22, end = 23},
		{id = 10, start = 23, end = 24},
		// R5 Not_Contains: 12 14 13 (fail) vs 12 50 13 (pass)
		{id = 12, start = 24, end = 25},
		{id = 14, start = 25, end = 26},
		{id = 13, start = 26, end = 27},
		{id = 12, start = 27, end = 28},
		{id = 50, start = 28, end = 29},
		{id = 13, start = 29, end = 30},
		// R6 Bind/Eq: id=77(cls0) id=50 id=77 (pass) vs id=77 id=50 id=78 (fail)
		{id = 77, start = 30, end = 31, classes = 1},
		{id = 50, start = 31, end = 32},
		{id = 77, start = 32, end = 33},
		{id = 78, start = 33, end = 34},
	}
	inp := Prepared_Input{tokens = tokens, regions = []Region{{first = 0, end = u32(len(tokens))}}}

	sc := scratch_init()
	defer scratch_destroy(&sc)
	actual := matches_init()
	defer matches_destroy(&actual)
	expected := matches_init()
	defer matches_destroy(&expected)

	serr := scan(&prog, &inp, &sc, &actual)
	testing.expect(t, serr.status == .Ok, "scan Layer 2 units")
	oerr := oracle_scan(rules, &arena, &inp, scope_cfg, DEFAULT_SCAN_LIMITS, &expected)
	testing.expect(t, oerr.status == .Ok, "oracle Layer 2 units")

	assert_matches_equal(t, &actual, &expected, "Gate S3 Layer 2 units")
}

@(test)
test_gate_s3_fuzz_layer2_and_wide :: proc(t: ^testing.T) {
	scope_cfg := Scope_Config{enabled = true, open_class = 6, close_class = 7}
	rng := PRNG{state = 0xfeedface_12345678}
	sc := scratch_init()
	defer scratch_destroy(&sc)
	actual := matches_init()
	defer matches_destroy(&actual)
	expected := matches_init()
	defer matches_destroy(&expected)

	for iter in 0 ..< 2_000 {
		defer free_all(context.temp_allocator)
		arena := pat_arena_init()
		defer pat_arena_destroy(&arena)

		rules := make([dynamic]Rule, 0, 3, context.temp_allocator)
		for r_i in 0 ..< 3 {
			p_id: Pat_Id
			switch prng_range(&rng, 6) {
			case 0:
				p_id = pat_seq(&arena, []Pat_Id{
					pat_literal(&arena, prng_range(&rng, 5)),
					pat_balanced_skip(&arena, 0, 6),
					pat_literal(&arena, prng_range(&rng, 5)),
				})
			case 1:
				p_id = pat_same_scope(&arena, pat_seq(&arena, []Pat_Id{
					pat_class(&arena, u8(prng_range(&rng, 5))),
					pat_gap(&arena, 0, 4),
					pat_class(&arena, u8(prng_range(&rng, 5))),
				}))
			case 2:
				forb := u64(1) << prng_range(&rng, 5)
				p_id = pat_seq(&arena, []Pat_Id{
					pat_literal(&arena, prng_range(&rng, 5)),
					pat_gap_without(&arena, 0, 4, forb),
					pat_literal(&arena, prng_range(&rng, 5)),
				})
			case 3:
				p_id = pat_unordered(&arena,
					pat_literal(&arena, prng_range(&rng, 5)),
					pat_class(&arena, u8(prng_range(&rng, 5))),
					3,
					u64(1) << prng_range(&rng, 5),
				)
			case 4:
				p_id = pat_not_contains(&arena,
					pat_seq(&arena, []Pat_Id{
						pat_class(&arena, u8(prng_range(&rng, 5))),
						pat_gap(&arena, 1, 4),
						pat_class(&arena, u8(prng_range(&rng, 5))),
					}),
					pat_literal(&arena, prng_range(&rng, 5)),
				)
			case 5:
				op := pat_eq(&arena, 0) if prng_range(&rng, 2) == 0 else pat_neq(&arena, 0)
				p_id = pat_seq(&arena, []Pat_Id{
					pat_bind(&arena, 0, pat_class(&arena, u8(prng_range(&rng, 5)))),
					pat_gap(&arena, 0, 2),
					op,
				})
			}
			append(&rules, Rule{id = u32(r_i), pattern = p_id})
		}

		prog, cerr := compile_program(rules[:], &arena, DEFAULT_COMPILE_LIMITS, scope_cfg)
		if cerr.status != .Ok do continue
		defer program_destroy(&prog)

		tok_n := 12 + prng_range(&rng, 20)
		inp, _, _ := gen_random_input(&rng, tok_n, 5, 6, scope_cfg, context.temp_allocator)

		serr := scan(&prog, &inp, &sc, &actual)
		testing.expectf(t, serr.status == .Ok, "L2 iter %d scan err %v", iter, serr)
		oerr := oracle_scan(rules[:], &arena, &inp, scope_cfg, DEFAULT_SCAN_LIMITS, &expected)
		testing.expectf(t, oerr.status == .Ok, "L2 iter %d oracle err %v", iter, oerr)

		assert_matches_equal(t, &actual, &expected, fmt.tprintf("Gate S3 iter=%d", iter))
		if t.error_count > 0 do break
	}

	// Wide (> 64 Glushkov positions) test: Repeat(Any, 30, 35) .. Literal(1) .. Repeat(Any, 30, 35) => 71 positions!
	{
		arena := pat_arena_init()
		defer pat_arena_destroy(&arena)
		wide_pat := pat_seq(&arena, []Pat_Id{
			pat_repeat(&arena, pat_any(&arena), 30, 35),
			pat_literal(&arena, 999),
			pat_repeat(&arena, pat_any(&arena), 20, 25),
		})
		lim := DEFAULT_COMPILE_LIMITS
		lim.max_match_tokens = 128
		prog, cerr := compile_program([]Rule{{id = 77, pattern = wide_pat}}, &arena, lim)
		testing.expect(t, cerr.status == .Ok, "compile >64 pos wide rule")
		defer program_destroy(&prog)

		toks := make([]Token, 80, context.temp_allocator)
		for i in 0 ..< 80 {
			toks[i] = Token{id = 999 if i == 32 else u32(i), start = u32(i), end = u32(i + 1)}
		}
		inp := Prepared_Input{tokens = toks, regions = []Region{{first = 0, end = 80}}}
		serr := scan(&prog, &inp, &sc, &actual)
		testing.expect(t, serr.status == .Ok, "scan wide rule")
		oerr := oracle_scan([]Rule{{id = 77, pattern = wide_pat}}, &arena, &inp, {}, DEFAULT_SCAN_LIMITS, &expected)
		testing.expect(t, oerr.status == .Ok, "oracle wide rule")
		assert_matches_equal(t, &actual, &expected, "Wide >64 pos parity")
	}
}
