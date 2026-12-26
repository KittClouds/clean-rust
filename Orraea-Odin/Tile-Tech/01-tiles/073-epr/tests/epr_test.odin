package epr_tests

import "core:mem"
import "core:testing"
import ep "../src"
import cold "../cold"

@(test)
ring_identities :: proc(t: ^testing.T) {
	for a in i64(-3)..=3 { for b in i64(-3)..=3 { for c in i64(-3)..=3 { for d in i64(-3)..=3 {
		x := ep.Octava{a, b, c, d}
		testing.expect(t, ep.oct_div_sqrt2(ep.oct_mul_sqrt2(x)) == x)
		testing.expect(t, ep.oct_mul_sqrt2(ep.oct_mul_sqrt2(x)) == x + x)
		testing.expect(t, ep.oct_conj(ep.oct_conj(x)) == x)
		u, v := ep.oct_norm_sq(x)
		testing.expect(t, ep.oct_mul(x, ep.oct_conj(x)) == ep.Octava{u, v, 0, -v})
		if ep.oct_is_div_sqrt2(x) { testing.expect(t, ep.oct_mul_sqrt2(ep.oct_div_sqrt2(x)) == x) }
	}}}}
}

@(test)
gates_undo_themselves :: proc(t: ^testing.T) {
	st: ep.State
	testing.expect(t, ep.state_init(&st, 4) == .OK)
	for q in 0..<4 { ep.apply_H(&st, q); ep.apply_phase(&st, q, q + 1); ep.apply_CNOT(&st, q, (q + 3) & 3) }
	was := st
	for q in 0..<4 {
		testing.expect(t, ep.apply_H(&st, q) == .OK && ep.apply_H(&st, q) == .OK)
		testing.expect(t, ep.apply_X(&st, q) == .OK && ep.apply_X(&st, q) == .OK)
		for p in 0..<4 {
			if p == q { continue }
			testing.expect(t, ep.apply_CNOT(&st, q, p) == .OK && ep.apply_CNOT(&st, q, p) == .OK)
		}
		for _ in 0..<8 { ep.apply_phase(&st, q, 1) }
		testing.expect(t, ep.state_equal(&st, &was))
	}
}

@(test)
directions_are_complete :: proc(t: ^testing.T) {
	for d, i in ep.DIRECTION {
		length: ep.Real
		for x in d { length += ep.real_mul(x, x) }
		testing.expect(t, length == {2, 0})
		opposite, same := 0, 0
		for e in ep.DIRECTION {
			same += int(e == d)
			opposite += int(e[0] == -d[0] && e[1] == -d[1] && e[2] == -d[2])
		}
		testing.expectf(t, same == 1 && opposite == 1, "direction %d", i)
	}
}

@(test)
singlet_is_the_same_from_all_sides :: proc(t: ^testing.T) {
	st: ep.State
	testing.expect(t, ep.prepare_singlet(&st, 2) == .OK)
	c := ep.correlation(&st, 0, 1)
	one := i64(1) << uint(c.sde)
	for i in 0..<3 {
		for j in 0..<3 { testing.expect(t, c.t[i][j] == {-one if i == j else 0, 0}) }
	}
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
	ch := ep.chain_init()
	for k in 0..=8 {
		before := ch.root
		r := ep.op_werner(&ch, k * 8)
		h := unmix(r.origin_root, u64(r.value_v_i64))
		h = unmix(h, u64(r.value_u_i64))
		h = unmix(h, r.aux_u64)
		h = unmix(h, r.result_u64)
		h = unmix(h, u64(u32(r.den_shift_i32)) | u64(r.ops_u32) << 32)
		h = unmix(h, u64(r.organ) | u64(r.status) << 8 | u64(r.flags) << 16 | u64(r.magic) << 32)
		testing.expect(t, unmix(h, r.state_epoch) == before)
	}
}

@(test)
snapshot_edges :: proc(t: ^testing.T) {
	ch := ep.chain_init(9)
	r := [2]ep.Epr_Receipt_64{ep.op_swap(&ch, 3), ep.op_werner(&ch, 99)}
	buf: [64 + 2 * 64 + 32]u8
	testing.expect(t, cold.encode(buf[:], 9, r[:]))
	testing.expect(t, !cold.encode(buf[1:], 9, r[:]))
	back: [2]ep.Epr_Receipt_64
	n, v := cold.decode(buf[:], 9, back[:])
	testing.expect(t, n == 2 && v == .OK && back == r)
	// records swapped and the digest recomputed: the chain still shows it
	swapped := [2]ep.Epr_Receipt_64{r[1], r[0]}
	testing.expect(t, cold.encode(buf[:], 9, swapped[:]))
	_, v = cold.decode(buf[:], 9)
	testing.expect(t, v == .CHAIN)
	empty: [96]u8
	testing.expect(t, cold.encode(empty[:], 9, nil))
	n, v = cold.decode(empty[:], 9)
	testing.expect(t, n == 0 && v == .OK)
	_, v = cold.decode(nil, 9)
	testing.expect(t, v == .LENGTH)
	_, v = cold.load("C:/orraea-odin-target/epr/no-such-file.bin", 9)
	testing.expect(t, v == .UNREADABLE)
}

@(test)
hot_calls_never_allocate :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	context.temp_allocator = context.allocator
	ch := ep.chain_init()
	for i in 0..<10_000 { r := ep.op_swap(&ch, i & 3); testing.expect(t, !ep.refused(r.status)) }
	testing.expect(t, track.total_allocation_count == 0)
}
