package credit

import "core:testing"

@(test)
test_crd_bitplane_surprise_and_rmsnorm :: proc(t: ^testing.T) {
	cnt, ep, en := crd_bitplane_surprise(0b11001010, 0b10101100, 0b11111111)
	testing.expect(t, cnt == 4 && ep == 0b00100100 && en == 0b01000010 && (ep & en) == 0, "exact signed surprise")
	// RMSNorm of constant 4 -> rms == 4 -> unit Q6 == 64!
	v: [16]i32; out: [16]i32
	for i in 0 ..< 16 { v[i] = 4 }
	crd_rmsnorm_unit_q6(v[:], 4, out[:])
	testing.expect(t, out[0] >= 60 && out[0] <= 66, "unit Q6 rmsnorm ~64")
}

@(test)
test_crd_vdc_stiff_no_deadzone :: proc(t: ^testing.T) {
	// stiff=12 -> sh=3 (1/8 rate): even delta=+1 MUST advance latent m across 8 ticks (no hard freeze!)
	w: i8 = 0; m: i8 = 0
	for clk in u32(0) ..< 8 {
		w, m = crd_update_ternary_v2(w, m, 1, 12, 24, 12, 64, clk)
	}
	testing.expect_value(t, m, i8(1))
}

@(test)
test_crd_pins6_i4_pack_and_schmitt :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(PINS6_Schmitt_32), 32)
	s: PINS6_Schmitt_32
	crd_pins6_set_i4(&s, 5, -7)
	crd_pins6_set_i4(&s, 6, 7)
	testing.expect_value(t, crd_pins6_get_i4(&s, 5), i32(-7))
	testing.expect_value(t, crd_pins6_get_i4(&s, 6), i32(7))
	lut: u64 = 0
	f1, f2, f3: bool
	lut, f1 = crd_pins6_schmitt_update(lut, &s, 10, 1)
	lut, f2 = crd_pins6_schmitt_update(lut, &s, 10, 1)
	lut, f3 = crd_pins6_schmitt_update(lut, &s, 10, 1)
	testing.expect(t, !f1 && !f2 && f3 && ((lut >> 10) & 1) == 1, "Schmitt flips at +3")
}
