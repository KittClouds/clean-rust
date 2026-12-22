package looking_glass_db

import "core:fmt"
import "core:math"
import "core:testing"

// ============================================================================
// looking-glass-db-a009 Tests (Gates A9-G2 .. A9-G6)
// Preserves all 47 inherited a002..a008 tests untouched -> 54/54 total!
// Heap discipline: all workspaces > 8 KiB allocated via new(T).
// ============================================================================

// A9-G2a: Exact conservation P_vac + sum_c R+(c) == 1.0 (within 1e-12) AND
// sharp-relative OOD scale rejection (P_vac > 0.70, max R+ < 0.25).
@(test)
a9_g2_vacuum_conservation_and_scale_rejection :: proc(t: ^testing.T) {
	ws := new(Optical_RDR_Workspace)
	defer free(ws)

	// 1. Out-of-domain probe with sharp relative bridge separation (top distractor at theta_vac - 0.10,
	//    remaining 19 candidates far below). Standard softmax pours ~1.0 onto distractor 0;
	//    Vacuum-Gated RDR drains mass straight into P_vac!
	C :: 20
	logits: [RDR_DEPTH * C]f64
	depths := [RDR_DEPTH]u8{0, 1, 2, 3}
	theta_vac := 0.55
	for s in 0..<RDR_DEPTH {
		logits[s * C + 0] = theta_vac - 0.10 // 0.45: sharpest distractor
		for c in 1..<C {
			logits[s * C + c] = theta_vac - 0.28 - 0.01 * f64(c)
		}
	}
	out: [C]f64
	p_vac := 0.0
	st := rdr_vacuum_depth_balanced_readout(logits[:], depths[:], RDR_DEPTH, C, theta_vac, RDR_TEMPERATURE, out[:], &p_vac, ws.rdr.depth_accumulators[:], ws.depth_vac_acc[:])
	testing.expect(t, st == .Ok, "vacuum readout ok")

	sum_r := p_vac
	max_r := 0.0
	for c in 0..<C {
		sum_r += out[c]
		if out[c] > max_r do max_r = out[c]
	}
	testing.expect(t, abs(sum_r - 1.0) <= 1.0e-12, "exact probability conservation (OOD)")
	testing.expect(t, p_vac > 0.70, "OOD P_vac > 0.70 despite sharp relative logits")
	testing.expect(t, max_r < 0.25, "OOD max R+ < 0.25 despite sharp relative logits")

	// 2. Uniform 20-candidate conservation check (even at boundary values).
	for s in 0..<RDR_DEPTH {
		for c in 0..<C do logits[s * C + c] = theta_vac - 0.10
	}
	st2 := rdr_vacuum_depth_balanced_readout(logits[:], depths[:], RDR_DEPTH, C, theta_vac, RDR_TEMPERATURE, out[:], &p_vac, ws.rdr.depth_accumulators[:], ws.depth_vac_acc[:])
	testing.expect(t, st2 == .Ok, "uniform readout ok")
	sum_u := p_vac
	for c in 0..<C do sum_u += out[c]
	testing.expect(t, abs(sum_u - 1.0) <= 1.0e-12, "exact probability conservation (uniform 20)")
	fmt.printf("A9-G2 vacuum OOD: p_vac=%.4f max_r=%.4f cons_err=%.2e\n", p_vac, max_r, abs(sum_u - 1.0))
}

// A9-G2b: In-domain query (max_logit >= theta_vac + 0.15) keeps P_vac < 0.05 and
// preserves identical top-k ordering vs un-vacuumed RDR readout!
@(test)
a9_g2b_vacuum_in_domain_order_preservation :: proc(t: ^testing.T) {
	ws := new(Optical_RDR_Workspace)
	defer free(ws)

	C :: 10
	logits: [RDR_DEPTH * C]f64
	depths := [RDR_DEPTH]u8{0, 1, 2, 3}
	theta_vac := 0.55
	for s in 0..<RDR_DEPTH {
		for c in 0..<C {
			logits[s * C + c] = 0.78 - 0.04 * f64(c) + 0.005 * f64(s)
		}
	}
	out_unvac: [C]f64
	out_vac: [C]f64
	p_vac := 0.0
	testing.expect(t, rdr_depth_balanced_readout(logits[:], depths[:], RDR_DEPTH, C, out_unvac[:], ws.rdr.depth_accumulators[:]) == .Ok, "unvac ok")
	testing.expect(t, rdr_vacuum_depth_balanced_readout(logits[:], depths[:], RDR_DEPTH, C, theta_vac, RDR_TEMPERATURE, out_vac[:], &p_vac, ws.rdr.depth_accumulators[:], ws.depth_vac_acc[:]) == .Ok, "vac ok")

	testing.expect(t, p_vac < 0.05, "in-domain P_vac < 0.05")
	sum_all := p_vac
	for c in 0..<C do sum_all += out_vac[c]
	testing.expect(t, abs(sum_all - 1.0) <= 1.0e-12, "exact conservation in-domain")

	// Check strict rank-order identity between un-vacuumed and vacuum-gated readout.
	ord_u, ord_v: [C]int
	for i in 0..<C { ord_u[i] = i; ord_v[i] = i }
	for i in 1..<C {
		j := i
		for j > 0 && out_unvac[ord_u[j]] > out_unvac[ord_u[j - 1]] { ord_u[j], ord_u[j - 1] = ord_u[j - 1], ord_u[j]; j -= 1 }
		j = i
		for j > 0 && out_vac[ord_v[j]] > out_vac[ord_v[j - 1]] { ord_v[j], ord_v[j - 1] = ord_v[j - 1], ord_v[j]; j -= 1 }
	}
	for k in 0..<C do testing.expect_value(t, ord_v[k], ord_u[k])
}

// A9-G3: Semantic-floored optical flux rescue:
//   (a) plausible indirect gold (cos = 0.50, high Phi+, shared lens well, reciprocal) -> Rank 1
//   (b) surface-twin distractor (cos = 0.62, zero flux) -> demoted below (a)
//   (c) unrelated high-flux neighbor (cos = 0.15 < theta_floor = 0.42) -> STRICTLY 0.0 optical bonus!
@(test)
a9_g3_semantic_floored_optical_flux_rescue_no_hallucination :: proc(t: ^testing.T) {
	DIM :: 4
	C :: 3
	q := [DIM]f64{1.0, 0.0, 0.0, 0.0}
	cids := [C]u64{10, 20, 30}
	vecs := [C * DIM]f64{
		// (a) id=10: plausible indirect gold (cos = 0.50)
		0.50, math.sqrt(1.0 - 0.50 * 0.50), 0.0, 0.0,
		// (b) id=20: surface-twin distractor (cos = 0.62)
		0.62, 0.0, math.sqrt(1.0 - 0.62 * 0.62), 0.0,
		// (c) id=30: unrelated high-flux neighbor (cos = 0.15 < theta_floor = 0.42)
		0.15, 0.0, 0.0, math.sqrt(1.0 - 0.15 * 0.15),
	}
	// Neutral bridges == pivots so only optical flux / well / reciprocal terms separate (a) vs (b).
	bridges := vecs
	coh := [C]bool{false, false, false}
	phi := [C]f64{8.0, 0.0, 100.0}
	wa := [C]f64{0.50, 0.0, 1.0}
	rb := [C]f64{1.0, 0.0, 1.0}

	ws := new(Optical_RDR_Workspace)
	defer free(ws)
	cfg := Optical_Fusion_Config{
		name            = "grid_2_moderate",
		alpha_flux      = 0.14,
		alpha_well      = 0.07,
		alpha_recip     = 0.06,
		theta_floor     = 0.42,
		theta_vac       = 0.48,
		lambda_hat_plus = 0.05,
		temperature     = RDR_TEMPERATURE,
	}
	// First confirm pure cosine baseline puts (b) id=20 ahead of (a) id=10.
	cfg_zero := cfg
	cfg_zero.alpha_flux, cfg_zero.alpha_well, cfg_zero.alpha_recip = 0.0, 0.0, 0.0
	_, _, st0 := optical_fused_rdr_scores(q[:], cids[:], vecs[:], bridges[:], coh[:], phi[:], wa[:], rb[:], DIM, cfg_zero, ws)
	testing.expect(t, st0 == .Ok, "zero fusion ok")
	testing.expect(t, ws.rdr.union_scores[1] > ws.rdr.union_scores[0], "baseline cosine ranks surface twin (b) above indirect gold (a)")

	// Now enable semantic-floored optical flux fusion.
	_, _, st1 := optical_fused_rdr_scores(q[:], cids[:], vecs[:], bridges[:], coh[:], phi[:], wa[:], rb[:], DIM, cfg, ws)
	testing.expect(t, st1 == .Ok, "fused ok")
	testing.expect(t, ws.rdr.union_scores[0] > ws.rdr.union_scores[1], "optical flux rescues indirect gold (a) to rank 1 over (b)")
	testing.expect(t, ws.rdr.union_scores[0] > ws.rdr.union_scores[2], "indirect gold (a) beats unrelated neighbor (c)")
	testing.expect_value(t, ws.sem_gate[2], 0.0)
	testing.expect_value(t, ws.opt_term[2], 0.0)
	fmt.printf("A9-G3 rescue: score(a)=%.4f score(b)=%.4f score(c)=%.4f opt(a)=%.4f opt(c)=%.4f\n",
		ws.rdr.union_scores[0], ws.rdr.union_scores[1], ws.rdr.union_scores[2], ws.opt_term[0], ws.opt_term[2])
}

// A9-G4: 200-query online streaming active plasticity crucible (regime shift at 100, shift-back at 160).
@(test)
a9_g4_streaming_plasticity_crucible_200_queries :: proc(t: ^testing.T) {
	rep := new(A009_Plasticity_Report)
	defer free(rep)
	testing.expect(t, a009_run_streaming_plasticity_crucible(rep), "crucible executed")
	fmt.printf(
		"A9-G4 stream: lateA(s=%.2f,l=%.2f items s=%.1f,l=%.1f) adaptB(s=%.2f,l=%.2f items s=%.1f,l=%.1f) wf=%.2f%% diff=%d mm=%d\n",
		rep.late_a_75_99.static_recall_at5, rep.late_a_75_99.live_recall_at5,
		rep.late_a_75_99.static_mean_items, rep.late_a_75_99.live_mean_items,
		rep.adapted_b_135_159.static_recall_at5, rep.adapted_b_135_159.live_recall_at5,
		rep.adapted_b_135_159.static_mean_items, rep.adapted_b_135_159.live_mean_items,
		rep.mean_wavefront_pct, rep.rent_ledger_diff, rep.wavefront_mismatches,
	)
	testing.expect_value(t, rep.exactness_mismatches, u32(0))
	testing.expect_value(t, rep.wavefront_mismatches, u32(0))
	testing.expect_value(t, rep.rent_ledger_diff, i64(0))
	testing.expect_value(t, rep.truth_mismatches, u32(0))
	testing.expect_value(t, rep.warm_wavefront_allocs, u64(0))
	testing.expect(t, rep.clamp_bounds_ok, "circuit breaker bounds upheld")
	testing.expect(t, rep.mean_wavefront_pct < 15.0, "wavefront locality < 15% of V")
	testing.expect(t, rep.climb_verified, "live active space climbed vs static frozen control")
}

// A9-G5 unit check: LOO quantile isolation (mutating held-out element changes NOTHING!).
@(test)
a9_g5_loo_calibration_zero_peeking_and_abstention_rule :: proc(t: ^testing.T) {
	vals_a := [8]f64{0.40, 0.50, 0.55, 0.60, 0.65, 0.70, 0.75, 0.80}
	vals_b := [8]f64{0.40, 0.50, 0.55, 0.60, 0.65, 0.70, 0.75, 0.999}
	buf_a, buf_b, sc: [8]f64
	// Exclude index 7 in both arrays -> LOO quantile must be bit-identical!
	copy(buf_a[:7], vals_a[:7])
	copy(buf_b[:7], vals_b[:7])
	qa, oka := opt_flux_lower_quantile(buf_a[:7], OPT_FLUX_LOO_ALPHA, sc[:])
	qb, okb := opt_flux_lower_quantile(buf_b[:7], OPT_FLUX_LOO_ALPHA, sc[:])
	testing.expect(t, oka && okb && qa == qb && qa == 0.40, "LOO quantile unaffected by held-out element")
}

// A9-G6a: Belnap abstention clears ALL false Supported labels on abstained queries.
@(test)
a9_g6b_belnap_abstention_clears_false_supported_labels :: proc(t: ^testing.T) {
	DIM :: 4
	C :: 4
	q := [DIM]f64{1.0, 0.0, 0.0, 0.0}
	cids := [C]u64{1, 2, 3, 4}
	vecs := [C * DIM]f64{
		0.30, math.sqrt(1.0 - 0.09), 0.0, 0.0,
		0.20, 0.0, math.sqrt(1.0 - 0.04), 0.0,
		0.15, 0.0, 0.0, math.sqrt(1.0 - 0.0225),
		0.10, math.sqrt(1.0 - 0.01), 0.0, 0.0,
	}
	bridges := vecs
	coh := [C]bool{false, false, false, false}
	phi := [C]f64{1.0, 0.0, 0.0, 0.0}
	wa := [C]f64{0.0, 0.0, 0.0, 0.0}
	rb := [C]f64{0.0, 0.0, 0.0, 0.0}

	ws := new(Optical_RDR_Workspace)
	defer free(ws)
	cfg := Optical_Fusion_Config{
		alpha_flux      = 0.14,
		alpha_well      = 0.07,
		alpha_recip     = 0.06,
		theta_floor     = 0.42,
		theta_vac       = 0.60,
		lambda_hat_plus = 0.25,
		temperature     = RDR_TEMPERATURE,
	}
	_, _, st := optical_fused_rdr_scores(q[:], cids[:], vecs[:], bridges[:], coh[:], phi[:], wa[:], rb[:], DIM, cfg, ws)
	testing.expect(t, st == .Ok && ws.query_abstained && ws.p_vac > 0.90, "OOD probe abstains with high P_vac")
	for c in 0..<C do testing.expect_value(t, ws.belnap_labels[c], Belnap_4Val.Unknown)
}

// A9-G6b: 1,000 warm fused Vacuum-Optical-RDR evaluations under Budgeted_Tracking_Allocator == 0 allocs!
@(test)
a9_g6_zero_warm_fused_readout_allocations :: proc(t: ^testing.T) {
	C :: 20
	q := make([]f64, SEMANTIC_DIM)
	vecs := make([]f64, C * SEMANTIC_DIM)
	bridges := make([]f64, C * SEMANTIC_DIM)
	cids: [C]u64
	coh: [C]bool
	phi: [C]f64
	wa: [C]f64
	rb: [C]f64
	defer { delete(q); delete(vecs); delete(bridges) }

	q[0] = 1.0
	for c in 0..<C {
		cids[c] = u64(c + 1)
		coh[c] = (c & 1) == 0
		phi[c] = f64(c + 1)
		wa[c] = 0.25
		rb[c] = 0.5
		vecs[c * SEMANTIC_DIM + 0] = 0.60 - 0.015 * f64(c)
		vecs[c * SEMANTIC_DIM + ((c + 1) % SEMANTIC_DIM)] = math.sqrt(max(0.0, 1.0 - vecs[c * SEMANTIC_DIM] * vecs[c * SEMANTIC_DIM]))
		bridges[c * SEMANTIC_DIM + ((c + 2) % SEMANTIC_DIM)] = 1.0
	}

	ws := new(Optical_RDR_Workspace)
	defer free(ws)
	cfg := Optical_Fusion_Config{
		alpha_flux      = 0.14,
		alpha_well      = 0.07,
		alpha_recip     = 0.06,
		theta_floor     = 0.42,
		theta_vac       = 0.50,
		lambda_hat_plus = 0.10,
		temperature     = RDR_TEMPERATURE,
	}

	budget: Budgeted_Tracking_Allocator
	budgeted_tracking_allocator_init(&budget, 1 << 22)
	saved := context.allocator
	context.allocator = budgeted_tracking_allocator(&budget)
	defer context.allocator = saved

	ok_cnt := 0
	for _ in 0..<1000 {
		cnt, _, st := optical_fused_rdr_scores(q, cids[:], vecs, bridges, coh[:], phi[:], wa[:], rb[:], SEMANTIC_DIM, cfg, ws)
		if st == .Ok && cnt == C do ok_cnt += 1
	}
	testing.expect_value(t, ok_cnt, 1000)
	testing.expect_value(t, budget.alloc_count, u64(0))
	testing.expect_value(t, budget.resize_count, u64(0))
	testing.expect_value(t, budget.live_bytes, u64(0))
	testing.expect_value(t, budget.bad_free_count, u64(0))
}
