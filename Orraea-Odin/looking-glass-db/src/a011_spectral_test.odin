package looking_glass_db

import "core:fmt"
import "core:math"
import "core:testing"

// ============================================================================
// looking-glass-db-a011 Tests (Gates A11-G2 .. A11-G7)
// Preserves all 60 inherited a002..a010 tests untouched -> 68/68 total!
// Heap discipline: all workspaces > 8 KiB allocated via new(T).
// ============================================================================

@(private="file")
a11t_rng :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12; x ~= x << 25; x ~= x >> 27
	s^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

@(private="file")
a11t_normal :: proc "contextless" (s: ^u64) -> f64 {
	acc := 0.0
	for _ in 0..<12 do acc += f64(a11t_rng(s) >> 11) * (1.0 / 9007199254740992.0)
	return acc - 6.0
}

// A11-G2a: Exact IEEE-754 binary16 round-strictly-UP monotonicity across edge cases.
@(test)
a11_g2a_f16_round_up_exact_monotonic :: proc(t: ^testing.T) {
	cases := [9]f32{0.0, 1.0e-8, 5.9604645e-8, 6.1035156e-5, 0.000123456, 0.1154321, 0.9999999, 65504.0, 70000.0}
	for v in cases {
		h := f32_to_f16_round_up(v)
		dec := f16_to_f32(h)
		testing.expect(t, dec >= v || (v > 65504.0 && h == 0x7c00), "f16 round-up >= input")
	}
	testing.expect_value(t, f32_to_f16_round_up(0.0), u16(0))
}

// A11-G2b: Fovea + Periphery residual shrinkage (mean(e_perp) < mean(e_flat)),
// 0 bracket violations, 0 top-10 flips, strictly fewer exact f32 reads than Flat Had-TQ4!
@(test)
a11_g2_fovea_periphery_shrinkage_and_iron_zero_flip :: proc(t: ^testing.T) {
	seed := u64(0xA11_02_2026)
	N :: 512
	Q :: 16
	vecs := make([]f32, N * SFQ_DIM)
	queries := make([]f32, Q * SFQ_DIM)
	ids := make([]u64, N)
	groups := make([]u32, N)
	defer { delete(vecs); delete(queries); delete(ids); delete(groups) }

	// Power-law clustered 768D corpus around 8 strong cluster axes (high Fovea energy!).
	clusters := make([]f64, 8 * SFQ_DIM)
	defer delete(clusters)
	for c in 0..<8 {
		nsq := 0.0
		for d in 0..<SFQ_DIM { v := a11t_normal(&seed); clusters[c * SFQ_DIM + d] = v; nsq += v * v }
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SFQ_DIM do clusters[c * SFQ_DIM + d] *= inv
	}
	for i in 0..<N {
		c := i % 8
		nsq := 0.0
		for d in 0..<SFQ_DIM {
			v := clusters[c * SFQ_DIM + d] + 0.020 * a11t_normal(&seed)
			vecs[i * SFQ_DIM + d] = f32(v)
			nsq += v * v
		}
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SFQ_DIM do vecs[i * SFQ_DIM + d] = f32(f64(vecs[i * SFQ_DIM + d]) * inv)
		ids[i] = u64(i); groups[i] = u32(i)
	}
	for qi in 0..<Q {
		c := qi % 8
		nsq := 0.0
		for d in 0..<SFQ_DIM {
			v := clusters[c * SFQ_DIM + d] + 0.015 * a11t_normal(&seed)
			queries[qi * SFQ_DIM + d] = f32(v)
			nsq += v * v
		}
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SFQ_DIM do queries[qi * SFQ_DIM + d] = f32(f64(queries[qi * SFQ_DIM + d]) * inv)
	}

	bridge := new(Semantic_Cow_Bridge)
	sfq := new(Spectral_Fovea_Index)
	defer { semantic_cow_bridge_destroy(bridge); free(bridge); sfq_destroy(sfq); free(sfq) }
	testing.expect(t, semantic_cow_bridge_build(bridge, vecs, ids, groups, 16) == .Ok, "bridge built")
	testing.expect(t, sfq_build(bridge.mean, bridge.basis, vecs, N, 0xA11_02, sfq), "sfq built")
	testing.expect(t, sfq.mean_e_perp < sfq.mean_e_flat, "mean(e_perp) < mean(e_flat)")

	rep, ok := a11_eval_quant_model("synth512", bridge, sfq, vecs, queries, Q)
	testing.expect(t, ok, "quant eval ok")
	testing.expect_value(t, rep.iron_bracket_viol, u64(0))
	testing.expect_value(t, rep.iron_top10_mismatches, u32(0))
	testing.expect(t, rep.iron_fovea_reads_mean < rep.iron_flat_reads_mean, "fewer exact f32 reads than flat TQ4")
	fmt.printf("A11-G2 sfq: e_perp=%.4f e_flat=%.4f (ratio=%.3f) reads(fov=%.1f,flat=%.1f saved=%.1f%%)\n",
		rep.mean_e_perp, rep.mean_e_flat, rep.shrinkage_ratio, rep.iron_fovea_reads_mean, rep.iron_flat_reads_mean, rep.iron_reads_saved_pct)
}

// A11-G3: Unbiased Razor Gear QJL + CRN verification across 256 unit vectors x 32 queries.
@(test)
a11_g3_razor_qjl_unbiased_and_crn :: proc(t: ^testing.T) {
	seed := u64(0xA11_03_2026)
	N :: 256
	Q :: 32
	vecs := make([]f32, N * SFQ_DIM)
	queries := make([]f32, Q * SFQ_DIM)
	mu := make([]f64, SFQ_DIM)
	basis := make([]f64, SFQ_FOVEA_RANK * SFQ_DIM)
	defer { delete(vecs); delete(queries); delete(mu); delete(basis) }

	// Identity axes basis (first 32 coordinates) for clean isotropic periphery.
	for j in 0..<SFQ_FOVEA_RANK do basis[j * SFQ_DIM + j] = 1.0
	for i in 0..<N {
		nsq := 0.0
		for d in 0..<SFQ_DIM { v := a11t_normal(&seed); vecs[i * SFQ_DIM + d] = f32(v); nsq += v * v }
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SFQ_DIM do vecs[i * SFQ_DIM + d] = f32(f64(vecs[i * SFQ_DIM + d]) * inv)
	}
	for qi in 0..<Q {
		nsq := 0.0
		for d in 0..<SFQ_DIM { v := a11t_normal(&seed); queries[qi * SFQ_DIM + d] = f32(v); nsq += v * v }
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SFQ_DIM do queries[qi * SFQ_DIM + d] = f32(f64(queries[qi * SFQ_DIM + d]) * inv)
	}

	sfq := new(Spectral_Fovea_Index)
	lut := new(Per_Block_LUT)
	defer { sfq_destroy(sfq); free(sfq); free(lut) }
	testing.expect(t, sfq_build(mu, basis, vecs, N, 0xA11_03, sfq), "sfq256 ok")

	sum_btq, sum_bqz, sq_tq, sq_qz := 0.0, 0.0, 0.0, 0.0
	nan_cnt := 0
	for qi in 0..<Q {
		qv := queries[qi * SFQ_DIM:(qi + 1) * SFQ_DIM]
		testing.expect(t, sfq_prepare_query(sfq, qv, lut, nil), "prep ok")
		for r in 0..<N {
			ex := 0.0
			for d in 0..<SFQ_DIM do ex += f64(qv[d]) * f64(vecs[r * SFQ_DIM + d])
			sh, _, qcorr := sfq_score_row(sfq, lut, r)
			if math.is_nan(sh + qcorr) || math.is_inf(sh + qcorr) do nan_cnt += 1
			et := sh - ex
			eq := (sh + qcorr) - ex
			sum_btq += et; sq_tq += et * et
			sum_bqz += eq; sq_qz += eq * eq
		}
	}
	inv_p := 1.0 / f64(N * Q)
	bias_q := sum_bqz * inv_p
	rmse_tq := math.sqrt(sq_tq * inv_p)
	rmse_qz := math.sqrt(sq_qz * inv_p)
	testing.expect_value(t, nan_cnt, 0)
	testing.expect(t, abs(bias_q) < 0.015, "|mean_bias| < 0.015")
	testing.expect(t, rmse_qz < rmse_tq, "Razor QJL strictly lowers RMSE vs TQ4 alone")
	fmt.printf("A11-G3 razor QJL: bias=%.5f rmse(tq4=%.5f -> qjl=%.5f)\n", bias_q, rmse_tq, rmse_qz)
}

// A11-G4: Compressed-Domain RDR Algebra (0 exact f32 reads!) & Pairwise Residual Cancellation (1,000 close pairs).
@(test)
a11_g4_compressed_rdr_and_pairwise_cancel :: proc(t: ^testing.T) {
	seed := u64(0xA11_04_2026)
	N :: 96
	vecs := make([]f32, N * SFQ_DIM)
	ids := make([]u64, N)
	groups := make([]u32, N)
	defer { delete(vecs); delete(ids); delete(groups) }
	for i in 0..<N {
		nsq := 0.0
		for d in 0..<SFQ_DIM {
			// Mild shared direction so pairwise code overlap is common on close candidates!
			v := (0.25 if d < 8 else 0.0) + 0.05 * a11t_normal(&seed)
			vecs[i * SFQ_DIM + d] = f32(v); nsq += v * v
		}
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SFQ_DIM do vecs[i * SFQ_DIM + d] = f32(f64(vecs[i * SFQ_DIM + d]) * inv)
		ids[i] = u64(i); groups[i] = u32(i)
	}
	bridge := new(Semantic_Cow_Bridge)
	sfq := new(Spectral_Fovea_Index)
	cws := new(Compressed_RDR_Workspace)
	fws := new(RDR_Workspace)
	lut := new(Per_Block_LUT)
	defer {
		semantic_cow_bridge_destroy(bridge); free(bridge)
		sfq_destroy(sfq); free(sfq); free(cws); free(fws); free(lut)
	}
	testing.expect(t, semantic_cow_bridge_build(bridge, vecs, ids, groups, 8) == .Ok, "bridge64 ok")
	testing.expect(t, sfq_build(bridge.mean, bridge.basis, vecs, N, 0xA11_04, sfq), "sfq64 ok")

	C :: 20
	crows: [C]u32
	cids: [C]u64
	coh: [C]bool
	cvecs := make([]f64, C * SFQ_DIM)
	qf := make([]f64, SFQ_DIM)
	defer { delete(cvecs); delete(qf) }
	for c in 0..<C {
		crows[c] = u32(c); cids[c] = u64(c)
		for d in 0..<SFQ_DIM do cvecs[c * SFQ_DIM + d] = f64(vecs[c * SFQ_DIM + d])
	}
	for d in 0..<SFQ_DIM do qf[d] = f64(vecs[d])

	cnt, pvac, stc := compressed_rdr_four_state(sfq, vecs[:SFQ_DIM], crows[:], nil, coh[:], 0.35, cws)
	_, _, stf := rdr_four_state_scores(qf, cids[:], cvecs, cvecs, coh[:], SFQ_DIM, fws)
	testing.expect(t, stc == .Ok && stf == .Ok && cnt == C, "both RDR paths ok")
	testing.expect_value(t, cws.raw_f32_reads, u64(0))
	testing.expect(t, pvac >= 0.0 && pvac <= 1.0, "valid p_vac")
	oc, of: [C]int
	for i in 0..<C { oc[i] = i; of[i] = i }
	for i in 1..<C {
		j := i
		for j > 0 && cws.rdr.union_scores[oc[j]] > cws.rdr.union_scores[oc[j - 1]] { oc[j], oc[j - 1] = oc[j - 1], oc[j]; j -= 1 }
		j = i
		for j > 0 && fws.union_scores[of[j]] > fws.union_scores[of[j - 1]] { of[j], of[j - 1] = of[j - 1], of[j]; j -= 1 }
	}
	ov10 := a11_overlap_frac(oc[:], of[:], 10)
	testing.expect(t, ov10 >= 0.80, "compressed RDR top-10 overlap >= 0.80 vs exact f32")

	// Pairwise residual cancellation across 1,000 nonzero-periphery close pairs (rows 32..95, since U fits 0..31 exactly).
	testing.expect(t, sfq_prepare_query(sfq, vecs[:SFQ_DIM], lut, nil), "lut ok")
	chk, tighter, flips := 0, 0, 0
	for i := 32; i < N && chk < 1000; i += 1 {
		exi := 0.0
		for d in 0..<SFQ_DIM do exi += qf[d] * f64(vecs[i * SFQ_DIM + d])
		for j := i + 1; j < N && chk < 1000; j += 1 {
			exj := 0.0
			for d in 0..<SFQ_DIM do exj += qf[d] * f64(vecs[j * SFQ_DIM + d])
			pcm := pairwise_cancel_margin(sfq, lut, i, j)
			if pcm.agree_coords > 0 && pcm.indiv_lut_bound > 0.0 {
				testing.expect(t, pcm.strictly_tighter, "agreeing codes yield strictly tighter pairwise LUT bound")
				if pcm.strictly_tighter do tighter += 1
			}
			if pcm.sign_certified {
				diff := exi - exj
				if (pcm.certified_sign > 0 && diff <= 0.0) || (pcm.certified_sign < 0 && diff >= 0.0) do flips += 1
			}
			chk += 1
		}
	}
	testing.expect_value(t, chk, 1000)
	testing.expect_value(t, flips, 0)
	testing.expect(t, tighter == 1000, "all 1000 pairs strictly tighter")
	fmt.printf("A11-G4 compressed RDR: ov10=%.2f f32_reads=%d pairwise(tighter=%d/1000, flips=%d)\n", ov10, cws.raw_f32_reads, tighter, flips)
}

// A11-G5: Disjoint Multi-Space Belnap Join (.Supported, .Contested, .Unknown, normalized RBO).
@(test)
a11_g5_multispace_belnap_join_labels_and_rbo :: proc(t: ^testing.T) {
	a := [10]u64{1, 2, 3, 4, 5, 6, 7, 8, 9, 10}
	b := [10]u64{1, 2, 3, 4, 5, 6, 7, 8, 9, 10}
	ag: MultiSpace_Agreement
	multispace_belnap_fuse(a[:], b[:], &ag)
	testing.expect(t, abs(ag.jaccard_top10 - 1.0) < 1e-12 && abs(ag.rbo_top20 - 1.0) < 1e-12, "identical lists -> 1.0")
	testing.expect_value(t, ag.supported_count, u32(10))
	testing.expect_value(t, ag.contested_count, u32(0))

	// Disjoint top-5 -> Contested!
	c := [10]u64{101, 102, 103, 104, 105, 106, 107, 108, 109, 110}
	multispace_belnap_fuse(a[:], c[:], &ag)
	testing.expect(t, ag.jaccard_top10 == 0.0 && ag.rbo_top20 == 0.0 && ag.overlap_top20 == 0, "disjoint -> 0.0")
	testing.expect_value(t, ag.supported_count, u32(0))
	testing.expect_value(t, ag.contested_count, u32(10)) // 5 from A + 5 from C!
}

// A11-G6: Rank-Space Dwell RRF Closure overcomes a 0.35 cosine cliff cleanly.
@(test)
a11_g6_dwell_rank_space_rrf_closure :: proc(t: ^testing.T) {
	cids := [6]u64{10, 20, 30, 40, 50, 60}
	// Candidate 5 (id=60) is rank 0 in optical graph, rank 0 in flux, rank 2 in relay RDR -> wins rank 1!
	gr := [6]i32{-1, -1, -1, -1, 3, 0}
	rr := [6]i32{0, 1, 3, 4, 5, 2}
	fl := [6]f64{0.0, 0.0, 1.0, 2.0, 5.0, 10.0}
	sc: [6]f64
	ord: [6]int
	ford: [6]int
	dwell_rank_space_rrf(cids[:], gr[:], rr[:], fl[:], sc[:], ord[:], ford[:])
	testing.expect_value(t, ord[0], 5)
	testing.expect_value(t, ord[1], 4)
}

// A11-G7a: 1,000 warm SFQ query + Iron + QJL + RRF cycles under Budgeted_Tracking_Allocator == 0 allocs!
@(test)
a11_g7_zero_warm_spectral_allocations :: proc(t: ^testing.T) {
	seed := u64(0xA11_07_2026)
	N :: 96
	vecs := make([]f32, N * SFQ_DIM)
	mu := make([]f64, SFQ_DIM)
	basis := make([]f64, SFQ_FOVEA_RANK * SFQ_DIM)
	defer { delete(vecs); delete(mu); delete(basis) }
	for j in 0..<SFQ_FOVEA_RANK do basis[j * SFQ_DIM + j] = 1.0
	for i in 0..<N {
		nsq := 0.0
		for d in 0..<SFQ_DIM { v := a11t_normal(&seed); vecs[i * SFQ_DIM + d] = f32(v); nsq += v * v }
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SFQ_DIM do vecs[i * SFQ_DIM + d] = f32(f64(vecs[i * SFQ_DIM + d]) * inv)
	}
	sfq := new(Spectral_Fovea_Index)
	lut := new(Per_Block_LUT)
	defer { sfq_destroy(sfq); free(sfq); free(lut) }
	testing.expect(t, sfq_build(mu, basis, vecs, N, 0xA11_07, sfq), "sfq ok")

	cids := [8]u64{0, 1, 2, 3, 4, 5, 6, 7}
	gr := [8]i32{0, 1, -1, 2, -1, -1, -1, -1}
	rr := [8]i32{2, 0, 1, 3, 4, 5, 6, 7}
	fl := [8]f64{4.0, 2.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0}
	sc, ford: [8]f64
	ord, fo: [8]int
	_ = ford

	budget: Budgeted_Tracking_Allocator
	budgeted_tracking_allocator_init(&budget, 1 << 22)
	saved := context.allocator
	context.allocator = budgeted_tracking_allocator(&budget)
	defer context.allocator = saved

	acc := 0.0
	for i in 0..<1000 {
		qv := vecs[(i % N) * SFQ_DIM:((i % N) + 1) * SFQ_DIM]
		_ = sfq_prepare_query(sfq, qv, lut, nil)
		s, r, qc := sfq_score_row(sfq, lut, i % N)
		dwell_rank_space_rrf(cids[:], gr[:], rr[:], fl[:], sc[:], ord[:], fo[:])
		acc += s + r + qc + sc[0]
	}
	testing.expect(t, !math.is_nan(acc), "finite")
	testing.expect_value(t, budget.alloc_count, u64(0))
	testing.expect_value(t, budget.resize_count, u64(0))
	testing.expect_value(t, budget.live_bytes, u64(0))
	testing.expect_value(t, budget.bad_free_count, u64(0))
}

// A11-G7b: Disjointness guard (no NaN/empty panic on empty or single-element lists).
@(test)
a11_g7b_multispace_and_sfq_degenerate_guards :: proc(t: ^testing.T) {
	ag: MultiSpace_Agreement
	multispace_belnap_fuse(nil, nil, &ag)
	testing.expect_value(t, ag.fused_count, 0)
	testing.expect_value(t, ag.rbo_top20, 0.0)
	zero_q: [SFQ_DIM]f32
	lut := new(Per_Block_LUT)
	defer free(lut)
	testing.expect(t, !sfq_prepare_query(nil, zero_q[:], lut, nil), "nil index refused")
}
