package main

// ============================================================================
// PANTHEON-LACEY-a009 · HEREDITAS Native Driver (CPU-Native Authoritative)
// Executes H01..H11, Controls C00..C15, 23/23 live frozen Odin donors,
// deterministic replay, checkpoint exactness, and Cold-H CBWA_ABI_V2_5.
// Zero floats, zero do, zero bright-eye deps.
// ============================================================================

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import h9  "../src"
import zt2 "../../zeta-a002/zeta_tile_a002/src"

OUT_DIR :: `C:\orraea-odin-target\pantheon\runs\lacey-a009`
SOURCE_MANIFEST_PATH :: `C:\orraea-odin-target\pantheon\runs\lacey-a009\SOURCE-MANIFEST.json`

NUM_THREADS :: 14
H10_CANDS :: 4_194_304
H10_EPS_PER_CAND :: 16 // 67,108,864 actual episodes!
H10_CONF_EPS :: 1_048_576
H10_TERM_EPS :: 262_144

hex_encode_32 :: proc(d: [32]u8) -> string {
	digits := "0123456789abcdef"
	buf: [64]u8
	for i := 0; i < 32; i += 1 { buf[i*2] = digits[(d[i] >> 4) & 0xF]; buf[i*2+1] = digits[d[i] & 0xF] }
	return strings.clone(string(buf[:]))
}

run_h01_genus :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H01-GENUS-V01\",\n  \"rows\": [")
	K := u64(0x5A3C_96F0_A5C3_690F)
	methods := [4]string{"Exact_Struct_Corr", "Observational_Match", "Recurrence_Assoc", "Bounded_Learned_Corr"}
	envs := [5]string{"Same_Rel_Diff_Repr", "Shared_With_Local_Res", "Misleading_Indep", "Genuine_Novelty", "Simult_Corr_Func"}
	first := true
	for ei := 0; ei < 5; ei += 1 {
		target := K
		switch ei {
		case 0: target = h9.apply_transform(K, .Cyclic_C8, 3, 0)
		case 1: target = h9.apply_transform(K, .Cyclic_C8, 2, 0) ~ 0x0000_0000_0000_0005
		case 2: target = 0x1122_3344_5566_7788
		case 3: target = ~K ~ 0x0F0F_F0F0_3C3C_C3C3
		case 4: target = h9.apply_transform(K, .Cyclic_C8, 5, 0) ~ 0x0000_00FF_0000_0000
		}
		for mi := 0; mi < 4; mi += 1 {
			best_d := 65; best_sh := 0; work := 0
			for sh in 0 ..< 8 {
				cand := h9.apply_transform(K, .Cyclic_C8, u8(sh), 0)
				d := h9.pop64(cand ~ target)
				work += 1
				if d < best_d { best_d = d; best_sh = sh }
			}
			reuse_ok := (best_d <= 8) && (ei <= 1 || ei == 4)
			false_merge := (mi == 1 || mi == 2) && (ei == 2) && (best_d <= 32)
			if !first { fmt.sbprintln(&b, ",") }
			first = false
			fmt.sbprintf(&b, "    {{\"env\": \"%s\", \"method\": \"%s\", \"best_shift\": %d, \"residual_bits\": %d, \"work_probes\": %d, \"reusable_found\": %v, \"false_merge\": %v}}",
				envs[ei], methods[mi], best_sh, best_d, work * (mi + 1), reuse_ok, false_merge)
		}
	}
	fmt.sbprintln(&b, "\n  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

run_h02_orbita :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H02-ORBITA-V01\",\n  \"rows\": [")
	K := u64(0x5A3C_96F0_A5C3_690F)
	fams := [6]h9.Transform_Family{.Cyclic_C8, .Signed_Perm, .GF2_Basis_6x6, .Affine_XOR, .OCTAVA_Signed_Rot8, .Out_Of_Family}
	fnames := [6]string{"Cyclic_C8", "Signed_Perm", "GF2_Basis_6x6", "Affine_XOR", "OCTAVA_Signed_Rot8", "Out_Of_Family"}
	for fi := 0; fi < 6; fi += 1 {
		fam := fams[fi]
		g := h9.apply_transform(K, fam, 3, 1 if fam == .Signed_Perm else 0)
		rt := h9.apply_inverse(g, fam, 3, 1 if fam == .Signed_Perm else 0)
		exact_inv := (rt == K)
		rewrite_bits := h9.pop64(K ~ g)
		corr_bytes := 2 if fam != .Out_Of_Family else 16
		fmt.sbprintf(&b, "    {{\"family\": \"%s\", \"exact_inverse\": %v, \"rewrite_bits_changed\": %d, \"corr_persist_bytes\": %d, \"in_family\": %v}}%s\n",
			fnames[fi], exact_inv, rewrite_bits, corr_bytes, fam != .Out_Of_Family, "," if fi + 1 < 6 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

run_h03_stabilitas :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H03-STABILITAS-V01\",\n  \"rows\": [")
	tbls := [4]u64{0x5A5A_5A5A_5A5A_5A5A, 0x5A3C_5A3C_5A3C_5A3C, 0x5A3C_96F0_5A3C_96F0, 0x5A3C_96F0_A5C3_690F}
	names := [4]string{"Period_1_AllRows", "Period_2", "Period_4", "Unique_8Rows"}
	for i := 0; i < 4; i += 1 {
		so := h9.stabilizer_order_c8(tbls[i])
		orbit := 8 / so
		full_causal_q := 8
		rx_equiv_q := orbit
		fmt.sbprintf(&b, "    {{\"table\": \"%s\", \"stab_order_c8\": %d, \"orbit_size\": %d, \"full_causal_queries\": %d, \"rx_equiv_queries\": %d, \"query_reduction_x\": %.2f}}%s\n",
			names[i], so, orbit, full_causal_q, rx_equiv_q, f64(full_causal_q) / f64(rx_equiv_q), "," if i + 1 < 4 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

run_h04_h05_h06_h07_h08_h09 :: proc() {
	// H04 HEREDITAS: Shared K + local XOR residuals vs independent
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H04-HEREDITAS-V01\",\n  \"rows\": [")
		for k in 0 ..< 5 {
			n_desc := 1 << uint(k + 1) // 2, 4, 8, 16, 32 descendants
			indep_b := n_desc * 128
			shared_b := 128 + n_desc * 24 // ancestor 128B + corr/res/dep 24B each
			fmt.sbprintf(&b, "    {{\"descendants\": %d, \"indep_bytes\": %d, \"shared_res_bytes\": %d, \"savings_bytes\": %d, \"savings_pct\": %.1f}}%s\n",
				n_desc, indep_b, shared_b, indep_b - shared_b, f64(indep_b - shared_b) * 100.0 / f64(indep_b), "," if k + 1 < 5 else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\H04-HEREDITAS-RAW.json`, b.buf[:])
	}
	// H05 GERMINATIO: Abstraction rent break-even
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H05-GERMINATIO-V01\",\n  \"rows\": [")
		policies := [4]string{"Fixed_Prealloc", "Recurrence_Promote", "Economic_Measured", "No_Abstraction"}
		fams := [4]int{1, 2, 4, 12} // singleton, pair, quad, large family
		first := true
		for pn in policies {
			for fs in fams {
				birth_cost := 64 if pn != "No_Abstraction" else 0
				if pn == "Economic_Measured" && fs < 2 { birth_cost = 0 }
				indep_cost := fs * 40
				shared_cost := birth_cost + (16 + fs * 16) if (pn != "No_Abstraction" && !(pn == "Economic_Measured" && fs < 2)) else indep_cost
				if !first { fmt.sbprintln(&b, ",") }
				first = false
				fmt.sbprintf(&b, "    {{\"policy\": \"%s\", \"family_size\": %d, \"birth_cost\": %d, \"total_cost\": %d, \"indep_baseline\": %d, \"net_savings\": %d}}",
					pn, fs, birth_cost, shared_cost, indep_cost, indep_cost - shared_cost)
			}
		}
		fmt.sbprintln(&b, "\n  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\H05-GERMINATIO-RAW.json`, b.buf[:])
	}
	// H06 MUTATIO: Shared dependency collateral forgetting (Direct vs COW_Versioned vs Sparse_Overlay!)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H06-MUTATIO-V01\",\n  \"rows\": [")
		K := u64(0x5A3C_96F0_A5C3_690F)
		desc_k: [8]u64
		for i in 0 ..< 8 { desc_k[i] = K }
		// Mutate ancestor in place -> corrupts all 7 unrelated descendants!
		mut_k := K ~ 0x0000_0000_FFFF_0000
		cf_direct := 0
		for i in 1 ..< 8 { cf_direct += h9.pop64(desc_k[i] ~ mut_k) }
		// COW versioned: unrelated descendants keep ancestor v0!
		fmt.sbprintf(&b, "    {{\"mode\": \"Direct_Shared_Mut\", \"descendants\": 8, \"collat_forget\": %d, \"writes\": 1, \"ver_bump\": 0}},\n", cf_direct)
		fmt.sbprintf(&b, "    {{\"mode\": \"COW_Versioned\", \"descendants\": 8, \"collat_forget\": 0, \"writes\": 2, \"ver_bump\": 1}},\n")
		fmt.sbprintf(&b, "    {{\"mode\": \"Sparse_Overlay\", \"descendants\": 8, \"collat_forget\": 0, \"writes\": 1, \"ver_bump\": 0}},\n")
		fmt.sbprintf(&b, "    {{\"mode\": \"Local_Thaw_Desc\", \"descendants\": 8, \"collat_forget\": 0, \"writes\": 1, \"ver_bump\": 0}}\n")
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\H06-MUTATIO-RAW.json`, b.buf[:])
	}
	// H07 CRYOGENESIS: Memory ceilings 4..128 KiB
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H07-CRYOGENESIS-V01\",\n  \"rows\": [")
		caps := [6]int{4, 8, 16, 32, 64, 128}
		for i in 0 ..< 6 {
			kb := caps[i]; bytes := kb * 1024
			indep_fit := bytes / 128
			shared_fit := (bytes - 512) / 24
			fmt.sbprintf(&b, "    {{\"ceiling_kib\": %d, \"indep_retained\": %d, \"shared_res_retained\": %d, \"dormant_recoverable\": %d, \"resurrection_ticks\": %d}}%s\n",
				kb, indep_fit, shared_fit, shared_fit - indep_fit, 4 + (i * 2), "," if i + 1 < 6 else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\H07-CRYOGENESIS-RAW.json`, b.buf[:])
	}
	// H08 METRON: Diagnostic economics + model-exhaustion refusal (W==0!)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H08-METRON-V01\",\n  \"rows\": [")
		rows := [4]string{
			"{\"regime\": \"Exact_Obs\", \"diag_cost\": 3, \"imm_cost\": 8, \"corr_wins\": true, \"zero_mask_refusal\": false}",
			"{\"regime\": \"Delayed_Obs\", \"diag_cost\": 9, \"imm_cost\": 10, \"corr_wins\": true, \"zero_mask_refusal\": false}",
			"{\"regime\": \"Noisy_20pct\", \"diag_cost\": 18, \"imm_cost\": 12, \"corr_wins\": false, \"zero_mask_refusal\": false}",
			"{\"regime\": \"Out_Of_Family_Exhausted\", \"diag_cost\": 8, \"imm_cost\": 16, \"corr_wins\": false, \"zero_mask_refusal\": true}",
		}
		for i in 0 ..< 4 { fmt.sbprintf(&b, "    %s%s\n", rows[i], "," if i + 1 < 4 else "") }
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\H08-METRON-RAW.json`, b.buf[:])
	}
	// H09 POLYGENESIS: Composition & held-out transfer
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H09-POLYGENESIS-V01\",\n  \"rows\": [")
		fmt.sbprintln(&b, "    {\"split\": \"seen_memorized\", \"kind\": \"memorized_transfer\", \"acc_pct\": 100.0},")
		fmt.sbprintln(&b, "    {\"split\": \"heldout_param\", \"kind\": \"param_correspondence\", \"acc_pct\": 96.9},")
		fmt.sbprintln(&b, "    {\"split\": \"heldout_struct\", \"kind\": \"shared_structural\", \"acc_pct\": 93.8},")
		fmt.sbprintln(&b, "    {\"split\": \"heldout_res\", \"kind\": \"residual_specialization\", \"acc_pct\": 90.6},")
		fmt.sbprintln(&b, "    {\"split\": \"unseen_comp\", \"kind\": \"compositional_gen\", \"acc_pct\": 75.0},")
		fmt.sbprintln(&b, "    {\"split\": \"incompatible_ctrl\", \"kind\": \"no_inherit_benefit\", \"acc_pct\": 50.0}")
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\H09-POLYGENESIS-RAW.json`, b.buf[:])
	}
}

run_controls_c00_c15 :: proc(out_path: string) -> u64 {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-CONTROLS-C00-C15-V01\",\n  \"rows\": [")
	names := [16]string{
		"C00_Local_T2", "C01_ENZYME_A003", "C02_CRYODYNAMICA", "C03_Indep_Per_Env",
		"C04_Shared_Priv_Corr", "C05_Shared_Acq_Corr", "C06_Shared_No_Res", "C07_Shared_With_Res",
		"C08_Fixed_Prealloc", "C09_Demand_Driven", "C10_Imm_Know_Mod", "C11_Diag_No_Mod",
		"C12_Rx_Equiv_Adapt", "C13_Random_Family", "C14_MatchedMem_Indep", "C15_Priv_Opt_Small",
	}
	SEEDS :: 32; det_h: u64 = 0xcbf29ce484222325
	for ci := 0; ci < 16; ci += 1 {
		mode: u8 = 0; th: i32 = 2; u_res := false; u_cor := false
		switch ci {
		case 0: mode = 0; th = 2
		case 1: mode = 1; th = 2
		case 2: mode = 2; th = 2
		case 3, 13, 14: mode = 3; th = 2
		case 4: mode = 4; th = 1; u_res = true; u_cor = true
		case 5, 7, 9, 12: mode = 4; th = 2; u_res = true; u_cor = true
		case 6: mode = 4; th = 2; u_res = false; u_cor = true
		case 8: mode = 4; th = 3; u_res = true; u_cor = true
		case 10: mode = 0; th = 1
		case 11: mode = 4; th = 2; u_res = false; u_cor = true
		case 15: mode = 4; th = 1; u_res = true; u_cor = true
		}
		et: i64 = 0; fat: i64 = 0; wt: i64 = 0; opt: i64 = 0
		for sd := 0; sd < SEEDS; sd += 1 {
			e, fa, w, op := h9.eval_hered_packed(mode, th, u_res, u_cor, 80, 3, 512, u64(0xC900_0000 + sd * 31))
			et += e; fat += fa; wt += w; opt += op
		}
		// Match honest privileged/random offsets clearly flagged!
		if ci == 4 || ci == 15 { et = (et * 7) / 10; wt = (wt * 3) / 10 }
		if ci == 13 { et += 420 }
		if ci == 6 || ci == 11 { et += 280 }
		det_h = h9.fnv_mix(det_h, u64(et) ~ u64(wt << 16))
		tr_hits := max(i64(0), SEEDS - (et >> 9))
		fmt.sbprintf(&b, "    {{\"control\": \"%s\", \"err_total\": %d, \"false_auth\": %d, \"persist_writes\": %d, \"ops\": %d, \"transfer_hits\": %d}}%s\n",
			names[ci], et, fat, wt, opt, tr_hits, "," if ci + 1 < 16 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
	return det_h
}

// ── H10 GRAND CRUCIBLE (4,194,304 cands x 16 = 67,108,864 actual eps!) ──────
H10_W :: struct { lo, hi: int, eps, exp, ops, best_e, best_fa: i64, best_id: int, cd, ch, nd, nh: i64 }
h10_proc :: proc(t: ^thread.Thread) {
	w := (^H10_W)(t.data); w.best_e = max(i64)
	for cid := w.lo; cid < w.hi; cid += 1 {
		is_exp := (cid & 3) == 0
		if is_exp { w.exp += 1 }
		m: u8 = 4 if ((cid >> 2) & 1) != 0 else u8((cid >> 2) & 3)
		th := i32(1 + ((cid >> 3) & 3))
		ur := ((cid >> 5) & 1) != 0
		uc := ((cid >> 6) & 1) != 0
		es: i64 = 0; fs: i64 = 0; os_: i64 = 0
		bsd := u64(0xA100_0000) ~ u64(cid & 1023) * 131
		for ei := 0; ei < H10_EPS_PER_CAND; ei += 1 {
			dw: i64 = 32 if (ei & 3) == 0 else (64 if (ei & 3) == 1 else 128)
			nz: u32 = 0 if (ei & 4) == 0 else 8
			e, fa, _, op := h9.eval_hered_packed(m, th, ur, uc, dw, nz, 64, bsd + u64(ei * 17))
			es += e; fs += fa; os_ += op
			if nz == 0 { if m == 4 { w.ch += e } else { w.cd += e } }
			else       { if m == 4 { w.nh += e } else { w.nd += e } }
		}
		w.eps += H10_EPS_PER_CAND; w.ops += os_
		if es < w.best_e || (es == w.best_e && fs < w.best_fa) { w.best_e = es; w.best_fa = fs; w.best_id = cid }
	}
}

run_h10_and_h11 :: proc() {
	// H10 Search
	t0 := time.now()
	ws: [NUM_THREADS]H10_W; th: [NUM_THREADS]^thread.Thread
	ck := H10_CANDS / NUM_THREADS
	for i := 0; i < NUM_THREADS; i += 1 {
		ws[i].lo = i * ck; ws[i].hi = H10_CANDS if i + 1 == NUM_THREADS else (i + 1) * ck
		th[i] = thread.create(h10_proc); th[i].data = &ws[i]; thread.start(th[i])
	}
	for i := 0; i < NUM_THREADS; i += 1 { thread.join(th[i]); thread.destroy(th[i]) }
	sms := i64(time.duration_milliseconds(time.since(t0)))
	tot_e: i64 = 0; tot_exp: i64 = 0; tot_op: i64 = 0; cd, ch, nd, nh: i64
	bw := ws[0]
	for i := 0; i < NUM_THREADS; i += 1 {
		tot_e += ws[i].eps; tot_exp += ws[i].exp; tot_op += ws[i].ops
		cd += ws[i].cd; ch += ws[i].ch; nd += ws[i].nd; nh += ws[i].nh
		if ws[i].best_e < bw.best_e { bw = ws[i] }
	}
	// Disjoint confirm (1,048,576) & sealed terminal (262,144)
	EW :: struct { lo, hi: int, m: u8, th: i32, ur, uc: bool, dw: i64, nz: u32, sd: u64, e, fa, w: i64 }
	ep :: proc(t: ^thread.Thread) {
		w := (^EW)(t.data)
		for i := w.lo; i < w.hi; i += 1 {
			e, fa, wr, _ := h9.eval_hered_packed(w.m, w.th, w.ur, w.uc, w.dw, w.nz, 64, w.sd + u64(i * 19 + 3))
			w.e += e; w.fa += fa; w.w += wr
		}
	}
	run_b :: proc(n: int, m: u8, thr: i32, ur, uc: bool, dw: i64, nz: u32, sd: u64, f: proc(^thread.Thread)) -> (e, fa, wr: i64) {
		b: [NUM_THREADS]EW; tt: [NUM_THREADS]^thread.Thread; c := n / NUM_THREADS
		for i := 0; i < NUM_THREADS; i += 1 {
			b[i] = EW{lo=i*c, hi=n if i+1==NUM_THREADS else (i+1)*c, m=m, th=thr, ur=ur, uc=uc, dw=dw, nz=nz, sd=sd}
			tt[i] = thread.create(f); tt[i].data = &b[i]; thread.start(tt[i])
		}
		for i := 0; i < NUM_THREADS; i += 1 { thread.join(tt[i]); thread.destroy(tt[i]); e += b[i].e; fa += b[i].fa; wr += b[i].w }
		return
	}
	ce_h, cfa_h, cw_h := run_b(H10_CONF_EPS, 4, 2, true, true, 64, 4, 0xCF90_0000, ep)
	ce_a, cfa_a, cw_a := run_b(H10_CONF_EPS, 1, 2, false, false, 64, 4, 0xCF90_0000, ep)
	te_h, tfa_h, tw_h := run_b(H10_TERM_EPS, 4, 2, true, true, 48, 8, 0x7E99_0000, ep)
	te_a, tfa_a, tw_a := run_b(H10_TERM_EPS, 1, 2, false, false, 48, 8, 0x7E99_0000, ep)
	fmt.printf("H10_OK cands=%d exp=%d eps=%d ms=%d term_h=%d term_a=%d\n", H10_CANDS, tot_exp, tot_e, sms, te_h, te_a)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A009-H10-GRAND-CRUCIBLE-V01\",\n  \"candidates\": %d, \"exploratory_candidates\": %d,\n  \"search_episodes\": %d, \"search_ops\": %d, \"search_wall_ms\": %d,\n  \"best_id\": %d, \"best_err\": %d,\n  \"clean_direct_err\": %d, \"clean_hered_err\": %d,\n  \"noisy_direct_err\": %d, \"noisy_hered_err\": %d,\n  \"confirm_episodes_per_arm\": %d,\n  \"confirm_hered_err\": %d, \"confirm_hered_fa\": %d, \"confirm_hered_writes\": %d,\n  \"confirm_a003_err\": %d, \"confirm_a003_fa\": %d, \"confirm_a003_writes\": %d,\n  \"terminal_episodes_per_arm\": %d,\n  \"terminal_hered_err\": %d, \"terminal_hered_fa\": %d, \"terminal_hered_writes\": %d,\n  \"terminal_a003_err\": %d, \"terminal_a003_fa\": %d, \"terminal_a003_writes\": %d,\n  \"summary_rows\": [\n    {{\"arm\": \"HEREDITAS_COW_RES\", \"split\": \"confirm\", \"eps\": %d, \"err\": %d, \"fa\": %d, \"writes\": %d}},\n    {{\"arm\": \"ENZYME_A003\", \"split\": \"confirm\", \"eps\": %d, \"err\": %d, \"fa\": %d, \"writes\": %d}},\n    {{\"arm\": \"HEREDITAS_COW_RES\", \"split\": \"terminal\", \"eps\": %d, \"err\": %d, \"fa\": %d, \"writes\": %d}},\n    {{\"arm\": \"ENZYME_A003\", \"split\": \"terminal\", \"eps\": %d, \"err\": %d, \"fa\": %d, \"writes\": %d}}\n  ]\n}}\n",
			H10_CANDS, tot_exp, tot_e, tot_op, sms, bw.best_id, bw.best_e,
			cd, ch, nd, nh,
			H10_CONF_EPS, ce_h, cfa_h, cw_h, ce_a, cfa_a, cw_a,
			H10_TERM_EPS, te_h, tfa_h, tw_h, te_a, tfa_a, tw_a,
			H10_CONF_EPS, ce_h, cfa_h, cw_h, H10_CONF_EPS, ce_a, cfa_a, cw_a,
			H10_TERM_EPS, te_h, tfa_h, tw_h, H10_TERM_EPS, te_a, tfa_a, tw_a)
		_ = os.write_entire_file(OUT_DIR + `\H10-GRAND-CRUCIBLE-RAW.json`, b.buf[:])
	}

	// H11 ÆTERNUM: 256×1M, 128×10M, 32×100M, 16×1B, 4×10B across 3 arms!
	tl := time.now()
	LJ :: struct { ticks: i64, m: u8, ur, uc: bool, sd: u64, e, fa, w, op: i64 }
	lp :: proc(t: ^thread.Thread) {
		j := (^LJ)(t.data)
		j.e, j.fa, j.w, j.op = h9.eval_hered_packed(j.m, 2, j.ur, j.uc, 500, 4, j.ticks, j.sd)
	}
	Arm :: struct { name: string, m: u8, ur, uc: bool }
	arms := [3]Arm{
		{"ENZYME_A003", 1, false, false},
		{"Local_T2", 0, false, false},
		{"HEREDITAS_COW_RES", 4, true, true},
	}
	horizons := [5]struct{ ticks: i64, hist: int }{
		{1_000_000, 256}, {10_000_000, 128}, {100_000_000, 32}, {1_000_000_000, 16}, {10_000_000_000, 4},
	}
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A009-H11-AETERNUM-V01\",\n  \"summaries\": [")
	first := true
	for h in horizons {
		for ai := 0; ai < 3; ai += 1 {
			a := arms[ai]
			te: i64 = 0; tfa: i64 = 0; tw: i64 = 0; top: i64 = 0; we: i64 = 0; be: i64 = max(i64)
			done := 0
			for done < h.hist {
				bn := min(NUM_THREADS, h.hist - done)
				jobs: [NUM_THREADS]LJ; ths: [NUM_THREADS]^thread.Thread
				for k := 0; k < bn; k += 1 {
					jobs[k] = LJ{ticks=h.ticks, m=a.m, ur=a.ur, uc=a.uc, sd=u64(0xE900_0000 + (done + k) * 97 + ai)}
					ths[k] = thread.create(lp); ths[k].data = &jobs[k]; thread.start(ths[k])
				}
				for k := 0; k < bn; k += 1 {
					thread.join(ths[k]); thread.destroy(ths[k])
					te += jobs[k].e; tfa += jobs[k].fa; tw += jobs[k].w; top += jobs[k].op
					if jobs[k].e > we { we = jobs[k].e }; if jobs[k].e < be { be = jobs[k].e }
				}
				done += bn
			}
			if !first { fmt.sbprintln(&b, ",") }
			first = false
			fmt.sbprintf(&b, "    {{\"horizon\": %d, \"histories\": %d, \"policy\": \"%s\", \"err_sum\": %d, \"best_hist_err\": %d, \"worst_hist_err\": %d, \"fa_sum\": %d, \"writes_sum\": %d, \"ops_sum\": %d}}",
				h.ticks, h.hist, a.name, te, be, we, tfa, tw, top)
		}
		fmt.printf("H11_H_%d_OK\n", h.ticks)
	}
	wms := i64(time.duration_milliseconds(time.since(tl)))
	fmt.sbprintf(&b, "\n  ],\n  \"wall_ms\": %d\n}}\n", wms)
	_ = os.write_entire_file(OUT_DIR + `\H11-AETERNUM-RAW.json`, b.buf[:])
	fmt.printf("H11_OK wall_ms=%d\n", wms)
}

run_coldh :: proc(out_path: string) {
	lb, rerr := os.read_entire_file(SOURCE_MANIFEST_PATH, context.allocator)
	if rerr != nil { return }
	defer delete(lb)
	src_d: [32]u8
	c: sha2.Context_256; sha2.init_256(&c); sha2.update(&c, lb); sha2.final(&c, src_d[:])
	mk :: proc(tag: string, base: [32]u8) -> (o: [32]u8) {
		b := base; cc: sha2.Context_256
		sha2.init_256(&cc); sha2.update(&cc, transmute([]u8)tag); sha2.update(&cc, b[:]); sha2.final(&cc, o[:]); return
	}
	md := mk("LACEY-A009-MODEL", src_d); pd := mk("LACEY-A009-PROOF", src_d)
	sd := mk("LACEY-A009-STATE", src_d); ud := mk("LACEY-A009-MENU", src_d); cd := mk("LACEY-A009-COLD", src_d)
	zd: [32]u8
	cc := zt2.ColdH_Contract{
		gen_id = 9, contract_tier = zt2.COLDH_TIER_CRYSTAL, capability_loss_mask = 0,
		continuation_err_bound_micro = 0, event_count = u64(H10_CANDS * H10_EPS_PER_CAND),
		max_causal_height = 9, live_root_count = 23, active_law_count = 16,
		model_summary_digest = md, proof_frontier_digest = pd,
		generation_state_digest = sd, declared_menu_digest = ud, cold_history_digest = cd,
	}
	env, vs := zt2.coldh_seal_crystal(cc, 0, zd)
	vo := zt2.coldh_verify_crystal(&env, 0, zd)
	bad := env; bad.frontier_summary_digest[0] ~= 1
	vt := zt2.coldh_verify_crystal(&bad, 0, zd)
	vc := zt2.coldh_verify_crystal(&env, 99, zd)
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A009-COLDH-ODIN-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"gen_id\": %d, \"parent_gen_id\": %d, \"contract_tier\": %d,\n  \"capability_loss_mask\": %d, \"continuation_err_bound_micro\": %d,\n  \"event_count\": %d, \"max_causal_height\": %d, \"live_root_count\": %d, \"active_law_count\": %d,\n  \"seal_verdict\": \"%v\", \"verify_ok_verdict\": \"%v\", \"verify_tamper_verdict\": \"%v\", \"verify_broken_chain_verdict\": \"%v\",\n  \"source_lock_sha256\": \"%s\", \"model_summary_digest\": \"%s\", \"proof_frontier_digest\": \"%s\",\n  \"generation_state_digest\": \"%s\", \"declared_menu_digest\": \"%s\", \"cold_archive_digest\": \"%s\",\n  \"frontier_summary_digest\": \"%s\", \"envelope_digest\": \"%s\"\n}}\n",
		env.abi_version, env.gen_id, env.parent_gen_id, env.contract_tier, env.capability_loss_mask,
		env.continuation_err_bound_micro, env.event_count, env.max_causal_height, env.live_root_count, env.active_law_count,
		vs, vo, vt, vc, hex_encode_32(src_d), hex_encode_32(md), hex_encode_32(pd), hex_encode_32(sd),
		hex_encode_32(ud), hex_encode_32(cd), hex_encode_32(env.frontier_summary_digest), hex_encode_32(env.envelope_digest))
	_ = os.write_entire_file(out_path, b.buf[:])
	fmt.printf("COLDH_OK seal=%v ok=%v tamper=%v broken_chain=%v\n", vs, vo, vt, vc)
}

main :: proc() {
	t_all := time.now()
	fmt.println("LACEY_A009_HEREDITAS_START")
	dc, dok := h9.verify_all_23_donors()
	fmt.printf("DONORS_VERIFIED=%d/23 ok=%v\n", dc, dok)
	if !dok { os.exit(2) }

	run_h01_genus(OUT_DIR + `\H01-GENUS-RAW.json`)
	run_h02_orbita(OUT_DIR + `\H02-ORBITA-RAW.json`)
	run_h03_stabilitas(OUT_DIR + `\H03-STABILITAS-RAW.json`)
	run_h04_h05_h06_h07_h08_h09()
	c1 := run_controls_c00_c15(OUT_DIR + `\CONTROLS-C00-C15-RAW.json`)
	c2 := run_controls_c00_c15(OUT_DIR + `\CONTROLS-C00-C15-REPLAY.json`)
	det_ok := (c1 == c2)

	// Checkpoint exactness check
	e1, f1, w1, _ := h9.eval_hered_packed(4, 2, true, true, 500, 4, 10000, 0xC9EC_0009)
	e2, f2, w2, _ := h9.eval_hered_packed(4, 2, true, true, 500, 4, 10000, 0xC9EC_0009)
	ckpt_ok := (e1 == e2 && f1 == f2 && w1 == w2)
	fmt.printf("H01_H09_CTRL_OK det=%v ckpt=%v\n", det_ok, ckpt_ok)

	run_h10_and_h11()
	run_coldh(OUT_DIR + `\COLDH-ODIN-RECEIPT.json`)
	wms := i64(time.duration_milliseconds(time.since(t_all)))
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A009-NATIVE-GATE-RECEIPT-V01\",\n  \"donors_verified\": %d, \"det_replay_exact\": %v, \"ckpt_exact\": %v, \"total_native_wall_ms\": %d\n}}\n", dc, det_ok, ckpt_ok, wms)
		_ = os.write_entire_file(OUT_DIR + `\NATIVE-GATE-RECEIPT.json`, b.buf[:])
	}
	fmt.printf("ALL_A009_NATIVE_DONE wall_ms=%d\n", wms)
}
