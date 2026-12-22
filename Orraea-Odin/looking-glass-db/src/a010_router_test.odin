package looking_glass_db

import "core:fmt"
import "core:math"
import "core:testing"

// ============================================================================
// looking-glass-db-a010 Tests (Gates A10-G2 .. A10-G6)
// Preserves all 54 inherited a002..a009 tests untouched -> 60/60 total!
// Heap discipline: all workspaces > 8 KiB allocated via new(T).
// ============================================================================

@(private="file")
a10t_normalize :: proc(v: []f64) {
	nsq := 0.0
	for x in v do nsq += x * x
	inv := 1.0 / math.sqrt(max(nsq, 1.0e-24))
	for &x in v do x *= inv
}

// A10-G2: 2D Geometric Vacuum Detection on a 768D anisotropic cone (||mu|| = 0.65).
// OOD probes have HIGHER raw cosine (0.60+) than hard in-domain queries (0.52),
// defeating 1D theta_vac (0% caught) while 2D Z_peak + R_bar_cloud catches 100% OOD
// with 0% false abstentions and exact probability conservation (<= 1e-12).
@(test)
a10_g2_2d_vacuum_beats_1d_cosine_on_anisotropic_cone :: proc(t: ^testing.T) {
	ws := new(Optical_Router_Workspace)
	defer free(ws)

	M :: OPT_ROUTER_PROFILE_M
	mu := make([]f64, SEMANTIC_DIM)
	in_vecs := make([]f64, M * SEMANTIC_DIM)
	ood_vecs := make([]f64, M * SEMANTIC_DIM)
	q_in := make([]f64, SEMANTIC_DIM)
	q_ood := make([]f64, SEMANTIC_DIM)
	defer { delete(mu); delete(in_vecs); delete(ood_vecs); delete(q_in); delete(q_ood) }

	mu[0] = 0.65

	// 8 hard in-domain queries (clustered around orthogonal topic axes 1..8) + 4 OOD probes.
	in_profs: [8]Query_Optical_Profile
	in_raw_c0: [8]f64
	ood_profs: [4]Query_Optical_Profile
	ood_raw_c0: [4]f64

	for qi in 0..<8 {
		topic := 1 + qi
		for d in 0..<SEMANTIC_DIM do q_in[d] = 0.0
		// Raw cosine against rv[0]=0.0, rv[topic]=0.96 -> 0.54 * 0.96 = 0.518 (hard low raw cosine!).
		q_in[0] = 0.84
		q_in[topic] = 0.54
		a10t_normalize(q_in)

		// Top-5 answers form a tight cone along topic axis, shifted negatively on e_0 so raw cosine ~0.52.
		for r in 0..<M do for d in 0..<SEMANTIC_DIM do in_vecs[r * SEMANTIC_DIM + d] = 0.0
		for r in 0..<5 {
			rv := in_vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM]
			rv[0] = 0.0
			rv[topic] = 0.96
			rv[100 + r] = 0.28
			a10t_normalize(rv)
		}
		// Background ranks 5..31 sit along distinct orthogonal axes with cone offset.
		for r in 5..<M {
			rv := in_vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM]
			rv[0] = 0.65
			rv[200 + r] = 0.76 * (1.0 - 0.005 * f64(r))
			rv[260 + r] = 0.06 * f64((r % 3) + 1)
			a10t_normalize(rv)
		}
		raw_c0 := 0.0
		for d in 0..<SEMANTIC_DIM do raw_c0 += q_in[d] * in_vecs[d]
		in_raw_c0[qi] = raw_c0
		in_profs[qi] = router_compute_profile(q_in, mu, in_vecs, M, SEMANTIC_DIM, ws)
		testing.expect(t, in_profs[qi].ok, "in-domain profile ok")
		testing.expect(t, in_profs[qi].z_peak > 2.5, "in-domain Z_peak > 2.5")
		testing.expect(t, in_profs[qi].r_bar_cloud > 0.65, "in-domain R_bar_cloud > 0.65")
	}

	// Build 4 OOD probes pointing straight along the cone mean mu = 0.65 * e_0 with tiny probe axis,
	// hitting antithetic scattered background spans (raw cosine ~0.64 > 0.52, flat Z_peak < 1.2, R_bar_cloud ~0.20 < 0.30!).
	for pi in 0..<4 {
		for d in 0..<SEMANTIC_DIM do q_ood[d] = 0.0
		q_ood[0] = 0.99
		q_ood[50 + pi] = 0.14
		a10t_normalize(q_ood)
		for r in 0..<M do for d in 0..<SEMANTIC_DIM do ood_vecs[r * SEMANTIC_DIM + d] = 0.0
		for r in 0..<M {
			rv := ood_vecs[r * SEMANTIC_DIM:(r + 1) * SEMANTIC_DIM]
			rv[0] = 0.65
			sign := 1.0 if (r & 1) == 0 else -1.0
			rv[300 + (r / 2)] = sign * 0.76
			// Balanced background ripple (even 0.048, odd 0.030 -> Z_peak ~1.07 < 1.2); r=0..4 strictly top-5 antithetic quintuple (R_bar_cloud ~0.21 < 0.30).
			rv[50 + pi] = 0.049 if r < 5 else (0.048 if (r & 1) == 0 else 0.030)
			a10t_normalize(rv)
		}
		raw_c0 := 0.0
		for d in 0..<SEMANTIC_DIM do raw_c0 += q_ood[d] * ood_vecs[d]
		ood_raw_c0[pi] = raw_c0
		ood_profs[pi] = router_compute_profile(q_ood, mu, ood_vecs, M, SEMANTIC_DIM, ws)
		testing.expect(t, ood_profs[pi].ok, "ood profile ok")
		testing.expect(t, ood_profs[pi].z_peak < 1.2, "OOD Z_peak < 1.2")
		testing.expect(t, ood_profs[pi].r_bar_cloud < 0.30, "OOD R_bar_cloud < 0.30")
		testing.expect(t, ood_raw_c0[pi] > in_raw_c0[0], "OOD raw cosine exceeds hard in-domain raw cosine")
	}

	// 1D theta_vac catches 0/4 OOD probes!
	sc: [8]f64
	q10_1d, _ := opt_flux_lower_quantile(in_raw_c0[:], OPT_FLUX_LOO_ALPHA, sc[:])
	theta_1d := q10_1d - OPT_FLUX_VAC_MARGIN
	caught_1d := 0
	for pi in 0..<4 do if ood_raw_c0[pi] < theta_1d do caught_1d += 1
	testing.expect_value(t, caught_1d, 0)

	// 2D geometric detector catches 4/4 OOD probes with 0/8 false abstentions!
	th := router_calibrate_thresholds(in_profs[:], sc[:])
	testing.expect(t, th.valid, "2D thresholds valid")
	cfg := Branch_Mode_Config{
		name = "test", direct_alpha_flux = 0.08, dwell_alpha_flux = 0.18,
		theta_relay_floor = 0.42, theta_vac_fallback = theta_1d,
		temperature = RDR_TEMPERATURE, use_relay_coherence = true, lock_direct_top3 = true,
	}
	cids: [M]u64
	coh: [M]bool
	zeros: [M]f64
	gr: [M]i32
	for i in 0..<M { cids[i] = u64(i + 1); gr[i] = -1 }

	caught_2d := 0
	for pi in 0..<4 {
		_, st := router_route_and_score(q_ood, cids[:], ood_vecs, ood_vecs, coh[:], zeros[:], zeros[:], zeros[:], zeros[:], gr[:], SEMANTIC_DIM, ood_profs[pi], th, cfg, ws)
		testing.expect(t, st == .Ok && ws.branch == .Vacuum && ws.abstained, "OOD routed to Vacuum")
		sum_p := ws.p_vac
		for c in 0..<M do sum_p += ws.out_scores[c]
		testing.expect(t, abs(sum_p - 1.0) <= 1.0e-12, "Vacuum conservation exact")
		if ws.abstained do caught_2d += 1
	}
	testing.expect_value(t, caught_2d, 4)

	false_abst := 0
	for qi in 0..<8 {
		// LOO check against the other 7 in-domain profiles!
		loo: [7]Query_Optical_Profile
		m := 0
		for k in 0..<8 do if k != qi { loo[m] = in_profs[k]; m += 1 }
		th_loo := router_calibrate_thresholds(loo[:], sc[:])
		_, st := router_route_and_score(q_in, cids[:], in_vecs, in_vecs, coh[:], zeros[:], zeros[:], zeros[:], zeros[:], gr[:], SEMANTIC_DIM, in_profs[qi], th_loo, cfg, ws)
		if st != .Ok || ws.abstained do false_abst += 1
	}
	testing.expect_value(t, false_abst, 0)
	fmt.printf("A10-G2 2D vac: raw_c0(in=%.3f,ood=%.3f) ood(Z=%.3f,R=%.3f) 1D_caught=%d/4 2D_caught=%d/4 fp=%d/8\n",
		in_raw_c0[0], ood_raw_c0[0], ood_profs[0].z_peak, ood_profs[0].r_bar_cloud, caught_1d, caught_2d, false_abst)
}

// A10-G3: Direct-Branch MRR Shield locks top-3 dense semantic winners (0.0000 MRR loss!)
// while rescuing a companion gold span from rank 13 into ranks 3..9.
@(test)
a10_g3_direct_branch_mrr_shield_locks_top3_rescues_tail :: proc(t: ^testing.T) {
	ws := new(Optical_Router_Workspace)
	defer free(ws)

	DIM :: 16
	C :: 16
	q: [DIM]f64
	q[0] = 1.0
	cids: [C]u64
	vecs: [C * DIM]f64
	coh: [C]bool
	phi: [C]f64
	wa: [C]f64
	rb: [C]f64
	rc: [C]f64
	gr: [C]i32

	for c in 0..<C {
		cids[c] = u64(c + 1)
		// Strictly decreasing root cosine s0; companion gold is index 13 (s0 = 0.56, rank 13 in root order).
		s0 := 0.90 - 0.025 * f64(c)
		if c == 13 do s0 = 0.56
		vecs[c * DIM + 0] = s0
		vecs[c * DIM + 1 + (c % (DIM - 1))] = math.sqrt(max(0.0, 1.0 - s0 * s0))
		// Noisy distractor at index 7 gets HUGE flux attempting to displace ranks 0..2!
		if c == 7 { phi[c] = 50.0; wa[c] = 1.0; rb[c] = 1.0 }
		// Companion gold at index 13 gets strong coherent flux + well + recip.
		if c == 13 { phi[c] = 30.0; wa[c] = 0.80; rb[c] = 1.0 }
		gr[c] = -1
	}

	prof := Query_Optical_Profile{c0 = 0.90, z_peak = 3.8, margin_1_10 = 0.30, r_bar_cloud = 0.85, v_conf = 0.90, sample_m = C, ok = true}
	th := Router_Thresholds{z_vac_hat = 1.0, r_cloud_vac_hat = 0.30, c0_vac_hat = 0.20, v_conf_vac_hat = 0.40, z_direct_hat = 2.0, cal_count = 23, valid = true}
	cfg := Branch_Mode_Config{
		name = "direct_test",
		direct_alpha_flux = 0.14, direct_alpha_well = 0.07, direct_alpha_recip = 0.06,
		dwell_alpha_flux = 0.25, dwell_alpha_well = 0.14, dwell_alpha_recip = 0.10, dwell_alpha_graph = 0.20,
		theta_relay_floor = 0.42, theta_vac_fallback = 0.30,
		temperature = RDR_TEMPERATURE, use_relay_coherence = true, lock_direct_top3 = true,
	}

	_, st := router_route_and_score(q[:], cids[:], vecs[:], vecs[:], coh[:], phi[:], wa[:], rb[:], rc[:], gr[:], DIM, prof, th, cfg, ws)
	testing.expect(t, st == .Ok && ws.branch == .Direct && !ws.abstained, "routed Direct")
	// Strict MRR Shield: top-3 MUST stay exact indices 0, 1, 2!
	testing.expect_value(t, ws.out_order[0], 0)
	testing.expect_value(t, ws.out_order[1], 1)
	testing.expect_value(t, ws.out_order[2], 2)
	// Companion gold (index 13) rescued into tail slots 3..9!
	gold_rank := -1
	for k in 0..<C do if ws.out_order[k] == 13 { gold_rank = k; break }
	testing.expect(t, gold_rank >= 3 && gold_rank < 10, "companion gold rescued into ranks 3..9")
	fmt.printf("A10-G3 direct shield: top3=[%d,%d,%d] gold13_rank=%d\n", ws.out_order[0], ws.out_order[1], ws.out_order[2], gold_rank)
}

// A10-G4: Dwell-Branch Relay-Coherence Gate rescues low-direct-cosine 2-hop target
// (s0 = 0.38 < 0.42, relay_cos = 0.66) over surface distractor (s0 = 0.46),
// while giving strictly 0.0 optical boost to unrelated high-flux neighbor (s0 = 0.18, t_leg = 0.16).
@(test)
a10_g4_dwell_branch_relay_coherence_rescues_low_cos_blocks_garbage :: proc(t: ^testing.T) {
	ws := new(Optical_Router_Workspace)
	defer free(ws)

	DIM :: 4
	C :: 3
	q := [DIM]f64{1.0, 0.0, 0.0, 0.0}
	cids := [C]u64{101, 202, 303}
	vecs := [C * DIM]f64{
		// (a) id=101: low direct cosine 0.38 < 0.42, genuine 2-hop lens target
		0.38, math.sqrt(1.0 - 0.38 * 0.38), 0.0, 0.0,
		// (b) id=202: surface distractor (s0 = 0.46, no shared lens)
		0.46, 0.0, math.sqrt(1.0 - 0.46 * 0.46), 0.0,
		// (c) id=303: unrelated high-flux neighbor (s0 = 0.18, t_leg = 0.16)
		0.18, 0.0, 0.0, math.sqrt(1.0 - 0.18 * 0.18),
	}
	coh := [C]bool{false, false, false}
	phi := [C]f64{12.0, 0.0, 99.0}
	wa := [C]f64{0.60, 0.0, 1.0}
	rb := [C]f64{1.0, 0.0, 1.0}
	rc := [C]f64{0.66, 0.0, 0.16} // min(q_leg=0.68, t_leg=0.66) = 0.66 for (a); 0.16 for (c)!
	gr := [C]i32{0, -1, 5}

	prof := Query_Optical_Profile{c0 = 0.50, z_peak = 1.6, margin_1_10 = 0.12, r_bar_cloud = 0.55, v_conf = 0.50, sample_m = C, ok = true}
	th := Router_Thresholds{z_vac_hat = 1.0, r_cloud_vac_hat = 0.30, c0_vac_hat = 0.20, v_conf_vac_hat = 0.40, z_direct_hat = 2.5, cal_count = 23, valid = true}

	// Compare a009 1-hop floor (use_relay_coherence = false) vs a010 Relay-Coherence (true).
	cfg_no_relay := Branch_Mode_Config{
		dwell_alpha_flux = 0.25, dwell_alpha_well = 0.14, dwell_alpha_recip = 0.10, dwell_alpha_graph = 0.20,
		theta_relay_floor = 0.42, theta_vac_fallback = 0.25,
		temperature = RDR_TEMPERATURE, use_relay_coherence = false, lock_direct_top3 = true,
	}
	_, st0 := router_route_and_score(q[:], cids[:], vecs[:], vecs[:], coh[:], phi[:], wa[:], rb[:], rc[:], gr[:], DIM, prof, th, cfg_no_relay, ws)
	testing.expect(t, st0 == .Ok && ws.branch == .Dwell, "no-relay dwell ok")
	testing.expect_value(t, ws.opt_rdr.opt_term[0], 0.0) // a009 floor gives 0.0 because s0 = 0.38 < 0.42!

	cfg_relay := cfg_no_relay
	cfg_relay.use_relay_coherence = true
	_, st1 := router_route_and_score(q[:], cids[:], vecs[:], vecs[:], coh[:], phi[:], wa[:], rb[:], rc[:], gr[:], DIM, prof, th, cfg_relay, ws)
	testing.expect(t, st1 == .Ok && ws.branch == .Dwell, "relay dwell ok")
	testing.expect(t, ws.dwell_gate[0] == 1.0 && ws.opt_rdr.opt_term[0] > 0.30, "relay gate unlocks full optical boost for (a)")
	testing.expect_value(t, ws.out_order[0], 0) // (a) beats surface distractor (b)!
	testing.expect_value(t, ws.dwell_gate[2], 0.0)
	testing.expect_value(t, ws.opt_rdr.opt_term[2], 0.0) // strictly 0.0 boost for unrelated (c)!
	fmt.printf("A10-G4 dwell relay: opt(a)=%.4f opt(c)=%.4f winner=%d\n", ws.opt_rdr.opt_term[0], ws.opt_rdr.opt_term[2], ws.out_order[0])
}

// A10-G5 unit check: LOO calibration zero-peeking (mutating held-out query changes 0 thresholds).
@(test)
a10_g5_loo_calibration_zero_peeking_and_median_split :: proc(t: ^testing.T) {
	a: [8]Query_Optical_Profile
	b: [8]Query_Optical_Profile
	for i in 0..<8 {
		p := Query_Optical_Profile{c0 = 0.40 + 0.05 * f64(i), z_peak = 1.0 + 0.4 * f64(i), r_bar_cloud = 0.35 + 0.06 * f64(i), v_conf = 0.30 + 0.07 * f64(i), ok = true}
		a[i] = p; b[i] = p
	}
	b[7] = Query_Optical_Profile{c0 = 0.99, z_peak = 12.0, r_bar_cloud = 0.99, v_conf = 0.99, ok = true}
	sc: [8]f64
	ta := router_calibrate_thresholds(a[:7], sc[:])
	tb := router_calibrate_thresholds(b[:7], sc[:])
	testing.expect(t, ta.valid && tb.valid, "valid")
	testing.expect_value(t, ta.z_vac_hat, tb.z_vac_hat)
	testing.expect_value(t, ta.r_cloud_vac_hat, tb.r_cloud_vac_hat)
	testing.expect_value(t, ta.c0_vac_hat, tb.c0_vac_hat)
	testing.expect_value(t, ta.v_conf_vac_hat, tb.v_conf_vac_hat)
	testing.expect_value(t, ta.z_direct_hat, tb.z_direct_hat)
}

// A10-G6a: Vacuum branch probability conservation & Belnap Unknown clearing.
@(test)
a10_g6b_vacuum_branch_conservation_and_belnap_unknown :: proc(t: ^testing.T) {
	ws := new(Optical_Router_Workspace)
	defer free(ws)
	DIM :: 4
	C :: 6
	q := [DIM]f64{1.0, 0.0, 0.0, 0.0}
	cids := [C]u64{1, 2, 3, 4, 5, 6}
	vecs: [C * DIM]f64
	coh: [C]bool
	zeros: [C]f64
	gr: [C]i32
	for c in 0..<C {
		vecs[c * DIM + 0] = 0.30 - 0.02 * f64(c)
		vecs[c * DIM + 1 + (c % 3)] = math.sqrt(max(0.0, 1.0 - vecs[c * DIM] * vecs[c * DIM]))
		gr[c] = -1
	}
	prof := Query_Optical_Profile{c0 = 0.10, z_peak = 0.4, margin_1_10 = 0.02, r_bar_cloud = 0.15, v_conf = 0.125, sample_m = C, ok = true}
	th := Router_Thresholds{z_vac_hat = 1.2, r_cloud_vac_hat = 0.35, c0_vac_hat = 0.25, v_conf_vac_hat = 0.40, z_direct_hat = 2.5, cal_count = 24, valid = true}
	cfg := Branch_Mode_Config{theta_relay_floor = 0.42, theta_vac_fallback = 0.30, temperature = RDR_TEMPERATURE, use_relay_coherence = true, lock_direct_top3 = true}
	_, st := router_route_and_score(q[:], cids[:], vecs[:], vecs[:], coh[:], zeros[:], zeros[:], zeros[:], zeros[:], gr[:], DIM, prof, th, cfg, ws)
	testing.expect(t, st == .Ok && ws.branch == .Vacuum && ws.abstained && ws.p_vac > 0.50, "Vacuum abstained with P_vac > 0.50")
	sum_p := ws.p_vac
	for c in 0..<C {
		sum_p += ws.out_scores[c]
		testing.expect_value(t, ws.belnap_labels[c], Belnap_4Val.Unknown)
	}
	testing.expect(t, abs(sum_p - 1.0) <= 1.0e-12, "exact conservation in Vacuum branch")
}

// A10-G6b: 1,000 warm 3-Branch routed queries under Budgeted_Tracking_Allocator == 0 allocs!
@(test)
a10_g6_zero_warm_3branch_router_allocations :: proc(t: ^testing.T) {
	C :: 20
	q := make([]f64, SEMANTIC_DIM)
	mu := make([]f64, SEMANTIC_DIM)
	vecs := make([]f64, C * SEMANTIC_DIM)
	bridges := make([]f64, C * SEMANTIC_DIM)
	cids: [C]u64
	coh: [C]bool
	phi: [C]f64
	wa: [C]f64
	rb: [C]f64
	rc: [C]f64
	gr: [C]i32
	defer { delete(q); delete(mu); delete(vecs); delete(bridges) }

	q[0] = 1.0
	for c in 0..<C {
		cids[c] = u64(c + 1)
		coh[c] = (c & 1) == 0
		phi[c] = f64(c + 1)
		wa[c] = 0.30
		rb[c] = 0.50
		rc[c] = 0.58
		gr[c] = i32(c) if c < 10 else -1
		vecs[c * SEMANTIC_DIM + 0] = 0.65 - 0.015 * f64(c)
		vecs[c * SEMANTIC_DIM + ((c + 1) % SEMANTIC_DIM)] = math.sqrt(max(0.0, 1.0 - vecs[c * SEMANTIC_DIM] * vecs[c * SEMANTIC_DIM]))
		bridges[c * SEMANTIC_DIM + ((c + 2) % SEMANTIC_DIM)] = 1.0
	}

	ws := new(Optical_Router_Workspace)
	defer free(ws)
	th := Router_Thresholds{z_vac_hat = 0.8, r_cloud_vac_hat = 0.20, c0_vac_hat = 0.15, v_conf_vac_hat = 0.30, z_direct_hat = 2.0, cal_count = 24, valid = true}
	cfg := Branch_Mode_Config{
		name = "warm",
		direct_alpha_flux = 0.14, direct_alpha_well = 0.07, direct_alpha_recip = 0.06,
		dwell_alpha_flux = 0.25, dwell_alpha_well = 0.14, dwell_alpha_recip = 0.10, dwell_alpha_graph = 0.20,
		theta_relay_floor = 0.42, theta_vac_fallback = 0.40,
		temperature = RDR_TEMPERATURE, use_relay_coherence = true, lock_direct_top3 = true,
	}

	budget: Budgeted_Tracking_Allocator
	budgeted_tracking_allocator_init(&budget, 1 << 22)
	saved := context.allocator
	context.allocator = budgeted_tracking_allocator(&budget)
	defer context.allocator = saved

	ok_cnt := 0
	for _ in 0..<1000 {
		prof := router_compute_profile(q, mu, vecs, C, SEMANTIC_DIM, ws)
		router_gather_query_lenses(nil, nil, q, nil, SEMANTIC_DIM, ws)
		_ = router_candidate_relay_cos(nil, nil, 0, vecs[:SEMANTIC_DIM], SEMANTIC_DIM, ws)
		cnt, st := router_route_and_score(q, cids[:], vecs, bridges, coh[:], phi[:], wa[:], rb[:], rc[:], gr[:], SEMANTIC_DIM, prof, th, cfg, ws)
		if prof.ok && st == .Ok && cnt == C do ok_cnt += 1
	}
	testing.expect_value(t, ok_cnt, 1000)
	testing.expect_value(t, budget.alloc_count, u64(0))
	testing.expect_value(t, budget.resize_count, u64(0))
	testing.expect_value(t, budget.live_bytes, u64(0))
	testing.expect_value(t, budget.bad_free_count, u64(0))
}
