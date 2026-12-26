package eye_folded_motion

import ar "../../../orraea-eyes/eye_arith"
import fo "../../../orraea-eyes/folded_ocellus_v2/src"
import abi "../../../orraea-eyes/ocellus_abi"

Efm_Outcome :: struct {
	mother:               Efm_Mother_64,
	receipt:              Efm_Receipt_64,
	state:                Efm_State_64,
	snap:                 [8]u64,
	all_ok:               bool,
	donor_abi_ok:         bool,
	normal_fast_ok:       bool,
	spike_escalated_ok:   bool,
	subnormal_ok:         bool,
	signed_zero_distinct: bool,
	affine_drift_refused: bool,
	gauss_drift_refused:  bool,
	conflict_contested:   bool,
	nb2_perm_ok:          bool,
	pool_slots_used:      u32,
	pair_probe_cost:      u32,
	unary_probe_cost:     u32,
	spike_probe_cost:     u32,
}

efm_run_tile :: proc() -> (out: Efm_Outcome) {
	// Verify frozen 64 B Ocellus_Receipt contract directly from donor ABI.
	out.donor_abi_ok = size_of(abi.Ocellus_Receipt) == 64 &&
		align_of(abi.Ocellus_Receipt) == 64 &&
		size_of(fo.Two_Speed_Score) == 64 &&
		size_of(fo.Residual_Bank_64) == 64 &&
		u8(abi.Ocellus_Kind.Folded_Motion) == EFM_OCELLUS_KIND

	backing: [8][ar.BIG_LIMBS]u64
	pool := fo.Exact_Side_Pool{limbs = backing[:], used = 0}
	causal := abi.Causal_Stamp{source_epoch = 4, available_epoch = 5, origin_root = 0x777}
	cases: u32 = 0
	refusals: u32 = 0

	// 1. Normal RN32 fast lane: [1, 2, 3, 4] . [0.5, 0.5, 0.5, 0.5] = 5.0 (0x40A00000), unescalated.
	q_norm := [4]u32{0x3F80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000}
	x_norm := [4]u32{0x3F00_0000, 0x3F00_0000, 0x3F00_0000, 0x3F00_0000}
	s_norm, e_norm := fo.eval_dot_two_speed(q_norm[:], x_norm[:], true, true, &pool)
	r_norm, ok_rn := fo.emit_unary_receipt(1, s_norm, causal, 0x01, q_norm[:], x_norm[:])
	out.normal_fast_ok = e_norm == .None &&
		!fo.score_is_escalated(s_norm) &&
		s_norm.delivered_f32 == 0x40A0_0000 &&
		s_norm.flux_checksum == fo.gauss_continuity_checksum(q_norm[:], x_norm[:]) &&
		ok_rn && r_norm.ocellus == .Folded_Motion && r_norm.belnap == .True
	out.unary_probe_cost = r_norm.probe_cost
	cases += 1

	// 2. Cancellation spike lane: [1e20, 1.0, -1e20, 0] . [1, 1, 1, 0] = 1.0 (0x3F800000), escalated to 640b side pool.
	q_spike := [4]u32{0x60AD_78EC, 0x3F80_0000, 0xE0AD_78EC, 0x0000_0000}
	x_spike := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x0000_0000}
	s_spike, e_spike := fo.eval_dot_two_speed(q_spike[:], x_spike[:], true, true, &pool)
	r_spike, ok_rs := fo.emit_unary_receipt(2, s_spike, causal, 0x01, q_spike[:], x_spike[:])
	limbs_sp, got_sp := fo.side_pool_get(&pool, s_spike.exact_slot)
	exact_sp, _ := ar.dot_f32_bits(q_spike[:], x_spike[:])
	out.spike_escalated_ok = e_spike == .None &&
		fo.score_is_escalated(s_spike) &&
		got_sp && limbs_sp == exact_sp.limbs &&
		s_spike.delivered_f32 == 0x3F80_0000 &&
		ok_rs && r_spike.ocellus == .Folded_Motion
	out.spike_probe_cost = r_spike.probe_cost
	cases += 1

	// 3. Subnormal lane: [min_sub, min_sub] . [1, 1] = 2 * min_sub (0x00000002), escalated exact.
	q_sub := [2]u32{0x0000_0001, 0x0000_0001}
	x_sub := [2]u32{0x3F80_0000, 0x3F80_0000}
	s_sub, e_sub := fo.eval_dot_two_speed(q_sub[:], x_sub[:], true, true, &pool)
	out.subnormal_ok = e_sub == .None && fo.score_is_escalated(s_sub) && s_sub.delivered_f32 == 0x0000_0002
	cases += 1

	// 4. Signed-zero flux distinction (+0.0 vs -0.0).
	q_pos0 := [2]u32{0x0000_0000, 0x3F80_0000}
	q_neg0 := [2]u32{0x8000_0000, 0x3F80_0000}
	s_p0, _ := fo.eval_dot_two_speed(q_pos0[:], x_sub[:], true, true, &pool)
	s_n0, _ := fo.eval_dot_two_speed(q_neg0[:], x_sub[:], true, true, &pool)
	out.signed_zero_distinct = s_p0.flux_checksum != s_n0.flux_checksum && s_p0.delivered_f32 == s_n0.delivered_f32
	cases += 1

	// 5. Split canary fail-closed refusals: affine drift & gauss flux mismatch.
	s_drift := s_norm
	s_drift.dd_hi += 0.25
	r_drift, ok_drift := fo.emit_unary_receipt(10, s_drift, causal, 0x01)
	out.affine_drift_refused = !ok_drift && r_drift.identity == .Refused_Fail_Closed && r_drift.ocellus == .Folded_Motion
	if out.affine_drift_refused { refusals += 1 }

	q_bad := q_norm
	q_bad[2] = 0x42C6_0000 // 99.0
	r_gauss, ok_gauss := fo.emit_unary_receipt(10, s_norm, causal, 0x01, q_bad[:], x_norm[:])
	out.gauss_drift_refused = !ok_gauss && r_gauss.identity == .Refused_Fail_Closed && r_gauss.ocellus == .Folded_Motion
	if out.gauss_drift_refused { refusals += 1 }

	// 6. Gauss conflict receipt (.Contested + .Refused_Fail_Closed).
	r_conf := fo.emit_gauss_conflict_receipt(10, 5, fo.COST_FAST_EFT + fo.COST_CANARY_AUDIT, 0x01)
	out.conflict_contested = r_conf.belnap == .Contested && r_conf.identity == .Refused_Fail_Closed && r_conf.ocellus == .Folded_Motion
	if out.conflict_contested { refusals += 1 }

	// 7. Pair receipts + NB2-G1 handle permutation check across 64 pairs.
	q_t := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	x_a := [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x3F80_0000}
	x_b := [4]u32{0x4000_0000, 0x4000_0000, 0x4000_0000, 0x4000_0000}
	sa, _ := fo.eval_dot_two_speed(q_t[:], x_a[:], true, true, &pool)
	sb, _ := fo.eval_dot_two_speed(q_t[:], x_b[:], true, true, &pool)
	r_ref_t, ok_rt := fo.emit_pair_receipt(1, sa, 2, sa, causal, 0, 0x03)
	r_ref_d, ok_rd := fo.emit_pair_receipt(1, sa, 2, sb, causal, 0xABCD, 0x03)
	out.pair_probe_cost = r_ref_d.probe_cost
	perm_ok := ok_rt && ok_rd && r_ref_t.identity == .Confirmed_Tie && r_ref_d.identity == .Confirmed_Distinct
	for i in 0 ..< 64 {
		a_p := u64((i * 37 + 11) & 255) + 4096
		b_p := u64(((i + 13) * 37 + 11) & 255) + 4096
		rt_p, okt := fo.emit_pair_receipt(a_p, sa, b_p, sa, causal, 0, 0x03)
		rd_p, okd := fo.emit_pair_receipt(a_p, sa, b_p, sb, causal, 0xABCD, 0x03)
		if !okt || !okd || !abi.ocellus_epistemic_equal(r_ref_t, rt_p) || !abi.ocellus_epistemic_equal(r_ref_d, rd_p) {
			perm_ok = false
		}
	}
	out.nb2_perm_ok = perm_ok
	out.pool_slots_used = pool.used
	out.all_ok = out.donor_abi_ok && out.normal_fast_ok && out.spike_escalated_ok && out.subnormal_ok &&
		out.signed_zero_distinct && out.affine_drift_refused && out.gauss_drift_refused &&
		out.conflict_contested && out.nb2_perm_ok

	flags := u32(0)
	if out.normal_fast_ok { flags |= EFM_FLAG_FAST_EFT_OK }
	if out.spike_escalated_ok && out.subnormal_ok { flags |= EFM_FLAG_ESCALATED_OK }
	if out.affine_drift_refused && out.gauss_drift_refused { flags |= EFM_FLAG_CANARY_SPLIT }
	if out.conflict_contested { flags |= EFM_FLAG_CONFLICT_OK }
	if out.nb2_perm_ok { flags |= EFM_FLAG_PAIR_NB2_OK }
	if out.signed_zero_distinct { flags |= EFM_FLAG_SIGNED_ZERO_OK }

	out.mother = efm_make_mother(flags)
	esc_cnt := u32(0)
	if fo.score_is_escalated(s_spike) { esc_cnt += 1 }
	if fo.score_is_escalated(s_sub) { esc_cnt += 1 }
	out.receipt = Efm_Receipt_64{
		magic_ver            = EFM_MAGIC,
		belnap               = EFM_BELNAP_TRUE if out.all_ok else EFM_BELNAP_FALSE,
		ocellus_kind         = EFM_OCELLUS_KIND,
		ocellus_slots_added  = 0,
		donor_receipt_bytes  = 64,
		cases_checked        = cases,
		escalated_count      = esc_cnt,
		refusals_verified    = refusals,
		nb2_perm_verified    = 64 if out.nb2_perm_ok else 0,
		normal_rn32_bits     = s_norm.delivered_f32,
		spike_rn32_bits      = s_spike.delivered_f32,
		subnormal_rn32_bits  = s_sub.delivered_f32,
		conflict_belnap      = u8(r_conf.belnap),
		conflict_identity    = u8(r_conf.identity),
		signed_zero_distinct = 1 if out.signed_zero_distinct else 0,
		all_ok               = 1 if out.all_ok else 0,
		flux_checksum_u64    = s_norm.flux_checksum,
		pair_diff_lo_bits    = transmute(u64)r_ref_d.bound_lo,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = efm_crc32_bytes(raw_r[:60])

	out.state = Efm_State_64{
		step_clk            = u64(cases + refusals),
		flags               = flags,
		ocellus_kind        = EFM_OCELLUS_KIND,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = cases,
		refusals_seen       = refusals,
		last_digest_lo      = s_norm.flux_checksum,
		last_digest_hi      = s_spike.flux_checksum ~ u64(out.receipt.checksum_crc32),
		rng_state           = 0x4546_4D5F_3230_3236,
	}
	out.snap = [8]u64{
		s_norm.flux_checksum,
		s_spike.flux_checksum,
		s_p0.flux_checksum,
		s_n0.flux_checksum,
		transmute(u64)r_norm.bound_lo,
		transmute(u64)r_spike.bound_lo,
		transmute(u64)r_ref_d.bound_lo,
		u64(out.receipt.checksum_crc32),
	}
	return out
}
