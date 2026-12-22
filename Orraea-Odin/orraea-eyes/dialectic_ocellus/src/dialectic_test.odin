package dialectic_ocellus

import "core:math"
import "core:mem"
import "core:testing"
import abi "../../ocellus_abi"

@(private="file")
xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^; x ~= x << 13; x ~= x >> 7; x ~= x << 17; s^ = x; return x
}

@(test)
test_do_g0_layouts_and_zero_alloc :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Optic_Evidence), 4)
	testing.expect_value(t, size_of(Proposition_Key), 64)
	testing.expect_value(t, align_of(Proposition_Key), 64)
	testing.expect_value(t, align_of(Version_Space_64), 64)
	testing.expect_value(t, align_of(Interface_Monoid), 64)
	testing.expect_value(t, size_of(Epicycle_State), 64)
	testing.expect_value(t, align_of(Epicycle_State), 64)
	testing.expect_value(t, size_of(Polarity_Commit), 32)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	causal := abi.Causal_Stamp{source_epoch = 1, available_epoch = 2, origin_root = 77}
	acc: u64
	for i in 0 ..< 10000 {
		lo, hi, err := log2_ratio_microbits_u128(u128(i + 10), u128(5))
		testing.expect_value(t, err, .None)
		r, ok := emit_dialectic_receipt(u64(i), 0, f64(lo), f64(hi), causal, 0, .True, .Unresolved_Identity, COST_PRISM_ADJUDICATE, 1)
		testing.expect(t, ok)
		acc ~= u64(r.belnap) ~ lo
	}
	testing.expect(t, acc != 0 || acc == 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_do_g1_prism_narcissus_and_chained_disclosure :: proc(t: ^testing.T) {
	base := Proposition_Key{prop_id = 1, subject_a = 10, subject_b = 20, temporal_scope = 1, intervention_ctx = 0, obs_semantics = 1, gen_epoch = 5, origin_root = 100}

	// (i) Modal complementarity stays non-contested!
	modal_k := base; modal_k.temporal_scope = 2; modal_k.origin_root = 999
	ws_modal := [2]Witness_Entry{
		{key = base,    evidence = Optic_Evidence{support_mask = 1, valid_mask = 1}},
		{key = modal_k, evidence = Optic_Evidence{oppose_mask = 1, valid_mask = 1}},
	}
	adj_m := adjudicate_optic_evidence(base, ws_modal[:])
	testing.expect_value(t, adj_m.verdict, .True)
	testing.expect_value(t, adj_m.modal_complement_skip, u32(1))

	// (ii) 6 echoing Ocelli sharing 1 origin_root CANNOT outvote 1 independent dissenter!
	ws_echo: [7]Witness_Entry
	for i in 0 ..< 6 {
		ws_echo[i] = Witness_Entry{key = base, evidence = Optic_Evidence{support_mask = 1, valid_mask = 1}}
	}
	diss := base; diss.origin_root = 202
	ws_echo[6] = Witness_Entry{key = diss, evidence = Optic_Evidence{oppose_mask = 1, valid_mask = 1}}
	adj_e := adjudicate_optic_evidence(base, ws_echo[:])
	testing.expect_value(t, adj_e.raw_support_witnesses, u32(6))
	testing.expect_value(t, adj_e.d_support_origins, u32(1))
	testing.expect_value(t, adj_e.d_oppose_origins, u32(1))
	testing.expect_value(t, adj_e.verdict, .Contested)

	// (iii) Trap 2 chained disclosure (4/3 -> 3/2 -> 2/1 == 4/1 = 2,000,000 microbits!)
	st := disclosure_init(0b1111, 0b0001) // 4 worlds; secret bit only on world 0
	d1, e1 := disclosure_apply_step(&st, 0b0111) // 4 -> 3 (secret still mixed: 0 vs 1,2)
	testing.expect_value(t, e1, .None)
	d2, e2 := disclosure_apply_step(&st, 0b0011) // 3 -> 2 (worlds 0,1)
	testing.expect_value(t, e2, .None)
	d3, e3 := disclosure_apply_step(&st, 0b0001) // 2 -> 1 (world 0 -> secret forced 1!)
	testing.expect_value(t, e3, .Split_Secret_Leak)
	testing.expect(t, d3.secret_leak)
	testing.expect(t, st.total_lo_mb <= 2_000_000 && 2_000_000 <= st.total_hi_mb)
	// Confirm unchained sum (4/3 + 4/2 + 4/1) would grossly overcount (> 3.4M microbits).
	u1, _, _ := log2_ratio_microbits_u128(4, 3)
	u2, _, _ := log2_ratio_microbits_u128(4, 2)
	u3, _, _ := log2_ratio_microbits_u128(4, 1)
	testing.expect(t, u1 + u2 + u3 > 3_400_000)
	_ = d1; _ = d2

	// (iv) Exact power-of-2 & 127-bit near-1 microbit log2 controls
	p_lo, p_hi, p_e := log2_ratio_microbits_u128(u128(1) << 120, u128(1) << 113)
	testing.expect_value(t, p_e, .None)
	testing.expect_value(t, p_lo, u64(7_000_000))
	testing.expect_value(t, p_hi, u64(7_000_000))
	big_n := (u128(1) << 127) - 1
	big_d := (u128(1) << 127) - 2
	b_lo, b_hi, b_e := log2_ratio_microbits_u128(big_n, big_d)
	testing.expect_value(t, b_e, .None)
	testing.expect(t, b_lo == 0 && b_hi >= 1)

	// (v) L_post == 0 saturates fail-closed to U64_MAX
	st_sat := disclosure_init(0b1111, 0b0001)
	ds, es := disclosure_apply_step(&st_sat, 0)
	testing.expect_value(t, es, .Disclosure_Exhausted)
	testing.expect(t, ds.saturated && ds.lo_microbits == U64_MAX && ds.hi_microbits == U64_MAX)
}

@(test)
test_do_g2_ariadne_ec2_dcond_and_monoid :: proc(t: ^testing.T) {
	// (i) XOR + nuisance over 8 states: (b1, b2, n), class = b1 ^ b2.
	//     p0 = b1 (cost 0.10), p1 = b2 (cost 0.10), p2 = nuisance (cost 0.10).
	c0, c1 := u64(0), u64(0)
	b1_0, b1_1, b2_0, b2_1, n_0, n_1 := u64(0), u64(0), u64(0), u64(0), u64(0), u64(0)
	for s := u64(0); s < 8; s += 1 {
		b1 := (s >> 0) & 1
		b2 := (s >> 1) & 1
		nn := (s >> 2) & 1
		if (b1 ~ b2) == 0 { c0 |= 1 << s } else { c1 |= 1 << s }
		if b1 == 0 { b1_0 |= 1 << s } else { b1_1 |= 1 << s }
		if b2 == 0 { b2_0 |= 1 << s } else { b2_1 |= 1 << s }
		if nn == 0 { n_0  |= 1 << s } else { n_1  |= 1 << s }
	}
	vs_xor := Version_Space_64{mask = 0xFF, class_mask = {0 = c0, 1 = c1}, n_states = 8, n_classes = 2}
	probes_xor := [3]Probe_Def{
		{outcome_mask = {0 = b1_0, 1 = b1_1}, n_outcomes = 2, cost_milli = 100},
		{outcome_mask = {0 = b2_0, 1 = b2_1}, n_outcomes = 2, cost_milli = 100},
		{outcome_mask = {0 = n_0,  1 = n_1},  n_outcomes = 2, cost_milli = 100},
	}
	ec0 := ec2_diagnostic_score(vs_xor, 0xFF, probes_xor[0])
	ec1 := ec2_diagnostic_score(vs_xor, 0xFF, probes_xor[1])
	ec2 := ec2_diagnostic_score(vs_xor, 0xFF, probes_xor[2])
	// All three balanced splits tie identically on EC^2!
	testing.expect(t, abs(ec0 - ec1) < 1e-12 && abs(ec1 - ec2) < 1e-12)
	plan_xor := ariadne_plan_depth2(vs_xor, probes_xor[:], 0b111)
	testing.expect_value(t, ariadne_depth1_status(plan_xor), .No_Immediate_Decision_Gain)
	testing.expect_value(t, plan_xor.verdict, .Probe_Selected)
	testing.expect(t, plan_xor.best_probe == 0 || plan_xor.best_probe == 1)
	// Exact net gain: (4000 - 1600) / 8000 = +0.300000! (nuisance net = -800 / 8000 = -0.100000)
	testing.expect_value(t, plan_xor.best_d2_net, i64(2400))

	// (ii) Destructive-probe trap:
	//   Probe 0 (D_destructive): cost=0.10, destroys {1, 2}, resolves 0.30 -> net +0.20 (cannot finish!)
	//   Probe 1 (S1_safe): cost=0.05, preserves 2, paired with Probe 2 (cost=0.05) resolves 0.50 -> net +0.40!
	probes_des := [3]Probe_Def{
		{outcome_mask = {0 = b1_0, 1 = b1_1}, n_outcomes = 2, cost_milli = 100, destroys_mask = 0b110},
		{outcome_mask = {0 = b1_0, 1 = b1_1}, n_outcomes = 2, cost_milli = 50,  destroys_mask = 0},
		{outcome_mask = {0 = b2_0, 1 = b2_1}, n_outcomes = 2, cost_milli = 50,  destroys_mask = 0},
	}
	// Make Probe 0 alone resolve half of loss (split c0/c1 imperfectly: 0b0011_0101 vs rest -> rem loss 1600)
	probes_des[0].outcome_mask[0] = 0b0000_0011 // {0(c0), 1(c1)} -> loss 1000
	probes_des[0].outcome_mask[1] = 0b1111_1100 // {2(c1),3(c0),4(c0),5(c1),6(c1),7(c0)} -> loss 3000
	// Actually use clean 4-state binary example:
	//   states {0(c0), 1(c0), 2(c1), 3(c1)}, base loss = 2000 (0.50).
	//   p0 (destructive, destroys p1,p2): splits {0,1,2} vs {3}, loss=1000, cost=200/state? Better: cost=50 => net (2000 - 1000 - 200) = 800 (+0.20).
	//   p1 (safe, cost=25): balanced split {0,2} vs {1,3} (d1 gain=0!).
	//   p2 (safe, cost=25): splits {0,1} vs {2,3} (resolves 100% -> 2*25=50 => net (2000 - 200)/4000 = +0.40? Wait: 2000 - 4*50 = 1800!).
	//   Even cleaner: base=2000, p0 rem=1000 cost=50 -> 2000-(1000+200)=800 (+0.20). p1 cost=25 + p2 cost=25 -> net = 1600 (+0.40) if p1,p2 cost=50 each!
	//   Check: 2000 - 4*(50+50) = 1600 (+0.400000)! And p0: 2000 - (1000 + 4*50) = 800 (+0.200000)!
	vs_des := Version_Space_64{mask = 0b1111, class_mask = {0 = 0b0011, 1 = 0b1100}, n_states = 4, n_classes = 2}
	probes_des = [3]Probe_Def{
		{outcome_mask = {0 = 0b0111, 1 = 0b1000}, n_outcomes = 2, cost_milli = 50, destroys_mask = 0b110}, // net +0.20
		{outcome_mask = {0 = 0b0101, 1 = 0b1010}, n_outcomes = 2, cost_milli = 50, destroys_mask = 0},     // paired w/ p2 -> net +0.40
		{outcome_mask = {0 = 0b0011, 1 = 0b1100}, n_outcomes = 2, cost_milli = 50, destroys_mask = 0},
	}
	// Make p2 require p1? Wait: if p2 alone wins +0.45, restrict p2 via safe_mask! Better: p1=x1, p2=x2 over XOR 4 states!
	// Let vs_des be 4-state XOR: {0(c0),1(c1),2(c1),3(c0)}, base=2000.
	//   p0 (destructive, destroys 1,2): splits {0,1,2} (loss=1000) vs {3} (loss=0), cost=50 -> net = 2000-(1000+200) = 800 (+0.20).
	//   p1 (safe, cost=50): splits {0,1} vs {2,3} (d1=0).
	//   p2 (safe, cost=50): splits {0,2} vs {1,3} (d1=0). Paired (p1,p2) -> loss=0, cost=4*(50+50)=400 -> net=1600 (+0.40)!
	vs_des = Version_Space_64{mask = 0b1111, class_mask = {0 = 0b1001, 1 = 0b0110}, n_states = 4, n_classes = 2}
	probes_des = [3]Probe_Def{
		{outcome_mask = {0 = 0b0111, 1 = 0b1000}, n_outcomes = 2, cost_milli = 50, destroys_mask = 0b110},
		{outcome_mask = {0 = 0b0011, 1 = 0b1100}, n_outcomes = 2, cost_milli = 50, destroys_mask = 0},
		{outcome_mask = {0 = 0b0101, 1 = 0b1010}, n_outcomes = 2, cost_milli = 50, destroys_mask = 0},
	}
	plan_des := ariadne_plan_depth2(vs_des, probes_des[:], 0b111)
	testing.expect_value(t, plan_des.verdict, .Probe_Selected)
	testing.expect(t, plan_des.best_probe == 1 || plan_des.best_probe == 2)
	testing.expect_value(t, plan_des.best_d2_net, i64(1600)) // +0.40 > +0.20!

	// (iv) FL-08 high-rent Stay_Blind_Rent_Optimal + Seal_Horizon_Active_Gap + WM-01C
	probes_hi := probes_xor
	probes_hi[0].cost_milli = 500; probes_hi[1].cost_milli = 500; probes_hi[2].cost_milli = 500
	plan_hi := ariadne_plan_depth2(vs_xor, probes_hi[:], 0b111)
	testing.expect_value(t, plan_hi.verdict, .Stay_Blind_Rent_Optimal)
	plan_gap := ariadne_plan_depth2(vs_xor, probes_xor[:], 0b100) // nuisance only!
	testing.expect_value(t, plan_gap.verdict, .Seal_Horizon_Active_Gap)
	testing.expect_value(t, wm01c_evidence_delta(0, 42), i64(0))
	testing.expect_value(t, wm01c_evidence_delta(1, 42), i64(42))

	// (v) D_cond 4-literal joint probe
	dc := dcond_verify_4literal_interrogator()
	testing.expect_value(t, dc.forbidden_count, u32(16))
	testing.expect_value(t, dc.caught_by_2lit_max, u32(0))
	testing.expect_value(t, dc.caught_by_3lit_max, u32(0))
	testing.expect_value(t, dc.caught_by_4lit_joint, u32(16))

	// (vi) Interface Monoid: 5,000 random associativity checks + depth-32 repeated doubling
	seed := u64(0xDEAD_BEEF_CAFE_2026)
	rand_monoid :: proc(st: ^u64, n: u8) -> Interface_Monoid {
		m := Interface_Monoid{n_states = n, hazards = xorshift64(st) & ((u64(1) << u64(n)) - 1)}
		for i := 0; i < int(n); i += 1 {
			m.map_to[i] = u8(xorshift64(st) % u64(n))
		}
		return m
	}
	for _ in 0 ..< 5000 {
		m1 := rand_monoid(&seed, 8)
		m2 := rand_monoid(&seed, 8)
		m3 := rand_monoid(&seed, 8)
		ab, e1 := compose_monoid(m1, m2); bc, e2 := compose_monoid(m2, m3)
		abc1, e3 := compose_monoid(ab, m3); abc2, e4 := compose_monoid(m1, bc)
		testing.expect(t, e1 == .None && e2 == .None && e3 == .None && e4 == .None)
		testing.expect(t, monoid_equal(abc1, abc2))
	}
	// Depth-32 repeated doubling preserves intermediate hazards!
	step := monoid_identity(8)
	step.map_to[0] = 1; step.map_to[1] = 2; step.map_to[2] = 3; step.hazards = (1 << 3)
	p32, ep := monoid_pow(step, 32)
	testing.expect_value(t, ep, .None)
	testing.expect(t, (p32.hazards & (1 << 0)) != 0) // state 0 hits hazard state 3 at hop 3!
}

@(test)
test_do_g3_constellation_lp_coverage_and_transit :: proc(t: ^testing.T) {
	// (i) 3-way synergy game: exact gamma* = 1/30, LOO delta_i = 17/60 = 0.283333...
	syn := [3][MAX_LP_PLAYERS]f64{
		{0 = 0.6,   1 = -0.25, 2 = -0.25, 3 = 0.6},   // lane 3 is exact clone of lane 0!
		{0 = -0.25, 1 = 0.6,   2 = -0.25, 3 = -0.25},
		{0 = -0.25, 1 = -0.25, 2 = 0.6,   3 = -0.25},
	}
	lp, e := constellation_lp_solve(syn[:], 3)
	testing.expect_value(t, e, .None)
	testing.expect(t, lp.weak_dual_ok)
	exact_g := 1.0 / 30.0
	testing.expect(t, lp.gamma_lo <= exact_g && exact_g <= lp.gamma_hi)
	testing.expect(t, (lp.gamma_hi - lp.gamma_lo) < 1e-12)

	// (ii) Clone-pruning trap: Narcissus-first dedup drops clone lane 3 so lane 0 keeps delta_0 = 17/60!
	origins := [4]u64{10, 20, 30, 40} // even with distinct origin_root, identical column is collapsed!
	loo, el := constellation_loo_narcissus(syn[:], origins[:], 4)
	testing.expect_value(t, el, .None)
	testing.expect_value(t, loo.unique_count, 3)
	testing.expect(t, loo.clone_dropped[3] && !loo.clone_dropped[0])
	exact_d := 17.0 / 60.0
	testing.expect(t, loo.delta_lo[0] <= exact_d && exact_d <= loo.delta_hi[0])
	testing.expect(t, loo.delta_lo[0] > 0.28)

	// (iv) CoverageLaw vs HasUniqueDescent on blockDiagonalAlgebra (missing |0><2|!)
	diag_only := u16((1 << 0) | (1 << 4) | (1 << 8))
	with_02   := diag_only | (1 << 2) // bit (0*3+2) = |0><2|
	cov := check_coverage_vs_unique_descent(diag_only, with_02)
	testing.expect(t, cov.has_unique_descent && !cov.coverage_law_holds)
	testing.expect_value(t, cov.witness_row, u8(0))
	testing.expect_value(t, cov.witness_col, u8(2))

	// (v) Observability Gramian + Two-Sided Principal-Angle Compatibility
	t_mat: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	t_mat[0][1] = 1.0 // maps e1 -> e0 (row space = span{e1}, col space = span{e0}, orthogonal!)
	min_c, max_c, ri, ro := two_sided_transit_cosines(t_mat, 3)
	testing.expect_value(t, ri, 1)
	testing.expect_value(t, ro, 1)
	testing.expect(t, abs(max_c) < 1e-10 && abs(min_c) < 1e-10)
	g_id: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	g_id[0][0] = 2.0; g_id[1][1] = 5.0
	gs := observability_gramian_summary(g_id, 3)
	testing.expect_value(t, gs.rank, 2)
	testing.expect(t, abs(gs.lambda_min_pos - 2.0) < 1e-10)
	testing.expect(t, abs(gs.trace - 7.0) < 1e-10)
}

@(test)
test_do_g4_holonomy_eighth_epicycle_and_polarity :: proc(t: ^testing.T) {
	// (i) Holonomy triangle: all 4 states + three_chains_cycle
	id_r: [64]u64
	for i := u64(0); i < 64; i += 1 { id_r[i] = u64(1) << i }
	bloat := id_r; bloat[0] = (1 << 0) | (1 << 5)
	brok := id_r; brok[0] = 0

	h_anc := holonomy_triangle_check(1, id_r, id_r, id_r, true, false)
	testing.expect_value(t, h_anc.status, .Flat_Anchored)
	testing.expect(t, h_anc.physical_allowed)

	h_un := holonomy_triangle_check(1, id_r, id_r, id_r, false, false)
	testing.expect_value(t, h_un.status, .Flat_Unanchored)
	testing.expect(t, !h_un.physical_allowed)

	h_bl := holonomy_triangle_check(1, bloat, id_r, id_r, true, false)
	testing.expect_value(t, h_bl.status, .Bloated_Lossy)
	testing.expect_value(t, h_bl.ghost_alias_mask, u64(1 << 5))

	h_br := holonomy_triangle_check(1, brok, id_r, id_r, true, false)
	testing.expect_value(t, h_br.status, .Broken_Contradict)

	h_cy := holonomy_triangle_check(1, id_r, id_r, id_r, true, true)
	testing.expect_value(t, h_cy.status, .Refused_Three_Chain)

	// (ii) Static parallax does NOT falsely trigger Active_Polyopsis_Gap
	oa := [4]f64{1.0, 2.0, 3.0, 4.0}
	ob_static := [4]f64{3.0, 4.0, 5.0, 6.0}
	st_stat, _ := classify_polyopsis_gap(oa[:], ob_static[:])
	testing.expect_value(t, st_stat, .Clear)
	ob_dyn := [4]f64{3.0, 4.0, 5.5, 6.0}
	st_dyn, _ := classify_polyopsis_gap(oa[:], ob_dyn[:])
	testing.expect_value(t, st_dyn, .Active_Polyopsis_Gap)

	// (iii) Interior bump 16xu(1-x)(1-u) = 0 on boundary, 1.0 at (0.5, 0.5), L_hat = 2.0 > 1.0
	testing.expect(t, interior_bump_fn(0.0, 0.5) == 0.0 && interior_bump_fn(1.0, 0.5) == 0.0)
	testing.expect(t, interior_bump_fn(0.5, 0.0) == 0.0 && interior_bump_fn(0.5, 1.0) == 0.0)
	mid := interior_bump_fn(0.5, 0.5)
	testing.expect_value(t, mid, 1.0)
	l_hat, l_err := check_lipschitz_contract(mid, 0.0, 0.5, 1.0)
	testing.expect_value(t, l_err, .Regularity_Contract_Violated)
	testing.expect_value(t, l_hat, 2.0)

	// (iv) Epicycle G0/G1/G2/G3 + Schur I_eff(A)=0 -> I_eff(A+B)=0.5 + O(d) scouting
	xs := [4]f64{0, 1, 2, 3}
	ys_g0 := [4]f64{5, 7, 9, 11}  // 2x + 5 (G0 coordinate shift for expected_a=2)
	ys_g1 := [4]f64{5, 8, 11, 14} // 3x + 5 (G1 parameter shift)
	testing.expect_value(t, classify_epicycle_obstruction(xs, ys_g0, 2.0, false, 0.0, 0.0).kind, .G0_Coordinate_Shift)
	testing.expect_value(t, classify_epicycle_obstruction(xs, ys_g1, 2.0, false, 0.0, 0.0).kind, .G1_Parameter_Shift)
	testing.expect_value(t, classify_epicycle_obstruction(xs, ys_g0, 2.0, true, 0.75, 0.0).kind, .G2_Lacuna_Context)
	md := mixed_finite_diff(1.0, 0.0, 0.0, 0.0)
	testing.expect_value(t, classify_epicycle_obstruction(xs, ys_g0, 2.0, false, 0.0, md).kind, .G3_Bilinear_Interior)
	ie_a, _ := schur_i_eff(1.0, 1.0, 1.0)
	ie_ab, _ := schur_i_eff(1.5, 1.0, 1.0)
	testing.expect_value(t, ie_a, 0.0)
	testing.expect_value(t, ie_ab, 0.5)

	// O(d) scouting: 64-var noisy parity coupled flip on bits {7, 42}
	coupled_fn :: proc "contextless" (mask: u64, ctx: rawptr) -> f64 {
		_ = ctx
		return 1.0 if (((mask >> 7) ~ (mask >> 42)) & 1) != 0 else 0.0
	}
	sc := unsigned_influence_scout(64, 64, coupled_fn, nil, 0x1357_9BDF_2468_ACE0)
	testing.expect_value(t, sc.coupled_hits, u32(2))
	testing.expect(t, sc.top_idx == 7 || sc.top_idx == 42)

	// (v) Polarity fence: optional weakening allowed; dropping ANY downward restrictor or mandatory vetoed!
	old_c := Polarity_Commit{restrictor_mask = RESTRICTOR_ALL, mandatory_mask = 0b011, optional_mask = 0b111, mdl_bits = 12.0, generality_score = 1.0}
	weak_ok := old_c; weak_ok.optional_mask = 0b001
	pv_w, pe_w := check_polarity_revision(old_c, weak_ok)
	testing.expect(t, pe_w == .None && pv_w == .Allowed_Upward_Weakening)
	for bit := u32(0); bit < 7; bit += 1 {
		bad := old_c; bad.restrictor_mask &~= (1 << bit)
		pv, pe := check_polarity_revision(old_c, bad)
		testing.expect(t, pe == .Refused_Polarity_Veto && pv == .Refused_Polarity_Veto)
	}
	bad_m := old_c; bad_m.mandatory_mask = 0b001
	pvm, pem := check_polarity_revision(old_c, bad_m)
	testing.expect(t, pem == .Refused_Mandatory_Evasion && pvm == .Refused_Mandatory_Evasion)
	mdl_ok := old_c; mdl_ok.mdl_bits = 9.0; mdl_ok.generality_score = 1.5
	pvs, pes := check_mdl_strict_subsumption(old_c, mdl_ok)
	testing.expect(t, pes == .None && pvs == .Allowed_MDL_Subsumed)
}

@(test)
test_do_g5_spider_dialect_inf_guard_and_nb2_g1 :: proc(t: ^testing.T) {
	causal := abi.Causal_Stamp{source_epoch = 3, available_epoch = 5, origin_root = 0xBEEF}
	pos_inf := math.inf_f64(1)
	neg_inf := math.inf_f64(-1)
	_, ok_pi := emit_dialectic_receipt(1, 2, 0.0, pos_inf, causal, 0, .True, .Unresolved_Identity, 1, 1)
	_, ok_ni := emit_dialectic_receipt(1, 2, neg_inf, 0.0, causal, 0, .True, .Unresolved_Identity, 1, 1)
	testing.expect(t, !ok_pi && !ok_ni)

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
	p1 := make_perm(0xAAA1_BBB2_CCC3_DDD4)
	p2 := make_perm(0x5551_6662_7773_8884)
	for i in 0 ..< 256 {
		r0, ok0 := emit_dialectic_pair_receipt(u64(i), 2.5, 2.5, u64((i+9)%256), 2.5, 2.5, causal, 0, 4, 0x0F)
		r1, ok1 := emit_dialectic_pair_receipt(u64(p1[i]), 2.5, 2.5, u64(p1[(i+9)%256]), 2.5, 2.5, causal, 0, 4, 0x0F)
		r2, ok2 := emit_dialectic_pair_receipt(u64(p2[i])+4096, 2.5, 2.5, u64(p2[(i+9)%256])+4096, 2.5, 2.5, causal, 0, 4, 0x0F)
		testing.expect(t, ok0 && ok1 && ok2)
		testing.expect_value(t, r0.ocellus, .Dialectic)
		testing.expect_value(t, r0.identity, .Confirmed_Tie)
		testing.expect(t, abi.ocellus_epistemic_equal(r0, r1))
		testing.expect(t, abi.ocellus_epistemic_equal(r1, r2))
	}
}
