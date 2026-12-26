package ak_tests

import "core:mem"
import "core:testing"
import ak "../src"
import cold "../cold"

@(test)
ring_identities :: proc(t: ^testing.T) {
	for a in i64(-3)..=3 { for b in i64(-3)..=3 { for c in i64(-3)..=3 { for d in i64(-3)..=3 {
		x := ak.Octava{a, b, c, d}
		testing.expect(t, ak.oct_div_sqrt2(ak.oct_mul_sqrt2(x)) == x)
		testing.expect(t, ak.oct_mul_sqrt2(ak.oct_mul_sqrt2(x)) == x + x)
		testing.expect(t, ak.oct_conj(ak.oct_conj(x)) == x)
		u, v := ak.oct_norm_sq(x)
		testing.expect(t, ak.oct_mul(x, ak.oct_conj(x)) == ak.Octava{u, v, 0, -v})
		if ak.oct_is_div_sqrt2(x) { testing.expect(t, ak.oct_mul_sqrt2(ak.oct_div_sqrt2(x)) == x) }
	}}}}
}

@(test)
gates_undo_themselves :: proc(t: ^testing.T) {
	st: ak.State
	testing.expect(t, ak.state_init(&st, 4) == .OK_EXACT)
	for q in 0..<4 { ak.apply_H(&st, q); ak.apply_phase(&st, q, q + 1); ak.apply_CNOT(&st, q, (q + 3) & 3) }
	was := st
	for q in 0..<4 {
		testing.expect(t, ak.apply_H(&st, q) == .OK_EXACT && ak.apply_H(&st, q) == .OK_EXACT)
		testing.expect(t, ak.apply_X(&st, q) == .OK_EXACT && ak.apply_X(&st, q) == .OK_EXACT)
		for p in 0..<4 {
			if p == q { continue }
			testing.expect(t, ak.apply_CNOT(&st, q, p) == .OK_EXACT && ak.apply_CNOT(&st, q, p) == .OK_EXACT)
		}
		for _ in 0..<8 { ak.apply_phase(&st, q, 1) }
		testing.expect(t, ak.state_equal(&st, &was))
	}
}

@(test)
pauli_strings_multiply :: proc(t: ^testing.T) {
	st: ak.State
	testing.expect(t, ak.state_init(&st, 1) == .OK_EXACT)
	testing.expect(t, ak.apply_H(&st, 0) == .OK_EXACT && ak.apply_phase(&st, 0, 1) == .OK_EXACT)
	// Y = i*X*Z: Z first, then X, then a factor i = zeta^2
	y, xz := st, st
	testing.expect(t, ak.apply_pauli_str(&y, "Y") == .OK_EXACT)
	testing.expect(t, ak.apply_Z(&xz, 0) == .OK_EXACT && ak.apply_X(&xz, 0) == .OK_EXACT)
	for k in 0..<2 { testing.expect(t, y.amp[k] == ak.oct_mul_z(ak.oct_mul_z(xz.amp[k]))) }
	// all 1024 five-letter strings undo themselves
	want: ak.State
	testing.expect(t, ak.code5_encode(&want, 3) == .OK_EXACT)
	for x in 0..<32 {
		for z in 0..<32 {
			s := want
			testing.expect(t, ak.pauli_apply(&s, {u8(x), u8(z)}) == .OK_EXACT && ak.pauli_apply(&s, {u8(x), u8(z)}) == .OK_EXACT)
			testing.expect(t, ak.state_equal(&s, &want))
		}
	}
}

@(test)
lattice_follows_the_rule :: proc(t: ^testing.T) {
	// One block at (2, 4) in an even step, one that wraps around the corner in an odd step.
	for v in 0..<16 {
		a, b, c, d := v & 1, v >> 1 & 1, v >> 2 & 1, v >> 3 & 1
		a1 := a ~ (b & c) ~ d
		b1 := b ~ (c | a1)
		c1 := c ~ (a1 & b1)
		d1 := d ~ b1 ~ c1
		place :: proc(a, b, c, d: int, cells: [4]uint) -> u64 {
			return u64(a) << cells[0] | u64(b) << cells[1] | u64(c) << cells[2] | u64(d) << cells[3]
		}
		even := [4]uint{20, 21, 28, 29}
		testing.expect(t, ak.lattice_forward(place(a, b, c, d, even), 1) == place(d1, a1, b1, c1, even))
		odd := [4]uint{63, 56, 7, 0}
		start := ak.lattice_backward(place(a, b, c, d, odd), 1) // so that step 0 leads to the block, step 1 changes it
		testing.expect(t, ak.lattice_forward(start, 2) == place(d1, a1, b1, c1, odd))
	}
}

@(test)
question_edges :: proc(t: ^testing.T) {
	p := ak.Question_Set{m = 1, n = 0}
	d, s := ak.exact_minimax_depth(&p)
	testing.expect(t, d == 0 && s == .OK_EXACT)
	p = {m = 12, n = 16}
	for i in 0..<12 { p.signature[i] = 1 << uint(i) } // one candidate per question: 11 questions, whatever the plan
	e, _ := ak.exact_minimax_depth(&p)
	g, _ := ak.greedy_worst_depth(&p)
	f, _ := ak.fixed_worst_depth(&p)
	testing.expect(t, e == 11 && g == 11 && f == 11)
	for i in 0..<12 { p.signature[i] = u16(i) }
	e, _ = ak.exact_minimax_depth(&p)
	testing.expect(t, e == 4)
}

// Undoes one mixing step, which shows that it is a bijection of the root.
unmix :: proc(h, word: u64) -> u64 {
	inv :: proc(a: u64) -> u64 { x := a; for _ in 0..<6 { x *= 2 - a * x }; return x }
	z := h
	z = z ~ z >> 31 ~ z >> 62
	z *= inv(0x94d0_49bb_1331_11eb)
	z = z ~ z >> 27 ~ z >> 54
	z *= inv(0xbf58_476d_1ce4_e5b9)
	z = z ~ z >> 30 ~ z >> 60
	return (z - 0x9e37_79b9_7f4a_7c15) ~ word
}

@(test)
chain_runs_backwards :: proc(t: ^testing.T) {
	ch := ak.chain_init()
	for k in 0..<16 {
		before := ch.root
		r := ak.op_recoherence(&ch, k, .PROJECTED)
		h := unmix(r.origin_root, u64(r.metric_den_i64))
		h = unmix(h, u64(r.metric_num_i64))
		h = unmix(h, r.aux_u64)
		h = unmix(h, r.result_u64)
		h = unmix(h, u64(r.syndrome_or_depth_u16) | u64(r.fiber_count_u16) << 16 | u64(r.ops_u32) << 32)
		h = unmix(h, u64(r.organ) | u64(r.status) << 8 | u64(r.flags) << 16 | u64(r.magic) << 32)
		testing.expect(t, unmix(h, r.state_epoch) == before)
	}
}

@(test)
snapshot_edges :: proc(t: ^testing.T) {
	ch := ak.chain_init(9)
	r := [2]ak.Ak_Receipt_64{ak.op_code5(&ch, 3, {4, 0}), ak.op_recoherence(&ch, 99, .RAW)}
	buf: [64 + 2 * 64 + 32]u8
	testing.expect(t, cold.encode(buf[:], 9, r[:]))
	testing.expect(t, !cold.encode(buf[1:], 9, r[:]))
	back: [2]ak.Ak_Receipt_64
	n, v := cold.decode(buf[:], 9, back[:])
	testing.expect(t, n == 2 && v == .OK && back == r)
	// records swapped and the digest recomputed: the chain still shows it
	swapped := [2]ak.Ak_Receipt_64{r[1], r[0]}
	testing.expect(t, cold.encode(buf[:], 9, swapped[:]))
	_, v = cold.decode(buf[:], 9)
	testing.expect(t, v == .CHAIN)
	empty: [96]u8
	testing.expect(t, cold.encode(empty[:], 9, nil))
	n, v = cold.decode(empty[:], 9)
	testing.expect(t, n == 0 && v == .OK)
	_, v = cold.decode(nil, 9)
	testing.expect(t, v == .LENGTH)
	_, v = cold.load("C:/orraea-odin-target/anamnesis_kodi/no-such-file.bin", 9)
	testing.expect(t, v == .UNREADABLE)
}

@(test)
hot_calls_never_allocate :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	context.temp_allocator = context.allocator
	ch := ak.chain_init()
	for i in 0..<10_000 { r := ak.op_recoherence(&ch, i & 15, .REPAIRED); testing.expect(t, !ak.refused(r.status)) }
	testing.expect(t, track.total_allocation_count == 0)
}
