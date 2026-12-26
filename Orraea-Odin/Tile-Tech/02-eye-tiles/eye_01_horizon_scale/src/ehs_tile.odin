package eye_horizon_scale

import ho "../../../orraea-eyes/horizon_ocellus/src"
import abi "../../../orraea-eyes/ocellus_abi"

Ehs_Outcome :: struct {
	mother:               Ehs_Mother_64,
	receipt:              Ehs_Receipt_64,
	state:                Ehs_State_64,
	snap:                 [8]u64,
	all_ok:               bool,
	donor_abi_ok:         bool,
	sat_ok:               bool,
	sat_ref_cnt:          u32,
	ladder_ok:            bool,
	bit_audit_ok:         bool,
	beta_ood_ok:          bool,
	contradiction_ok:     bool,
	inf_refused:          bool,
	future_causal_refused:bool,
	nb2_perm_ok:          bool,
	sat_probe_cost:       u32,
	beta_mu_lo:           f64,
	beta_mu_hi:           f64,
	beta_var_lo:          f64,
	beta_var_hi:          f64,
	beta_p025_lo:         f64,
	beta_q01_lo:          f64,
	beta_q01_hi:          f64,
	cantelli_q01_hi:      f64,
	sat_h_lo:             f64,
	sat_h_hi:             f64,
	unif_part:            f64,
}

ehs_run_tile :: proc() -> (out: Ehs_Outcome) {
	out.donor_abi_ok = size_of(abi.Ocellus_Receipt) == 64 &&
		align_of(abi.Ocellus_Receipt) == 64 &&
		size_of(ho.Saturation_Ceiling) == 64 &&
		size_of(ho.Ladder_Pin) == 64 &&
		size_of(ho.Bit_Audit) == 64 &&
		size_of(ho.OOD_Calib) == 128 &&
		u8(abi.Ocellus_Kind.Horizon_Scale) == EHS_OCELLUS_KIND

	ok_causal := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xAA55}
	bad_causal := abi.Causal_Stamp{source_epoch = 13, available_epoch = 12, origin_root = 0xAA55}
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	cases: u32 = 0
	refusals: u32 = 0

	// 1. Saturation doubling (A1=1, A2=3 => H = 3 + 2*sqrt(3) ~= 6.4641016), shell-lapse, two-radius drift.
	sat := ho.saturation_doubling_ceiling(ho.interval_point(1.0), ho.interval_point(3.0))
	r_sat, ok_rs := ho.emit_saturation_receipt(7, sat, ok_causal, 0x05)
	sl := ho.saturation_shell_lapse(ho.interval_point(2.0), ho.Interval_F64{0.6, 0.8})
	dr := ho.saturation_two_radius_drift(10.0, 2.0, 0.5, 4.0)
	out.sat_h_lo = sat.h_lo
	out.sat_h_hi = sat.h_hi
	out.sat_probe_cost = r_sat.probe_cost
	sat_refs := u32(0)
	if ho.saturation_doubling_ceiling(ho.interval_point(1.0), ho.interval_point(4.0)).verdict == .Refused { sat_refs += 1 }
	if ho.saturation_doubling_ceiling(ho.interval_point(1.0), ho.Interval_F64{3.9, 4.01}).verdict == .Refused { sat_refs += 1 }
	if ho.saturation_shell_lapse(ho.interval_point(2.0), ho.Interval_F64{0.5, 1.0}).verdict == .Refused { sat_refs += 1 }
	if ho.saturation_two_radius_drift(10.0, 0.0, 0.5, 4.0).verdict == .Refused { sat_refs += 1 }
	out.sat_ref_cnt = sat_refs
	out.sat_ok = ok_rs && r_sat.ocellus == .Horizon_Scale && r_sat.belnap == .True &&
		sat.verdict == .Certified && sl.verdict == .Certified && dr.verdict == .Certified && sat_refs == 4
	refusals += sat_refs
	cases += 3

	// 2. Ladder pin & contradictory join.
	rates := [5]f64{10.0, 7.0, 4.0, 2.0, 0.5}
	p2 := ho.ladder_validate_and_pin(rates[:], ho.Interval_F64{2.1, 6.9})
	ps := ho.ladder_validate_and_pin(rates[:], ho.Interval_F64{2.0, 4.0})
	r_p2, ok_p2 := ho.emit_ladder_pin_receipt(1, p2, ok_causal, 0x05)
	bad_eq := [3]f64{5.0, 5.0, 1.0}
	out.ladder_ok = ok_p2 && r_p2.ocellus == .Horizon_Scale && p2.level_k == 2 &&
		ps.verdict == .Unresolved && ps.identity == .Unresolved_Identity &&
		ho.ladder_validate_and_pin(bad_eq[:], ho.interval_point(5.0)).err == .Ladder_Not_Antitone
	if ho.ladder_validate_and_pin(bad_eq[:], ho.interval_point(5.0)).err == .Ladder_Not_Antitone { refusals += 1 }
	cases += 2

	pa := ho.ladder_validate_and_pin(rates[:], ho.Interval_F64{3.0, 5.0}) // k=2
	pb := ho.ladder_validate_and_pin(rates[:], ho.Interval_F64{1.5, 2.5}) // k=3
	r_con, ok_con := ho.emit_ladder_contradiction_join(99, pa, pb, ok_causal, 0x03)
	out.contradiction_ok = ok_con && r_con.ocellus == .Horizon_Scale && r_con.belnap == .Contested && r_con.identity == .Refused_Fail_Closed
	if out.contradiction_ok { refusals += 1 }

	// 3. Exact 2^b / 2^b+1 bit audits + entropy b=288012 control.
	p_ok: u32 = 0
	p_st: u32 = 0
	for b := u8(1); b <= 63; b += 1 {
		pw := u64(1) << u64(b)
		if ho.bit_record_code_bound(pw, b).verdict == .Certified { p_ok += 1 }
		if ho.bit_record_code_bound(pw + 1, b).verdict == .Bit_Starved { p_st += 1 }
	}
	ln2_iv := ho.Interval_F64{lo = ho.ln2_lo(), hi = ho.ln2_hi()}
	b_big := ho.CENTER_RECORD_BITS_1000_CONTROL
	ent_ok := ho.bit_record_entropy_bound(ho.iv_mul_nonneg(ho.iv_from_u64(b_big - 1), ln2_iv), b_big)
	ent_st := ho.bit_record_entropy_bound(ho.iv_mul_nonneg(ho.iv_from_u64(b_big + 10), ln2_iv), b_big)
	r_ba, ok_ba := ho.emit_bit_audit_receipt(5, ent_ok, ok_causal, 0x05)
	out.bit_audit_ok = ok_ba && r_ba.ocellus == .Horizon_Scale && p_ok == 63 && p_st == 63 &&
		ent_ok.verdict == .Certified && ent_st.verdict == .Bit_Starved
	cases += 2

	// 4. Beta(m/2,(d-m)/2) moments + Cantelli + quantile + joint OOD gate + SIMD stats.
	mu_iv, var_iv, merr := ho.beta_moments_interval(16, 768)
	p025, perr := ho.beta_upper_tail_interval(16, 768, 0.025)
	q01, qerr := ho.beta_upper_quantile_interval(16, 768, 0.01)
	cant01, cerr := ho.beta_cantelli_upper_hi(mu_iv, var_iv, 0.01)
	g_ref := ho.ood_evaluate_joint_gate(16, 768, 0.01, 0.20, 0.025, 0.5, 0.1, 128.0, 32.0)
	g_acc := ho.ood_evaluate_joint_gate(16, 768, 0.01, 0.20, 0.055, 0.5, 0.1, 128.0, 32.0)
	r_ood, ok_ood := ho.emit_ood_receipt(8, g_acc, ok_causal, 0x05)
	unif: [768]f64
	for i in 0 ..< 768 { unif[i] = 1.0 }
	pr, part, serr := ho.ood_vector_stats_simd(unif[:], 16)
	out.beta_mu_lo = mu_iv.lo; out.beta_mu_hi = mu_iv.hi
	out.beta_var_lo = var_iv.lo; out.beta_var_hi = var_iv.hi
	out.beta_p025_lo = p025.lo
	out.beta_q01_lo = q01.lo; out.beta_q01_hi = q01.hi
	out.cantelli_q01_hi = cant01
	out.unif_part = part
	out.beta_ood_ok = merr == .None && perr == .None && qerr == .None && cerr == .None && serr == .None &&
		q01.hi < cant01 && p025.lo > 0.25 &&
		g_ref.bulk_collision && !g_ref.accepted_ood && g_ref.verdict == .Refused &&
		!g_acc.bulk_collision && g_acc.accepted_ood && ok_ood && r_ood.ocellus == .Horizon_Scale &&
		pr > 0.02 && part > 767.0
	if g_ref.verdict == .Refused { refusals += 1 }
	cases += 3

	// 5. Fail-closed +Inf & future-epoch causal firewall + NB2-G1 pair invariance.
	r_inf, ok_inf := ho.emit_pair_scale_receipt(1, ho.Interval_F64{0.0, pos_inf}, 2, ho.interval_point(1.0), ok_causal, 99, 2, 0x01)
	out.inf_refused = !ok_inf && r_inf.identity == .Refused_Fail_Closed
	if out.inf_refused { refusals += 1 }

	r_badc, ok_bc := ho.emit_saturation_receipt(7, sat, bad_causal, 0x05)
	out.future_causal_refused = !ok_bc && r_badc.identity == .Refused_Fail_Closed
	if out.future_causal_refused { refusals += 1 }

	t0, ot0 := ho.emit_pair_scale_receipt(1, ho.interval_point(5.0), 2, ho.interval_point(5.0), ok_causal, 0, 4, 0x07)
	t1, ot1 := ho.emit_pair_scale_receipt(4100, ho.interval_point(5.0), 4200, ho.interval_point(5.0), ok_causal, 0, 4, 0x07)
	out.nb2_perm_ok = ot0 && ot1 && t0.ocellus == .Horizon_Scale && t0.identity == .Confirmed_Tie && abi.ocellus_epistemic_equal(t0, t1)

	out.all_ok = out.donor_abi_ok && out.sat_ok && out.ladder_ok && out.bit_audit_ok &&
		out.beta_ood_ok && out.contradiction_ok && out.inf_refused && out.future_causal_refused && out.nb2_perm_ok

	flags := u32(0)
	if out.sat_ok { flags |= EHS_FLAG_SAT_OK }
	if out.ladder_ok { flags |= EHS_FLAG_LADDER_OK }
	if out.bit_audit_ok { flags |= EHS_FLAG_BIT_AUDIT_OK }
	if out.beta_ood_ok { flags |= EHS_FLAG_BETA_OOD_OK }
	if out.contradiction_ok { flags |= EHS_FLAG_CONTESTED_OK }
	if out.inf_refused && out.future_causal_refused { flags |= EHS_FLAG_REFUSAL_OK }

	out.mother = ehs_make_mother(flags)
	out.receipt = Ehs_Receipt_64{
		magic_ver            = EHS_MAGIC,
		belnap               = EHS_BELNAP_TRUE if out.all_ok else EHS_BELNAP_FALSE,
		ocellus_kind         = EHS_OCELLUS_KIND,
		ocellus_slots_added  = 0,
		donor_receipt_bytes  = 64,
		sat_refusals_ok      = sat_refs,
		pow2_exact_pass      = p_ok,
		pow2_plus1_starved   = p_st,
		refusals_verified    = refusals,
		entropy_starved_def  = u32(ent_st.bit_deficit),
		contradiction_belnap = u8(r_con.belnap),
		ood_collision_ref    = 1 if g_ref.bulk_collision && !g_ref.accepted_ood else 0,
		ood_calib_accepted   = 1 if g_acc.accepted_ood else 0,
		all_ok               = 1 if out.all_ok else 0,
		sat_h_lo_bits        = transmute(u64)sat.h_lo,
		beta_q01_hi_bits     = transmute(u64)q01.hi,
		cantelli_q01_hi_bits = transmute(u64)cant01,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = ehs_crc32_bytes(raw_r[:60])

	out.state = Ehs_State_64{
		step_clk            = u64(cases + refusals),
		flags               = flags,
		ocellus_kind        = EHS_OCELLUS_KIND,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = cases,
		refusals_seen       = refusals,
		last_digest_lo      = transmute(u64)sat.h_lo,
		last_digest_hi      = transmute(u64)q01.hi ~ u64(out.receipt.checksum_crc32),
		rng_state           = 0x4548_535F_3230_3236,
	}
	out.snap = [8]u64{
		transmute(u64)sat.h_lo,
		transmute(u64)sat.h_hi,
		transmute(u64)mu_iv.lo,
		transmute(u64)var_iv.lo,
		transmute(u64)q01.lo,
		transmute(u64)q01.hi,
		transmute(u64)cant01,
		u64(out.receipt.checksum_crc32),
	}
	return out
}
