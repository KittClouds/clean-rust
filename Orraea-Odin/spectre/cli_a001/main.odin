package main

// ============================================================================
// SPECTRE · a001 CLI Runner (Tag: Tempest)
// Emits deterministic CSVs & GATE-RECEIPT.json (zero timing fields inside!),
// writes measured ns/op & ns/solve to separate SP-A001-TIMING-SIDECAR.json,
// and executes child-process Cold-H H0/H1/H32 write/verify/tamper checks.
// Zero `do`; zero floats in organism computation.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sp "../src"

write_lf :: proc(path: string, content: string) {
	if os.write_entire_file(path, transmute([]u8)content) != nil {
		fmt.eprintfln("WRITE_FAIL %s", path)
		os.exit(2)
	}
}

run_cold_child :: proc(mode: string, dir: string, horizon: u32, tamper: bool) {
	mother := sp.sp_make_mother(0x5350_4130_3031_5445)
	st := sp.sp_init_basis(3, 0)
	for q in 0 ..< u8(3) { _ = sp.sp_apply_h(&st, q) }
	if horizon >= 1 { _ = sp.sp_apply_cccz(&st, 7); _ = sp.sp_apply_grover_diffusion(&st) }
	if horizon >= 32 { _ = sp.sp_apply_cccz(&st, 7); _ = sp.sp_apply_grover_diffusion(&st) }
	num, den := sp.sp_prob_exact(&st, 7)
	rec := sp.Spectre_Receipt_64{
		magic_ver      = sp.SP_MAGIC,
		chamber_id     = sp.SP_CH_GROVER_CCZ,
		n_qubits       = 3,
		belnap         = sp.SP_BELNAP_TRUE,
		manifold_size  = 240,
		prob_num       = u32(num),
		prob_den       = u32(den),
		norm_viols     = u32(st.norm_viols),
		oracle_queries = 0 if horizon == 0 else (1 if horizon < 32 else 2),
		custody_digest = sp.sp_state_digest(&st),
	}
	ops4 := [4]sp.Spectre_Op_16{
		{op_id = 15, gate_len = 2, n_qubits = 3, roi_q12 = 489, flags = 0x000F},
		{op_id = 16, gate_len = 3, n_qubits = 3, roi_q12 = 272, flags = 0x000F},
		{},
		{},
	}
	if mode == "write" {
		r := sp.sp_cold_write(dir, &mother, &st, &rec, &ops4, horizon)
		fmt.printfln("SP_COLD_WRITE ok=%v abi=0x%08x horizon=%d records=%d inc=%d digest=%s",
			r.ok, r.envelope_abi, r.horizon, r.record_count, r.incarnation_written, string(r.digest_hex[:]))
		if !r.ok { os.exit(3) }
		return
	}
	if tamper { mother.lineage_salt ~= 0x55 }
	r := sp.sp_cold_verify(dir, &mother, &st, &rec, &ops4, horizon)
	fmt.printfln("SP_COLD_VERIFY ok=%v abi=0x%08x horizon=%d records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d state_ok=%v mother_ok=%v rec_ok=%v ops_ok=%v digest=%s",
		r.ok, r.envelope_abi, r.horizon, r.record_count, r.incarnation_written, r.incarnation_reopened,
		r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles,
		r.state_ok, r.mother_ok, r.receipt_ok, r.ops_ok, string(r.digest_hex[:]))
	if !tamper && !r.ok { os.exit(4) }
	if tamper && r.ok { os.exit(5) }
}

main :: proc() {
	if len(os.args) >= 4 && (os.args[1] == "--cold-write" || os.args[1] == "--cold-verify" || os.args[1] == "--cold-tamper") {
		hz, ok_h := strconv.parse_int(os.args[3])
		if !ok_h { os.exit(2) }
		run_cold_child("write" if os.args[1] == "--cold-write" else "verify", os.args[2], u32(hz), os.args[1] == "--cold-tamper")
		return
	}

	out_dir := "C:\\orraea-odin-target\\spectre\\a001"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	core := new(sp.Spectre_Core); defer free(core)

	// ---- SP-G1: Real-Clifford 1,000-gate exact bound on n=4 ----
	cs := sp.sp_init_basis(4, 0)
	rng := sp.sp_trng_seed(20261222)
	cliff_max_p2 := u8(0)
	cliff_max_abs := i16(0)
	for _ in 0 ..< 1000 {
		k := sp.sp_trng_range(&rng, 4)
		q1 := u8(sp.sp_trng_range(&rng, 4))
		q2 := u8((int(q1) + 1 + sp.sp_trng_range(&rng, 3)) & 3)
		switch k {
		case 0: _ = sp.sp_apply_h(&cs, q1)
		case 1: _ = sp.sp_apply_x(&cs, q1)
		case 2: _ = sp.sp_apply_z(&cs, q1)
		case 3: _ = sp.sp_apply_cx(&cs, q1, q2)
		}
		if cs.p2_norm > cliff_max_p2 { cliff_max_p2 = cs.p2_norm }
		for i in 0 ..< 16 {
			a := cs.amp[i] if cs.amp[i] >= 0 else -cs.amp[i]
			if a > cliff_max_abs { cliff_max_abs = a }
		}
	}

	// ---- SP-G2 & SP-G5: Exact Grover, Bell Readout & Classical Matched-Budget Baselines ----
	base_res := sp.sp_run_matched_baselines()

	// ---- SP-G3: Autonomous PRISM-Gated Macro Forge (n=2 & n=3, Dual + c_gate=1/20) ----
	f2_base, f2_r1, _ := sp.sp_run_forge_n2(core)
	f3_base, f3_rds := sp.sp_run_forge_n3(core)
	s0_r1, s0_r2, s0_max1, s0_max2 := sp.sp_run_forge_n3_src0_check(core)

	fsb := strings.builder_make(); defer strings.builder_destroy(&fsb)
	fmt.sbprintln(&fsb, "n_qubits,round,manifold_size,gate_len,admitted,all_before,all_after,src0_before,src0_after,all_max_d,src0_max_d,delta_all,roi_q12,n_candidates,n_no_gain")
	fmt.sbprintfln(&fsb, "2,1,%d,%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
		f2_base.manifold_size, f2_r1.best_gate_len, f2_r1.admitted,
		f2_r1.all_pairs_before, f2_r1.all_pairs_after,
		f2_r1.src0_before, f2_r1.src0_after,
		f2_r1.all_max_d, f2_r1.src0_max_d,
		f2_r1.delta_all, f2_r1.roi_q12, f2_r1.n_candidates, f2_r1.n_traps_slower)
	for i in 0 ..< 3 {
		r := f3_rds[i]
		fmt.sbprintfln(&fsb, "3,%d,%d,%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
			r.round, f3_base.manifold_size, r.best_gate_len, r.admitted,
			r.all_pairs_before, r.all_pairs_after,
			r.src0_before, r.src0_after,
			r.all_max_d, r.src0_max_d,
			r.delta_all, r.roi_q12, r.n_candidates, r.n_traps_slower)
	}
	write_lf(fmt.tprintf("%s\\SP-A001-FORGE.csv", out_dir), strings.to_string(fsb))

	// ---- SP-G4: Prime-Stride Sigma Z-Dephasing (gamma_q8 in {0, 16, 32, 64, 128}) + Banned Controls ----
	GAMMAS := [5]u8{0, 16, 32, 64, 128}
	dsb := strings.builder_make(); defer strings.builder_destroy(&dsb)
	fmt.sbprintln(&dsb, "stride_mode,gamma_q8,n_traj,norm_viols,it1_num,it1_den,it2_num,it2_den,it3_num,it3_den,it4_num,it4_den")
	deph_viols: u32 = 0
	it3_prime_num: [5]u64
	for gi in 0 ..< 5 {
		row := sp.sp_run_dephase_n4(GAMMAS[gi], false)
		deph_viols += row.norm_viols
		it3_prime_num[gi] = row.it_prob_num[2]
		fmt.sbprintfln(&dsb, "prime,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
			row.gamma_q8, row.n_traj, row.norm_viols,
			row.it_prob_num[0], row.it_prob_den[0],
			row.it_prob_num[1], row.it_prob_den[1],
			row.it_prob_num[2], row.it_prob_den[2],
			row.it_prob_num[3], row.it_prob_den[3])
	}
	// Power-of-2 stride aliasing negative control (gamma=64 vs gamma=128)
	bad64 := sp.sp_run_dephase_n4(64, true)
	bad128 := sp.sp_run_dephase_n4(128, true)
	fmt.sbprintfln(&dsb, "pow2_alias,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
		bad64.gamma_q8, bad64.n_traj, bad64.norm_viols,
		bad64.it_prob_num[0], bad64.it_prob_den[0], bad64.it_prob_num[1], bad64.it_prob_den[1],
		bad64.it_prob_num[2], bad64.it_prob_den[2], bad64.it_prob_num[3], bad64.it_prob_den[3])
	fmt.sbprintfln(&dsb, "pow2_alias,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
		bad128.gamma_q8, bad128.n_traj, bad128.norm_viols,
		bad128.it_prob_num[0], bad128.it_prob_den[0], bad128.it_prob_num[1], bad128.it_prob_den[1],
		bad128.it_prob_num[2], bad128.it_prob_den[2], bad128.it_prob_num[3], bad128.it_prob_den[3])
	write_lf(fmt.tprintf("%s\\SP-A001-DEPHASE.csv", out_dir), strings.to_string(dsb))

	neg_shift_norm, neg_shift_exp, neg_shift_fake, neg_shift_ok := sp.sp_negctrl_naive_shift()
	neg_stoch_exp, neg_stoch_got, neg_stoch_bp := sp.sp_negctrl_stochastic_round_blowup()

	// Hard coherence horizon collapse test (p2_cap = 12 on n=4 Grover -> collapses cleanly on it3, 0 norm viols!)
	hz_s := sp.sp_init_basis(4, 0, 12)
	for q in 0 ..< u8(4) { _ = sp.sp_apply_h(&hz_s, q) }
	for _ in 0 ..< 4 { _ = sp.sp_apply_cccz(&hz_s, 15); _ = sp.sp_apply_grover_diffusion(&hz_s) }
	hz_collapsed := (hz_s.flags & sp.SP_SF_HORIZON_COLLAPSED) != 0
	hz_norm_ok := sp.sp_check_norm(&hz_s)

	// ---- SP-G5: Baselines CSV (deterministic, no wall clock!) ----
	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintln(&bsb, "task,system,queries,num,den")
	fmt.sbprintfln(&bsb, "bell_4state,spectre_vbell,1,%d,4", base_res.bell_spectre_ok)
	fmt.sbprintfln(&bsb, "bell_4state,classical_z_only,1,%d,4", base_res.bell_z_only_hits)
	fmt.sbprintfln(&bsb, "grover_n3_it1,spectre,1,%d,%d", base_res.grover3_it_num[0], base_res.grover3_it_den[0])
	fmt.sbprintfln(&bsb, "grover_n3_it2,spectre,2,%d,%d", base_res.grover3_it_num[1], base_res.grover3_it_den[1])
	fmt.sbprintfln(&bsb, "grover_n3_it3,spectre,3,%d,%d", base_res.grover3_it_num[2], base_res.grover3_it_den[2])
	fmt.sbprintfln(&bsb, "grover_n3_it2,classical_strict,2,%d,%d", base_res.classical3_strict_n, base_res.classical3_strict_d)
	fmt.sbprintfln(&bsb, "grover_n3_it2,classical_plus_guess,2,%d,%d", base_res.classical3_guess_n, base_res.classical3_guess_d)
	fmt.sbprintfln(&bsb, "grover_n4_it1,spectre,1,%d,%d", base_res.grover4_it_num[0], base_res.grover4_it_den[0])
	fmt.sbprintfln(&bsb, "grover_n4_it2,spectre,2,%d,%d", base_res.grover4_it_num[1], base_res.grover4_it_den[1])
	fmt.sbprintfln(&bsb, "grover_n4_it3,spectre,3,%d,%d", base_res.grover4_it_num[2], base_res.grover4_it_den[2])
	fmt.sbprintfln(&bsb, "grover_n4_it4,spectre,4,%d,%d", base_res.grover4_it_num[3], base_res.grover4_it_den[3])
	fmt.sbprintfln(&bsb, "grover_n4_it3,classical_strict,3,%d,%d", base_res.classical4_strict_n, base_res.classical4_strict_d)
	fmt.sbprintfln(&bsb, "grover_n4_it3,classical_plus_guess,3,%d,%d", base_res.classical4_guess_n, base_res.classical4_guess_d)
	write_lf(fmt.tprintf("%s\\SP-A001-BASELINES.csv", out_dir), strings.to_string(bsb))

	// ---- Separate Honest CPU Timing Sidecar (cheap 0-iter oracle vs expensive 1000-iter oracle!) ----
	sink: u64 = 0
	t0 := time.now()
	for _ in 0 ..< 1000 {
		gs := sp.sp_init_basis(4, 0)
		for q in 0 ..< u8(4) { _ = sp.sp_apply_h(&gs, q) }
		for _ in 0 ..< 3 { _ = sp.sp_apply_cccz(&gs, 15); _ = sp.sp_apply_grover_diffusion(&gs) }
		sink += u64(gs.amp[15])
	}
	sp_n4_ns := u64(time.duration_nanoseconds(time.since(t0))) / 1000

	t1 := time.now()
	for _ in 0 ..< 10000 { sink += u64(sp.sp_classical_scan_n(16, 15, 0)) }
	cl_cheap_ns := u64(time.duration_nanoseconds(time.since(t1))) / 10000

	t2 := time.now()
	for _ in 0 ..< 100 { sink += u64(sp.sp_classical_scan_n(16, 15, 1000)) }
	cl_exp_ns := u64(time.duration_nanoseconds(time.since(t2))) / 100

	// 3-query expensive oracle simulation (3 * 1000 vs 16 * 1000!)
	t3 := time.now()
	for _ in 0 ..< 100 {
		gs := sp.sp_init_basis(4, 0)
		for q in 0 ..< u8(4) { _ = sp.sp_apply_h(&gs, q) }
		for _ in 0 ..< 3 {
			h := 15
			for _ in 0 ..< 1000 { h = (h * 0x9e3779b1) ~ (h >> 13) }
			if h != 0x123456789 { _ = sp.sp_apply_cccz(&gs, 15) }
			_ = sp.sp_apply_grover_diffusion(&gs)
		}
		sink += u64(gs.amp[15])
	}
	sp_exp_ns := u64(time.duration_nanoseconds(time.since(t3))) / 100
	if sink == 123456789012345 { fmt.println("never") }

	// ---- Deterministic GATE-RECEIPT.json (zero timing fields!) ----
	gsb := strings.builder_make(); defer strings.builder_destroy(&gsb)
	fmt.sbprintln(&gsb, "{")
	fmt.sbprintln(&gsb, "  \"run\": \"spectre-a001\",")
	fmt.sbprintfln(&gsb, "  \"state_64_bytes\": %d, \"op_16_bytes\": %d, \"receipt_64_bytes\": %d, \"core_bytes\": %d,",
		size_of(sp.Spectre_State_64), size_of(sp.Spectre_Op_16), size_of(sp.Spectre_Receipt_64), size_of(sp.Spectre_Core))
	fmt.sbprintfln(&gsb, "  \"ocellus_slots_allocated\": 0,")
	fmt.sbprintfln(&gsb, "  \"sp_g1_clifford_1000\": {{\"norm_viols\": %d, \"max_p2\": %d, \"max_abs_amp\": %d}},",
		cs.norm_viols, cliff_max_p2, cliff_max_abs)
	fmt.sbprintfln(&gsb, "  \"sp_g2_baselines\": {{\"norm_viols\": %d, \"bell_ok\": %d, \"bell_z_only\": %d, \"g3_it2_num\": %d, \"g3_it2_den\": %d, \"g4_it3_num\": %d, \"g4_it3_den\": %d, \"g4_it4_num\": %d, \"g4_it4_den\": %d}},",
		base_res.norm_viols, base_res.bell_spectre_ok, base_res.bell_z_only_hits,
		base_res.grover3_it_num[1], base_res.grover3_it_den[1],
		base_res.grover4_it_num[2], base_res.grover4_it_den[2],
		base_res.grover4_it_num[3], base_res.grover4_it_den[3])
	fmt.sbprintfln(&gsb, "  \"sp_g3_forge\": {{\"n2_states\": %d, \"n2_base_all\": %d, \"n2_r1_all\": %d, \"n2_r1_max\": %d, \"n2_r1_admit\": %v, \"n3_states\": %d, \"n3_base_all\": %d, \"n3_base_src0\": %d, \"n3_r1_admit\": %v, \"n3_r2_admit\": %v, \"n3_r3_admit\": %v, \"n3_src0_only_r1\": %d, \"n3_src0_only_r2\": %d, \"n3_src0_r1_max\": %d, \"n3_src0_r2_max\": %d}},",
		f2_base.manifold_size, f2_base.all_pairs_tot_d, f2_r1.all_pairs_after, f2_r1.all_max_d, f2_r1.admitted,
		f3_base.manifold_size, f3_base.all_pairs_tot_d, f3_base.src0_tot_d,
		f3_rds[0].admitted, f3_rds[1].admitted, f3_rds[2].admitted,
		s0_r1, s0_r2, s0_max1, s0_max2)
	fmt.sbprintfln(&gsb, "  \"sp_g4_dephase\": {{\"norm_viols\": %d, \"it3_prime_nums\": [%d, %d, %d, %d, %d], \"pow2_alias_64_it3\": %d, \"pow2_alias_128_it3\": %d, \"horizon_collapsed\": %v, \"horizon_norm_ok\": %v}},",
		deph_viols, it3_prime_num[0], it3_prime_num[1], it3_prime_num[2], it3_prime_num[3], it3_prime_num[4],
		bad64.it_prob_num[2], bad128.it_prob_num[2], hz_collapsed, hz_norm_ok)
	fmt.sbprintfln(&gsb, "  \"neg_controls\": {{\"naive_shift_norm\": %d, \"naive_shift_exp\": %d, \"naive_shift_fake_t_num\": %d, \"naive_shift_norm_ok\": %v, \"stoch_exact_norm\": %d, \"stoch_expected_norm\": %d, \"stoch_blowup_bp\": %d}}",
		neg_shift_norm, neg_shift_exp, neg_shift_fake, neg_shift_ok,
		neg_stoch_exp, neg_stoch_got, neg_stoch_bp)
	fmt.sbprintln(&gsb, "}")
	write_lf(fmt.tprintf("%s\\GATE-RECEIPT.json", out_dir), strings.to_string(gsb))

	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintln(&tsb, "{")
	fmt.sbprintfln(&tsb, "  \"n4_spectre_grover_3it_ns\": %d,", sp_n4_ns)
	fmt.sbprintfln(&tsb, "  \"n4_classical_cheap_oracle_ns\": %d,", cl_cheap_ns)
	fmt.sbprintfln(&tsb, "  \"n4_classical_expensive_1000_ns\": %d,", cl_exp_ns)
	fmt.sbprintfln(&tsb, "  \"n4_spectre_expensive_1000_ns\": %d", sp_exp_ns)
	fmt.sbprintln(&tsb, "}")
	write_lf(fmt.tprintf("%s\\SP-A001-TIMING-SIDECAR.json", out_dir), strings.to_string(tsb))

	fmt.printfln("SP_A001_OK core=%dB g1_p2=%d g1_abs=%d g3_admit=%v/%v/%v deph_viols=%d hz=%v",
		size_of(sp.Spectre_Core), cliff_max_p2, cliff_max_abs,
		f3_rds[0].admitted, f3_rds[1].admitted, f3_rds[2].admitted, deph_viols, hz_collapsed)
}
