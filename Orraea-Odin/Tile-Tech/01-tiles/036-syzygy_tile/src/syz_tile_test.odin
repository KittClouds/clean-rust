package syzygy_tile

import "core:testing"

@(test)
test_syz_perm_gf2_and_lossy_refusals :: proc(t: ^testing.T) {
	// Permutation bijection + collision refusal
	p_ok := [8]u8{3, 7, 0, 5, 1, 6, 2, 4}
	inv_p: [8]u8
	v, r, lb, _ := syz_audit_and_invert_perm(p_ok[:], inv_p[:])
	testing.expect_value(t, v, Syz_Gauge_Verdict.Admitted_Invertible)
	testing.expect_value(t, r, u8(8)); testing.expect_value(t, lb, u8(0))
	for i in 0 ..< 8 { testing.expect_value(t, int(inv_p[p_ok[i]]), i) }

	p_bad := [8]u8{3, 7, 0, 5, 1, 6, 2, 3} // duplicate 3 -> 1 lost slot!
	vb, rb, lbb, _ := syz_audit_and_invert_perm(p_bad[:], inv_p[:])
	testing.expect_value(t, vb, Syz_Gauge_Verdict.Refused_Lossy)
	testing.expect_value(t, rb, u8(7)); testing.expect_value(t, lbb, u8(1))

	// GF(2) involution + general invertible + 1-bit loss refusal
	cnot_inv := [4]u64{0b0011, 0b0010, 0b1100, 0b1000}
	gf_inv: [4]u64
	vg, rg, lg, is_inv, _ := syz_audit_and_invert_gf2(cnot_inv[:], 4, gf_inv[:])
	testing.expect_value(t, vg, Syz_Gauge_Verdict.Admitted_Invertible)
	testing.expect_value(t, rg, u8(4)); testing.expect_value(t, lg, u8(0))
	testing.expect(t, is_inv, "double CNOT is involution")

	drop0 := [4]u64{0b0000, 0b0010, 0b0100, 0b1000}
	vd, rd, ld, _, _ := syz_audit_and_invert_gf2(drop0[:], 4, gf_inv[:])
	testing.expect_value(t, vd, Syz_Gauge_Verdict.Refused_Rank_Deficient)
	testing.expect_value(t, rd, u8(3)); testing.expect_value(t, ld, u8(1))
}

@(test)
test_syz_orth_walsh_hadamard_and_stale_gen :: proc(t: ^testing.T) {
	// Exact 4x4 Walsh-Hadamard orthogonal rotation: H^T H = 4 * I (shift_log2 = 2, zero float/sqrt!)
	h4 := [16]i64{
		1,  1,  1,  1,
		1, -1,  1, -1,
		1,  1, -1, -1,
		1, -1, -1,  1,
	}
	h4_inv: [16]i64
	v, sh, _ := syz_audit_and_invert_orth(h4[:], 4, h4_inv[:])
	testing.expect_value(t, v, Syz_Gauge_Verdict.Admitted_Invertible)
	testing.expect_value(t, sh, u8(2))
	x := [4]i64{7, -3, 12, 5}
	y: [4]i64; xr: [4]i64
	syz_transport_vec_orth(h4[:], 4, 0, x[:], y[:])
	syz_transport_vec_orth(h4_inv[:], 4, sh, y[:], xr[:])
	for i in 0 ..< 4 { testing.expect_value(t, xr[i], x[i]) }

	// Non-orthogonal shear MUST refuse!
	shear := [16]i64{1, 1, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1}
	vs, _, _ := syz_audit_and_invert_orth(shear[:], 4, h4_inv[:])
	testing.expect_value(t, vs, Syz_Gauge_Verdict.Refused_Non_Orthogonal)

	// Stale gauge_gen replay MUST refuse!
	st: Syz_State_64
	f1 := syz_emit_seam_frame(&st, 1, 2, 10, .Orth_Signed_Hadamard, 4, 4, 0, sh, .Admitted_Invertible, true, 0xABC, 4)
	testing.expect_value(t, f1.verdict, Syz_Gauge_Verdict.Admitted_Invertible)
	f2 := syz_emit_seam_frame(&st, 1, 2, 9, .Orth_Signed_Hadamard, 4, 4, 0, sh, .Admitted_Invertible, true, 0xABC, 4)
	testing.expect_value(t, f2.verdict, Syz_Gauge_Verdict.Refused_Stale_Gen)
}

@(test)
test_syz_f2b_and_vespera_arena :: proc(t: ^testing.T) {
	st: Syz_State_64
	ih, it, ic, lr, la := syz_run_f2b_arena(&st)
	testing.expect_value(t, ic, i32(0))
	testing.expect_value(t, lr, u32(1024))
	testing.expect_value(t, la, u32(0))
	testing.expect(t, (ih * 1000) / it >= 930, "F2B invertible accuracy")

	wh, nh, tot, cw, sr, lrv, nor := syz_run_vespera_seam_sim(&st)
	testing.expect_value(t, cw, u32(0))
	testing.expect_value(t, sr, u32(2))
	testing.expect_value(t, lrv, u32(2))
	testing.expect_value(t, nor, u32(1))
	testing.expect(t, wh > nh + 50, "SYZYGY preserves Vespera co-adaptation")
	_ = tot
}
