package eye_dialectic

import di "../../../orraea-eyes/dialectic_ocellus/src"
import abi "../../../orraea-eyes/ocellus_abi"

Edl_Outcome :: struct {
	mother:               Edl_Mother_64,
	receipt:              Edl_Receipt_64,
	state:                Edl_State_64,
	snap:                 [8]u64,
	all_ok:               bool,
	donor_abi_ok:         bool,
	prism_ok:             bool,
	ariadne_ok:           bool,
	lp_ok:                bool,
	holonomy_ok:          bool,
	polarity_ok:          bool,
	inf_refused:          bool,
	causal_refused:       bool,
	nb2_perm_ok:          bool,
	disclosure_lo_mb:     u64,
	disclosure_hi_mb:     u64,
	lp_gamma_lo:          f64,
	lp_gamma_hi:          f64,
	loo_delta0_lo:        f64,
	holonomy_5_ok:        bool,
	monoid_hazard_ok:     bool,
	restrictor_vetoes:    u32,
	mandatory_vetoed:     bool,
	echo_raw_support:     u32,
}

edl_run_tile :: proc() -> (out: Edl_Outcome) {
	out.donor_abi_ok = size_of(abi.Ocellus_Receipt) == 64 &&
		align_of(abi.Ocellus_Receipt) == 64 &&
		size_of(di.Proposition_Key) == 64 &&
		size_of(di.Epicycle_State) == 64 &&
		u8(abi.Ocellus_Kind.Dialectic) == EDL_OCELLUS_KIND

	cases: u32 = 0
	refusals: u32 = 0

	// 1. Prism Narcissus (6 echoing origins vs 1 dissenter -> .Contested) + Chained disclosure (4->3->2->1 == 2,000,000 mb).
	base := di.Proposition_Key{prop_id = 1, subject_a = 10, subject_b = 20, temporal_scope = 1, obs_semantics = 1, gen_epoch = 5, origin_root = 100}
	modal_k := base; modal_k.temporal_scope = 2; modal_k.origin_root = 999
	ws_modal := [2]di.Witness_Entry{
		{key = base,    evidence = di.Optic_Evidence{support_mask = 1, valid_mask = 1}},
		{key = modal_k, evidence = di.Optic_Evidence{oppose_mask = 1, valid_mask = 1}},
	}
	adj_m := di.adjudicate_optic_evidence(base, ws_modal[:])
	ws_echo: [7]di.Witness_Entry
	for i in 0 ..< 6 {
		ws_echo[i] = di.Witness_Entry{key = base, evidence = di.Optic_Evidence{support_mask = 1, valid_mask = 1}}
	}
	diss := base; diss.origin_root = 202
	ws_echo[6] = di.Witness_Entry{key = diss, evidence = di.Optic_Evidence{oppose_mask = 1, valid_mask = 1}}
	adj_e := di.adjudicate_optic_evidence(base, ws_echo[:])
	out.echo_raw_support = adj_e.raw_support_witnesses

	st := di.disclosure_init(0b1111, 0b0001)
	_, e1 := di.disclosure_apply_step(&st, 0b0111)
	_, e2 := di.disclosure_apply_step(&st, 0b0011)
	d3, e3 := di.disclosure_apply_step(&st, 0b0001)
	st_sat := di.disclosure_init(0b1111, 0b0001)
	ds, es := di.disclosure_apply_step(&st_sat, 0)
	out.disclosure_lo_mb = st.total_lo_mb
	out.disclosure_hi_mb = st.total_hi_mb
	out.prism_ok = adj_m.verdict == .True && adj_m.modal_complement_skip == 1 &&
		adj_e.verdict == .Contested && adj_e.d_support_origins == 1 && adj_e.d_oppose_origins == 1 &&
		e1 == .None && e2 == .None && e3 == .Split_Secret_Leak && d3.secret_leak &&
		st.total_lo_mb <= 2_000_000 && 2_000_000 <= st.total_hi_mb &&
		es == .Disclosure_Exhausted && ds.saturated
	if e3 == .Split_Secret_Leak { refusals += 1 }
	if es == .Disclosure_Exhausted { refusals += 1 }
	cases += 2

	// 2. Ariadne depth-2 XOR planner + D_cond 4-literal + Interface Monoid doubling.
	c0, c1, b1_0, b1_1, b2_0, b2_1, n_0, n_1: u64
	for s := u64(0); s < 8; s += 1 {
		b1 := (s >> 0) & 1; b2 := (s >> 1) & 1; nn := (s >> 2) & 1
		if (b1 ~ b2) == 0 { c0 |= 1 << s } else { c1 |= 1 << s }
		if b1 == 0 { b1_0 |= 1 << s } else { b1_1 |= 1 << s }
		if b2 == 0 { b2_0 |= 1 << s } else { b2_1 |= 1 << s }
		if nn == 0 { n_0 |= 1 << s } else { n_1 |= 1 << s }
	}
	vs_xor := di.Version_Space_64{mask = 0xFF, class_mask = {0 = c0, 1 = c1}, n_states = 8, n_classes = 2}
	probes_xor := [3]di.Probe_Def{
		{outcome_mask = {0 = b1_0, 1 = b1_1}, n_outcomes = 2, cost_milli = 100},
		{outcome_mask = {0 = b2_0, 1 = b2_1}, n_outcomes = 2, cost_milli = 100},
		{outcome_mask = {0 = n_0,  1 = n_1},  n_outcomes = 2, cost_milli = 100},
	}
	plan_xor := di.ariadne_plan_depth2(vs_xor, probes_xor[:], 0b111)
	dc := di.dcond_verify_4literal_interrogator()
	step := di.monoid_identity(8)
	step.map_to[0] = 1; step.map_to[1] = 2; step.map_to[2] = 3; step.hazards = 1 << 3
	p32, ep := di.monoid_pow(step, 32)
	out.monoid_hazard_ok = ep == .None && (p32.hazards & (1 << 0)) != 0
	out.ariadne_ok = plan_xor.verdict == .Probe_Selected && plan_xor.best_d2_net == 2400 &&
		dc.caught_by_2lit_max == 0 && dc.caught_by_3lit_max == 0 && dc.caught_by_4lit_joint == 16 &&
		out.monoid_hazard_ok
	cases += 3

	// 3. Constellation LP + Narcissus clone dedup + CoverageLaw vs HasUniqueDescent.
	syn := [3][di.MAX_LP_PLAYERS]f64{
		{0 = 0.6,   1 = -0.25, 2 = -0.25, 3 = 0.6},
		{0 = -0.25, 1 = 0.6,   2 = -0.25, 3 = -0.25},
		{0 = -0.25, 1 = -0.25, 2 = 0.6,   3 = -0.25},
	}
	lp, elp := di.constellation_lp_solve(syn[:], 3)
	origins := [4]u64{10, 20, 30, 40}
	loo, eloo := di.constellation_loo_narcissus(syn[:], origins[:], 4)
	diag_only := u16((1 << 0) | (1 << 4) | (1 << 8))
	cov := di.check_coverage_vs_unique_descent(diag_only, diag_only | (1 << 2))
	out.lp_gamma_lo = lp.gamma_lo; out.lp_gamma_hi = lp.gamma_hi
	out.loo_delta0_lo = loo.delta_lo[0]
	out.lp_ok = elp == .None && lp.weak_dual_ok && lp.gamma_lo <= (1.0 / 30.0) && (1.0 / 30.0) <= lp.gamma_hi &&
		eloo == .None && loo.unique_count == 3 && loo.clone_dropped[3] &&
		cov.has_unique_descent && !cov.coverage_law_holds
	cases += 3

	// 4. Holonomy triangle (all 5 states).
	id_r: [64]u64
	for i := u64(0); i < 64; i += 1 { id_r[i] = u64(1) << i }
	bloat := id_r; bloat[0] = (1 << 0) | (1 << 5)
	brok := id_r; brok[0] = 0
	h_anc := di.holonomy_triangle_check(1, id_r, id_r, id_r, true, false)
	h_un := di.holonomy_triangle_check(1, id_r, id_r, id_r, false, false)
	h_bl := di.holonomy_triangle_check(1, bloat, id_r, id_r, true, false)
	h_br := di.holonomy_triangle_check(1, brok, id_r, id_r, true, false)
	h_cy := di.holonomy_triangle_check(1, id_r, id_r, id_r, true, true)
	out.holonomy_5_ok = h_anc.status == .Flat_Anchored && h_anc.physical_allowed &&
		h_un.status == .Flat_Unanchored && !h_un.physical_allowed &&
		h_bl.status == .Bloated_Lossy && h_bl.ghost_alias_mask == (1 << 5) &&
		h_br.status == .Broken_Contradict && h_cy.status == .Refused_Three_Chain
	out.holonomy_ok = out.holonomy_5_ok
	if !h_un.physical_allowed { refusals += 1 }
	if h_cy.status == .Refused_Three_Chain { refusals += 1 }
	cases += 1

	// 5. Polarity fence (optional weakening ok; dropping each of 7 restrictors or mandatory vetoed).
	old_c := di.Polarity_Commit{restrictor_mask = di.RESTRICTOR_ALL, mandatory_mask = 0b011, optional_mask = 0b111, mdl_bits = 12.0, generality_score = 1.0}
	weak_ok := old_c; weak_ok.optional_mask = 0b001
	pv_w, pe_w := di.check_polarity_revision(old_c, weak_ok)
	vetoes: u32 = 0
	for bit := u32(0); bit < 7; bit += 1 {
		bad := old_c; bad.restrictor_mask &~= (1 << bit)
		pv, pe := di.check_polarity_revision(old_c, bad)
		if pe == .Refused_Polarity_Veto && pv == .Refused_Polarity_Veto { vetoes += 1 }
	}
	bad_m := old_c; bad_m.mandatory_mask = 0b001
	pvm, pem := di.check_polarity_revision(old_c, bad_m)
	out.mandatory_vetoed = pem == .Refused_Mandatory_Evasion && pvm == .Refused_Mandatory_Evasion
	out.restrictor_vetoes = vetoes
	out.polarity_ok = pe_w == .None && pv_w == .Allowed_Upward_Weakening && vetoes == 7 && out.mandatory_vetoed
	refusals += vetoes
	if out.mandatory_vetoed { refusals += 1 }
	cases += 1

	// 6. Dialectic 64 B Ocellus_Receipt (+Inf refused, future causal refused, NB2-G1 tie).
	causal := abi.Causal_Stamp{source_epoch = 3, available_epoch = 5, origin_root = 0xBEEF}
	bad_c := abi.Causal_Stamp{source_epoch = 9, available_epoch = 5, origin_root = 0xBEEF}
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	_, ok_inf := di.emit_dialectic_receipt(1, 2, 0.0, pos_inf, causal, 0, .True, .Unresolved_Identity, 1, 1)
	_, ok_cau := di.emit_dialectic_receipt(1, 2, 1.0, 2.0, bad_c, 0, .True, .Unresolved_Identity, 1, 1)
	out.inf_refused = !ok_inf
	out.causal_refused = !ok_cau
	if out.inf_refused { refusals += 1 }
	if out.causal_refused { refusals += 1 }
	r0, ok0 := di.emit_dialectic_pair_receipt(1, 2.5, 2.5, 9, 2.5, 2.5, causal, 0, 4, 0x0F)
	r1, ok1 := di.emit_dialectic_pair_receipt(4100, 2.5, 2.5, 4200, 2.5, 2.5, causal, 0, 4, 0x0F)
	out.nb2_perm_ok = ok0 && ok1 && r0.ocellus == .Dialectic && r0.identity == .Confirmed_Tie && abi.ocellus_epistemic_equal(r0, r1)

	out.all_ok = out.donor_abi_ok && out.prism_ok && out.ariadne_ok && out.lp_ok &&
		out.holonomy_ok && out.polarity_ok && out.inf_refused && out.causal_refused && out.nb2_perm_ok

	flags := u32(0)
	if out.prism_ok { flags |= EDL_FLAG_PRISM_OK }
	if out.ariadne_ok { flags |= EDL_FLAG_ARIADNE_OK }
	if out.lp_ok { flags |= EDL_FLAG_LP_OK }
	if out.holonomy_ok { flags |= EDL_FLAG_HOLONOMY_OK }
	if out.polarity_ok { flags |= EDL_FLAG_POLARITY_OK }
	if out.inf_refused && out.causal_refused && out.nb2_perm_ok { flags |= EDL_FLAG_RECEIPT_OK }

	out.mother = edl_make_mother(flags)
	out.receipt = Edl_Receipt_64{
		magic_ver           = EDL_MAGIC,
		belnap              = EDL_BELNAP_TRUE if out.all_ok else EDL_BELNAP_FALSE,
		ocellus_kind        = EDL_OCELLUS_KIND,
		ocellus_slots_added = 0,
		donor_receipt_bytes = 64,
		cases_checked       = cases,
		refusals_verified   = refusals,
		echo_verdict        = u8(adj_e.verdict),
		d_support_origins   = u8(adj_e.d_support_origins),
		d_oppose_origins    = u8(adj_e.d_oppose_origins),
		clone_dropped       = 1 if loo.clone_dropped[3] else 0,
		dcond_caught_4lit   = dc.caught_by_4lit_joint,
		restrictor_vetoes   = vetoes,
		all_ok              = 1 if out.all_ok else 0,
		cov_unique_descent  = 1 if cov.has_unique_descent else 0,
		cov_law_holds       = 1 if cov.coverage_law_holds else 0,
		inf_refused         = 1 if out.inf_refused else 0,
		disclosure_lo_mb    = st.total_lo_mb,
		ariadne_xor_d2_net  = plan_xor.best_d2_net,
		lp_gamma_lo_bits    = transmute(u64)lp.gamma_lo,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = edl_crc32_bytes(raw_r[:60])

	out.state = Edl_State_64{
		step_clk            = u64(cases + refusals),
		flags               = flags,
		ocellus_kind        = EDL_OCELLUS_KIND,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = cases,
		refusals_seen       = refusals,
		last_digest_lo      = st.total_lo_mb ~ u64(plan_xor.best_d2_net),
		last_digest_hi      = transmute(u64)lp.gamma_lo ~ u64(out.receipt.checksum_crc32),
		rng_state           = 0x4544_4C5F_3230_3236,
	}
	out.snap = [8]u64{
		st.total_lo_mb,
		st.total_hi_mb,
		u64(plan_xor.best_d2_net),
		transmute(u64)lp.gamma_lo,
		transmute(u64)loo.delta_lo[0],
		u64(dc.caught_by_4lit_joint),
		u64(vetoes),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
