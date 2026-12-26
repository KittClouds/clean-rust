package eye_blind_scout

import dk "../../../orraea-eyes/dark_ocellus"
import abi "../../../orraea-eyes/ocellus_abi"

Ebs_Outcome :: struct {
	mother:               Ebs_Mother_64,
	receipt:              Ebs_Receipt_64,
	state:                Ebs_State_64,
	snap:                 [8]u64,
	all_ok:               bool,
	donor_abi_ok:         bool,
	quiet_ok:             bool,
	hole_ok:              bool,
	linear_pos_ok:        bool,
	linear_neg_ok:        bool,
	refused_kind_ok:      bool,
	corr_noise_ok:        bool,
	belay_veto_ok:        bool,
	bad_den_refused:      bool,
	bad_mag_refused:      bool,
	bad_causal_refused:   bool,
	consult_folded_u32:   u32,
	linear_probe_cost:    u32,
}

ebs_run_tile :: proc() -> (out: Ebs_Outcome) {
	out.donor_abi_ok = size_of(dk.Dark_Evidence_64) == 64 &&
		align_of(dk.Dark_Evidence_64) == 64 &&
		size_of(abi.Ocellus_Receipt) == 64 &&
		align_of(abi.Ocellus_Receipt) == 64 &&
		u8(abi.Ocellus_Kind.Blind_Scout) == EBS_OCELLUS_KIND

	base := dk.Dark_Evidence_64{
		witness_num    = 7,
		witness_den    = 2,
		void_mask      = 0xF000_0000_0000_0001,
		consult_mask   = 0x8000_0000_0000_0005,
		origin_root    = 0xD4B0_0001,
		ebch_syndrome  = 0x1234,
		h1_modulus     = 2,
		h1_residual    = 1,
		decoded_slot_a = 3,
		decoded_slot_b = 61,
		probe_cost     = 14,
		reopen_bytes   = 0,
		kind           = .Dark_Linear_Decoded,
		cause_mask     = 0x01,
		belnap         = u8(abi.Belnap_Val.True),
		flags          = dk.DARK_FLAG_TACTILE_ANCHOR,
		gen_epoch      = 9,
	}
	cases: u32 = 0
	refusals: u32 = 0

	// 1. Quiet certified (0/1 => EXACT_ZERO flag set).
	ev_quiet := base
	ev_quiet.witness_num = 0; ev_quiet.witness_den = 1
	ev_quiet.kind = .Dark_Quiet_Certified
	rq, ok_q := dk.project_dark_to_ocellus(ev_quiet, 5, 10)
	out.quiet_ok = ok_q && rq.ocellus == .Blind_Scout && rq.bound_lo == 0 && rq.bound_hi == 0 &&
		(rq.flags & abi.OCELLUS_FLAG_EXACT_ZERO) != 0 && rq.identity == .Unresolved_Identity
	cases += 1

	// 2. Hole confirmed (5/1, origin_root != 0 => Confirmed_Distinct).
	ev_hole := base
	ev_hole.witness_num = 5; ev_hole.witness_den = 1
	ev_hole.kind = .Dark_Hole_Confirmed
	rh, ok_h := dk.project_dark_to_ocellus(ev_hole, 5, 10)
	out.hole_ok = ok_h && rh.ocellus == .Blind_Scout && rh.bound_lo == 5 && rh.bound_hi == 5 &&
		rh.identity == .Confirmed_Distinct
	cases += 1

	// 3. Linear decoded positive (7/2 => [3, 4]) and negative (-7/2 => [-4, -3]) outward rounding.
	rl, ok_l := dk.project_dark_to_ocellus(base, 5, 10)
	out.linear_pos_ok = ok_l && rl.ocellus == .Blind_Scout && rl.bound_lo == 3 && rl.bound_hi == 4 &&
		rl.identity == .Confirmed_Distinct && rl.consult_mask != 0
	out.consult_folded_u32 = rl.consult_mask
	out.linear_probe_cost = rl.probe_cost
	cases += 1

	ev_neg := base; ev_neg.witness_num = -7; ev_neg.witness_den = 2
	rn, ok_n := dk.project_dark_to_ocellus(ev_neg, 5, 10)
	out.linear_neg_ok = ok_n && rn.ocellus == .Blind_Scout && rn.bound_lo == -4 && rn.bound_hi == -3
	cases += 1

	// 4. CorrelatedNoise => OCELLUS_FLAG_SLIP_QUARANTINED.
	ev_cn := base; ev_cn.flags |= dk.DARK_FLAG_CORR_NOISE_SUSPECT
	rcn, ok_cn := dk.project_dark_to_ocellus(ev_cn, 5, 10)
	out.corr_noise_ok = ok_cn && (rcn.flags & abi.OCELLUS_FLAG_SLIP_QUARANTINED) != 0
	cases += 1

	// 5. BelayVeto => OCELLUS_FLAG_IS_PROVISIONAL.
	ev_vt := base; ev_vt.flags |= dk.DARK_FLAG_BELAY_VETO_ONLY
	rvt, ok_vt := dk.project_dark_to_ocellus(ev_vt, 5, 10)
	out.belay_veto_ok = ok_vt && (rvt.flags & abi.OCELLUS_FLAG_IS_PROVISIONAL) != 0
	cases += 1

	// 6. Fail-closed refusals: Dark_Refused_Fail_Closed, den==0, |num|>2^53, causal violation.
	ev_ref := base; ev_ref.kind = .Dark_Refused_Fail_Closed
	rr, ok_r := dk.project_dark_to_ocellus(ev_ref, 5, 10)
	out.refused_kind_ok = !ok_r && rr.ocellus == .Blind_Scout && rr.identity == .Refused_Fail_Closed
	if out.refused_kind_ok { refusals += 1 }

	ev_d0 := base; ev_d0.witness_den = 0
	rd0, ok_d0 := dk.project_dark_to_ocellus(ev_d0, 5, 10)
	out.bad_den_refused = !ok_d0 && rd0.identity == .Refused_Fail_Closed
	if out.bad_den_refused { refusals += 1 }

	ev_mag := base; ev_mag.witness_num = (i64(1) << 53) + 1
	rmag, ok_mag := dk.project_dark_to_ocellus(ev_mag, 5, 10)
	out.bad_mag_refused = !ok_mag && rmag.identity == .Refused_Fail_Closed
	if out.bad_mag_refused { refusals += 1 }

	rcau, ok_cau := dk.project_dark_to_ocellus(base, 12, 10)
	out.bad_causal_refused = !ok_cau && rcau.identity == .Refused_Fail_Closed
	if out.bad_causal_refused { refusals += 1 }

	out.all_ok = out.donor_abi_ok && out.quiet_ok && out.hole_ok && out.linear_pos_ok &&
		out.linear_neg_ok && out.refused_kind_ok && out.corr_noise_ok && out.belay_veto_ok &&
		out.bad_den_refused && out.bad_mag_refused && out.bad_causal_refused

	flags := u32(0)
	if out.quiet_ok { flags |= EBS_FLAG_QUIET_OK }
	if out.hole_ok { flags |= EBS_FLAG_HOLE_OK }
	if out.linear_pos_ok && out.linear_neg_ok { flags |= EBS_FLAG_LINEAR_OK }
	if out.refused_kind_ok && out.bad_den_refused && out.bad_mag_refused && out.bad_causal_refused { flags |= EBS_FLAG_REFUSED_OK }
	if out.corr_noise_ok { flags |= EBS_FLAG_CORR_NOISE_OK }
	if out.belay_veto_ok { flags |= EBS_FLAG_BELAY_VETO_OK }

	out.mother = ebs_make_mother(flags)
	out.receipt = Ebs_Receipt_64{
		magic_ver           = EBS_MAGIC,
		belnap              = EBS_BELNAP_TRUE if out.all_ok else EBS_BELNAP_FALSE,
		ocellus_kind        = EBS_OCELLUS_KIND,
		ocellus_slots_added = 0,
		donor_receipt_bytes = 64,
		cases_projected     = cases,
		refusals_verified   = refusals,
		pos_lo_i64          = i64(rl.bound_lo),
		pos_hi_i64          = i64(rl.bound_hi),
		neg_lo_i64          = i64(rn.bound_lo),
		neg_hi_i64          = i64(rn.bound_hi),
		quiet_exact_zero    = 1 if out.quiet_ok else 0,
		corr_quarantined    = 1 if out.corr_noise_ok else 0,
		veto_provisional    = 1 if out.belay_veto_ok else 0,
		all_ok              = 1 if out.all_ok else 0,
		consult_folded_u32  = rl.consult_mask,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = ebs_crc32_bytes(raw_r[:60])

	out.state = Ebs_State_64{
		step_clk            = u64(cases + refusals),
		flags               = flags,
		ocellus_kind        = EBS_OCELLUS_KIND,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = cases,
		refusals_seen       = refusals,
		last_digest_lo      = base.origin_root,
		last_digest_hi      = u64(rl.consult_mask) ~ u64(out.receipt.checksum_crc32),
		rng_state           = 0x4542_535F_3230_3236,
	}
	out.snap = [8]u64{
		u64(rl.bound_lo),
		u64(rl.bound_hi),
		u64(i64(rn.bound_lo)),
		u64(i64(rn.bound_hi)),
		u64(rl.consult_mask),
		u64(rq.flags),
		u64(rcn.flags),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
