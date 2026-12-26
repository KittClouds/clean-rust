package tb_tests

import "core:mem"
import "core:testing"
import tb "../src"
import cold "../cold"

next :: proc(s: ^u64) -> u64 {
	s^ += 0x9e37_79b9_7f4a_7c15
	return tb.mix(s^, 0)
}

@(test)
helix_steps_undo_each_other :: proc(t: ^testing.T) {
	for p in 0..<13 {
		w := u64(0x8000_0000_1234_0001)
		q, x := tb.helical_step_right(p, w)
		back, y := tb.helical_step_left(q, x)
		testing.expect(t, back == p && y == w)
		q, x = tb.helical_step_left(p, w)
		back, y = tb.helical_step_right(q, x)
		testing.expect(t, back == p && y == w)
	}
}

@(test)
half_steps_are_their_own_inverse :: proc(t: ^testing.T) {
	seed := u64(7)
	for _ in 0..<50 {
		l: tb.Lattice
		for &w in l { w = next(&seed) }
		for phase in 0..<2 {
			x := l
			tb.helical_feistel_ca_substep(&x, phase)
			testing.expect(t, x != l)
			tb.helical_feistel_ca_substep(&x, phase)
			testing.expect(t, x == l)
		}
		x := l
		tb.ca_run(&x, 5)
		tb.ca_unrun(&x, 5)
		testing.expect(t, x == l)
	}
}

@(test)
growth_stays_in_range :: proc(t: ^testing.T) {
	seed := u64(11)
	tip := tb.tip_init()
	for _ in 0..<20_000 {
		r := next(&seed)
		islands := card(transmute(bit_set[0..<64; u64])tip.gtp_islands)
		c := tb.Command{credit = i8(r % 3) - 1, plant_island = r >> 8 & 3 == 0, force_catastrophe = r >> 16 & 63 == 0}
		was := tip
		tb.dynamic_instability_step(&tip, c)
		testing.expect(t, tip.tip_len >= 2 && tip.tip_len <= 63 && tip.gtp_cap <= 15)
		testing.expect(t, (tip.gtp_cap == 0) == (tip.mode == .CATASTROPHE))
		testing.expect(t, card(transmute(bit_set[0..<64; u64])tip.gtp_islands) >= islands - 1)
		testing.expect(t, tip.rescued == (was.mode == .CATASTROPHE && tip.mode != .CATASTROPHE))
	}
}

@(test)
kinesin_takes_the_left_when_the_right_is_closed :: proc(t: ^testing.T) {
	x, ok := tb.track_init(10)
	testing.expect(t, ok)
	x.tau[0] |= 1 << 1
	x.tau[1] |= 1 << 1
	testing.expect(t, tb.motor_add(&x, .KINESIN, 0, 0))
	tb.motor_step_steric_tasep(&x)
	testing.expect(t, x.motor[0].p == 12 && x.motor[0].z == 1 && x.sidesteps == 1)
	x.tau[11] |= 1 << 2
	x.tau[12] |= 1 << 2
	x.occupied[0] |= 1 << 2 // somebody stands on the only free cell
	tb.motor_step_steric_tasep(&x)
	testing.expect(t, x.motor[0].p == 12 && x.motor[0].z == 1 && x.motor[0].state == .ACTIVE)
}

@(test)
walk_refuses_and_reverses :: proc(t: ^testing.T) {
	for seam in 0..<8 {
		for walls in ([3]u16{0, 1 << 3, 0x1FFF}) {
			r := tb.ring_even(seam)
			start := r
			for _ in 0..<20 { testing.expect(t, tb.ring13_walk_step_checked(&r, seam, walls) == .OK_EXACT) }
			testing.expect(t, tb.ring_check(&r) == .OK_EXACT)
			for _ in 0..<20 { testing.expect(t, tb.ring13_walk_unstep(&r, seam, walls) == .OK_EXACT) }
			testing.expect(t, r == start)
		}
	}
}

@(test)
hexagon_and_vote :: proc(t: ^testing.T) {
	for a in u8(0)..<8 {
		x := tb.majority3_u6(a & 1, a >> 1 & 1, a >> 2 & 1)
		testing.expect(t, x == (1 if card(transmute(bit_set[0..<8; u8])a) >= 2 else 0))
	}
	l: tb.Lattice = max(u64)
	tb.hex_write(&l, 0, 1, 0) // across the seam and below height 0
	testing.expect(t, tb.hex_read(&l, 0, 1) == 0 && tb.hex_read(&l, 0, 1, false) != 0)
	zeros := 0
	for w in l { zeros += 64 - card(transmute(bit_set[0..<64; u64])w) }
	testing.expect(t, zeros == 6)
}

@(test)
determinants_of_small_rings :: proc(t: ^testing.T) {
	b := tb.ssh_bonds(3, {1, 0}) // bonds 2, 1, 1: twice the product
	testing.expect(t, tb.ssh_det(&b) == {4, 0})
	b = tb.ssh_bonds(3, {3, 5}) // only the real part counts
	testing.expect(t, tb.ssh_det(&b) == {12, 0})
	b = tb.ssh_bonds(4, {0, 0}) // open chain 2, 1, 2
	testing.expect(t, tb.ssh_det(&b) == {16, 0})
}

@(test)
snapshot_refuses_what_it_should :: proc(t: ^testing.T) {
	ch := tb.chain_init()
	r: [3]tb.Tubulin_Receipt_64
	for &x, i in r { x = tb.op_trp(&ch, i) }
	buf := make([]u8, cold.snapshot_bytes(3))
	defer delete(buf)
	testing.expect(t, cold.encode(buf, tb.SEED, r[:]))
	back: [3]tb.Tubulin_Receipt_64
	n, v := cold.decode(buf, tb.SEED, back[:])
	testing.expect(t, n == 3 && v == .OK && back == r)
	swap: [64]u8
	mem.copy(&swap[0], &buf[64], 64)
	mem.copy(&buf[64], &buf[128], 64)
	mem.copy(&buf[128], &swap[0], 64)
	cold.reseal(buf)
	_, v = cold.decode(buf, tb.SEED)
	testing.expect(t, v == .CHAIN)
	small: [96]u8
	testing.expect(t, cold.encode(small[:], tb.SEED, nil))
	n, v = cold.decode(small[:], tb.SEED)
	testing.expect(t, n == 0 && v == .OK)
}
