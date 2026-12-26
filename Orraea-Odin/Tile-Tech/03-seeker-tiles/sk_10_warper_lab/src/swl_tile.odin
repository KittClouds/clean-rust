package sk_warper_lab

import wl "../../../warper-lab/src"

Swl_Outcome :: struct {
	mother:            Swl_Mother_64,
	receipt:           Swl_Receipt_64,
	state:             Swl_State_64,
	snap:              [8]u64,
	all_ok:            bool,
	abi_ok:            bool,
	seam_ok:           bool,
	transport_ok:      bool,
	stage4_ok:         bool,
	boundary_ok:       bool,
	refusal_probe_ok:  bool,
	guard_cnt:         u32,
	r2_cnt:            u32,
	search_ops:        u32,
	disc:              wl.Transport_Discovery_Report,
	stage4:            wl.Stage4_Report,
	refusals_verified: u32,
}

swl_run_tile :: proc() -> (out: Swl_Outcome) {
	out.abi_ok = size_of(wl.Transport_Law_4) == 4 &&
		size_of(wl.Transport_Table_64) == 64 &&
		size_of(wl.Warper_Capsule_128) == 128

	ws := new(wl.WL_Math_WS)
	defer free(ws)
	wl.wl_build_math_ws(ws)
	out.guard_cnt = u32(ws.guard_cnt)
	out.r2_cnt    = u32(ws.r2_cnt)

	// Real donor invocations: wl_discover_transport + wl_run_stage4 + run_suite refusal probe.
	disc := wl.wl_discover_transport(ws)
	s4 := wl.wl_run_stage4(ws, &disc.table)
	out.disc = disc
	out.stage4 = s4
	out.search_ops = u32(disc.search_ops)

	out.seam_ok = disc.seam.pi_and_preserves_and_raw &&
		disc.seam.pi_and_preserves_or_raw &&
		disc.seam.pi_and_preserves_xor_raw &&
		!disc.seam.pi_and_preserves_not_raw &&
		!disc.seam.pi_or_preserves_xor_raw &&
		disc.seam.pi_or_preserves_and_raw &&
		disc.seam.pi_or_preserves_or_raw &&
		!disc.seam.pi_or_preserves_not_raw

	not_pi_and := disc.table.laws[int(wl.Proj_Kind.Pi_And)][int(wl.Bool_Op.Not)]
	xor_pi_or  := disc.table.laws[int(wl.Proj_Kind.Pi_Or)][int(wl.Bool_Op.Xor)]
	xnor_pi_or := disc.table.laws[int(wl.Proj_Kind.Pi_Or)][int(wl.Bool_Op.Xnor)]
	imp_pi_or  := disc.table.laws[int(wl.Proj_Kind.Pi_Or)][int(wl.Bool_Op.Imp)]

	out.transport_ok = disc.all_16_ok &&
		disc.tv32k_errs == 0 &&
		not_pi_and.comb == .G_Xor_U &&
		xor_pi_or.comb == .Xor_Join_G &&
		xnor_pi_or.raw_survived == 1 &&
		imp_pi_or.raw_survived == 1

	out.stage4_ok = s4.deep_and.solved == 120 && s4.deep_and.recover_errors == 0 &&
		s4.deep_xnor.solved == 120 && s4.deep_xnor.recover_errors == 0 &&
		s4.deep_or_dual.solved == 120 && s4.deep_or_dual.recover_errors == 0 &&
		s4.deep_comp.solved == 120 && s4.deep_comp.recover_errors == 0

	out.boundary_ok = s4.deep_lit.solved == 0 &&
		s4.deep_or_with_pi_and_fail == 120 &&
		s4.deep_or_with_raw_xor_fail == 120

	// Explicit fail-closed refusal probe: run_suite on deep_or_dual under wrong projector (.Pi_And).
	neg := wl.run_suite(ws, "neg_probe", ws.deep_or_dual[:8], &disc.table, .Pi_And, true, false, false)
	refusals: u32 = 0
	if neg.solved == 0                      { refusals += 1 }
	if s4.deep_or_with_pi_and_fail == 120   { refusals += 1 }
	if s4.deep_or_with_raw_xor_fail == 120  { refusals += 1 }
	if s4.deep_lit.solved == 0              { refusals += 1 }
	out.refusals_verified = refusals
	out.refusal_probe_ok = (refusals == 4)

	out.all_ok = out.abi_ok && out.seam_ok && out.transport_ok && out.stage4_ok && out.boundary_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.seam_ok          { flags |= SWL_FLAG_SEAM_OK }
	if out.transport_ok     { flags |= SWL_FLAG_TRANSPORT_OK }
	if out.stage4_ok        { flags |= SWL_FLAG_STAGE4_OK }
	if out.boundary_ok      { flags |= SWL_FLAG_BOUNDARY_OK }
	if out.refusal_probe_ok { flags |= SWL_FLAG_REFUSALS_OK }
	if out.abi_ok           { flags |= SWL_FLAG_ABI_OK }

	raw_pi_or := u32(xnor_pi_or.raw_survived) + u32(imp_pi_or.raw_survived)
	rec_errs := u32(s4.deep_and.recover_errors + s4.deep_xnor.recover_errors + s4.deep_or_dual.recover_errors + s4.deep_comp.recover_errors)

	out.mother = swl_make_mother(flags, u16(ws.guard_cnt), u32(ws.r2_cnt), u32(disc.search_ops))
	out.receipt = Swl_Receipt_64{
		magic_ver           = SWL_MAGIC,
		belnap              = SWL_BELNAP_TRUE if out.all_ok else SWL_BELNAP_FALSE,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		all_16_laws_ok      = 1 if disc.all_16_ok else 0,
		tv32k_errs          = u32(disc.tv32k_errs),
		deep_and_solved     = u32(s4.deep_and.solved),
		deep_xnor_solved    = u32(s4.deep_xnor.solved),
		deep_or_dual_solved = u32(s4.deep_or_dual.solved),
		deep_comp_solved    = u32(s4.deep_comp.solved),
		deep_lit_solved     = u32(s4.deep_lit.solved),
		pi_and_fail_cnt     = u32(s4.deep_or_with_pi_and_fail),
		raw_xor_fail_cnt    = u32(s4.deep_or_with_raw_xor_fail),
		not_pi_and_comb     = u32(not_pi_and.comb),
		xor_pi_or_comb      = u32(xor_pi_or.comb),
		raw_survived_pi_or  = raw_pi_or,
		refusals_verified   = refusals,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = swl_crc32_bytes(raw_r[:56])

	dlo := (u64(u32(ws.guard_cnt)) << 32) | u64(u32(disc.search_ops))
	dhi := (u64(u32(s4.deep_and.solved + s4.deep_xnor.solved + s4.deep_or_dual.solved + s4.deep_comp.solved)) << 32) | u64(out.receipt.checksum_crc32)
	out.state = Swl_State_64{
		step_clk            = u64(disc.search_ops),
		flags               = flags,
		ocellus_slots_added = 0,
		checks_passed       = 6 if out.all_ok else 0,
		refusals_seen       = refusals,
		search_ops          = u32(disc.search_ops),
		recover_errors      = rec_errs,
		all_ok              = 1 if out.all_ok else 0,
		digest_lo           = dlo,
		digest_hi           = dhi,
		rng_state           = 0x5357_4C5F_3230_3236,
	}
	out.snap = [8]u64{
		u64(ws.guard_cnt),
		u64(ws.r2_cnt),
		u64(disc.search_ops),
		u64(s4.deep_and.solved),
		u64(s4.deep_xnor.solved),
		u64(s4.deep_or_dual.solved),
		u64(s4.deep_comp.solved),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
