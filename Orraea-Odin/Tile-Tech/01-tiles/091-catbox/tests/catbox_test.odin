package catbox_test

import cold "../cold"
import cb "../src"
import "core:testing"

same :: proc(a, b: ^cb.State) -> bool { return a.amp == b.amp && a.sde == b.sde }

@(test)
gate_matrices :: proc(t: ^testing.T) {
	s: cb.State
	cb.state_zero(&s, 1)
	cb.apply_H(&s, 0)
	testing.expect(t, s.amp[0] == {1, 0, 0, 0} && s.amp[1] == {1, 0, 0, 0} && s.sde == 1)
	cb.apply_Rz_octant(&s, 0, 3)
	testing.expect(t, s.amp[1] == {0, 0, 0, 1})
	cb.apply_Z(&s, 0)
	testing.expect(t, s.amp[1] == {0, 0, 0, -1} && s.amp[0] == {1, 0, 0, 0})
	cb.apply_X(&s, 0)
	testing.expect(t, s.amp[0] == {0, 0, 0, -1} && s.amp[1] == {1, 0, 0, 0})
	cb.state_zero(&s, 1)
	cb.apply_M1_rot45(&s, 0) // (1 + z, 1 - z) / 2
	testing.expect(t, s.amp[0] == {1, 1, 0, 0} && s.amp[1] == {1, -1, 0, 0} && s.sde == 2 && s.ops == 3)
}

@(test)
dividing_and_adding :: proc(t: ^testing.T) {
	testing.expect(t, !cb.oct_is_div_sqrt2({1, 0, 0, 0}) && !cb.oct_is_div_sqrt2({1, 1, 1, 0}) && !cb.oct_is_div_sqrt2({0, 1, 1, 1}))
	testing.expect(t, cb.oct_is_div_sqrt2({1, 0, 1, 0}) && cb.oct_is_div_sqrt2({0, 1, 0, -1}) && cb.oct_div_sqrt2({1, 0, 1, 0}) == {0, 1, 0, 0})
	a, b := cb.Exact{{1, 3}, 1}, cb.Exact{{5, -1}, 3}
	testing.expect(t, cb.exact_add(a, b) == {{9, 11}, 3} && cb.exact_add(b, a) == {{9, 11}, 3})
}

@(test)
norm_must_be_exactly_one :: proc(t: ^testing.T) {
	s: cb.State
	cb.state_zero(&s, 1)
	s.amp[1] = {1, 0, 0, 0} // norm 2, no part in sqrt 2
	testing.expect(t, cb.check_state_admissible(&s) == .REFUSED_NON_UNITARY)
	s.sde = 1
	testing.expect(t, cb.check_state_admissible(&s) == .OK_COHERENT)
	s.sde, s.amp[0], s.amp[1] = 0, {1, 1, 0, 0}, {} // norm 2 + sqrt 2
	testing.expect(t, cb.check_state_admissible(&s) == .REFUSED_NON_UNITARY)
}

@(test)
controlled_gates_on_every_input :: proc(t: ^testing.T) {
	for c in uint(0) ..< 3 {
		for q in uint(0) ..< 3 {
			if c == q { continue }
			for x in uint(0) ..< 8 {
				s: cb.State
				cb.state_zero(&s, 3)
				for b in uint(0) ..< 3 { if x >> b & 1 == 1 { cb.apply_X(&s, b) } }
				cb.apply_CNOT(&s, c, q)
				y := x ~ (x >> c & 1) << q
				testing.expect(t, s.amp[y] == {1, 0, 0, 0})
				cb.apply_CRz(&s, c, q, 1)
				both := (y >> c) & (y >> q) & 1 == 1
				testing.expect(t, s.amp[y] == ({0, 1, 0, 0} if both else {1, 0, 0, 0}))
			}
		}
	}
}

@(test)
comparison_against_wide_roots :: proc(t: ^testing.T) {
	// sqrt 2 to 40 bits decides every small case: 1554944255987 / 2^40 is below it by less than 2^-40.
	for u in i64(-60) ..= 60 {
		for v in i64(-60) ..= 60 {
			scaled := i128(u) << 40 + i128(v) * 1554944255987
			want := 0 if u == 0 && v == 0 else (1 if scaled > 0 else -1)
			testing.expect_value(t, cb.cmp_zsqrt2({u + 7, v - 3}, {7, -3}), want)
		}
	}
	testing.expect(t, cb.exact_cmp({{0, 16}, 3}, 2) == 1 && cb.exact_cmp({{16, 0}, 3}, 2) == 0 && cb.exact_cmp({{0, 40}, 5}, 2) == -1)
}

@(test)
bad_requests_change_nothing :: proc(t: ^testing.T) {
	s, before: cb.State
	cb.prepare_cat_box(&s, 3, 3, 1)
	before = s
	cb.apply_CNOT(&s, 0, 3)
	testing.expect(t, s.status == .REFUSED_OVERFLOW && same(&s, &before) && s.ops == before.ops)
	cb.apply_H(&s, 0)
	cb.apply_X(&s, 1)
	testing.expect(t, same(&s, &before) && cb.check_state_admissible(&s) == .REFUSED_OVERFLOW)
	cb.prepare_cat_box(&s, 7, 3, 0)
	testing.expect(t, s.status == .REFUSED_OVERFLOW)
	cb.prepare_cat_box(&s, 3, 4, 0)
	testing.expect(t, s.status == .REFUSED_OVERFLOW)
	cb.state_zero(&s, 2)
	s.amp[0], s.amp[5] = {}, {1, 0, 0, 0} // outside the two qubits
	testing.expect(t, cb.check_state_admissible(&s) == .REFUSED_NON_UNITARY)
	cb.state_zero(&s, 1)
	s.sde = 62
	testing.expect(t, cb.check_state_admissible(&s) == .REFUSED_OVERFLOW)
}

@(test)
repairs_every_light_error :: proc(t: ^testing.T) {
	for n in uint(3) ..= 6 {
		for error in uint(0) ..< 1 << n {
			weight := uint(0)
			s, want: cb.State
			cb.prepare_cat_box(&want, n, n, 3)
			s = want
			for q in 0 ..< n { if error >> q & 1 == 1 { cb.apply_X(&s, q); weight += 1 } }
			syndrome, clear := cb.z_syndrome(&s, n)
			testing.expect(t, clear)
			cb.z_repair(&s, n, syndrome)
			if 2 * weight < n { testing.expect(t, same(&s, &want)) }
			if 2 * weight > n { testing.expect(t, !same(&s, &want)) } // alive and dead have changed places
		}
	}
}

@(test)
syndrome_refuses_a_state_it_would_disturb :: proc(t: ^testing.T) {
	s: cb.State
	cb.state_zero(&s, 3)
	cb.apply_H(&s, 1)
	_, clear := cb.z_syndrome(&s, 3)
	testing.expect(t, !clear)
}

@(test)
perfect_code_checks :: proc(t: ^testing.T) {
	seen: [16]int
	seen[cb.perfect_syndrome(0, 0)] += 1
	for q in uint(0) ..< 5 {
		b := uint(1) << q
		seen[cb.perfect_syndrome(b, 0)] += 1
		seen[cb.perfect_syndrome(0, b)] += 1
		seen[cb.perfect_syndrome(b, b)] += 1
	}
	for n in seen { testing.expect_value(t, n, 1) }
	testing.expect(t, cb.perfect_syndrome(31, 0) == 0 && cb.perfect_syndrome(0, 31) == 0) // logical X and Z show nothing
	testing.expect(t, cb.perfect_syndrome(0b01001, 0b00110) == 0) // XZZXI itself
}

@(test)
refused_requests_carry_no_value :: proc(t: ^testing.T) {
	c: cb.Chain
	for word in u64(0) ..< 15 * 256 {
		q, _ := cb.request_from_word(word & 255 % 15 | word >> 8 << 8)
		r := cb.run(&c, q)
		if r.status >= .REFUSED_OVERFLOW { testing.expect(t, r.val_u_i64 == 0 && r.val_v_i64 == 0 && r.result_u64 == 0 && r.den_shift_i32 == 0) }
	}
}

@(test)
gate_counts :: proc(t: ^testing.T) {
	testing.expect_value(t, cb.cat_parity(1).ops, 9) // H, three CNOT, one phase, four H
	testing.expect_value(t, cb.damp(6).ops, 18)
	testing.expect_value(t, cb.ecc_sense(2, true).ops, 14)
	testing.expect_value(t, cb.leggett_garg(3, false).ops, 9)
	testing.expect_value(t, cb.chsh_undo_all(true).ops, 31) // 7 to prepare, 6 in each of four settings
	testing.expect_value(t, cb.open_bath(2).ops, 12)
}

@(test)
snapshot_goes_on_after_loading :: proc(t: ^testing.T) {
	chain := cold.start(3)
	r := [2]cb.Catbox_Receipt_64{cb.run(&chain, {op = .HEISENBERG, a = 3}), cb.run(&chain, {op = .CHSH_ASK_FRIEND})}
	image: [32 + 2 * 64 + 32]u8
	testing.expect(t, cold.encode(3, chain, r[:], image[:]))
	testing.expect(t, !cold.encode(3, chain, r[:1], image[:96 + 32]))
	back, fault := cold.decode(image[:])
	testing.expect(t, fault == .NONE)
	testing.expect(t, cb.run(&back, {op = .DAMP, a = 2}) == cb.run(&chain, {op = .DAMP, a = 2}))
	damage :: proc(image: []u8, at: int) -> cold.Fault {
		copy_of: [192]u8
		copy(copy_of[:], image)
		copy_of[at] ~= 1
		cold.digest(copy_of[:], copy_of[160:])
		_, fault := cold.decode(copy_of[:])
		return fault
	}
	testing.expect_value(t, damage(image[:], 0), cold.Fault.HEADER)
	testing.expect_value(t, damage(image[:], 12), cold.Fault.HEADER)
	testing.expect_value(t, damage(image[:], 16), cold.Fault.RECEIPT) // another seed
	testing.expect_value(t, damage(image[:], 24), cold.Fault.HEADER)
	testing.expect_value(t, damage(image[:], 48), cold.Fault.RECEIPT)
}
