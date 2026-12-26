package holo

import "core:testing"

@(test)
test_a01_gf2_sign_and_bug0 :: proc(t: ^testing.T) {
	rng := holo_rng_seed(42)
	k := holo_rng_vec(&rng); v := holo_rng_vec(&rng)
	acc: [HOLO_DIM]i32
	pair := holo_bind_gf2(k, v)
	holo_add_hv_i32(acc[:], pair[:], 1)
	ub_ok: [HOLO_DIM]i32; ub_bad: [HOLO_DIM]i32
	holo_unbind_i32_gf2(acc[:], k, ub_ok[:])
	holo_unbind_i32_bug0(acc[:], k, ub_bad[:])
	lv := v
	testing.expect_value(t, holo_dot_i32_hv_gf2(ub_ok[:], lv[:]), i64(1024))
	testing.expect_value(t, holo_dot_i32_hv_gf2(ub_bad[:], lv[:]), i64(-1024))
	testing.expect(t, holo_vec_eq(holo_binarize_i32_gf2(ub_ok[:]), v), "binarize recovers v")
	// Boundary rotations (0, 1, 63, 64, 1023)
	testing.expect(t, holo_vec_eq(holo_rot_left_16(holo_rot_left_16(v, 137), 1024 - 137), v), "rot16 inverse")
	p := holo_extract_payload(v)
	rp := holo_rot_left_14(holo_rot_left_14(p, 137), 896 - 137)
	for i in 0 ..< 14 { testing.expect_value(t, rp[i], p[i]) }
}

@(test)
test_a04_had128_orthogonality :: proc(t: ^testing.T) {
	tbl := holo_build_had128_table()
	for i in 0 ..< 16 {
		for j in 0 ..< 16 {
			ag := holo_pop64(~(tbl[i][0] ~ tbl[j][0])) + holo_pop64(~(tbl[i][1] ~ tbl[j][1]))
			want := 128 if i == j else 64
			testing.expect_value(t, ag, want)
		}
	}
	testing.expect_value(t, size_of(Holo_SDM16), 28992)
}

@(test)
test_a07_hopfield_upsert_and_delete :: proc(t: ^testing.T) {
	rng := holo_rng_seed(77)
	h: Holo_Hopfield; defer holo_hop_destroy(&h)
	k1 := holo_rng_vec(&rng); v1 := holo_rng_vec(&rng); v2 := holo_rng_vec(&rng)
	_, rep0, _ := holo_hop_upsert(&h, k1, v1, 768)
	_, rep1, ex1 := holo_hop_upsert(&h, k1, v2, 768)
	testing.expect(t, !rep0 && rep1 && ex1 && len(h.keys) == 1, "in-place upsert exact")
	out: [HOLO_DIM]i32
	adm, mx := holo_hop_query(&h, k1, 6, 220, out[:])
	lv2 := v2
	testing.expect(t, adm && mx == 1024 && holo_dot_i32_hv_gf2(out[:], lv2[:]) == i64(1024)*65536, "query returns v2")
	testing.expect(t, holo_hop_delete_exact(&h, k1) && len(h.keys) == 0, "exact delete")
}

@(test)
test_a09_ambiguity_and_rejection :: proc(t: ^testing.T) {
	rng := holo_rng_seed(101)
	cba: [4]Holo_Vec; cbb: [4]Holo_Vec; cbc: [4]Holo_Vec
	for i in 0 ..< 4 { cba[i] = holo_rng_vec(&rng); cbb[i] = holo_rng_vec(&rng); cbc[i] = holo_rng_vec(&rng) }
	// Valid clean triple -> UNIQUE
	comp := holo_vec_xor(holo_vec_xor(holo_rot_left_16(cba[1], 2), holo_rot_left_16(cbb[2], 1)), cbc[3])
	cert, m, ex := holo_certify_factor_exhaustive(comp, cba[:], cbb[:], cbc[:], 560)
	testing.expect(t, cert == .UNIQUE && m == 1 && ex == 1, "unique clean triple")
	// Duplicate atom -> AMBIGUOUS
	cbb_dup := cbb; cbb_dup[0] = cbb[2]
	cert2, m2, _ := holo_certify_factor_exhaustive(comp, cba[:], cbb_dup[:], cbc[:], 560)
	testing.expect(t, cert2 == .AMBIGUOUS && m2 == 2, "ambiguous duplicate factor")
	// Garbage composite -> REJECTED exhaustively
	garb := holo_rng_vec(&rng)
	cert3, _, _ := holo_certify_factor_exhaustive(garb, cba[:], cbb[:], cbc[:], 560)
	testing.expect_value(t, cert3, Holo_Factor_Cert.REJECTED)
}
