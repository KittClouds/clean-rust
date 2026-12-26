package attention

import "core:testing"

@(test)
test_exp_outward_soundness_and_r2_negative_control :: proc(t: ^testing.T) {
	// Verify anchor constants match exact 60-digit floor/ceil & unit-gap check
	testing.expect_value(t, ATTN_LN2_LO_Q20, i64(726817))
	testing.expect_value(t, ATTN_LN2_HI_Q20, i64(726818))
	testing.expect(t, ATTN_R2_FAILED_LUT8_LO1 > ATTN_LUT8_LO_Q20[1], "R2 LUT8 failure preserved")
	testing.expect(t, ATTN_R2_FAILED_LUT16_LO1 > ATTN_LUT16_LO_Q20[1], "R2 LUT16 failure preserved")
	// Verify monotonicity and ordering across modes
	prev_lo: i64 = ATTN_Q20_ONE
	prev_hi: i64 = ATTN_Q20_ONE
	for i := 0; i <= 4096; i += 1 {
		x := -i64(i) * (ATTN_Q20_ONE / 256) // [-16, 0] Q8.8
		l3, h3 := attn_exp_bounds(x, x, .TAYLOR3)
		l4, h4 := attn_exp_bounds(x, x, .TAYLOR4)
		l8, h8 := attn_exp_bounds(x, x, .LUT8)
		l16, h16 := attn_exp_bounds(x, x, .LUT16)
		testing.expect(t, l3 <= h3 && l4 <= h4 && l8 <= h8 && l16 <= h16, "lo <= hi")
		// All 4 enclosures must overlap (non-empty intersection!)
		max_l := max(max(l3, l4), max(l8, l16))
		min_h := min(min(h3, h4), min(h8, h16))
		testing.expect(t, max_l <= min_h, "common intersection non-empty")
		testing.expect(t, l16 <= prev_lo + 1 && h16 <= prev_hi + 1, "monotonic non-increasing")
		prev_lo = l16; prev_hi = h16
	}
	// Checked positive clamp & deep underflow
	_, _, clamped, _ := attn_exp_bounds_checked(100, 200, .LUT16)
	testing.expect(t, clamped, "positive clamp flagged")
	ul, uh, _, ufl := attn_exp_bounds_checked(-22 * ATTN_LN2_HI_Q20, -22 * ATTN_LN2_HI_Q20, .LUT16)
	testing.expect(t, ufl && ul == 0 && uh == 1, "underflow yields (0,1)")
	// Verify inv_sqrt_q20 bounds for standard head dims
	lo64, hi64 := attn_inv_sqrt_q20_bounds(64)
	testing.expect(t, lo64 == 131072 && hi64 == 131072, "1/sqrt(64) exact")
	lo32, hi32 := attn_inv_sqrt_q20_bounds(32)
	testing.expect(t, lo32 == 185363 && hi32 == 185364, "1/sqrt(32) bracket")
}

@(test)
test_masking_and_streaming_softmax_parity :: proc(t: ^testing.T) {
	scores := [?]i64{10, -4, 7, 2, -12, 9, 0, 5}
	vals   := [?]i64{1000, -500, 2048, 300, -900, 4096, 100, 750}
	zero_mask := [1]u64{0}
	res_all := attn_standard_dense_ref(scores[:], vals[:], zero_mask[:], 131072, 0, .LUT16, false)
	testing.expect(t, res_all.status == .ALL_MASKED && res_all.belnap == ATTN_BELNAP_UNKNOWN, "all-masked refused")
	res_str_all := attn_standard_streaming_softmax(scores[:], vals[:], zero_mask[:], 131072, 0, .LUT16)
	testing.expect(t, res_str_all.status == .ALL_MASKED, "streaming all-masked refused")

	// Causal mask allowing first 5 tokens
	mask := [1]u64{0b0001_1111}
	rd := attn_standard_dense_ref(scores[:], vals[:], mask[:], 131072, 0, .LUT16, false)
	rs := attn_standard_streaming_softmax(scores[:], vals[:], mask[:], 131072, 0, .LUT16)
	testing.expect(t, rd.status == .OK && rs.status == .OK && rd.active_count == 5, "masked ok")
	diff := rd.out_q12 - rs.out_q12
	if diff < 0 { diff = -diff }
	testing.expect(t, diff <= 2, "streaming matches dense within 2 Q12 ULPs")
}

@(test)
test_ratio_divfree_strict_nonstrict_and_256bit_cmp :: proc(t: ^testing.T) {
	// Test 256-bit comparison safety near i128 boundary
	big := i128(1) << 100
	testing.expect_value(t, attn_cmp_rat_i128(big, big + 1, big - 1, big), 1)
	testing.expect_value(t, attn_cmp_rat_i128(-big, big + 1, -(big - 1), big), -1)

	// Exact threshold equality: w = [1, 1], v = [10, 20], theta = 15 (strict FALSE, non-strict TRUE!)
	a := [?]i64{1000, 1000}
	b := [?]i64{1000, 1000}
	v := [?]i64{10, 20}
	ord := [?]int{0, 1}
	scr: [8 * 3]i128
	rr := attn_ratio_rational_extrema(a[:], b[:], v[:], ord[:], scr[:])
	testing.expect(t, attn_ratio_predicate_check(rr, 15, 1, true) == -1, "strict 15 > 15 is FALSE")
	testing.expect(t, attn_ratio_predicate_check(rr, 15, 1, false) == 1, "non-strict 15 >= 15 is TRUE")
	ds, _, _, _ := attn_obligation_divfree_rat(a[:], b[:], v[:], 15, 1, true)
	dn, _, _, _ := attn_obligation_divfree_rat(a[:], b[:], v[:], 15, 1, false)
	testing.expect(t, ds == -1 && dn == 1, "divfree exact equality matches ratio")

	// Random 1,000-trial equivalence (strict & non-strict)
	rng := attn_rng_seed(0xC0FFEE_2026)
	av := make([]i64, 16); defer delete(av)
	bv := make([]i64, 16); defer delete(bv)
	vv := make([]i64, 16); defer delete(vv)
	ov := make([]int, 16); defer delete(ov)
	s8 := make([]i128, 8 * 17); defer delete(s8)
	for trial in 0 ..< 1000 {
		for i in 0 ..< 16 {
			lo := attn_rng_range_i64(&rng, 0, 10000)
			hi := lo + attn_rng_range_i64(&rng, 0, 5000)
			if i == 0 && hi == 0 { hi = 1 }
			av[i] = lo; bv[i] = hi
			vv[i] = attn_rng_range_i64(&rng, -200, 200)
			ov[i] = i
		}
		// insertion sort ov by vv
		for i in 1 ..< 16 {
			key := ov[i]
			j := i - 1
			for j >= 0 && vv[ov[j]] > vv[key] { ov[j + 1] = ov[j]; j -= 1 }
			ov[j + 1] = key
		}
		theta_n := i128(attn_rng_range_i64(&rng, -220, 220))
		strict := (trial & 1) == 0
		r := attn_ratio_rational_extrema(av, bv, vv, ov, s8)
		dr := attn_ratio_predicate_check(r, theta_n, 1, strict)
		dd, _, _, ok := attn_obligation_divfree_rat(av, bv, vv, theta_n, 1, strict)
		testing.expect(t, ok && dr == dd, "1000/1000 exact equivalence")
	}
}

@(test)
test_bca_published_plain_gla_sw_and_rebase :: proc(t: ^testing.T) {
	rng := attn_rng_seed(0xBCA_2612)
	T :: 36; DK :: 8; R :: 4; M :: 6
	q := make([]i64, T * DK); defer delete(q)
	k := make([]i64, T * DK); defer delete(k)
	a := make([]i64, T * R);  defer delete(a)
	b := make([]i64, T * R);  defer delete(b)
	c := make([]i64, T * M);  defer delete(c)
	B := make([]i64, M * DK); defer delete(B)
	lam := make([]i64, T * M); defer delete(lam)
	for i in 0 ..< len(q) { q[i] = attn_rng_range_i64(&rng, -3, 3) }
	for i in 0 ..< len(k) { k[i] = attn_rng_range_i64(&rng, -3, 3) }
	for i in 0 ..< len(a) { a[i] = attn_rng_range_i64(&rng, -2, 2) }
	for i in 0 ..< len(b) { b[i] = attn_rng_range_i64(&rng, -2, 2) }
	for i in 0 ..< len(c) { c[i] = attn_rng_range_i64(&rng, -2, 2) }
	for i in 0 ..< len(B) { B[i] = attn_rng_range_i64(&rng, -2, 2) }
	for i in 0 ..< len(lam) { lam[i] = attn_rng_range_i64(&rng, 0, 50000) }

	// Plain global + SW-BCA (w=10) + right-context gate eta=3
	mm_g, ck_g := attn_bca_plain_parity(T, DK, R, M, q, k, a, b, c, B, 3, 0)
	testing.expect(t, mm_g == 0 && ck_g == T*(T+1)/2, "plain BCA exact parity")
	mm_w, _ := attn_bca_plain_parity(T, DK, R, M, q, k, a, b, c, B, 2, 10)
	testing.expect(t, mm_w == 0, "SW-BCA exact parity")

	// GLA with lambda == 0 MUST be 0 error exact!
	zero_lam := make([]i64, T * M); defer delete(zero_lam)
	g0 := attn_bca_gla_verify(T, DK, R, M, 16, q, k, a, b, c, B, zero_lam, 200000)
	testing.expect(t, g0.max_abs_err_fold == 0 && g0.max_abs_err_tiled == 0, "GLA zero-decay exact")

	// GLA with nonzero decay & 16-token tiling
	g1 := attn_bca_gla_verify(T, DK, R, M, 16, q, k, a, b, c, B, lam, 200000)
	testing.expect(t, g1.max_abs_err_fold < 50000 && g1.max_abs_err_tiled < 50000, "GLA tiled bounded rounding")

	// Rebased fixed-epoch parity
	rb := attn_bca_rebase_benchmark(256, 4, 4, 16, 0x1234, 0, 256)
	testing.expect(t, rb.mismatches == 0 && rb.same_signed_bits < rb.naive_signed_bits, "rebase exact & narrower")
}

@(test)
test_gda2_published_wy_and_tied_reductions :: proc(t: ^testing.T) {
	rng := attn_rng_seed(0x6DA2_2605)
	C :: 8; DK :: 4; DV :: 4
	S0 := make([]i64, DK * DV); defer delete(S0)
	S_tok := make([]i64, DK * DV); defer delete(S_tok)
	S_wy := make([]i64, DK * DV); defer delete(S_wy)
	q_c := make([]i64, C * DK); defer delete(q_c)
	k_c := make([]i64, C * DK); defer delete(k_c)
	v_c := make([]i64, C * DV); defer delete(v_c)
	g_c := make([]i64, C * DK); defer delete(g_c)
	a_c := make([]i64, C * DK); defer delete(a_c)
	b_c := make([]i64, C * DK); defer delete(b_c)
	w_c := make([]i64, C * DV); defer delete(w_c)
	O_tok := make([]i64, C * DV); defer delete(O_tok)
	O_wy  := make([]i64, C * DV); defer delete(O_wy)

	for i in 0 ..< len(S0) { S0[i] = attn_rng_range_i64(&rng, -200000, 200000) }
	copy(S_tok, S0)
	for r in 0 ..< C {
		for i in 0 ..< DK {
			q_c[r*DK + i] = attn_rng_range_i64(&rng, -400000, 400000)
			k_c[r*DK + i] = attn_rng_range_i64(&rng, -350000, 350000)
			g_c[r*DK + i] = -attn_rng_range_i64(&rng, 0, 120000)
			lo, hi := attn_exp_bounds(g_c[r*DK + i], g_c[r*DK + i], .LUT16)
			a_c[r*DK + i] = (lo + hi) >> 1
			b_c[r*DK + i] = attn_rng_range_i64(&rng, 0, ATTN_Q20_ONE)
		}
		for j in 0 ..< DV {
			v_c[r*DV + j] = attn_rng_range_i64(&rng, -400000, 400000)
			w_c[r*DV + j] = attn_rng_range_i64(&rng, 0, ATTN_Q20_ONE)
		}
	}
	eb: [DK]i64; rb: [DV]i64; zb: [DV]i64
	for r in 0 ..< C {
		inp := GDA2_Step_Inputs{
			q = q_c[r*DK : (r+1)*DK], k = k_c[r*DK : (r+1)*DK], v = v_c[r*DV : (r+1)*DV],
			alpha = a_c[r*DK : (r+1)*DK], b = b_c[r*DK : (r+1)*DK], w = w_c[r*DV : (r+1)*DV],
		}
		ov := attn_gda2_step_q20(S_tok, DK, DV, inp, eb[:], rb[:], zb[:], O_tok[r*DV : (r+1)*DV])
		testing.expect(t, !ov, "no overflow")
	}
	attn_gda2_chunk_wy_reldecay_q20(C, DK, DV, S0, q_c, k_c, v_c, g_c, b_c, w_c, S_wy, O_wy)
	max_s: i64 = 0
	for i in 0 ..< len(S_tok) { d := S_tok[i] - S_wy[i]; if d < 0 { d = -d }; if d > max_s { max_s = d } }
	max_o: i64 = 0
	for i in 0 ..< len(O_tok) { d := O_tok[i] - O_wy[i]; if d < 0 { d = -d }; if d > max_o { max_o = d } }
	testing.expect(t, max_s <= 64 && max_o <= 64, "chunkwise WY matches tokenwise GDA-2 within Q20 rounding")

	// Exact tied-gate reduction: b_t = beta*1, w_t = beta*1 == KDA bit-for-bit!
	S_g: [DK * DV]i64
	S_k: [DK * DV]i64
	copy(S_g[:], S0); copy(S_k[:], S0)
	beta := i64(600000)
	bt: [DK]i64; wt: [DV]i64; og: [DV]i64; ok: [DV]i64
	for i in 0 ..< DK { bt[i] = beta }
	for j in 0 ..< DV { wt[j] = beta }
	inp0 := GDA2_Step_Inputs{q = q_c[:DK], k = k_c[:DK], v = v_c[:DV], alpha = a_c[:DK], b = bt[:], w = wt[:]}
	_ = attn_gda2_step_q20(S_g[:], DK, DV, inp0, eb[:], rb[:], zb[:], og[:])
	attn_kda_step_q20(S_k[:], DK, DV, q_c[:DK], k_c[:DK], v_c[:DV], a_c[:DK], beta, rb[:], ok[:])
	for i in 0 ..< len(S_g) {
		d := S_g[i] - S_k[i]; if d < 0 { d = -d }
		testing.expect(t, d <= 2, "GDA-2 tied-gate matches KDA within <=2 Q20 ULP rounding associativity")
	}
	for j in 0 ..< DV {
		d := og[j] - ok[j]; if d < 0 { d = -d }
		testing.expect(t, d <= 2, "GDA-2 tied-gate output matches KDA within <=2 Q20 ULP")
	}
	// Exact 0-diff tied-gate reduction when beta = Q20_ONE (exact 1.0!)
	S_g1: [DK * DV]i64; S_k1: [DK * DV]i64
	copy(S_g1[:], S0); copy(S_k1[:], S0)
	for i in 0 ..< DK { bt[i] = ATTN_Q20_ONE }
	for j in 0 ..< DV { wt[j] = ATTN_Q20_ONE }
	inp1 := GDA2_Step_Inputs{q = q_c[:DK], k = k_c[:DK], v = v_c[:DV], alpha = a_c[:DK], b = bt[:], w = wt[:]}
	_ = attn_gda2_step_q20(S_g1[:], DK, DV, inp1, eb[:], rb[:], zb[:], og[:])
	attn_kda_step_q20(S_k1[:], DK, DV, q_c[:DK], k_c[:DK], v_c[:DV], a_c[:DK], ATTN_Q20_ONE, rb[:], ok[:])
	for i in 0 ..< len(S_g1) { testing.expect_value(t, S_g1[i], S_k1[i]) }
	for j in 0 ..< DV { testing.expect_value(t, og[j], ok[j]) }
}
