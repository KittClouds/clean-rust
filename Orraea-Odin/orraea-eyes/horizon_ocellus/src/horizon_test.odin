package horizon_ocellus

import "core:math"
import "core:mem"
import "core:testing"
import abi "../../ocellus_abi"

@(private="file")
xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	s^ = x
	return x
}

@(private="file")
make_perm256 :: proc "contextless" (seed: u64) -> [256]u8 {
	p: [256]u8
	for i in 0 ..< 256 {
		p[i] = u8(i)
	}
	st := seed
	for i := 255; i > 0; i -= 1 {
		st = st * 6364136223846793005 + 1442695040888963407
		j := int((st >> 33) % u64(i + 1))
		p[i], p[j] = p[j], p[i]
	}
	return p
}

@(test)
test_ho_layout_and_zero_heap_pointers :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Saturation_Ceiling), 64)
	testing.expect_value(t, align_of(Saturation_Ceiling), 64)
	testing.expect_value(t, size_of(Ladder_Pin), 64)
	testing.expect_value(t, align_of(Ladder_Pin), 64)
	testing.expect_value(t, size_of(Bit_Audit), 64)
	testing.expect_value(t, align_of(Bit_Audit), 64)
	testing.expect_value(t, size_of(OOD_Calib), 128)
	testing.expect_value(t, align_of(OOD_Calib), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)
	testing.expect_value(t, align_of(abi.Ocellus_Receipt), 64)
}

@(test)
test_ho_g1_saturation_lapse_drift_and_refusals :: proc(t: ^testing.T) {
	nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	neg_inf := transmute(f64)u64(0xfff0_0000_0000_0000)

	// Exact analytic check: A_1 = 1, A_2 = 3 => H = 1 / (2/sqrt(3) - 1) = (2/sqrt(3) + 1)/(4/3 - 1) = 3 + 2*sqrt(3) ~= 6.464101615137754
	s := saturation_doubling_ceiling(interval_point(1.0), interval_point(3.0))
	testing.expect_value(t, s.verdict, .Certified)
	testing.expect_value(t, s.belnap, .True)
	expected_h := 3.0 + 2.0 * math.sqrt(3.0)
	testing.expect(t, s.h_lo <= expected_h && expected_h <= s.h_hi)
	testing.expect(t, s.h_hi - s.h_lo < 1e-13)
	// Deficit bound: 0 <= 1 - r <= 2*f
	testing.expect(t, s.deficit_hi >= 0.25 && s.deficit_hi <= 2.0*s.f_hi + 1e-15)

	// Near horizon A_2 = 4*A_1 - 1e-9 (rationalized formula stays tight & sound!)
	near := saturation_doubling_ceiling(interval_point(1.0), interval_point(4.0 - 1.0e-9))
	testing.expect_value(t, near.verdict, .Certified)
	testing.expect(t, near.h_lo > 7.99e9 && near.h_hi < 8.01e9)
	testing.expect(t, near.deficit_hi <= 2.0*near.f_hi + 1e-15)

	// Hard refusals: A_1 <= 0, A_2 <= A_1, A_2 >= 4*A_1, straddling A_2 = 4*A_1, NaN, Inf, inverted
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(0.0), interval_point(2.0)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(-1.0), interval_point(2.0)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(2.0), interval_point(2.0)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(2.0), interval_point(1.5)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(1.0), interval_point(4.0)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(1.0), interval_point(5.0)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(1.0), Interval_F64{3.9, 4.01}).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(Interval_F64{0.99, 1.01}, Interval_F64{3.9, 3.97}).verdict, .Refused) // 4*0.99=3.96 <= 3.97!
	testing.expect_value(t, saturation_doubling_ceiling(Interval_F64{nan, 1.0}, interval_point(2.0)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(interval_point(1.0), Interval_F64{2.0, pos_inf}).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(Interval_F64{neg_inf, 1.0}, interval_point(2.0)).verdict, .Refused)
	testing.expect_value(t, saturation_doubling_ceiling(Interval_F64{2.0, 1.0}, interval_point(3.0)).verdict, .Refused)

	// Shell-lapse: a=2, z=[0.6, 0.8] => [2/0.64, 2/0.36] = [3.125, 5.5555...]
	sl := saturation_shell_lapse(interval_point(2.0), Interval_F64{0.6, 0.8})
	testing.expect_value(t, sl.verdict, .Certified)
	testing.expect(t, sl.h_lo <= 3.125 && 3.125 <= sl.h_hi)
	testing.expect(t, sl.h_lo <= (2.0/0.36) && (2.0/0.36) <= sl.h_hi)
	// Strictly refuse z_hi >= 1, z_lo < 0, a_lo <= 0, NaN/Inf
	testing.expect_value(t, saturation_shell_lapse(interval_point(2.0), Interval_F64{0.5, 1.0}).verdict, .Refused)
	testing.expect_value(t, saturation_shell_lapse(interval_point(2.0), Interval_F64{0.5, 1.2}).verdict, .Refused)
	testing.expect_value(t, saturation_shell_lapse(interval_point(2.0), Interval_F64{-0.1, 0.5}).verdict, .Refused)
	testing.expect_value(t, saturation_shell_lapse(interval_point(0.0), Interval_F64{0.1, 0.2}).verdict, .Refused)
	testing.expect_value(t, saturation_shell_lapse(interval_point(2.0), Interval_F64{0.1, nan}).verdict, .Refused)

	// Two-radius drift: c=10, r_0=2, eps=0.5, t_lo=4 => 5 +/- 0.0625
	dr := saturation_two_radius_drift(10.0, 2.0, 0.5, 4.0)
	testing.expect_value(t, dr.verdict, .Certified)
	testing.expect(t, dr.h_lo <= 4.9375 && 5.0625 <= dr.h_hi)
	testing.expect_value(t, saturation_two_radius_drift(10.0, 0.0, 0.5, 4.0).verdict, .Refused)
	testing.expect_value(t, saturation_two_radius_drift(10.0, 2.0, 0.5, 0.0).verdict, .Refused)
	testing.expect_value(t, saturation_two_radius_drift(10.0, 2.0, -0.1, 4.0).verdict, .Refused)
	testing.expect_value(t, saturation_two_radius_drift(pos_inf, 2.0, 0.5, 4.0).verdict, .Refused)
}

@(test)
test_ho_g2_scale_pin_and_bit_audits :: proc(t: ^testing.T) {
	nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
	rates := [5]f64{10.0, 7.0, 4.0, 2.0, 0.5}

	// Non-monotone and duplicate-rate ladders refused fail-closed.
	bad_eq := [3]f64{5.0, 5.0, 1.0}
	bad_up := [3]f64{1.0, 3.0, 2.0}
	testing.expect_value(t, ladder_validate_and_pin(bad_eq[:], interval_point(5.0)).err, .Ladder_Not_Antitone)
	testing.expect_value(t, ladder_validate_and_pin(bad_up[:], interval_point(2.0)).err, .Ladder_Not_Antitone)
	testing.expect_value(t, ladder_validate_and_pin(nil, interval_point(1.0)).err, .Ladder_Empty)

	// Edge k=0, interior k=2, edge k=4
	p0 := ladder_validate_and_pin(rates[:], Interval_F64{8.5, 12.0})
	testing.expect_value(t, p0.verdict, .Certified)
	testing.expect_value(t, p0.level_k, i32(0))
	testing.expect_value(t, p0.belnap, .True)

	p2 := ladder_validate_and_pin(rates[:], Interval_F64{2.1, 6.9})
	testing.expect_value(t, p2.verdict, .Certified)
	testing.expect_value(t, p2.level_k, i32(2))

	p4 := ladder_validate_and_pin(rates[:], Interval_F64{0.1, 1.9})
	testing.expect_value(t, p4.verdict, .Certified)
	testing.expect_value(t, p4.level_k, i32(4))

	// Straddling two rungs (including exact endpoint touch) -> Unresolved_Identity
	ps := ladder_validate_and_pin(rates[:], Interval_F64{2.0, 4.0})
	testing.expect_value(t, ps.verdict, .Unresolved)
	testing.expect_value(t, ps.identity, .Unresolved_Identity)
	testing.expect_value(t, ps.belnap, .Neither)
	testing.expect_value(t, ps.straddle_lo, i32(2))
	testing.expect_value(t, ps.straddle_hi, i32(3))

	// Single-element ladder boundary
	one := [1]f64{3.0}
	testing.expect_value(t, ladder_validate_and_pin(one[:], Interval_F64{2.5, 3.5}).level_k, i32(0))
	testing.expect_value(t, ladder_validate_and_pin(one[:], Interval_F64{3.5, 4.0}).verdict, .Refused)

	// Out-of-range, gap between rungs, inverted, NaN -> Refused_Fail_Closed
	testing.expect_value(t, ladder_validate_and_pin(rates[:], Interval_F64{10.5, 11.0}).identity, .Refused_Fail_Closed)
	testing.expect_value(t, ladder_validate_and_pin(rates[:], Interval_F64{0.1, 0.4}).identity, .Refused_Fail_Closed)
	testing.expect_value(t, ladder_validate_and_pin(rates[:], Interval_F64{4.5, 6.5}).identity, .Refused_Fail_Closed)
	testing.expect_value(t, ladder_validate_and_pin(rates[:], Interval_F64{6.0, 3.0}).identity, .Refused_Fail_Closed)
	testing.expect_value(t, ladder_validate_and_pin(rates[:], Interval_F64{nan, 5.0}).identity, .Refused_Fail_Closed)

	// Exact integer 2^b boundary for b = 1..63
	for b := u8(1); b <= 63; b += 1 {
		pow2 := u64(1) << u64(b)
		ok_a := bit_record_code_bound(pow2, b)
		testing.expect_value(t, ok_a.verdict, .Certified)
		testing.expect_value(t, ok_a.belnap, .True)
		testing.expect_value(t, ok_a.bit_deficit, u64(0))

		over_a := bit_record_code_bound(pow2 + 1, b)
		testing.expect_value(t, over_a.verdict, .Bit_Starved)
		testing.expect_value(t, over_a.belnap, .False)
		testing.expect_value(t, over_a.bit_deficit, u64(1))
	}
	testing.expect_value(t, bit_record_code_bound(0, 8).verdict, .Refused)
	testing.expect_value(t, bit_record_code_bound(8, 0).verdict, .Refused)
	testing.expect_value(t, bit_record_code_bound(8, 64).verdict, .Refused)

	// Big-width entropy audit including external constant b = 288012
	ln2_iv := Interval_F64{lo = ln2_lo(), hi = ln2_hi()}
	b_big := CENTER_RECORD_BITS_1000_CONTROL
	ok_big := bit_record_entropy_bound(iv_mul_nonneg(iv_from_u64(b_big - 1), ln2_iv), b_big)
	testing.expect_value(t, ok_big.verdict, .Certified)
	testing.expect_value(t, ok_big.belnap, .True)
	starved_big := bit_record_entropy_bound(iv_mul_nonneg(iv_from_u64(b_big + 10), ln2_iv), b_big)
	testing.expect_value(t, starved_big.verdict, .Bit_Starved)
	testing.expect_value(t, starved_big.belnap, .False)
	testing.expect(t, starved_big.bit_deficit >= 9 && starved_big.bit_deficit <= 11)
}

@(test)
test_ho_g3_beta_ood_simd_and_joint_gate :: proc(t: ^testing.T) {
	// Canonical m=16, d=768 moments
	mu_iv, var_iv, merr := beta_moments_interval(16, 768)
	testing.expect_value(t, merr, .None)
	testing.expect(t, mu_iv.lo <= (16.0/768.0) && (16.0/768.0) <= mu_iv.hi)
	expected_var := 2.0 * 16.0 * 752.0 / (768.0 * 768.0 * 770.0)
	testing.expect(t, var_iv.lo <= expected_var && expected_var <= var_iv.hi)

	// Naive threshold 0.025 sits well inside random Beta(8, 376) bulk (alpha=0.01 -> q ~= 0.0413).
	p_025, perr := beta_upper_tail_interval(16, 768, 0.025)
	testing.expect_value(t, perr, .None)
	testing.expect(t, p_025.lo > 0.25 && p_025.hi < 0.265)

	q_01, qerr := beta_upper_quantile_interval(16, 768, 0.01)
	testing.expect_value(t, qerr, .None)
	testing.expect(t, q_01.lo > 0.041 && q_01.hi < 0.042)
	cant_01, _ := beta_cantelli_upper_hi(mu_iv, var_iv, 0.01)
	testing.expect(t, q_01.hi < cant_01) // Beta quantile is >3x tighter in excess above mu than Cantelli!

	// Odd m case (m=15, d=768): verify Euler positive series stays tight around exact value (~0.008777 at x=0.04)
	p_odd, oerr := beta_upper_tail_interval(15, 768, 0.04)
	testing.expect_value(t, oerr, .None)
	testing.expectf(t, p_odd.lo > 0.0087 && p_odd.hi < 0.0089, "p_odd=[%.16e, %.16e]", p_odd.lo, p_odd.hi)

	// Edge cases: m=1 (a=0.5, non-monotone ratio guard), odd d, x=0/1, subnormal ln
	p_m1, m1err := beta_upper_tail_interval(1, 768, 0.04)
	testing.expect_value(t, m1err, .None)
	testing.expect(t, p_m1.lo >= 0.0 && p_m1.hi <= 1.0 && p_m1.lo <= p_m1.hi)
	p_od, oderr := beta_upper_tail_interval(16, 769, 0.025)
	testing.expect_value(t, oderr, .None)
	testing.expect(t, p_od.lo > 0.25 && p_od.hi < 0.265)
	p_z, _ := beta_upper_tail_interval(16, 768, 0.0)
	p_1, _ := beta_upper_tail_interval(16, 768, 1.0)
	testing.expect(t, p_z.lo == 1.0 && p_z.hi == 1.0 && p_1.lo == 0.0 && p_1.hi == 0.0)
	ln_sub := iv_ln_scalar(min_subnormal_f64())
	true_ln_sub := -1074.0 * 0.693147180559945309417
	testing.expectf(t, ln_sub.lo <= true_ln_sub && ln_sub.hi >= true_ln_sub && (ln_sub.hi - ln_sub.lo) < 1e-11, "ln_sub=[%.15e, %.15e]", ln_sub.lo, ln_sub.hi)
	ln_max := iv_ln_scalar(transmute(f64)u64(0x7fef_ffff_ffff_ffff))
	true_ln_max := 709.782712893384 // ln((2 - 2^-52)*2^1023)
	testing.expectf(t, ln_max.lo <= true_ln_max && ln_max.hi >= true_ln_max && (ln_max.hi - ln_max.lo) < 1e-11, "ln_max=[%.15e, %.15e]", ln_max.lo, ln_max.hi)

	// Raw-threshold-only acceptance refused when raw_threshold = 0.025 collides with Beta bulk!
	g_ref := ood_evaluate_joint_gate(16, 768, 0.01, 0.20, 0.025, 0.5, 0.1, 128.0, 32.0)
	testing.expect(t, g_ref.bulk_collision)
	testing.expect(t, !g_ref.accepted_ood)
	testing.expect_value(t, g_ref.verdict, .Refused)
	testing.expect_value(t, g_ref.identity, .Refused_Fail_Closed)

	// Calibrated threshold = 0.055 (> beta_q_hi) passes all three gates -> Accepted!
	g_acc := ood_evaluate_joint_gate(16, 768, 0.01, 0.20, 0.055, 0.5, 0.1, 128.0, 32.0)
	testing.expect(t, !g_acc.bulk_collision)
	testing.expect(t, g_acc.accepted_ood)
	testing.expect_value(t, g_acc.belnap, .True)

	// Fails participation (1-hot spike) or margin -> Rejected (belnap = .False)!
	g_low_part := ood_evaluate_joint_gate(16, 768, 0.01, 0.20, 0.055, 0.5, 0.1, 1.0, 32.0)
	testing.expect(t, !g_low_part.accepted_ood)
	testing.expect_value(t, g_low_part.belnap, .False)
	g_low_marg := ood_evaluate_joint_gate(16, 768, 0.01, 0.20, 0.055, 0.02, 0.1, 128.0, 32.0)
	testing.expect(t, !g_low_marg.accepted_ood)
	testing.expect_value(t, g_low_marg.belnap, .False)

	// SIMD norm/participation kernel on uniform vector (proj = m/d, participation = d) and spike (participation = 1).
	unif: [768]f64
	for i in 0 ..< 768 { unif[i] = 1.0 }
	pr, part, serr := ood_vector_stats_simd(unif[:], 16)
	testing.expect_value(t, serr, .None)
	testing.expect(t, abs(pr - (16.0/768.0)) < 1e-14)
	testing.expect(t, abs(part - 768.0) < 1e-11)

	spike: [768]f64
	spike[0] = 3.0
	pr_s, part_s, serr_s := ood_vector_stats_simd(spike[:], 16)
	testing.expect_value(t, serr_s, .None)
	testing.expect(t, abs(pr_s - 1.0) < 1e-14)
	testing.expect(t, abs(part_s - 1.0) < 1e-14)

	// Zero / non-finite vectors refused fail-closed.
	zero_v: [16]f64
	_, _, zerr := ood_vector_stats_simd(zero_v[:], 4)
	testing.expect_value(t, zerr, .Invalid_OOD_Vector)
	nan_v: [16]f64
	nan_v[7] = transmute(f64)u64(0x7ff8_0000_0000_0000)
	_, _, nerr := ood_vector_stats_simd(nan_v[:], 4)
	testing.expect_value(t, nerr, .Non_Finite_Input)
}

@(test)
test_ho_g4_ocellus_emit_causal_belnap_and_nb2_g1 :: proc(t: ^testing.T) {
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	ok_causal := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xAA55}
	bad_causal := abi.Causal_Stamp{source_epoch = 13, available_epoch = 12, origin_root = 0xAA55}

	sat := saturation_doubling_ceiling(interval_point(1.0), interval_point(3.0))
	r_sat, ok_s := emit_saturation_receipt(7, sat, ok_causal, 0x05)
	testing.expect(t, ok_s)
	testing.expect_value(t, r_sat.ocellus, .Horizon_Scale)
	testing.expect_value(t, r_sat.probe_cost, COST_SATURATION_CEIL)
	testing.expect_value(t, r_sat.belnap, .True)

	// Future epoch smuggling refused.
	r_bad_c, ok_bc := emit_saturation_receipt(7, sat, bad_causal, 0x05)
	testing.expect(t, !ok_bc)
	testing.expect_value(t, r_bad_c.identity, .Refused_Fail_Closed)

	// Strict +/-Inf refusal (Camp 5 First Light intake discipline).
	r_inf, ok_inf := emit_pair_scale_receipt(1, Interval_F64{0.0, pos_inf}, 2, interval_point(1.0), ok_causal, 99, 2, 0x01)
	testing.expect(t, !ok_inf)
	testing.expect_value(t, r_inf.identity, .Refused_Fail_Closed)

	// Contradictory certified scale-ladder pins -> Belnap .Contested!
	rates := [4]f64{10.0, 5.0, 2.0, 1.0}
	pin_a := ladder_validate_and_pin(rates[:], Interval_F64{4.0, 6.0}) // k=1
	pin_b := ladder_validate_and_pin(rates[:], Interval_F64{1.5, 2.5}) // k=2
	r_con, ok_con := emit_ladder_contradiction_join(99, pin_a, pin_b, ok_causal, 0x03)
	testing.expect(t, ok_con)
	testing.expect_value(t, r_con.belnap, .Contested)
	testing.expect_value(t, r_con.identity, .Refused_Fail_Closed)

	// NB2-G1 S_256 permutation + epoch_offset = 4096 invariance (no raw-handle tiebreak).
	p1 := make_perm256(0x1234_5678_9ABC_DEF0)
	p2 := make_perm256(0xFEDC_BA98_7654_3210)
	iv_a := Interval_F64{sat.h_lo, sat.h_hi}
	iv_b := Interval_F64{sat.h_lo, sat.h_hi}
	for i in 0 ..< 256 {
		a0, b0 := u64(i), u64((i + 17) % 256)
		a1, b1 := u64(p1[i]), u64(p1[(i + 17) % 256])
		a2, b2 := u64(p2[i]) + 4096, u64(p2[(i + 17) % 256]) + 4096
		r0, o0 := emit_pair_scale_receipt(a0, iv_a, b0, iv_b, ok_causal, 0, 4, 0x07)
		r1, o1 := emit_pair_scale_receipt(a1, iv_a, b1, iv_b, ok_causal, 0, 4, 0x07)
		r2, o2 := emit_pair_scale_receipt(a2, iv_a, b2, iv_b, ok_causal, 0, 4, 0x07)
		testing.expect(t, o0 && o1 && o2)
		testing.expect_value(t, r0.ocellus, .Horizon_Scale)
		testing.expect_value(t, r0.identity, .Unresolved_Identity) // overlapping non-point interval
		testing.expect(t, abi.ocellus_epistemic_equal(r0, r1))
		testing.expect(t, abi.ocellus_epistemic_equal(r1, r2))

		// Point tie -> Confirmed_Tie, permutation-invariant.
		t0, ot0 := emit_pair_scale_receipt(a0, interval_point(5.0), b0, interval_point(5.0), ok_causal, 0, 4, 0x07)
		t1, ot1 := emit_pair_scale_receipt(a1, interval_point(5.0), b1, interval_point(5.0), ok_causal, 0, 4, 0x07)
		t2, ot2 := emit_pair_scale_receipt(a2, interval_point(5.0), b2, interval_point(5.0), ok_causal, 0, 4, 0x07)
		testing.expect(t, ot0 && ot1 && ot2)
		testing.expect_value(t, t0.identity, .Confirmed_Tie)
		testing.expect(t, abi.ocellus_epistemic_equal(t0, t1))
		testing.expect(t, abi.ocellus_epistemic_equal(t1, t2))
	}
}

@(test)
test_ho_zero_alloc_hot_path_10000 :: proc(t: ^testing.T) {
	rates := [16]f64{1000, 500, 250, 125, 64, 32, 16, 8, 4, 2, 1, 0.5, 0.25, 0.125, 0.0625, 0.03125}
	causal := abi.Causal_Stamp{source_epoch = 1, available_epoch = 2, origin_root = 0x55}
	vec: [64]f64
	for i in 0 ..< 64 { vec[i] = f64(i + 1) * 0.01 }

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	seed := u64(0x9E37_79B9_7F4A_7C15)
	acc: u64
	for iter in 0 ..< 10000 {
		u := f64(1 + (xorshift64(&seed) % 1000)) / 1000.0
		a1 := 1.0 + u * 0.1
		a2 := a1 * (1.2 + u * 2.5)
		sat := saturation_doubling_ceiling(interval_point(a1), interval_point(a2))
		r_sat, _ := emit_saturation_receipt(u64(iter), sat, causal, 1)
		pin := ladder_pin_prevalidated(rates[:], Interval_F64{15.5, 16.5})
		ba := bit_record_code_bound(u64(1 << 10) + u64(iter % 3), 10)
		pr, part, _ := ood_vector_stats_simd(vec[:], 16)
		pt, _ := beta_upper_tail_interval(16, 64, 0.30)
		acc ~= u64(r_sat.belnap) ~ u64(pin.level_k + 1) ~ u64(ba.bit_deficit) ~ u64(pr > 0.0 && part > 1.0 && pt.hi <= 1.0)
	}
	testing.expect(t, acc != 0 || acc == 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
