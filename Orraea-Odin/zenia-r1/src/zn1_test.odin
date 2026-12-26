package zenia_r1

import "core:testing"

@(test)
test_zn1_abi_and_mother :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Zenia_R1_Core_16384), 16384)
	testing.expect_value(t, align_of(Zenia_R1_Core_16384), 64)
	testing.expect_value(t, size_of(ZN1_Episode_Rec_64), 64)
	core: Zenia_R1_Core_16384
	testing.expect(t, zn1_mother_init(&core), "Mother SHA-256 must match ZN1_MOTHER_HEX")
	testing.expect(t, zn1_mother_verify(&core), "Mother SHA-256 post must match pre")
}

@(test)
test_zn1_fermat257_and_bch_t3 :: proc(t: ^testing.T) {
	a: i128 = 1; b: i128 = 0; den: i128 = 1
	for _ in 0 ..< 12 {
		a, b = zn1_fermat257_step(a, b)
		den *= 257
		testing.expect(t, a * a + b * b == den * den, "Fermat-257 norm must stay exact")
	}
	gf := zn1_gf64_build()
	// Verify BCH t=3 exact decode on k=1,2,3!
	test_masks := [3]u64{
		(1 << 5),
		(1 << 5) | (1 << 21),
		(1 << 5) | (1 << 21) | (1 << 45),
	}
	for tm in test_masks {
		s1: u8 = 0; s3: u8 = 0; s5: u8 = 0
		for pos in 0 ..< 63 {
			if ((tm >> uint(pos)) & 1) != 0 {
				ap := gf.exp[pos]
				s1 ~= ap; s3 ~= zn1_gf64_pow_n(&gf, ap, 3); s5 ~= zn1_gf64_pow_n(&gf, ap, 5)
			}
		}
		ok, _, em := zn1_bch_decode_t3(&gf, s1, s3, s5)
		testing.expect(t, ok && em == tm, "BCH t=3 must decode k<=3 exactly")
	}
}

@(test)
test_zn1_gf257_inv_lut :: proc(t: ^testing.T) {
	lut: [256]u16
	zn1_gf257_build_inv_lut(&lut)
	for a in u32(1) ..< 256 {
		p := zn1_mod257(a * u32(lut[a]))
		testing.expect_value(t, p, u32(1))
	}
}
