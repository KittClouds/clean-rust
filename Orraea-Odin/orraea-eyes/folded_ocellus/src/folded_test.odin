package folded_ocellus

import "core:mem"
import "core:testing"
import ar "../../eye_arith"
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

@(test)
test_fo_g0_zero_alloc_hot_path :: proc(t: ^testing.T) {
	q: [64]u32
	x: [64]u32
	for i in 0 ..< 64 {
		q[i] = transmute(u32)(f32(i + 1) * 0.125)
		x[i] = transmute(u32)(f32(64 - i) * 0.0625)
	}

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	causal := abi.Causal_Stamp{source_epoch = 1, available_epoch = 2, origin_root = 0x55}
	acc: u64
	for iter in 0 ..< 10000 {
		s, err := eval_dot_two_speed(q[:], x[:], false, true)
		testing.expect_value(t, err, .None)
		r, ok := emit_unary_receipt(u64(iter), s, causal, 0x01)
		testing.expect(t, ok)
		acc ~= u64(r.belnap) ~ u64(r.flags)
	}
	testing.expect(t, acc == 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_fo_g1_two_speed_escalation_and_signed_zero :: proc(t: ^testing.T) {
	// (i) 10^20 -> 1.0 transient spike must escalate automatically to [10]u64 with 0 bit loss.
	q_spike := [4]u32{
		transmute(u32)f32(1.0e20),
		transmute(u32)f32(1.0),
		transmute(u32)f32(-1.0e20),
		transmute(u32)f32(0.0),
	}
	x_spike := [4]u32{
		transmute(u32)f32(1.0),
		transmute(u32)f32(1.0),
		transmute(u32)f32(1.0),
		transmute(u32)f32(0.0),
	}
	s_spike, e_spike := eval_dot_two_speed(q_spike[:], x_spike[:], true, true)
	testing.expect_value(t, e_spike, .None)
	testing.expect(t, s_spike.escalated)
	testing.expect(t, s_spike.exact_bits_ok)
	testing.expect_value(t, s_spike.delivered_f32, transmute(u32)f32(1.0))

	// (ii) Subnormal near-tie must escalate automatically to [10]u64 with exact RN32 match.
	q_sub := [2]u32{0x0000_0001, 0x0000_0001}
	x_sub := [2]u32{0x3F80_0000, 0x3F80_0000}
	s_sub, e_sub := eval_dot_two_speed(q_sub[:], x_sub[:], true, true)
	testing.expect_value(t, e_sub, .None)
	testing.expect(t, s_sub.escalated)
	exact_sub, _ := ar.dot_f32_bits(q_sub[:], x_sub[:])
	testing.expect_value(t, s_sub.exact_640, exact_sub.limbs)
	testing.expect_value(t, s_sub.delivered_f32, ar.round_to_f32_bits(exact_sub))

	// (iii) Well-conditioned dyadic row stays on EFT fast path.
	q_norm := [4]u32{
		transmute(u32)f32(1.0),
		transmute(u32)f32(2.0),
		transmute(u32)f32(3.0),
		transmute(u32)f32(4.0),
	}
	x_norm := [4]u32{
		transmute(u32)f32(0.5),
		transmute(u32)f32(0.5),
		transmute(u32)f32(0.5),
		transmute(u32)f32(0.5),
	}
	s_norm, e_norm := eval_dot_two_speed(q_norm[:], x_norm[:], true, true)
	testing.expect_value(t, e_norm, .None)
	testing.expect(t, !s_norm.escalated)
	testing.expect_value(t, s_norm.delivered_f32, transmute(u32)f32(5.0))

	// (iv) +0.0 -> -0.0 raw-bit identity must change gauss_continuity flux checksum!
	q_pos0 := [2]u32{0x0000_0000, 0x3F80_0000}
	q_neg0 := [2]u32{0x8000_0000, 0x3F80_0000}
	x_id   := [2]u32{0x3F80_0000, 0x3F80_0000}
	s_pos, _ := eval_dot_two_speed(q_pos0[:], x_id[:], true, true)
	s_neg, _ := eval_dot_two_speed(q_neg0[:], x_id[:], true, true)
	testing.expect(t, s_pos.flux_checksum != s_neg.flux_checksum)
	testing.expect_value(t, s_pos.delivered_f32, s_neg.delivered_f32)
}

@(test)
test_fo_g2_split_canary_honesty_blowup1 :: proc(t: ^testing.T) {
	q_old := [4]u32{0x3F80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000}
	x_vec := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	s, err := eval_dot_two_speed(q_old[:], x_vec[:], true, true)
	testing.expect_value(t, err, .None)
	testing.expect_value(t, affine_probe_verify(s), .None)
	testing.expect_value(t, gauss_continuity_verify(s.flux_checksum, q_old[:], x_vec[:]), .None)

	// (i) Injected EFT rounding/scaling drift trips affine_probe in O(1).
	s_drift := s
	s_drift.dd_hi += 0.25
	testing.expect_value(t, affine_probe_verify(s_drift), .Canary_Affine_Drift)
	causal := abi.Causal_Stamp{source_epoch = 1, available_epoch = 1, origin_root = 11}
	r_drift, ok_drift := emit_unary_receipt(10, s_drift, causal, 0x01)
	testing.expect(t, !ok_drift)
	testing.expect_value(t, r_drift.identity, .Refused_Fail_Closed)

	// (ii) Blowup #1 negative control: omitted dirty coordinate in J(n)!
	// Live q_new changed coord 2, while stale score state kept old coord 2.
	// affine_probe stays CLEAN (cannot detect omitted edit), while gauss_continuity catches it 100%!
	q_new := q_old
	q_new[2] = transmute(u32)f32(99.0)
	testing.expect_value(t, affine_probe_verify(s), .None)
	testing.expect_value(t, gauss_continuity_verify(s.flux_checksum, q_new[:], x_vec[:]), .Canary_Gauss_Flux_Mismatch)

	r_gauss, ok_gauss := emit_unary_receipt(10, s, causal, 0x01, q_new[:], x_vec[:])
	testing.expect(t, !ok_gauss)
	testing.expect_value(t, r_gauss.identity, .Refused_Fail_Closed)
	rc := emit_gauss_conflict_receipt(10, 1, COST_FAST_EFT + COST_CANARY_AUDIT, 0x01)
	testing.expect_value(t, rc.belnap, .Contested)
	testing.expect_value(t, rc.identity, .Refused_Fail_Closed)
}

@(test)
test_fo_g3_portfolio_trail_aperture_binade_and_fence :: proc(t: ^testing.T) {
	// 1. Score-only anchor MUST refuse endpoint factorization.
	p := Motion_Portfolio{
		mode_count   = 2,
		a_now        = {0 = 0.0, 1 = 0.0},
		a_anchor     = {0 = 0.0, 1 = 0.0},
		b_anchor     = {0 = 2.0, 1 = -3.0},
		delta_b_lo   = {0 = 0.0, 1 = 0.0},
		delta_b_hi   = {0 = 0.0, 1 = 0.0},
		bilinear_m   = {0 = 4.0, 1 = 5.0},
		has_latent_b = false,
	}
	_, err_score_only := portfolio_bilinear_interval(p)
	testing.expect_value(t, err_score_only, .Missing_Latent_Anchor)

	// 2. a_t: 0 -> +1 -> 0 collapses cross-term uncertainty to exact [0, 0].
	p.has_latent_b = true
	p.a_now[0] = 1.0
	iv_mid, err_mid := portfolio_bilinear_interval(p)
	testing.expect_value(t, err_mid, .None)
	testing.expect(t, iv_mid.lo <= 8.0 && 8.0 <= iv_mid.hi)
	p.a_now[0] = 0.0
	iv_ret, err_ret := portfolio_bilinear_interval(p)
	testing.expect_value(t, err_ret, .None)
	testing.expect(t, iv_ret.lo == 0.0 && iv_ret.hi == 0.0)

	// 3. 10x query-norm amplification control: live bound covers true drift, static q0 fails!
	p.q0_norm_hi = 1.0
	p.q_norm_hi  = 10.0
	p.unobs_rho  = 0.5
	p.condensation_radius = 0.0
	live_r, err_lr := portfolio_private_residual(p)
	testing.expect_value(t, err_lr, .None)
	testing.expect(t, live_r >= 5.0)
	testing.expect(t, p.q0_norm_hi * p.unobs_rho < 5.0)

	// 4. TrailAperture 1-register bank cap: 0 false bounds over 10,000 random subsets!
	rhos: [BANK_CAP]f64
	seed := u64(0xBADC0FFE_12345678)
	for i in 0 ..< BANK_CAP {
		rhos[i] = f64(1 + (xorshift64(&seed) % 100)) * 0.001
	}
	// Make item 0 quiet and item 1 noisy to verify singleton never blows up to full bank_cap.
	rhos[0] = 0.001
	rhos[1] = 1.0
	live := u64(0xFFFF_FFFF_FFFF_FFFF)
	bank, err_b := trail_aperture_build_bank(2.0, rhos[:], live, 1000.0)
	testing.expect_value(t, err_b, .None)
	testing.expect(t, bank.quiet_certified)
	testing.expect(t, trail_aperture_subset_bound(bank, u64(1)) <= bank.max_item_rho)
	testing.expect(t, trail_aperture_subset_bound(bank, u64(1)) < bank.bank_cap)
	for _ in 0 ..< 10000 {
		mask := xorshift64(&seed)
		bound := trail_aperture_subset_bound(bank, mask)
		true_sum := 0.0
		for i in 0 ..< BANK_CAP {
			if (mask & (u64(1) << u64(i))) != 0 {
				true_sum += 2.0 * rhos[i]
			}
		}
		testing.expect(t, bound >= true_sum * (1.0 - 1e-12))
	}

	// 5. On-demand sparse residual matches full vector dot delta.
	q0 := [8]u32{0x3F80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000, 0x3F00_0000, 0xBF80_0000, 0x40A0_0000, 0x3E80_0000}
	x0 := [8]u32{0x3F80_0000, 0xBF80_0000, 0x4000_0000, 0x3F00_0000, 0x4040_0000, 0x4000_0000, 0x3E80_0000, 0x4080_0000}
	qe := [2]Sparse_Edit{{1, 0x4080_0000}, {5, 0x3F80_0000}}
	xe := [2]Sparse_Edit{{1, 0x4000_0000}, {7, 0xBF80_0000}}
	delta, err_d := eval_sparse_delta_exact_640(q0[:], x0[:], qe[:], xe[:])
	testing.expect_value(t, err_d, .None)
	q1 := q0; x1 := x0
	q1[1] = 0x4080_0000; q1[5] = 0x3F80_0000
	x1[1] = 0x4000_0000; x1[7] = 0xBF80_0000
	d0, _ := ar.dot_f32_bits(q0[:], x0[:])
	d1, _ := ar.dot_f32_bits(q1[:], x1[:])
	expected_delta := ar.Fixed_640{limbs = ar.subtract_unsigned_640(d1.limbs, d0.limbs)}
	testing.expect_value(t, delta.limbs, expected_delta.limbs)

	// 6. O(1) RN32 binade-crossing guard catches translation collapsing separation!
	ok_bin, err_bin := rn32_binade_guard_ok(1.0, 1.0 + transmute(f64)u64((1023 - 23) << 52), 1048576.0)
	testing.expect(t, !ok_bin)
	testing.expect_value(t, err_bin, .Binade_Crossing_Hazard)

	// 7. Two-Sided 64-bit Lens_Fence rejects upstream guard writes & downstream collapsed reads.
	fence := Lens_Fence{guard_mask = 0b0101, collapsed_mask = 0b1010, authority_mark = 0xDEAD_BEEF}
	testing.expect_value(t, fence_check_upstream_write(fence, 0b0001, 0xDEAD_BEEF), .Lens_Fence_Blocked)
	testing.expect_value(t, fence_check_upstream_write(fence, 0b0010, 0xDEAD_BEEF), .None)
	testing.expect_value(t, fence_check_downstream_query(fence, 0b0010, 0xDEAD_BEEF), .Lens_Fence_Blocked)
	testing.expect_value(t, fence_check_downstream_query(fence, 0b0001, 0xDEAD_BEEF), .None)
	testing.expect_value(t, fence_check_upstream_write(fence, 0b0000, 0x1234), .Lens_Fence_Blocked)
}

@(test)
test_fo_g4_spider_dialect_and_nb2_g1 :: proc(t: ^testing.T) {
	q := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	x_same := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	x_diff := [4]u32{0x4000_0000, 0x4000_0000, 0x4000_0000, 0x4000_0000}
	sa, _ := eval_dot_two_speed(q[:], x_same[:], true, true)
	sb, _ := eval_dot_two_speed(q[:], x_same[:], true, true)
	sc, _ := eval_dot_two_speed(q[:], x_diff[:], true, true)

	causal := abi.Causal_Stamp{source_epoch = 4, available_epoch = 5, origin_root = 0x777}
	make_perm :: proc(seed: u64) -> [256]u8 {
		p: [256]u8
		for i in 0 ..< 256 { p[i] = u8(i) }
		st := seed
		for i := 255; i > 0; i -= 1 {
			st = st * 6364136223846793005 + 1442695040888963407
			j := int((st >> 33) % u64(i + 1))
			p[i], p[j] = p[j], p[i]
		}
		return p
	}
	p1 := make_perm(0x1111_2222_3333_4444)
	p2 := make_perm(0x9999_8888_7777_6666)
	for i in 0 ..< 256 {
		a0, b0 := u64(i), u64((i + 7) % 256)
		a1, b1 := u64(p1[i]), u64(p1[(i + 7) % 256])
		a2, b2 := u64(p2[i]) + 4096, u64(p2[(i + 7) % 256]) + 4096

		r0, ok0 := emit_pair_receipt(a0, sa, b0, sb, causal, 0, 0x03)
		r1, ok1 := emit_pair_receipt(a1, sa, b1, sb, causal, 0, 0x03)
		r2, ok2 := emit_pair_receipt(a2, sa, b2, sb, causal, 0, 0x03)
		testing.expect(t, ok0 && ok1 && ok2)
		testing.expect_value(t, r0.ocellus, .Folded_Motion)
		testing.expect_value(t, r0.identity, .Confirmed_Tie)
		testing.expect(t, abi.ocellus_epistemic_equal(r0, r1))
		testing.expect(t, abi.ocellus_epistemic_equal(r1, r2))

		// Distinct witnessed pair across permutations.
		d0, dok0 := emit_pair_receipt(a0, sa, b0, sc, causal, 0xABCD, 0x03)
		d1, dok1 := emit_pair_receipt(a1, sa, b1, sc, causal, 0xABCD, 0x03)
		d2, dok2 := emit_pair_receipt(a2, sa, b2, sc, causal, 0xABCD, 0x03)
		testing.expect(t, dok0 && dok1 && dok2)
		testing.expect_value(t, d0.identity, .Confirmed_Distinct)
		testing.expect(t, abi.ocellus_epistemic_equal(d0, d1))
		testing.expect(t, abi.ocellus_epistemic_equal(d1, d2))

		// Belnap contradiction preserved (True ⊔ False = Contested).
		testing.expect_value(t, join_anchor_verdicts(r0, d0), .Contested)
	}
}
