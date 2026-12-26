package main

import "core:fmt"
import "core:os"
import "core:strings"
import mg "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/morphogeometria-a001"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	if os.write_entire_file(path, transmute([]u8)content) != nil {
		fmt.eprintfln("WRITE_ERR %s", path); os.exit(1)
	}
}

main :: proc() {
	os.make_directory(OUT_DIR)
	SEEDS :: 64

	// 1. Geometries & 10-class Fano symmetry verification
	fano := mg.MG_FANO_7; pyr := mg.MG_PYRAMID_3; ring := mg.MG_RING_7; star := mg.MG_STAR_7; disj := mg.MG_DISJOINT_7; st11 := mg.MG_STEINER_11
	fc, ft, fbc, fbt, fmm := mg.mg_count_pair_coverage(7, fano[:])
	pc, pt, _, _, _ := mg.mg_count_pair_coverage(7, pyr[:])
	rc, rt, _, _, _ := mg.mg_count_pair_coverage(7, ring[:])
	sc, st, _, _, _ := mg.mg_count_pair_coverage(7, star[:])
	dc, dt, _, _, _ := mg.mg_count_pair_coverage(7, disj[:])
	stc, stt, _, _, _ := mg.mg_count_pair_coverage(8, st11[:])
	p3, l3, ppl3, c3, t3, ok3 := mg.mg_verify_pg23()
	p4, l4, ppl4, c4, t4, ok4 := mg.mg_verify_pg24()
	cls, n_cls, tot_a, autos := mg.mg_fano_10_classes()

	gb := strings.builder_make(); defer strings.builder_destroy(&gb)
	fmt.sbprintf(&gb,
		"{{\n  \"schema\": \"MORPHOGEOMETRIA-A001-GEOMETRY-V01\",\n  \"FANO_7\": {{\"bit_cov\": %d, \"bit_tot\": %d, \"byte_cov\": %d, \"byte_tot\": %d, \"max_mult\": %d}},\n  \"PYRAMID_3\": {{\"bit_cov\": %d, \"bit_tot\": %d}},\n  \"RING_7\": {{\"bit_cov\": %d, \"bit_tot\": %d}},\n  \"STAR_7\": {{\"bit_cov\": %d, \"bit_tot\": %d}},\n  \"DISJOINT_7\": {{\"bit_cov\": %d, \"bit_tot\": %d}},\n  \"STEINER_11\": {{\"bit_cov\": %d, \"bit_tot\": %d}},\n  \"PG_2_3\": {{\"pts\": %d, \"lines\": %d, \"ppl\": %d, \"pairs_cov\": %d, \"pairs_tot\": %d, \"exact\": %v}},\n  \"PG_2_4\": {{\"pts\": %d, \"lines\": %d, \"ppl\": %d, \"pairs_cov\": %d, \"pairs_tot\": %d, \"exact\": %v}},\n  \"fano_sym\": {{\"n_classes\": %d, \"total_assignments\": %d, \"n_autos\": %d, \"orbits\": [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]}}\n}}\n",
		fc, ft, fbc, fbt, fmm, pc, pt, rc, rt, sc, st, dc, dt, stc, stt,
		p3, l3, ppl3, c3, t3, ok3, p4, l4, ppl4, c4, t4, ok4,
		n_cls, tot_a, autos,
		cls[0].orbit_size, cls[1].orbit_size, cls[2].orbit_size, cls[3].orbit_size, cls[4].orbit_size,
		cls[5].orbit_size, cls[6].orbit_size, cls[7].orbit_size, cls[8].orbit_size, cls[9].orbit_size)
	write_file_str(OUT_DIR + "/GEOMETRY-VERIFICATION.json", strings.to_string(gb))

	// 2. 64-seed Baseline Reproduction across G00..G04 (deg-4 AND-of-XORs)
	sum_fano, sum_pyr, sum_ring, sum_star, sum_disj: int
	ex_fano, ex_pyr, ex_ring, ex_star: int
	for s in 0 ..< SEEDS {
		seed := u64(0xB000_0000 + s * 97)
		rf := mg.mg_run_gw_lattice56(fano[:], 2, 1, {0, 9, 17, 25}, seed)
		rp := mg.mg_run_gw_lattice56(pyr[:],  2, 1, {0, 9, 17, 25}, seed)
		rr := mg.mg_run_gw_lattice56(ring[:], 2, 1, {0, 9, 17, 25}, seed)
		rs := mg.mg_run_gw_lattice56(star[:], 2, 1, {0, 9, 17, 25}, seed)
		rd := mg.mg_run_gw_lattice56(disj[:], 2, 1, {0, 9, 17, 25}, seed)
		sum_fano += rf.acc_pm; if rf.exact { ex_fano += 1 }
		sum_pyr  += rp.acc_pm; if rp.exact { ex_pyr += 1 }
		sum_ring += rr.acc_pm; if rr.exact { ex_ring += 1 }
		sum_star += rs.acc_pm; if rs.exact { ex_star += 1 }
		sum_disj += rd.acc_pm
	}

	bb := strings.builder_make(); defer strings.builder_destroy(&bb)
	fmt.sbprintf(&bb,
		"{{\n  \"schema\": \"MORPHOGEOMETRIA-A001-BASELINE-V01\",\n  \"seeds\": %d,\n  \"FANO_7_2W\": {{\"mean_pm\": %d, \"exact\": %d}},\n  \"PYRAMID_3\": {{\"mean_pm\": %d, \"exact\": %d}},\n  \"RING_7\": {{\"mean_pm\": %d, \"exact\": %d}},\n  \"STAR_7\": {{\"mean_pm\": %d, \"exact\": %d}},\n  \"DISJOINT_7\": {{\"mean_pm\": %d, \"exact\": 0}}\n}}\n",
		SEEDS, sum_fano / SEEDS, ex_fano, sum_pyr / SEEDS, ex_pyr, sum_ring / SEEDS, ex_ring, sum_star / SEEDS, ex_star, sum_disj / SEEDS)
	write_file_str(OUT_DIR + "/BASELINE-REPRODUCTION.json", strings.to_string(bb))

	// 3. Five Primary Reaction Families (R01..R05) — 64 paired seeds!
	r1_ok, r1_pm_sum, r2_ok, r2_st_sum, r3_det, r3_gw_sum, r3_q_sum, r5_hit, r5_tot_hit: int
	r4 := mg.mg_run_r04_gw_cap()
	for s in 0 ..< SEEDS {
		seed := u64(0xC000_0000 + s * 131)
		r1 := mg.mg_run_r01_gw_pw({0, 9, 17, 25}, seed)
		if r1.pw_exact { r1_ok += 1 }; r1_pm_sum += r1.pw_acc_pm
		r2 := mg.mg_run_r02_gw_cs(1 + (s % 8), seed)
		if r2.lag_exact { r2_ok += 1 }; r2_st_sum += r2.stateless_acc_pm
		r3 := mg.mg_run_r03_gw_jester(seed)
		if r3.jester_detected { r3_det += 1 }; r3_gw_sum += r3.passive_gw_pm; r3_q_sum += int(r3.queries_billed)
		r5 := mg.mg_run_r05_gw_holo(seed)
		if r5.destroyed_leaf_hit { r5_hit += 1 }; r5_tot_hit += r5.exact_leaf_hits
	}

	pb := strings.builder_make(); defer strings.builder_destroy(&pb)
	fmt.sbprintf(&pb,
		"reaction,seeds,primary_metric,exact_or_hits,control_pm,queries_or_drifts,status\nR01_GW_x_PW,%d,%d,%d,%d,0,completed\nR02_GW_x_CS,%d,%d,%d,%d,0,completed\nR03_GW_x_JESTER,%d,%d,%d,%d,%d,completed\nR04_GW_x_CAP,3,%d,%d,0,%d,completed\nR05_GW_x_HOLO,%d,%d,%d,0,0,completed\n",
		SEEDS, r1_pm_sum / SEEDS, r1_ok, sum_fano / SEEDS,
		SEEDS, 1000 * r2_ok / SEEDS, r2_ok, r2_st_sum / SEEDS,
		SEEDS, 1000 * r3_det / SEEDS, r3_det, r3_gw_sum / SEEDS, r3_q_sum,
		int(r4.total_mdl_saved), r4.leaves_crystallized, r4.total_drifts,
		SEEDS, (r5_tot_hit * 1000) / (SEEDS * 7), r5_hit)
	write_file_str(OUT_DIR + "/PRIMARY-REACTIONS.csv", strings.to_string(pb))

	// 4. Complete 8-Way AXON/DENDRITE/TUBULINA Factorial (A000..A111)
	irows, i_ad, i_at, i_dt := mg.mg_run_8way_factorial(0x2026_1224)
	ib := strings.builder_make(); defer strings.builder_destroy(&ib)
	fmt.sbprintf(&ib, "id,axon,dendrite,tubulina,events_ok,dend_merges,tub_steps,useful_score_pm,ledger_balanced,work_ops\n")
	for r in irows {
		fmt.sbprintf(&ib, "%s,%v,%v,%v,%d,%d,%d,%d,%v,%d\n",
			r.id, r.use_axon, r.use_dendrite, r.use_tubulina,
			r.events_ok, r.dend_merges, r.tub_steps, r.useful_score_pm, r.ledger_balanced, r.work_ops)
	}
	fmt.sbprintf(&ib, "# interactions: I_AD=%d I_AT=%d I_DT=%d\n", i_ad, i_at, i_dt)
	write_file_str(OUT_DIR + "/INFRASTRUCTURE-FACTORIAL.csv", strings.to_string(ib))

	// 5. Cold-H CBWA_ABI_V2_5 Verification
	snap := mg.Mg_Snapshot{
		tick = 128, fano_ok = 1, r01_exact = 1, r02_lag = 5, r03_det = 1, r04_drifts = r4.total_drifts, r05_corr = 400,
		ledger = mg.Mg_Resource_Ledger{initial = 1000, injected = 200, available = 700, consumed = 400, retired = 100},
		seed = 0x2026_1224,
	}
	ch := mg.mg_run_coldh_check(&snap)
	fhb, ehb: [64]u8
	hb := strings.builder_make(); defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"MORPHOGEOMETRIA-A001-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"reject_malformed\": %v,\n  \"reject_ledger\": %v,\n  \"restore_exact\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, hex32(ch.frontier_digest, &fhb), hex32(ch.envelope_digest, &ehb),
		ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken,
		ch.reject_malformed, ch.reject_ledger, ch.restore_exact, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(hb))

	if !ch.verified || !ok3 || !ok4 || r4.total_drifts != 0 { os.exit(1) }
	fmt.printfln("MORPHOGEOMETRIA_A001_OK fano=%d(%d/64) r1=%d/64 r2=%d/64 r3=%d/64 r4_drifts=%d r5=%d/64 coldh=%v",
		sum_fano / SEEDS, ex_fano, r1_ok, r2_ok, r3_det, r4.total_drifts, r5_hit, ch.verified)
}
