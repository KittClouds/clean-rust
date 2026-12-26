package qst_tests

import cold "../cold"
import qst "../src"
import v2 "../v2"
import "core:testing"

expect :: testing.expect_value

@(test)
quarter_turns_by_hand :: proc(t: ^testing.T) {
	for want, turns in ([4][2]i64{{3, 5}, {-5, 3}, {-3, -5}, {5, -3}}) {
		re, im := qst.Lanes{2 = 3, 7 = 1}, qst.Lanes{2 = 5}
		qst.phase_kick_zi(&re, &im, 1 << 2, u32(turns) + 4)
		expect(t, [2]i64{re[2], im[2]}, want)
		expect(t, [2]i64{re[7], im[7]}, [2]i64{1, 0})
	}
}

@(test)
transform_against_its_definition :: proc(t: ^testing.T) {
	rng := u64(8)
	re, im: qst.Lanes
	for i in 0 ..< 16 { re[i], im[i] = i64(qst.sm64(&rng) >> 44), -i64(qst.sm64(&rng) >> 44) }
	a, b := re, im
	qst.wht_inplace_zi(&a, &b)
	for k in u8(0) ..< 16 {
		x, y := i64(0), i64(0)
		for i in 0 ..< 16 {
			s := 1 - 2 * i64(qst.parity_code(k) >> uint(i) & 1)
			x += s * re[i]
			y += s * im[i]
		}
		expect(t, [2]i64{a[k], b[k]}, [2]i64{x, y})
	}
}

// One Grover step from sixteen ones onto lane 5: 11 against 3, so 121 of 256.
@(test)
first_grover_step_by_hand :: proc(t: ^testing.T) {
	s := qst.state_uniform()
	c: qst.Qst_Chain
	r := qst.qst_grover_cryo_step(&s, &c, qst.GROVER_DEFAULT, 32)
	expect(t, s.re[5], i64(11))
	expect(t, s.re[4], i64(3))
	expect(t, [2]u64{r.peak_mag_u64, r.norm_sq_u64}, [2]u64{121, 256})
	expect(t, r.wht_ops_u32, u32(2))
	expect(t, r.status, qst.Qst_Status.COHERENT_ACTIVE)
}

@(test)
shrink_takes_every_common_two :: proc(t: ^testing.T) {
	re, im := qst.Lanes{0 = 48, 3 = -16}, qst.Lanes{9 = 80}
	expect(t, qst.gcd2_shrink_zi(&re, &im), u32(4))
	expect(t, [3]i64{re[0], re[3], im[9]}, [3]i64{3, -1, 5})
	re, im = {}, {}
	expect(t, qst.gcd2_shrink_zi(&re, &im), u32(0))
}

@(test)
frozen_parity_allows_three_wrong_signs :: proc(t: ^testing.T) {
	c: qst.Qst_Chain
	s := qst.state_uniform()
	code := qst.parity_code(9)
	qst.qst_parity_cryo_step(&s, &c, qst.PARITY_DEFAULT, code)
	r := qst.qst_parity_cryo_step(&s, &c, qst.PARITY_DEFAULT, code)
	testing.expect(t, s.frozen && .FROZE_NOW in r.flags_u16)
	expect(t, qst.qst_parity_cryo_step(&s, &c, qst.PARITY_DEFAULT, code ~ 0x0111).suspicion_u4_u8, u8(0))
	expect(t, qst.qst_parity_cryo_step(&s, &c, qst.PARITY_DEFAULT, code ~ 0x1111).suspicion_u4_u8, u8(1))
	expect(t, qst.qst_parity_cryo_step(&s, &c, qst.PARITY_DEFAULT, ~code).suspicion_u4_u8, u8(0)) // a global sign means nothing
	for want in ([3]qst.Qst_Status{.FROZEN_CRYSTAL, .FROZEN_CRYSTAL, .THAWED_SHIFT}) {
		r = qst.qst_parity_cryo_step(&s, &c, qst.PARITY_DEFAULT, qst.parity_code(6))
		expect(t, r.status, want)
		expect(t, r.emitted_sym_u8, u8(9))
	}
	expect(t, s, qst.state_uniform())
}

@(test)
suspicion_stops_at_fifteen :: proc(t: ^testing.T) {
	c: qst.Qst_Chain
	s := qst.state_uniform()
	s.frozen = true
	for _ in 0 ..< 20 { qst.qst_grover_cryo_step(&s, &c, {2, 16, 4, false}, 2) }
	expect(t, s.suspicion_u4, u8(15))
	testing.expect(t, s.frozen)
}

// The first numbers of random.Random(999) in CPython.
@(test)
twister_matches_cpython :: proc(t: ^testing.T) {
	m: qst.Mt
	qst.mt_seed(&m, 999)
	for want in MT_999 { expect(t, qst.mt_u32(&m), want) }
}

@(test)
wide_numbers :: proc(t: ^testing.T) {
	a := qst.wide_neg(qst.wide_from(5))
	expect(t, qst.wide_add(a, qst.wide_from(7)), qst.wide_from(2))
	expect(t, qst.wide_abs(a), qst.wide_from(5))
	big := qst.wide_shl(qst.wide_shl(qst.wide_from(3), 63), 63)
	expect(t, qst.wide_sar(qst.wide_sar(qst.wide_neg(big), 63), 63), qst.wide_neg(qst.wide_from(3)))
	expect(t, qst.wide_mul(big, qst.wide_from(4)), qst.wide_shl(big, 2))
	testing.expect(t, qst.wide_less(qst.wide_from(max(u64)), big) && !qst.wide_less(big, big))
}

@(test)
a_snapshot_goes_on_where_it_stopped :: proc(t: ^testing.T) {
	run := cold.start(.GROVER_CRYO, qst.GROVER_DEFAULT, 3)
	receipts: [3]qst.Qst_Receipt_64
	for &r in receipts { r = cold.step(&run, 1 << 4) }
	image: [cold.HEAD + cold.STATE + 3 * 64 + cold.DIGEST]u8
	testing.expect(t, cold.encode(&run, receipts[:], image[:]))
	testing.expect(t, !cold.encode(&run, receipts[:2], image[:]))
	back, count, fault := cold.decode(image[:])
	expect(t, fault, cold.Fault.NONE)
	expect(t, count, 3)
	expect(t, cold.step(&back, 1 << 4), cold.step(&run, 1 << 4))
}

@(test)
two_strikes_by_hand :: proc(t: ^testing.T) {
	s: v2.One_Hot
	want := [?]u8{5, 5, 5, 5, 13, 13}
	for lane, i in ([?]uint{5, 9, 5, 13, 13, 5}) {
		got, _ := v2.one_hot_step(&s, 1 << lane)
		expect(t, got, want[i])
	}
	_, set := v2.one_hot_step(&s, 1 << 2 | 1 << 13)
	expect(t, set, u16(1 << 2 | 1 << 13)) // nothing in common with the last mask, so all of it
	_, set = v2.one_hot_step(&s, 1 << 2)
	expect(t, set, u16(1 << 2))
	v2.one_hot_step(&s, 1 << 2 | 1 << 13)
	_, set = v2.one_hot_step(&s, 1 << 2 | 1 << 7) // only lane 2 fits both observations
	expect(t, set, u16(1 << 2))
}

@(test)
wide_parity_finds_every_key :: proc(t: ^testing.T) {
	s: v2.Parity(256, 4)
	for key in u16(0) ..< 256 {
		got, whts := v2.parity_step(&s, v2.Policy{}, v2.walsh_code(key, 256, 4))
		expect(t, got, key)
		expect(t, whts, u32(1))
		got, whts = v2.parity_step(&s, v2.Policy{}, v2.walsh_code(key, 256, 4))
		expect(t, got, key)
		expect(t, whts, u32(0))
	}
}

@(test)
field_arithmetic :: proc(t: ^testing.T) {
	expect(t, v2.mul(v2.P - 1, v2.P - 1), u64(1))
	expect(t, v2.halve(1, 2), u64(1) << 59)
	expect(t, v2.mul(v2.halve(12345, 2), 4), u64(12345))
	r := v2.ring_from(&qst.Lanes{0 = -1}, &qst.Lanes{1 = 2})
	expect(t, [2]u64{r.re[0], r.im[1]}, [2]u64{v2.P - 1, 2})
	expect(t, v2.ring_norm(&r), u64(5))
}

MT_999 := [8]u32{3355859300, 2915466388, 343879192, 3850240720, 3747326723, 2438627193, 2464259866, 2292230327}
