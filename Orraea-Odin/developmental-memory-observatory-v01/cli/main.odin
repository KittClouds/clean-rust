package main

// ============================================================================
// DMO-00A · Developmental Memory Observatory CLI Runner
// Executes all 10 exact crucibles (M0..M9) + Bounded Counterexample Discovery.
// Zero floats in computation (timing in host reporting only), zero `do`.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import dmo "../src"

main :: proc() {
	out_dir := "C:/orraea-odin-target/developmental-memory-observatory-v01/run1"
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
	}
	t0 := time.now()
	fmt.printf("==========================================================================\n")
	fmt.printf("DMO-00A · THE DEVELOPMENTAL MEMORY OBSERVATORY (Exact Integer Reference)\n")
	fmt.printf("==========================================================================\n")

	led := dmo.Ledger{root = dmo.DMO_CHAIN_SEED}
	recs: [12]dmo.Dmo_Receipt_64
	nr := 0

	// M0 · Census
	m0 := dmo.run_m0_census(); defer delete(m0)
	neg_ok := false
	for r in m0 {
		if r.family == "neg_ctrl_unreachable" && r.n_physical == 11 && r.n_reachable == 9 && r.n_obs == 2 { neg_ok = true }
	}
	fmt.printf("[M0 · CENSUS] rows=%d | neg_ctrl_unreachable_ok=%v (11 phys -> 9 reach, 2 obs)\n", len(m0), neg_ok)
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(len(m0)), aux_u64 = 1 if neg_ok else 0, crucible = 0, status = 0 if neg_ok else 1}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M1 · Quotients
	m1 := dmo.run_m1_quotients()
	fmt.printf("[M1 · QUOTIENT 16b] phys=%d | agg=%d coord=%d rel=%d agg+coord=%d full=%d | refine_mono=%v\n",
		m1.n_16bit_physical, m1.q_agg_popcount_cls, m1.q_coord_nibble_cls, m1.q_rel_xor_end_cls, m1.q_agg_plus_coord_cls, m1.q_full_cls, m1.refine_mono_ok)
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(m1.q_agg_popcount_cls), aux_u64 = u64(m1.q_agg_plus_coord_cls), crucible = 1, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M2 · Developmental Information Spectra
	m2 := dmo.run_m2_spectra(); defer { for &r in m2 { delete(r.counts_k) }; delete(m2) }
	fmt.printf("[M2 · SPECTRUM] families=%d\n", len(m2))
	for &r in m2 {
		fmt.printf("  %-22s | reach=%3d k0=%3d dyn=%3d | counts=%v | wit=(s%d,s%d,k=%d,len=%d,o=%d/%d)\n",
			r.name, r.n_reach, r.n_k0, r.n_dyn, r.counts_k[:], r.wit_s1, r.wit_s2, r.wit_k, r.wit_len, r.wit_o1, r.wit_o2)
	}
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(len(m2)), aux_u64 = u64(m2[2].counts_k[1]), crucible = 2, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M3 · Information Accounting (COPY, MOVE, ERASE, SCRAMBLE)
	m3 := dmo.run_m3_accounting()
	fmt.printf("[M3 · ACCOUNTING] mechanisms=6 | COPY_chg=%d MOVE_chg=%d (physical vs info separated!)\n",
		m3[0].m_changed_cnt, m3[1].m_changed_cnt)
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(m3[0].m_changed_cnt), aux_u64 = u64(m3[1].m_changed_cnt), crucible = 3, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M4 · Accessibility Topology
	m4 := dmo.run_m4_topology()
	fmt.printf("[M4 · TOPOLOGY]\n")
	for r in m4 {
		fmt.printf("  %-16s | max_cls=%d min_p=%d | pairs=%v triple=%v | AB=%v BA=%v | sub_mask=0b%03b\n",
			r.name, r.max_classes_single, r.min_probes_for_max, r.pair_all_ok, r.triple_ok, r.ab_ok, r.ba_ok, r.recov_subset_mask)
	}
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(m4[3].recov_subset_mask), aux_u64 = u64(m4[2].max_classes_single), crucible = 4, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M5 · Permutation Transplant (zero decode!)
	m5 := dmo.run_m5_transplant()
	fmt.printf("[M5 · TRANSPLANT (order 8, 8!=40320)]\n")
	for r in m5 {
		fmt.printf("  %-14s | acc=%2d/%2d | calls=%2d | recon_len=%d proc_b=%d\n",
			r.name, r.correct, r.total, r.sub_calls, r.reconstructed_len, r.proc_state_bytes)
	}
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(m5[2].correct), aux_u64 = u64(m5[6].correct), crucible = 5, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M6 · Exact GL(n, F_2) Alignment & Centralizer Equivalence Class
	m6 := dmo.run_m6_alignment()
	fmt.printf("[M6 · ALIGNMENT] GL3=%d GL4=%d | n3: dir=%d/8 known=%d/8 blind=%d/8 mismatch=%d/8 | equiv_class_sz=%d exact_g=%v evals=%d | n4: dir=%d/16 align=%d/16\n",
		m6.gl3_count, m6.gl4_count, m6.direct_acc, m6.known_align_acc, m6.blind_align_acc, m6.blind_mismatch_acc,
		m6.align_equiv_class_sz, m6.blind_found_exact_g, m6.blind_evals, m6.n4_direct_acc, m6.n4_align_acc)
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(m6.gl3_count), aux_u64 = u64(m6.align_equiv_class_sz), crucible = 6, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M7 · Amputation & Analytic Scaling
	m7 := dmo.run_m7_amputation(); defer delete(m7)
	m7s := dmo.run_m7_redundant_subset()
	fmt.printf("[M7 · AMPUTATION] scaling_rows=%d | subset: del_r1=(%d,%d) del_r2=(%d,%d) del_both=(%d,%d)\n",
		len(m7), m7s.v_del_r1_0, m7s.v_del_r1_u, m7s.v_del_r2_0, m7s.v_del_r2_u, m7s.v_del_both_0, m7s.v_del_both_u)
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(len(m7)), aux_u64 = u64(m7s.v_del_both_u), crucible = 7, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M8 · Plasticity Recovery Reachability
	m8 := dmo.run_m8_recovery()
	fmt.printf("[M8 · RECOVERY]\n")
	for r in m8 {
		fmt.printf("  %-16s | R_state=%v(d=%d) R_func=%v(d=%d) R_dev=%v(d=%d) ord_only=%v\n",
			r.name, r.reach_state, r.dist_state, r.reach_func, r.dist_func, r.reach_dev, r.dist_dev, r.ord_only_dev)
	}
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = 1 if m8[2].reach_dev && !m8[2].reach_state else 0, aux_u64 = 1 if !m8[3].reach_dev else 0, crucible = 8, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// M9 · Beneficial Forgetting (D0..D6, exact p0 = 500,000 ppm)
	m9 := dmo.run_m9_beneficial_forgetting()
	fmt.printf("[M9 · BENEFICIAL FORGETTING (mean cumulative |p_t - p*_t|, lower better; all p0=0.5)]\n")
	for r in m9 {
		fmt.printf("  %-17s | STAT=%5d ABR=%5d GRAD=%5d REC=%5d HELD=%5d | fid_dev=%5d\n",
			r.name, r.err_by_env[0], r.err_by_env[1], r.err_by_env[2], r.err_by_env[3], r.err_by_env[4], r.fid_dev)
	}
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(m9[5].err_by_env[4]), aux_u64 = u64(m9[0].err_by_env[4]), crucible = 9, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	// Discovery Engine
	disc := dmo.run_witness_discovery(512)
	fmt.printf("[DISCOVERY ENGINE]\n")
	for d in disc {
		fmt.printf("  %-22s | found=%v tested=%d wit_k=%d dyn=%d seed=%016x\n",
			d.target, d.found, d.search_count, d.wit_k, d.n_dyn, d.seed_id)
	}
	recs[nr] = dmo.Dmo_Receipt_64{result_u64 = u64(disc[1].wit_k), aux_u64 = 1 if disc[2].found else 0, crucible = 10, status = 0}
	dmo.seal_receipt(&led, &recs[nr]); nr += 1

	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))
	fmt.printf("\n[DONE] elapsed=%d ms | ROOT=%016x\n", elapsed_ms, led.root)

	// Export exact JSON receipt
	sb: strings.Builder
	strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"developmental-memory-observatory-v01\",\n  \"instrument\": \"DMO-00A\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"elapsed_ms\": %d,\n  \"final_chain_root\": \"%016x\",\n", elapsed_ms, led.root)

	// M0
	strings.write_string(&sb, "  \"m0_census\": [\n")
	for r, i in m0 {
		fmt.sbprintf(&sb, "    {{\"family\":\"%s\",\"phys\":%d,\"reach\":%d,\"obs\":%d,\"dyn\":%d,\"bounded\":%v}}%s\n",
			r.family, r.n_physical, r.n_reachable, r.n_obs, r.n_dyn, r.bounded, "," if i < len(m0) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	// M1
	fmt.sbprintf(&sb, "  \"m1_quotients\": {{\"phys\":%d,\"agg\":%d,\"coord\":%d,\"rel\":%d,\"agg_coord\":%d,\"full\":%d,\"refine_mono\":%v}},\n",
		m1.n_16bit_physical, m1.q_agg_popcount_cls, m1.q_coord_nibble_cls, m1.q_rel_xor_end_cls, m1.q_agg_plus_coord_cls, m1.q_full_cls, m1.refine_mono_ok)
	// M2
	strings.write_string(&sb, "  \"m2_spectra\": [\n")
	for &r, i in m2 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"reach\":%d,\"k0\":%d,\"dyn\":%d,\"counts\":[", r.name, r.n_reach, r.n_k0, r.n_dyn)
		for v, j in r.counts_k { fmt.sbprintf(&sb, "%d%s", v, "," if j < len(r.counts_k) - 1 else "") }
		fmt.sbprintf(&sb, "],\"has_wit\":%v,\"wit_k\":%d,\"wit_len\":%d,\"wit_s1\":%d,\"wit_s2\":%d,\"wit_o1\":%d,\"wit_o2\":%d}}%s\n",
			r.has_wit, r.wit_k, r.wit_len, r.wit_s1, r.wit_s2, r.wit_o1, r.wit_o2, "," if i < len(m2) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	// M3 (sparse nonzero joint counts!)
	strings.write_string(&sb, "  \"m3_accounting\": [\n")
	for r, i in m3 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"total\":%d,\"m_changed\":%d,\"entries\":[", r.name, r.total_trials, r.m_changed_cnt)
		first := true
		for idx in 0 ..< 128 {
			c := r.joint_counts[idx]
			if c == 0 { continue }
			x := idx >> 5
			y := (idx >> 3) & 3
			mp := idx & 7
			if !first { strings.write_string(&sb, ",") }
			first = false
			fmt.sbprintf(&sb, "[%d,%d,%d,%d]", x, y, mp, c)
		}
		fmt.sbprintf(&sb, "]}}%s\n", "," if i < len(m3) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	// M4
	strings.write_string(&sb, "  \"m4_topology\": [\n")
	for r, i in m4 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"max_cls\":%d,\"min_probes\":%d,\"pair_all_ok\":%v,\"triple_ok\":%v,\"ab_ok\":%v,\"ba_ok\":%v,\"sub_mask\":%d,\"policies\":%d}}%s\n",
			r.name, r.max_classes_single, r.min_probes_for_max, r.pair_all_ok, r.triple_ok, r.ab_ok, r.ba_ok, r.recov_subset_mask, r.n_policies_tested, "," if i < len(m4) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	// M5
	strings.write_string(&sb, "  \"m5_transplant\": [\n")
	for r, i in m5 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"correct\":%d,\"total\":%d,\"calls\":%d,\"recon_len\":%d,\"proc_bytes\":%d}}%s\n",
			r.name, r.correct, r.total, r.sub_calls, r.reconstructed_len, r.proc_state_bytes, "," if i < len(m5) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	// M6
	fmt.sbprintf(&sb, "  \"m6_alignment\": {{\"gl3\":%d,\"gl4\":%d,\"n3_dir\":%d,\"n3_known\":%d,\"n3_blind\":%d,\"n3_mismatch\":%d,\"equiv_sz\":%d,\"exact_g\":%v,\"evals\":%d,\"n4_dir\":%d,\"n4_align\":%d}},\n",
		m6.gl3_count, m6.gl4_count, m6.direct_acc, m6.known_align_acc, m6.blind_align_acc, m6.blind_mismatch_acc,
		m6.align_equiv_class_sz, m6.blind_found_exact_g, m6.blind_evals, m6.n4_direct_acc, m6.n4_align_acc)
	// M7
	strings.write_string(&sb, "  \"m7_scaling\": [\n")
	for r, i in m7 {
		fmt.sbprintf(&sb, "    {{\"a\":%d,\"b\":%d,\"ratio\":%d,\"t_star\":%d,\"d_max_ppm\":%d,\"d0\":%d}}%s\n",
			r.a, r.b, r.ratio, r.t_star_obs, r.d_max_ppm, r.d_init_diff, "," if i < len(m7) - 1 else "")
	}
	fmt.sbprintf(&sb, "  ],\n  \"m7_subset\": {{\"none_u\":%d,\"r1_0\":%d,\"r1_u\":%d,\"r2_0\":%d,\"r2_u\":%d,\"both_0\":%d,\"both_u\":%d}},\n",
		m7s.v_none_u, m7s.v_del_r1_0, m7s.v_del_r1_u, m7s.v_del_r2_0, m7s.v_del_r2_u, m7s.v_del_both_0, m7s.v_del_both_u)
	// M8
	strings.write_string(&sb, "  \"m8_recovery\": [\n")
	for r, i in m8 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"r_state\":%v,\"d_state\":%d,\"r_func\":%v,\"d_func\":%d,\"r_dev\":%v,\"d_dev\":%d,\"ord_only\":%v}}%s\n",
			r.name, r.reach_state, r.dist_state, r.reach_func, r.dist_func, r.reach_dev, r.dist_dev, r.ord_only_dev, "," if i < len(m8) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	// M9
	strings.write_string(&sb, "  \"m9_forgetting\": [\n")
	for r, i in m9 {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"init_p\":%d,\"stat\":%d,\"abr\":%d,\"grad\":%d,\"rec\":%d,\"held\":%d,\"fid_dev\":%d}}%s\n",
			r.name, r.init_p_ppm, r.err_by_env[0], r.err_by_env[1], r.err_by_env[2], r.err_by_env[3], r.err_by_env[4], r.fid_dev, "," if i < len(m9) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")
	// Discovery
	strings.write_string(&sb, "  \"discovery\": [\n")
	for d, i in disc {
		fmt.sbprintf(&sb, "    {{\"target\":\"%s\",\"found\":%v,\"tested\":%d,\"wit_k\":%d,\"dyn\":%d,\"seed\":\"%016x\"}}%s\n",
			d.target, d.found, d.search_count, d.wit_k, d.n_dyn, d.seed_id, "," if i < len(disc) - 1 else "")
	}
	strings.write_string(&sb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/dmo_a001_results.json", out_dir), transmute([]u8)strings.to_string(sb))
}
