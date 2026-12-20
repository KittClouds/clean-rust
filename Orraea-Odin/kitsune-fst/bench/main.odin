package main

import "core:fmt"
import "core:os"
import "core:time"
import kitsune "kitsune:."

Rng :: struct { s: u64 }

rng_next :: proc(r: ^Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

run_lazy_compose_100k :: proc() {
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)

	t1_lower := kitsune.expr_atom(&u, kitsune.pred_range('a', 'z'), kitsune.Output_Fn{kind = .Offset, delta = -32})
	t1_other := kitsune.expr_atom(&u, kitsune.pred_from_ranges([]kitsune.Char_Range{{'0', '9'}, {'A', 'Z'}, {'_', '_'}, {' ', ' '}}), kitsune.Output_Fn{kind = .Echo})
	t1 := kitsune.expr_star(&u, kitsune.expr_union(&u, t1_lower, t1_other))

	t2_dig := kitsune.expr_atom(&u, kitsune.pred_range('0', '9'), kitsune.Output_Fn{kind = .Drop})
	t2_keep := kitsune.expr_atom(&u, kitsune.pred_from_ranges([]kitsune.Char_Range{{'A', 'Z'}, {'_', '_'}, {' ', ' '}}), kitsune.Output_Fn{kind = .Echo})
	t2 := kitsune.expr_star(&u, kitsune.expr_union(&u, t2_dig, t2_keep))

	t3_und := kitsune.expr_atom(&u, kitsune.pred_single('_'), kitsune.intern_const_out(&u, []rune{'-'}))
	t3_am  := kitsune.expr_atom(&u, kitsune.pred_range('A', 'M'), kitsune.Output_Fn{kind = .Offset, delta = 13})
	t3_nz  := kitsune.expr_atom(&u, kitsune.pred_range('N', 'Z'), kitsune.Output_Fn{kind = .Offset, delta = -13})
	t3_sp  := kitsune.expr_atom(&u, kitsune.pred_single(' '), kitsune.Output_Fn{kind = .Echo})
	t3 := kitsune.expr_star(&u, kitsune.expr_union(&u, t3_und, t3_am, t3_nz, t3_sp))

	t4_dash := kitsune.expr_atom(&u, kitsune.pred_single('-'), kitsune.intern_const_out(&u, []rune{'+'}))
	t4_rest := kitsune.expr_atom(&u, kitsune.pred_from_ranges([]kitsune.Char_Range{{'A', 'Z'}, {' ', ' '}}), kitsune.Output_Fn{kind = .Echo})
	t4 := kitsune.expr_star(&u, kitsune.expr_union(&u, t4_dash, t4_rest))

	pipe := kitsune.expr_compose(&u, kitsune.expr_compose(&u, t1, t2), kitsune.expr_compose(&u, t3, t4))

	eager := kitsune.eager_compile(&u, pipe)
	defer kitsune.eager_sft_destroy(&eager)

	N :: 100_000
	alphabet := []rune{'a', 'b', 'm', 'n', 'z', 'A', 'Z', '0', '5', '9', '_', ' '}
	input := make([]rune, N)
	defer delete(input)
	rng := Rng{s = 0xfeed_face_cafe_beef}
	for i in 0..<N {
		input[i] = alphabet[rng_next(&rng) % u64(len(alphabet))]
	}

	t0 := time.tick_now()
	l_out, l_ok := kitsune.lazy_transduce(&u, pipe, input)
	lazy_ns := i64(time.tick_since(t0))
	assert(l_ok)
	defer delete(l_out)

	t1_tick := time.tick_now()
	e_out, e_ok := kitsune.eager_transduce(&u, &eager, input)
	eager_ns := i64(time.tick_since(t1_tick))
	assert(e_ok && len(l_out) == len(e_out))
	defer delete(e_out)

	chk := u64(0)
	for r, i in l_out {
		assert(r == e_out[i])
		chk += u64(r)
	}
	fmt.printf("engine=kitsune scenario=lazy_compose_100k elapsed_ns=%d eager_ns=%d count=%d out_len=%d checksum=%d\n", lazy_ns, eager_ns, N, len(l_out), chk)
}

run_monoid_rope_5k :: proc() {
	dfa: kitsune.DFA_Transducer
	dfa.num_states = 3
	dfa.init_state = 0
	for b in 0..<256 {
		ch := u8(b)
		out_ch := ch - 32 if (ch >= 'a' && ch <= 'z') else ch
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
		if ch == '\n' {
			dfa.next_state[2][b] = 0; dfa.emits[2][b] = 1; dfa.out_byte[2][b] = '\n'
		} else {
			dfa.next_state[2][b] = 2; dfa.emits[2][b] = 0
		}
	}

	rng := Rng{s = 0xdead_c0de_f00d_1234}
	alphabet := []u8{'a', 'b', 'c', 'x', ' ', '#', '\n', '0', '9'}
	init_buf := make([]u8, 10_000)
	defer delete(init_buf)
	for i in 0..<len(init_buf) {
		init_buf[i] = alphabet[rng_next(&rng) % u64(len(alphabet))]
	}
	rope := kitsune.rope_init(&dfa, init_buf)
	defer kitsune.rope_destroy(&rope)
	rope.recomputed_nodes = 0

	patch := [16]u8{'h', 'e', 'l', 'l', 'o', ' ', 'w', 'o', 'r', 'l', 'd', '\n', 'a', 'b', 'c', '1'}
	t0 := time.tick_now()
	checksum := u64(0)
	for step in 0..<5_000 {
		cur_len := kitsune.rope_len(&rope)
		if (step % 2) == 0 || cur_len < 64 {
			pos := u32(rng_next(&rng) % u64(cur_len + 1))
			plen := 1 + int(rng_next(&rng) % 16)
			kitsune.rope_insert(&rope, pos, patch[:plen])
		} else {
			pos := u32(rng_next(&rng) % u64(cur_len))
			dlen := 1 + u32(rng_next(&rng) % u64(min(16, int(cur_len - pos))))
			kitsune.rope_delete(&rope, pos, dlen)
		}
		st, olen := kitsune.rope_summary_query(&rope)
		checksum = (checksum * 131) ~ (u64(st) << 32) ~ u64(olen)
	}
	elapsed := i64(time.tick_since(t0))
	st, olen := kitsune.rope_summary_query(&rope)
	fmt.printf("engine=kitsune scenario=monoid_rope_5k elapsed_ns=%d count=5000 checksum=%d final_len=%d out_len=%d end_state=%d recomputed_nodes=%d\n",
		elapsed, checksum, kitsune.rope_len(&rope), olen, st, rope.recomputed_nodes)
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: kitsune-fst-bench <lazy_compose_100k|monoid_rope_5k>")
		os.exit(1)
	}
	switch os.args[1] {
	case "lazy_compose_100k":
		run_lazy_compose_100k()
	case "monoid_rope_5k":
		run_monoid_rope_5k()
	case:
		fmt.eprintln("unknown scenario:", os.args[1])
		os.exit(1)
	}
}
