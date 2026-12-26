package entropia_tests

import "core:mem"
import "core:testing"
import en "../src"
import cold "../cold"

@(test)
ring_identities :: proc(t: ^testing.T) {
	for a in i64(-3)..=3 { for b in i64(-3)..=3 { for c in i64(-3)..=3 { for d in i64(-3)..=3 {
		x := en.Octava{a, b, c, d}
		testing.expect(t, en.oct_div_sqrt2(en.oct_mul_sqrt2(x)) == x)
		testing.expect(t, en.oct_mul_sqrt2(en.oct_mul_sqrt2(x)) == x + x)
		testing.expect(t, en.oct_conj(en.oct_conj(x)) == x)
		u, v := en.oct_norm_sq(x)
		testing.expect(t, en.oct_mul(x, en.oct_conj(x)) == en.Octava{u, v, 0, -v})
		if en.oct_is_div_sqrt2(x) { testing.expect(t, en.oct_mul_sqrt2(en.oct_div_sqrt2(x)) == x) }
	}}}}
}

@(test)
gates_undo_themselves :: proc(t: ^testing.T) {
	st: en.State
	testing.expect(t, en.state_init(&st, 7) == .OK_EXACT)
	for q in 0..<7 { en.apply_H(&st, q); en.apply_phase(&st, q, q + 1); en.apply_CH(&st, q, (q + 3) & 7 if q != 4 else 0) }
	was := st
	for q in 0..<7 {
		en.apply_H(&st, q); en.apply_H(&st, q)
		en.apply_X(&st, q); en.apply_X(&st, q)
		for p in 0..<7 {
			if p == q { continue }
			testing.expect(t, en.apply_CH(&st, q, p) == .OK_EXACT && en.apply_CH(&st, q, p) == .OK_EXACT)
			testing.expect(t, en.apply_CNOT(&st, q, p) == .OK_EXACT && en.apply_CNOT(&st, q, p) == .OK_EXACT)
		}
		for _ in 0..<8 { en.apply_phase(&st, q, 1) }
		testing.expect(t, en.state_equal(&st, &was))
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
	ch := en.chain_init()
	for k in 0..=6 {
		before := ch.root
		r := en.op_collision(&ch, k, false)
		h := unmix(r.origin_root, u64(r.purity_v_i64))
		h = unmix(h, u64(r.purity_u_i64))
		h = unmix(h, r.aux_u64)
		h = unmix(h, r.result_u64)
		h = unmix(h, u64(u32(r.sde_i32)) | u64(r.ops_u32) << 32)
		h = unmix(h, u64(r.organ) | u64(r.status) << 8 | u64(r.flags) << 16 | u64(r.magic) << 32)
		testing.expect(t, unmix(h, r.state_epoch) == before)
	}
}

@(test)
snapshot_edges :: proc(t: ^testing.T) {
	ch := en.chain_init(9)
	r := [2]en.Entropia_Receipt_64{en.op_dfs(&ch, .COLLECTIVE, 3), en.op_collision(&ch, 9, false)}
	buf: [64 + 2 * 64 + 32]u8
	testing.expect(t, cold.encode(buf[:], 9, r[:]))
	testing.expect(t, !cold.encode(buf[1:], 9, r[:]))
	back: [2]en.Entropia_Receipt_64
	n, v := cold.decode(buf[:], 9, back[:])
	testing.expect(t, n == 2 && v == .OK && back == r)
	// records swapped and the digest recomputed: the chain still shows it
	swapped := [2]en.Entropia_Receipt_64{r[1], r[0]}
	testing.expect(t, cold.encode(buf[:], 9, swapped[:]))
	_, v = cold.decode(buf[:], 9)
	testing.expect(t, v == .CHAIN)
	empty: [96]u8
	testing.expect(t, cold.encode(empty[:], 9, nil))
	n, v = cold.decode(empty[:], 9)
	testing.expect(t, n == 0 && v == .OK)
	_, v = cold.decode(nil, 9)
	testing.expect(t, v == .LENGTH)
	_, v = cold.load("C:/orraea-odin-target/entropia/no-such-file.bin", 9)
	testing.expect(t, v == .UNREADABLE)
}

@(test)
hot_calls_never_allocate :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	context.temp_allocator = context.allocator
	ch := en.chain_init()
	for i in 0..<10_000 { r := en.op_darwinism(&ch, en.Darwin_Mode(i % 5)); testing.expect(t, !en.refused(r.status)) }
	testing.expect(t, track.total_allocation_count == 0)
}
