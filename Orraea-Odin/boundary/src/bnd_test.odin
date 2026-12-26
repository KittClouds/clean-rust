package boundary

import "core:testing"

@(test)
test_io1_kerdock_field_and_addr :: proc(t: ^testing.T) {
	testing.expect(t, bnd_gf512_is_primitive(), "p(t)=t^9+t^4+1 must be primitive in GF(2^9)")
	testing.expect_value(t, size_of(Bnd_Kerdock_Gen), 128)
	testing.expect_value(t, bnd_gf512_trace(1), u32(1)) // odd extension degree => Tr(1)=1
	g := bnd_kerdock_build_gen()
	// Address roundtrip + distinctness of sample codewords
	for c in ([3]u32{0, 17, 511}) {
		for a in ([3]u32{0, 333, 1023}) {
			addr := bnd_addr_pack(c, a)
			uc, ua := bnd_addr_unpack(addr)
			testing.expect_value(t, uc, c)
			testing.expect_value(t, ua, a)
		}
	}
	w0 := bnd_kerdock_codeword(&g, bnd_addr_pack(7, 13))
	w1 := bnd_kerdock_codeword(&g, bnd_addr_pack(7, 14))
	w2 := bnd_kerdock_codeword(&g, bnd_addr_pack(19, 13))
	testing.expect_value(t, bnd_dot_binary(w0, w0), i32(1024))
	testing.expect_value(t, bnd_dot_binary(w0, w1), i32(0)) // orthogonal within coset
	d_cross := bnd_dot_binary(w0, w2)
	testing.expect(t, d_cross == 32 || d_cross == -32, "cross-coset dot must be +-32")
}

@(test)
test_io2_hdc_contracts :: proc(t: ^testing.T) {
	rng := bnd_rng_seed(99)
	a := bnd_rng_vec(&rng); b := bnd_rng_vec(&rng); c := bnd_rng_vec(&rng); d := bnd_rng_vec(&rng)
	// Bind/unbind exact involution + permute inverse
	testing.expect(t, bnd_vec_eq(bnd_unbind(bnd_bind(a, b), b), a), "bind/unbind involution")
	testing.expect(t, bnd_vec_eq(bnd_inv_permute(bnd_permute(a, 137), 137), a), "permute inverse")
	// SHAKE-256 empty string FIPS-202 KAT prefix: 46b9dd2b0ba88d13...
	empty_dig := bnd_shake256_128(nil)
	testing.expect(t, empty_dig[0] == 0x46 && empty_dig[1] == 0xB9 && empty_dig[2] == 0xDD && empty_dig[3] == 0x2B, "SHAKE-256 FIPS-202 KAT mismatch")
	// Permutation invariance of canonical + fast_comm, and multiplicity non-cancellation!
	xs := [4]Bnd_Vec{a, b, c, d}
	ys := [4]Bnd_Vec{d, c, b, a}
	testing.expect(t, bnd_vec_eq(bnd_bundle_set_canonical(xs[:]), bnd_bundle_set_canonical(ys[:])), "canonical set perm inv")
	testing.expect(t, bnd_vec_eq(bnd_bundle_set_fast_comm(xs[:]), bnd_bundle_set_fast_comm(ys[:])), "fast_comm set perm inv")
	// Multiplicity test: [a, a, b] vs [b] must NOT cancel a!
	m1 := [3]Bnd_Vec{a, a, b}
	m2 := [1]Bnd_Vec{b}
	testing.expect(t, bnd_vec_eq(bnd_bundle_set_canonical(m1[:]), a), "majority [a,a,b] == a")
	testing.expect(t, !bnd_vec_eq(bnd_bundle_set_canonical(m1[:]), bnd_bundle_set_canonical(m2[:])), "no duplicate cancellation")
}

@(test)
test_io3_prob_and_edges :: proc(t: ^testing.T) {
	// Q16 unity must be 65536 (no u16 wrap!)
	testing.expect_value(t, bnd_exp2_neg_q16(0), u32(65536))
	testing.expect_value(t, bnd_exp2_neg_q16(16 << 16), u32(1))
	testing.expect_value(t, bnd_exp2_neg_q16(17 << 16), u32(0))
	// Nucleus witness: (n=2, p=36864, pref=1)
	testing.expect(t, bnd_nucleus_reached_legacy_rounded(1, 2, 36864), "legacy witness admits pref=1")
	testing.expect(t, !bnd_nucleus_reached_exact(1, 2, 36864), "exact rejects pref=1")
	testing.expect(t, bnd_nucleus_reached_exact(2, 2, 36864), "exact accepts pref=2")
	// Tail-mass certification: m=65536, d=17 -> U=32768 vs S=65536 -> 33.33% fails eps=1bp!
	u17 := bnd_tail_upper_bound(65536, 17, 16)
	testing.expect_value(t, u17, u128(32768))
	testing.expect(t, !bnd_tail_mass_admitted(65536, u17, 1, 10000), "d=17 must fail 1bp")
	u30 := bnd_tail_upper_bound(65536, 30, 16)
	testing.expect(t, bnd_tail_mass_admitted(65536, u30, 1, 10000), "d=30 must pass 1bp")
	// Validation errors
	ids_dup := [2]u32{5, 5}
	testing.expect_value(t, bnd_validate_sample_cfg(ids_dup[:], .WEIGHTED, 65536, 0), Bnd_Sample_Err.DUPLICATE_TOKEN_ID)
	ids_ok := [2]u32{1, 2}
	testing.expect_value(t, bnd_validate_sample_cfg(ids_ok[:], .WEIGHTED, 0, 0), Bnd_Sample_Err.ZERO_INV_TEMP_EXPLICIT)
	testing.expect_value(t, bnd_validate_sample_cfg(ids_ok[:], .UNIFORM, 65536, 0), Bnd_Sample_Err.ZERO_UNIFORM_BOUND)
	testing.expect_value(t, bnd_validate_sample_cfg(nil, .GREEDY, 65536, 0), Bnd_Sample_Err.EMPTY_CANDIDATES)
}

@(test)
test_io4_radix_crown_edge_cases :: proc(t: ^testing.T) {
	// Include min(i32) = -2147483648 and max(i32) = 2147483647!
	y: [BND_DIM]i32
	y[0] = min(i32)
	y[1] = max(i32)
	y[2] = -5
	y[3] = 5
	y[4] = 0
	qp := bnd_prepare_query(&y)
	cw := Bnd_Vec{}
	testing.expect_value(t, bnd_score_bitsliced_1024(&qp, cw), bnd_score_scalar_1024(&y, cw))
	// Eligible mask covers coords 0..4
	var_m := Bnd_Vec{0 = 0x1F}
	// Radius 0 -> 0
	testing.expect_value(t, bnd_radix_crown(var_m, &qp, 0), u128(0))
	// Radius 1 -> |min(i32)| = 2147483648
	testing.expect_value(t, bnd_radix_crown(var_m, &qp, 1), u128(2147483648))
	// Radius 2 -> 2147483648 + 2147483647 = 4294967295
	testing.expect_value(t, bnd_radix_crown(var_m, &qp, 2), u128(4294967295))
	// Radius exceeding eligible count -> exact sum of all 5 (zero doesn't add)
	testing.expect_value(t, bnd_radix_crown(var_m, &qp, 100), u128(4294967305))
	// Empty mask -> 0
	testing.expect_value(t, bnd_radix_crown(Bnd_Vec{}, &qp, 50), u128(0))
}
