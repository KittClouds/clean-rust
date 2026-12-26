package arithmetica_a001

import "core:testing"

@(test)
test_ar1_mother_and_sizes :: proc(t: ^testing.T) {
	m := ar1_make_mother()
	raw := ([^]u8)(&m)[:64]
	hx := ar1_hex32(ar1_sha256_bytes(raw))
	testing.expect(t, string(hx[:]) == AR1_MOTHER_HEX, "mother sha256 mismatch")
	testing.expect(t, size_of(AR1_Episode_Rec_64) == 64, "rec size != 64")
	testing.expect(t, size_of(AR1_Capsule_64) == 64, "capsule size != 64")
	testing.expect(t, size_of(AR1_Question_Seed_16) == 16, "qseed size != 16")
	testing.expect(t, AR1_TOTAL == 130048, "total episodes != 130048")
}

@(test)
test_ar1_gf257_and_bm :: proc(t: ^testing.T) {
	lut: [257]u16
	ar1_gf257_init_lut(&lut)
	for a in u16(1) ..= 256 {
		p := ar1_gf257_mul(a, lut[a])
		testing.expect(t, p == 1, "gf257 inverse failed")
	}
	// Fibonacci mod 257 -> L == 2, 40/40 rollout
	seq: [64]u16
	seq[0] = 1; seq[1] = 1
	for i in 2 ..< 64 { seq[i] = ar1_gf257_add(seq[i - 1], seq[i - 2]) }
	L, C := ar1_bm257_solve(seq[0:24], &lut)
	testing.expect(t, L == 2, "fib L != 2")
	for i in 24 ..< 64 {
		testing.expect(t, ar1_bm257_predict(seq[:], i, L, &C) == seq[i], "fib rollout mismatch")
	}
	// Tribonacci mod 257 -> L == 3, 40/40 rollout
	tr: [64]u16
	tr[0] = 1; tr[1] = 1; tr[2] = 2
	for i in 3 ..< 64 { tr[i] = ar1_gf257_add(ar1_gf257_add(tr[i - 1], tr[i - 2]), tr[i - 3]) }
	Lt, Ct := ar1_bm257_solve(tr[0:24], &lut)
	testing.expect(t, Lt == 3, "trib L != 3")
	for i in 24 ..< 64 {
		testing.expect(t, ar1_bm257_predict(tr[:], i, Lt, &Ct) == tr[i], "trib rollout mismatch")
	}
}

@(test)
test_ar1_barrett_and_fermat :: proc(t: ^testing.T) {
	mr := ar1_make_mod_recip(35)
	for x in u32(0) ..< 1000 {
		testing.expect(t, ar1_rem_fast(x, mr) == x % 35, "barrett mod 35 mismatch")
	}
	va: i128 = 17
	vb: i128 = 29
	n0 := va * va + vb * vb
	sc: i128 = 1
	for _ in 0 ..< 10 {
		va, vb = ar1_fermat257_step(va, vb)
		sc *= i128(257 * 257)
		testing.expect(t, va * va + vb * vb == n0 * sc, "fermat norm drift")
	}
	qs := ar1_qseed_make(3, AR1_DIM_PRIME_GAP, 0b0111, 12345)
	testing.expect(t, ar1_qseed_verify(&qs), "qseed crc32 verify failed")
	testing.expect(t, ar1_gcd_bin(15, 25) == 5, "binary gcd failed")
}

@(test)
test_ar1_capsule_guards :: proc(t: ^testing.T) {
	c := AR1_Capsule_64{
		magic = 0x4331_5241, version = 1, kind_id = 0, domain_tag = 1,
		flags = 0b111, modulus_u32 = 257, mother_lo_u32 = 0x4D4C_0001,
	}
	ar1_cap_seal(&c)
	ok, lossy, tampered := ar1_cap_verify(&c, 0x4D4C_0001)
	testing.expect(t, ok && !lossy && !tampered, "valid capsule rejected")

	// Lossy control
	cl := c; cl.domain_tag = 0; cl.flags = 0b010
	ar1_cap_seal(&cl)
	ok2, lossy2, _ := ar1_cap_verify(&cl, 0x4D4C_0001)
	testing.expect(t, !ok2 && lossy2, "lossy capsule not refused")

	// Tamper control
	ct := c; raw := ([^]u8)(&ct)[:64]; raw[20] ~= 0x08
	ok3, _, tamp3 := ar1_cap_verify(&ct, 0x4D4C_0001)
	testing.expect(t, !ok3 && tamp3, "tampered capsule not refused")
}
