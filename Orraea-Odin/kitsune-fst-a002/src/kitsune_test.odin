package kitsune_fst_a002

import "core:bytes"
import "core:slice"
import "core:testing"

Test_Rng :: struct { s: u64 }
trng_next :: proc(r: ^Test_Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

@(test)
test_eba_algebra_and_minterm_partition :: proc(t: ^testing.T) {
	p_alpha := pred_range('a', 'z')
	defer pred_destroy(&p_alpha)
	p_upper := pred_range('A', 'Z')
	defer pred_destroy(&p_upper)
	p_mid   := pred_range('m', 'z')
	defer pred_destroy(&p_mid)
	p_uni   := pred_range(0x03b1, 0x03c9) // Greek lowercase alpha..omega
	defer pred_destroy(&p_uni)

	p_or := pred_or(p_alpha, p_mid)
	defer pred_destroy(&p_or)
	testing.expect(t, pred_equals(p_or, p_alpha))

	p_diff := pred_diff(p_alpha, p_mid)
	defer pred_destroy(&p_diff)
	p_expect := pred_range('a', 'l')
	defer pred_destroy(&p_expect)
	testing.expect(t, pred_equals(p_diff, p_expect))

	p_not_a := pred_not(p_alpha)
	defer pred_destroy(&p_not_a)
	p_rejoin := pred_or(p_alpha, p_not_a)
	defer pred_destroy(&p_rejoin)
	p_full := pred_full()
	defer pred_destroy(&p_full)
	testing.expect(t, pred_equals(p_rejoin, p_full))

	ms := pred_minterms([]Pred{p_alpha, p_mid, p_upper, p_uni})
	defer minterms_destroy(ms)
	// Verify complete disjoint cover of sample scalars across entire Unicode range
	samples := []rune{0, 'A', 'Z', 'a', 'l', 'm', 'z', 0x03b1, 0x03c9, RUNE_MAX}
	for r in samples {
		hits := 0
		for m in ms {
			if pred_matches(m.pred, r) {
				hits += 1
				testing.expect(t, ((m.mask & 1) != 0) == pred_matches(p_alpha, r))
				testing.expect(t, ((m.mask & 2) != 0) == pred_matches(p_mid, r))
				testing.expect(t, ((m.mask & 4) != 0) == pred_matches(p_upper, r))
				testing.expect(t, ((m.mask & 8) != 0) == pred_matches(p_uni, r))
			}
		}
		testing.expectf(t, hits == 1, "expected minterms to cover rune %v cleanly, got %d hits", r, hits)
	}
}

@(test)
test_lazy_four_stage_compose_10000_streams :: proc(t: ^testing.T) {
	u := universe_init()
	defer universe_destroy(&u)

	// Stage 1: lowercase [a-z] -> uppercase [A-Z] (Offset -32), other [0-9A-Z_ ] -> Echo
	t1_lower := expr_atom(&u, pred_range('a', 'z'), Output_Fn{kind = .Offset, delta = -32})
	t1_other := expr_atom(&u, pred_from_ranges([]Char_Range{{'0', '9'}, {'A', 'Z'}, {'_', '_'}, {' ', ' '}}), Output_Fn{kind = .Echo})
	t1 := expr_star(&u, expr_union(&u, t1_lower, t1_other))

	// Stage 2: strip digits [0-9] -> Drop, keep [A-Z_ ] -> Echo
	t2_dig := expr_atom(&u, pred_range('0', '9'), Output_Fn{kind = .Drop})
	t2_keep := expr_atom(&u, pred_from_ranges([]Char_Range{{'A', 'Z'}, {'_', '_'}, {' ', ' '}}), Output_Fn{kind = .Echo})
	t2 := expr_star(&u, expr_union(&u, t2_dig, t2_keep))

	// Stage 3: replace '_' -> '-', shift [A-M] -> +13, [N-Z] -> -13, space -> space (ROT13!)
	t3_und := expr_atom(&u, pred_single('_'), intern_const_out(&u, []rune{'-'}))
	t3_am  := expr_atom(&u, pred_range('A', 'M'), Output_Fn{kind = .Offset, delta = 13})
	t3_nz  := expr_atom(&u, pred_range('N', 'Z'), Output_Fn{kind = .Offset, delta = -13})
	t3_sp  := expr_atom(&u, pred_single(' '), Output_Fn{kind = .Echo})
	t3 := expr_star(&u, expr_union(&u, t3_und, t3_am, t3_nz, t3_sp))

	// Stage 4: replace '-' -> '+', Echo [A-Z ]
	t4_dash := expr_atom(&u, pred_single('-'), intern_const_out(&u, []rune{'+'}))
	t4_rest := expr_atom(&u, pred_from_ranges([]Char_Range{{'A', 'Z'}, {' ', ' '}}), Output_Fn{kind = .Echo})
	t4 := expr_star(&u, expr_union(&u, t4_dash, t4_rest))

	// Composed 4-stage lazy pipeline AST (graphless!)
	pipe := expr_compose(&u, expr_compose(&u, t1, t2), expr_compose(&u, t3, t4))

	// Compile eager reference oracle once + persistent lazy memoized DFA
	eager := eager_compile(&u, pipe)
	defer eager_sft_destroy(&eager)
	lazy_dfa := lazy_sft_init(&u, pipe)
	defer lazy_sft_destroy(&lazy_dfa)

	alphabet := []rune{'a', 'b', 'm', 'n', 'z', 'A', 'Z', '0', '5', '9', '_', ' ', '!'}
	rng := Test_Rng{s = 0xfeed_face_cafe_beef}
	in_buf := make([dynamic]rune, 0, 32)
	defer delete(in_buf)

	for _ in 0..<10_000 {
		clear(&in_buf)
		ln := int(trng_next(&rng) % 24)
		for _ in 0..<ln {
			idx := int(trng_next(&rng) % u64(len(alphabet)))
			// Keep invalid '!' rare so both accept and reject paths are covered
			if idx == len(alphabet) - 1 && (trng_next(&rng) % 8) != 0 {
				idx = 0
			}
			append(&in_buf, alphabet[idx])
		}
		l_out, l_ok := lazy_transduce(&u, pipe, in_buf[:])
		m_out, m_ok := lazy_sft_transduce(&u, &lazy_dfa, in_buf[:])
		e_out, e_ok := eager_transduce(&u, &eager, in_buf[:])
		testing.expect(t, l_ok == e_ok && m_ok == e_ok)
		if l_ok {
			testing.expect(t, len(l_out) == len(e_out) && len(m_out) == len(e_out))
			for j in 0..<len(l_out) {
				testing.expect(t, l_out[j] == e_out[j] && m_out[j] == e_out[j])
			}
		}
		delete(l_out)
		delete(m_out)
		delete(e_out)
	}
}

@(test)
test_aci_and_bisimulation_equivalence :: proc(t: ^testing.T) {
	u := universe_init()
	defer universe_destroy(&u)

	a := expr_atom(&u, pred_single('a'), Output_Fn{kind = .Echo})
	b := expr_atom(&u, pred_single('b'), Output_Fn{kind = .Echo})
	c := expr_atom(&u, pred_single('c'), Output_Fn{kind = .Echo})

	e1 := expr_star(&u, expr_union(&u, a, b, a))
	e2 := expr_star(&u, expr_union(&u, b, a))
	testing.expect(t, e1 == e2) // Exact ACI intern identity
	testing.expect(t, expr_equiv(&u, e1, e2))

	cat1 := expr_concat(&u, expr_concat(&u, a, b), c)
	cat2 := expr_concat(&u, a, expr_concat(&u, b, c))
	testing.expect(t, cat1 == cat2)
	testing.expect(t, expr_equiv(&u, cat1, cat2))

	// Distinct expressions MUST fail bisimulation: (a|b)* vs a*
	star_a := expr_star(&u, a)
	testing.expect(t, !expr_equiv(&u, e1, star_a))

	// Semantically equal despite distinct AST shape: [a-z]+ == [a-l]([a-z])* | [m-z]([a-z])*
	az := expr_atom(&u, pred_range('a', 'z'), Output_Fn{kind = .Echo})
	al := expr_atom(&u, pred_range('a', 'l'), Output_Fn{kind = .Echo})
	mz := expr_atom(&u, pred_range('m', 'z'), Output_Fn{kind = .Echo})
	plus_az := expr_concat(&u, az, expr_star(&u, az))
	split_az := expr_union(&u, expr_concat(&u, al, expr_star(&u, az)), expr_concat(&u, mz, expr_star(&u, az)))
	testing.expect(t, expr_equiv(&u, plus_az, split_az))
}

@(test)
test_bidirectional_lenses_getput_putget_fuzz :: proc(t: ^testing.T) {
	// Source format: "<lower_key><spaces><digits><tag_spaces>"; View format: "<UPPER_KEY>:<digits>"
	lower_cls: Byte_Class
	for ch in 'a'..='z' { lower_cls += {u8(ch)} }
	space_cls: Byte_Class
	space_cls += {' '}
	digit_cls: Byte_Class
	for ch in '0'..='9' { digit_cls += {u8(ch)} }
	tag_cls: Byte_Class
	tag_cls += {' ', '#'}

	to_upper := proc(b: u8) -> u8 { return b - 32 }
	to_lower := proc(b: u8) -> u8 { return b + 32 }

	// Build structured lens preserving concrete whitespace & trailing '#' tags across view edits
	l := lens_concat(
		lens_map_byte(lower_cls, to_upper, to_lower),
		lens_concat(
			lens_del(space_cls, []u8{' '}),
			lens_concat(
				lens_ins([]u8{':'}),
				lens_concat(
					lens_copy(digit_cls),
					lens_del(tag_cls, []u8{' ', '#'}),
				),
			),
		),
	)
	defer lens_destroy(l)

	rng := Test_Rng{s = 0x1234_5678_9abc_def0}
	src := make([dynamic]u8)
	edited := make([dynamic]u8)
	defer { delete(src); delete(edited) }

	for _ in 0..<1_000 {
		clear(&src)
		klen := 1 + int(trng_next(&rng) % 6)
		for _ in 0..<klen { append(&src, u8('a' + (trng_next(&rng) % 26))) }
		slen := 1 + int(trng_next(&rng) % 4)
		for _ in 0..<slen { append(&src, u8(' ')) }
		dlen := 1 + int(trng_next(&rng) % 5)
		for _ in 0..<dlen { append(&src, u8('0' + (trng_next(&rng) % 10))) }
		tlen := int(trng_next(&rng) % 4)
		for _ in 0..<tlen { append(&src, u8('#' if (trng_next(&rng) & 1) == 0 else ' ')) }

		view, ok_g := lens_get(l, src[:])
		testing.expect(t, ok_g)

		// 1. GetPut law: put(s, get(s)) == s
		roundtrip, ok_gp := lens_put(l, src[:], view)
		testing.expect(t, ok_gp && bytes.equal(roundtrip, src[:]))
		delete(view)
		delete(roundtrip)

		// 2. PutGet law across edited view v'
		clear(&edited)
		eklen := 1 + int(trng_next(&rng) % 6)
		for _ in 0..<eklen { append(&edited, u8('A' + (trng_next(&rng) % 26))) }
		append(&edited, u8(':'))
		edlen := 1 + int(trng_next(&rng) % 5)
		for _ in 0..<edlen { append(&edited, u8('0' + (trng_next(&rng) % 10))) }

		updated_src, ok_p := lens_put(l, src[:], edited[:])
		testing.expect(t, ok_p)
		view2, ok_g2 := lens_get(l, updated_src)
		testing.expect(t, ok_g2 && bytes.equal(view2, edited[:]))
		// Untouched metadata tail & spacing preserved when non-empty!
		delete(updated_src)
		delete(view2)
	}
}

@(test)
test_monoid_rope_5000_midstream_edits :: proc(t: ^testing.T) {
	// 4-state DFA transducer:
	//   State 0: normal (whitespace -> drop & goto State 1; '#' -> drop & goto State 2; else uppercase & emit)
	//   State 1: collapsed single space (whitespace -> drop; '#' -> drop & goto State 2; else emit ' ', switch to 0?)
	// Simpler 3-state exact transducer (pure Mealy emitting 0 or 1 byte per input byte):
	//   State 0: ground (' ' -> emit '_', State 1; '#' -> drop, State 2; [a-z] -> uppercase, State 0; other -> echo, State 0)
	//   State 1: skipping extra spaces (' ' -> drop, State 1; '#' -> drop, State 2; other -> process as State 0 & go 0)
	//   State 2: in '#...\n' comment ('\n' -> emit '\n', State 0; anything else -> drop, State 2)
	dfa: DFA_Transducer
	dfa.num_states = 3
	dfa.init_state = 0
	for b in 0..<256 {
		ch := u8(b)
		out_ch := ch - 32 if (ch >= 'a' && ch <= 'z') else ch
		// State 0 & State 1 default transitions for non-space non-'#'
		if ch == ' ' {
			dfa.next_state[0][b] = 1; dfa.emits[0][b] = 1; dfa.out_byte[0][b] = '_'
			dfa.next_state[1][b] = 1; dfa.emits[1][b] = 0
		} else if ch == '#' {
			dfa.next_state[0][b] = 2; dfa.emits[0][b] = 0
			dfa.next_state[1][b] = 2; dfa.emits[1][b] = 0
		} else {
			dfa.next_state[0][b] = 0; dfa.emits[0][b] = 1; dfa.out_byte[0][b] = out_ch
			dfa.next_state[1][b] = 0; dfa.emits[1][b] = 1; dfa.out_byte[1][b] = out_ch
		}
		// State 2: comment until '\n'
		if ch == '\n' {
			dfa.next_state[2][b] = 0; dfa.emits[2][b] = 1; dfa.out_byte[2][b] = '\n'
		} else {
			dfa.next_state[2][b] = 2; dfa.emits[2][b] = 0
		}
	}

	rng := Test_Rng{s = 0xdead_c0de_f00d_1234}
	alphabet := []u8{'a', 'b', 'c', 'x', ' ', '#', '\n', '0', '9'}
	oracle_buf := make([dynamic]u8, 0, 8192)
	defer delete(oracle_buf)
	for _ in 0..<4096 {
		append(&oracle_buf, alphabet[trng_next(&rng) % u64(len(alphabet))])
	}

	rope := rope_init(&dfa, oracle_buf[:])
	defer rope_destroy(&rope)
	rope.recomputed_nodes = 0 // Count purely mid-stream patch recomputations

	patch_buf := make([dynamic]u8, 0, 32)
	defer delete(patch_buf)

	for step in 0..<5_000 {
		op := trng_next(&rng) % 2
		if op == 0 || len(oracle_buf) < 64 {
			pos := u32(trng_next(&rng) % u64(len(oracle_buf) + 1))
			plen := 1 + int(trng_next(&rng) % 16)
			clear(&patch_buf)
			for _ in 0..<plen {
				append(&patch_buf, alphabet[trng_next(&rng) % u64(len(alphabet))])
			}
			rope_insert(&rope, pos, patch_buf[:])
			// Mirror in flat oracle
			old_len := len(oracle_buf)
			resize(&oracle_buf, old_len + plen)
			if int(pos) < old_len {
				copy(oracle_buf[int(pos) + plen:], oracle_buf[int(pos) : old_len])
			}
			copy(oracle_buf[int(pos) : int(pos) + plen], patch_buf[:])
		} else {
			pos := u32(trng_next(&rng) % u64(len(oracle_buf)))
			dlen := 1 + u32(trng_next(&rng) % u64(min(16, len(oracle_buf) - int(pos))))
			rope_delete(&rope, pos, dlen)
			old_len := len(oracle_buf)
			end := int(pos + dlen)
			if end < old_len {
				copy(oracle_buf[int(pos):], oracle_buf[end:])
			}
			resize(&oracle_buf, old_len - int(dlen))
		}

		testing.expect(t, int(rope_len(&rope)) == len(oracle_buf))
		r_state, r_olen := rope_summary_query(&rope)
		e_out, e_state := dfa_transduce_eager(&dfa, oracle_buf[:])
		testing.expect(t, r_state == e_state && int(r_olen) == len(e_out))
		if step % 100 == 0 || step == 4_999 {
			r_out := rope_transduce(&rope)
			testing.expect(t, bytes.equal(r_out, e_out))
			delete(r_out)
		}
		delete(e_out)
	}

	// Verify O(log N) amortized summary recomputation count (on ~4KB rope height ~7 -> <= 20 nodes/edit)
	avg_recomputed := f64(rope.recomputed_nodes) / 5000.0
	testing.expectf(t, avg_recomputed <= 24.0, "expected O(log N) rope recompute <= 24, got %.2f", avg_recomputed)
	_ = slice.sort // quiet unused import if any
}
