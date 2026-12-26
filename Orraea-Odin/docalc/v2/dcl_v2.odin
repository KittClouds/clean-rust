package main

import "core:fmt"
import "base:intrinsics"
import "core:os"
import "core:strings"
import "core:time"
import dcl "../src"

make_exog :: proc "contextless" () -> (exog: [6]u64) {
	for b in uint(0) ..< 6 {
		for w in uint(0) ..< 64 {
			if ((w >> b) & 1) != 0 { exog[b] |= u64(1) << w }
		}
	}
	return exog
}

lut_id  :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (i & 1) != 0 { l |= u64(1) << i } }; return l }
lut_and :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (i & 3) == 3 { l |= u64(1) << i } }; return l }
lut_or3 :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (i & 7) != 0 { l |= u64(1) << i } }; return l }
lut_xor :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if ((i & 1) ~ ((i >> 1) & 1)) != 0 { l |= u64(1) << i } }; return l }
lut_mux :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { s := i & 1; a := (i >> 1) & 1; b := (i >> 2) & 1; if (a if s != 0 else b) != 0 { l |= u64(1) << i } }; return l }
lut_ym  :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { x := i & 1; m := (i >> 1) & 1; u1 := (i >> 2) & 1; u2 := (i >> 3) & 1; if ((x & u1) | (m & (u1 ~ 1) & u2)) != 0 { l |= u64(1) << i } }; return l }
lut_syn :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { x := i & 1; m := (i >> 1) & 1; u1 := (i >> 2) & 1; if ((x ~ m) & u1) != 0 { l |= u64(1) << i } }; return l }

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "."
	_ = os.make_directory_all(out_dir)

	exog := make_exog()
	id := lut_id(); and_l := lut_and(); or3_l := lut_or3(); xor_l := lut_xor(); mux_l := lut_mux()

	// OMEGA-01: Rung-3 Additive & Non-Additive Synergy Mediation Decomposition
	g_add := [3]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = id, srcs = {6, 0, 0, 0, 0, 0}}, {lut = lut_ym(), srcs = {6, 7, 1, 2, 0, 0}}}
	c0, c1, cn: [9]u64; c1[6] = dcl.DCL_MASK64
	y0, y1, yn: [9]u64
	dcl.dag_eval_mutilate(exog[:], g_add[:], 1 << 6, c0[:], y0[:])
	dcl.dag_eval_mutilate(exog[:], g_add[:], 1 << 6, c1[:], y1[:])
	cn[6] = dcl.DCL_MASK64; cn[7] = y0[7]
	dcl.dag_eval_mutilate(exog[:], g_add[:], (1 << 6) | (1 << 7), cn[:], yn[:])
	te_add  := intrinsics.count_ones(y1[8] ~ y0[8])
	nde_add := intrinsics.count_ones(yn[8] ~ y0[8])
	nie_add := intrinsics.count_ones(y1[8] ~ yn[8])

	g_syn := [3]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = id, srcs = {6, 0, 0, 0, 0, 0}}, {lut = lut_syn(), srcs = {6, 7, 1, 0, 0, 0}}}
	s0, s1, snd, snr: [9]u64
	dcl.dag_eval_mutilate(exog[:], g_syn[:], 1 << 6, c0[:], s0[:])
	dcl.dag_eval_mutilate(exog[:], g_syn[:], 1 << 6, c1[:], s1[:])
	cn[6] = dcl.DCL_MASK64; cn[7] = s0[7]
	dcl.dag_eval_mutilate(exog[:], g_syn[:], (1 << 6) | (1 << 7), cn[:], snd[:])
	cn[6] = 0; cn[7] = s1[7]
	dcl.dag_eval_mutilate(exog[:], g_syn[:], (1 << 6) | (1 << 7), cn[:], snr[:])
	te_syn  := intrinsics.count_ones(s1[8] ~ s0[8])
	nde_syn := intrinsics.count_ones(snd[8] ~ s0[8])
	nre_syn := intrinsics.count_ones(s1[8] ~ snr[8])
	int_syn := intrinsics.count_ones(s1[8] ~ snr[8] ~ snd[8] ~ s0[8])

	// OMEGA-02: 8-SCM Balke-Pearl committee narrowing under surgical intervention(X=1, M=1)
	l_n0: u64 = 0; l_n1: u64 = 0; l_n2: u64 = 0; l_n3: u64 = 0
	l_c0: u64 = 0; l_c1: u64 = 0; l_c2: u64 = 0; l_c3: u64 = 0
	for idx in uint(0) ..< 64 {
		x := idx & 1; m := (idx >> 1) & 1; u1 := (idx >> 2) & 1; u2 := (idx >> 3) & 1
		if u1 != 0 { l_n0 |= u64(1) << idx }
		if (u1 ~ u2) != 0 { l_n1 |= u64(1) << idx }
		if ((u1 & u2) | (m & (u2 ~ 1))) != 0 { l_n2 |= u64(1) << idx }
		if (u1 | (m & u2)) != 0 { l_n3 |= u64(1) << idx }
		if (x ~ u1) != 0 { l_c0 |= u64(1) << idx }
		if ((x & u1) | ((x ~ 1) & u2)) != 0 { l_c1 |= u64(1) << idx }
		if (x ~ m ~ u1) != 0 { l_c2 |= u64(1) << idx }
		if ((x & m) | ((m ~ 1) & u1)) != 0 { l_c3 |= u64(1) << idx }
	}
	scms_lut := [8]u64{l_n0, l_n1, l_n2, l_n3, l_c0, l_c1, l_c2, l_c3}
	scms_arr: [8][3]dcl.Dcl_Gate_16
	comm8: [8][]dcl.Dcl_Gate_16
	for ci in 0 ..< 8 {
		scms_arr[ci] = {
			{lut = id, srcs = {0, 0, 0, 0, 0, 0}},
			{lut = id, srcs = {1, 0, 0, 0, 0, 0}},
			{lut = scms_lut[ci], srcs = {6, 7, 2, 3, 0, 0}},
		}
		comm8[ci] = scms_arr[ci][:]
	}
	b0_lo, b0_ld, b0_hi, b0_hd, _ := dcl.balke_pearl_committee_pn_bounds(exog[:], comm8[:], 0xFF, 6, 8)
	cm_xm := u64((1 << 6) | (1 << 7))
	c_xm: [9]u64; c_xm[6] = dcl.DCL_MASK64; c_xm[7] = dcl.DCL_MASK64
	out_xm: [9]u64
	dcl.dag_eval_mutilate(exog[:], comm8[4], cm_xm, c_xm[:], out_xm[:])
	sig_t := intrinsics.count_ones(out_xm[8])
	filt: u64 = 0
	for ci in uint(0) ..< 8 {
		dcl.dag_eval_mutilate(exog[:], comm8[ci], cm_xm, c_xm[:], out_xm[:])
		if intrinsics.count_ones(out_xm[8]) == sig_t { filt |= u64(1) << ci }
	}
	b1_lo, b1_ld, b1_hi, b1_hd, _ := dcl.balke_pearl_committee_pn_bounds(exog[:], comm8[:], filt, 6, 8)

	// OMEGA-03: 64-world Evaluator Tournament (Scalar vs Shannon-63mux vs Sparse ANF) on Causal vs Random Dense
	causal_l := [5]u64{id, and_l, or3_l, xor_l, mux_l}
	causal_a: [5]u64
	for i in 0 ..< 5 { causal_a[i] = dcl.pins6_to_anf(causal_l[i]) }
	rng := dcl.dcl_rng_seed(0xD0CA_0202)
	dense_l: [5]u64; dense_a: [5]u64
	for i in 0 ..< 5 { dense_l[i] = dcl.dcl_rng_u64(&rng); dense_a[i] = dcl.pins6_to_anf(dense_l[i]) }
	pins := [6]u64{dcl.dcl_rng_u64(&rng), dcl.dcl_rng_u64(&rng), dcl.dcl_rng_u64(&rng), dcl.dcl_rng_u64(&rng), dcl.dcl_rng_u64(&rng), dcl.dcl_rng_u64(&rng)}

	bench_evals :: proc(luts: [5]u64, anfs: [5]u64, base_p: [6]u64) -> (ns_sc, ns_sh, ns_an: i64, parity_ok: bool) {
		ITERS :: 8192
		s1: u64 = 0; s2: u64 = 0; s3: u64 = 0
		t0 := time.tick_now()
		for it in u64(0) ..< ITERS { p := base_p; p[0] ~= it; s1 ~= dcl.pins6_eval_64worlds(luts[it % 5], p) }
		ns_sc = time.duration_nanoseconds(time.tick_since(t0))
		t1 := time.tick_now()
		for it in u64(0) ..< ITERS { p := base_p; p[0] ~= it; s2 ~= dcl.pins6_eval_64worlds_shannon(luts[it % 5], p) }
		ns_sh = time.duration_nanoseconds(time.tick_since(t1))
		t2 := time.tick_now()
		for it in u64(0) ..< ITERS { p := base_p; p[0] ~= it; s3 ~= dcl.pins6_eval_64worlds_anf(anfs[it % 5], p) }
		ns_an = time.duration_nanoseconds(time.tick_since(t2))
		return ns_sc, ns_sh, ns_an, (s1 == s2 && s1 == s3)
	}
	c_sc, c_sh, c_an, c_ok := bench_evals(causal_l, causal_a, pins)
	d_sc, d_sh, d_an, d_ok := bench_evals(dense_l, dense_a, pins)
	if !c_ok || !d_ok { fmt.eprintln("EVAL TOURNAMENT PARITY FAIL"); os.exit(9) }

	// OMEGA-04: Backdoor safety + Transitive Narcissus taint
	g10 := [4]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = xor_l, srcs = {6, 1, 0, 0, 0, 0}}, {lut = id, srcs = {7, 0, 0, 0, 0, 0}}, {lut = or3_l, srcs = {6, 7, 8, 0, 0, 0}}}
	bd_z := dcl.dag_check_backdoor_safe(6, g10[:], 7, 1 << 6)
	bd_m := dcl.dag_check_backdoor_safe(6, g10[:], 7, 1 << 8)
	fw: dcl.Dcl_Firewall
	for s in u64(0) ..< 100 { _, _, _ = dcl.dream_firewall_admit(&fw, .Dream_Witness, 1000 + s, false) }
	_, _, _ = dcl.dream_firewall_admit(&fw, .Actual_Witness, 99, true)
	_, _, _ = dcl.dream_firewall_admit(&fw, .Actual_Witness, 42, false)
	_, _, _ = dcl.dream_firewall_admit(&fw, .Actual_Witness, 42, false)

	sb: strings.Builder; strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"docalc-omega-v2-receipt-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"docalc-omega-v2\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"omega01_mediation\": {{\"add_te\": %d, \"add_nde\": %d, \"add_nie\": %d, \"syn_te\": %d, \"syn_nde\": %d, \"syn_nie_rev\": %d, \"syn_int\": %d}},\n", te_add, nde_add, nie_add, te_syn, nde_syn, nre_syn, int_syn)
	fmt.sbprintf(&sb, "  \"omega02_balke_pearl_8scm\": {{\"all8\": [%d,%d,%d,%d], \"filt_mask\": %d, \"after_xm\": [%d,%d,%d,%d]}},\n", b0_lo, b0_ld, b0_hi, b0_hd, filt, b1_lo, b1_ld, b1_hi, b1_hd)
	fmt.sbprintf(&sb, "  \"omega03_eval_parity\": true,\n")
	fmt.sbprintf(&sb, "  \"omega04_backdoor_and_taint\": {{\"bd_z_safe\": %v, \"bd_m_safe\": %v, \"dreams\": %d, \"tainted\": %d, \"actual_roots\": %d, \"dup_hits\": %d}}\n", bd_z, bd_m, fw.dream_props, fw.tainted_props, fw.n_roots, fw.dup_hits)
	fmt.sbprintf(&sb, "}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\DCL-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bb: strings.Builder; strings.builder_init(&bb)
	fmt.sbprintf(&bb, "suite,scalar_ns,shannon_ns,anf_ns\n")
	fmt.sbprintf(&bb, "causal5_8192,%d,%d,%d\n", c_sc, c_sh, c_an)
	fmt.sbprintf(&bb, "dense5_8192,%d,%d,%d\n", d_sc, d_sh, d_an)
	_ = os.write_entire_file(fmt.tprintf("%s\\DCL-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bb))

	fmt.printf("DCL_V2_DONE add=%d=%d+%d syn=%d/%d/%d/%d bp8=[%d/%d,%d/%d]->[%d/%d,%d/%d] causal_ns=%d/%d/%d dense_ns=%d/%d/%d bd=%v/%v\n",
		te_add, nde_add, nie_add, te_syn, nde_syn, nre_syn, int_syn,
		b0_lo, b0_ld, b0_hi, b0_hd, b1_lo, b1_ld, b1_hi, b1_hd,
		c_sc, c_sh, c_an, d_sc, d_sh, d_an, bd_z, bd_m)
}
