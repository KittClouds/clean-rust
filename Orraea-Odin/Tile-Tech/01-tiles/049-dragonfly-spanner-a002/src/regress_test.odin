package dragonfly_spanner_a002

import "core:fmt"
import "core:testing"

// Regression tests for the defects fixed in a002.

@(private = "file")
same_tokens :: proc(n: int) -> Prepared_Input {
	toks := make([]Token, n, context.temp_allocator)
	for &tok, i in toks { tok = Token{id = u32(i), start = u32(i), end = u32(i + 1), classes = 1} }
	regs := make([]Region, 1, context.temp_allocator)
	regs[0] = Region{first = 0, end = u32(n)}
	return Prepared_Input{tokens = toks, regions = regs}
}

@(test)
test_a002_wide_gaps_around_capture :: proc(t: ^testing.T) {
	arena := pat_arena_init()
	defer pat_arena_destroy(&arena)
	defer free_all(context.temp_allocator)
	c0 := pat_class(&arena, 0)
	rules := []Rule{{id = 1, pattern = pat_seq(&arena, {c0, pat_gap(&arena, 0, 24), pat_capture(&arena, 0, pat_any(&arena)), pat_gap(&arena, 0, 24), c0})}}
	prog, cerr := compile_program(rules, &arena)
	testing.expect_value(t, cerr.status, Compile_Status.Ok)
	defer program_destroy(&prog)
	inp := same_tokens(24)
	sc := scratch_init()
	defer scratch_destroy(&sc)
	got, want := matches_init(), matches_init()
	defer { matches_destroy(&got); matches_destroy(&want) }
	lim := DEFAULT_SCAN_LIMITS
	lim.max_work = 200_000
	scan(&prog, &inp, &sc, &got, lim)
	oracle_scan(rules, &arena, &inp, {}, DEFAULT_SCAN_LIMITS, &want)
	testing.expect_value(t, matches_len(&got), 2024)
	assert_matches_equal(t, &got, &want, "wide gaps")
}

@(test)
test_a002_repeated_windows_are_reported_once :: proc(t: ^testing.T) {
	arena := pat_arena_init()
	defer pat_arena_destroy(&arena)
	defer free_all(context.temp_allocator)
	c0 := pat_class(&arena, 0)
	gap := pat_gap(&arena, 0, 28)
	rules := []Rule{{id = 1, pattern = pat_seq(&arena, {gap, c0, gap, c0})}}
	prog, cerr := compile_program(rules, &arena)
	testing.expect_value(t, cerr.status, Compile_Status.Ok)
	defer program_destroy(&prog)
	N :: 200
	inp := same_tokens(N)
	sc := scratch_init()
	defer scratch_destroy(&sc)
	got := matches_init()
	defer matches_destroy(&got)
	scan(&prog, &inp, &sc, &got)
	want := 0
	for n in 2 ..= 58 { want += N - n + 1 }
	testing.expect_value(t, matches_len(&got), want)
	for i in 1 ..< matches_len(&got) {
		a, b := matches_get(&got, i - 1), matches_get(&got, i)
		testing.expect(t, a.token_start != b.token_start || a.token_end != b.token_end, "same match twice")
	}
}

@(private = "file")
random_item :: proc(p: ^PRNG, arena: ^Pattern_Arena, slots: u32) -> Pat_Id {
	leaf :: proc(p: ^PRNG, arena: ^Pattern_Arena) -> Pat_Id {
		switch prng_range(p, 4) {
		case 0: return pat_any(arena)
		case 1: return pat_literal(arena, prng_range(p, 3))
		}
		return pat_class(arena, u8(prng_range(p, 2)))
	}
	cap :: proc(p: ^PRNG, arena: ^Pattern_Arena, slots: u32) -> Pat_Id {
		body := leaf(p, arena)
		switch prng_range(p, 4) {
		case 0: body = pat_repeat(arena, body, 1, 1 + prng_range(p, 3))
		case 1: body = pat_seq(arena, {body, pat_gap(arena, 0, 2)})
		}
		return pat_capture(arena, u8(prng_range(p, slots)), body)
	}
	switch prng_range(p, 9) {
	case 0: return leaf(p, arena)
	case 1: return pat_gap(arena, 0, 1 + prng_range(p, 4))
	case 2: return pat_optional(arena, cap(p, arena, slots))
	case 3: return pat_repeat(arena, cap(p, arena, slots), prng_range(p, 2), 2 + prng_range(p, 2))
	case 4: return pat_alt(arena, {cap(p, arena, slots), cap(p, arena, slots)})
	case 5: return pat_alt(arena, {cap(p, arena, slots), pat_seq(arena, {leaf(p, arena), cap(p, arena, slots)})})
	case 6: return pat_repeat(arena, pat_alt(arena, {cap(p, arena, slots), leaf(p, arena)}), 1, 3)
	}
	return cap(p, arena, slots)
}

// Few token kinds and up to eight capture slots, so most windows have many paths.
@(test)
test_a002_ambiguous_captures_vs_oracle :: proc(t: ^testing.T) {
	rng := PRNG{state = 0xa002_0002}
	sc := scratch_init()
	defer scratch_destroy(&sc)
	got, want := matches_init(), matches_init()
	defer { matches_destroy(&got); matches_destroy(&want) }
	checked, with_captures, many_slots := 0, 0, 0
	for ci in 0 ..< 6000 {
		defer free_all(context.temp_allocator)
		arena := pat_arena_init()
		defer pat_arena_destroy(&arena)
		slots := u32(1 + ci % 8)
		items: [9]Pat_Id
		n := 2 + int(prng_range(&rng, 3 if slots < 6 else 8))
		for &it in items[:n] { it = random_item(&rng, &arena, slots) }
		if slots == 8 && ci % 16 == 7 { // every slot at once, each optional
			n = 8
			for &it, s in items[:n] { it = pat_optional(&arena, pat_capture(&arena, u8(s), pat_any(&arena))) }
		}
		rules := []Rule{{id = 7, pattern = pat_seq(&arena, items[:n])}}
		prog, cerr := compile_program(rules, &arena)
		if cerr.status != .Ok { continue }
		defer program_destroy(&prog)
		inp, _, _ := gen_random_input(&rng, 4 + prng_range(&rng, 7), 3, 2, {}, context.temp_allocator)
		scan(&prog, &inp, &sc, &got)
		oracle_scan(rules, &arena, &inp, {}, DEFAULT_SCAN_LIMITS, &want)
		assert_matches_equal(t, &got, &want, fmt.tprintf("ambiguous case %d", ci))
		if t.error_count > 0 { return }
		checked += 1
		if prog.rules[0].slots > 0 && len(prog.rules[0].aux_arena.nodes) == 0 && matches_len(&got) > 0 {
			with_captures += 1
			many_slots += 1 if prog.rules[0].slots >= 6 else 0
		}
	}
	testing.expectf(t, checked > 3000 && with_captures > 1500 && many_slots > 300, "weak test: checked=%d captures=%d many_slots=%d", checked, with_captures, many_slots)
}

@(test)
test_a002_registers_do_not_duplicate_matches :: proc(t: ^testing.T) {
	rng := PRNG{state = 0xa002_0003}
	sc := scratch_init()
	defer scratch_destroy(&sc)
	got, want := matches_init(), matches_init()
	defer { matches_destroy(&got); matches_destroy(&want) }
	found := 0
	for ci in 0 ..< 3000 {
		defer free_all(context.temp_allocator)
		arena := pat_arena_init()
		defer pat_arena_destroy(&arena)
		leaf :: proc(p: ^PRNG, arena: ^Pattern_Arena) -> Pat_Id {
			return pat_any(arena) if prng_range(p, 2) == 0 else pat_class(arena, u8(prng_range(p, 2)))
		}
		body := pat_alt(&arena, {
			pat_bind(&arena, 0, leaf(&rng, &arena)),
			pat_bind(&arena, u8(prng_range(&rng, 2)), leaf(&rng, &arena)),
			leaf(&rng, &arena),
		})
		if ci % 3 != 0 {
			op := pat_eq(&arena, 0) if prng_range(&rng, 2) == 0 else pat_neq(&arena, 1)
			body = pat_seq(&arena, {body, pat_gap(&arena, 0, prng_range(&rng, 3)), pat_alt(&arena, {op, leaf(&rng, &arena)})})
		}
		if ci % 5 == 0 { body = pat_capture(&arena, 0, body) }
		rules := []Rule{{id = 3, pattern = body}}
		prog, cerr := compile_program(rules, &arena)
		if cerr.status != .Ok { continue }
		defer program_destroy(&prog)
		inp, _, _ := gen_random_input(&rng, 1 + prng_range(&rng, 8), 3, 2, {}, context.temp_allocator)
		scan(&prog, &inp, &sc, &got)
		oracle_scan(rules, &arena, &inp, {}, DEFAULT_SCAN_LIMITS, &want)
		assert_matches_equal(t, &got, &want, fmt.tprintf("register case %d", ci))
		if t.error_count > 0 { return }
		found += matches_len(&got)
	}
	testing.expectf(t, found > 5000, "weak test: %d matches", found)
}
