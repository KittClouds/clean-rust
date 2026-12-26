package main

import "core:fmt"
import "base:intrinsics"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import dcl "../src"

make_lut_and :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (i & 3) == 3 { l |= u64(1) << i } }; return l }
make_lut_or  :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (i & 3) != 0 { l |= u64(1) << i } }; return l }
make_lut_or3 :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (i & 7) != 0 { l |= u64(1) << i } }; return l }
make_lut_xor :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if ((i & 1) ~ ((i >> 1) & 1)) != 0 { l |= u64(1) << i } }; return l }
make_lut_xor3 :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (((i & 1) ~ ((i >> 1) & 1) ~ ((i >> 2) & 1))) != 0 { l |= u64(1) << i } }; return l }
make_lut_mux :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { s := i & 1; a := (i >> 1) & 1; b := (i >> 2) & 1; if (a if s != 0 else b) != 0 { l |= u64(1) << i } }; return l }
make_lut_id  :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { if (i & 1) != 0 { l |= u64(1) << i } }; return l }
make_lut_xc  :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { z := i & 1; u := (i >> 1) & 7; if (z ~ (1 if u == 7 else 0)) != 0 { l |= u64(1) << i } }; return l }
make_lut_amb :: proc "contextless" () -> u64 { l: u64 = 0; for i in uint(0) ..< 64 { x := i & 1; u1 := (i >> 1) & 1; u2 := (i >> 2) & 1; if ((x & u1) | u2) != 0 { l |= u64(1) << i } }; return l }

make_exog :: proc "contextless" () -> (exog: [6]u64) {
	for b in uint(0) ..< 6 {
		for w in uint(0) ..< 64 {
			if ((w >> b) & 1) != 0 { exog[b] |= u64(1) << w }
		}
	}
	return exog
}

build_snapshot :: proc() -> (m: dcl.Dcl_Mother_64, r: dcl.Dcl_Receipt_64, st: dcl.Dcl_State_64, snap: [8]u64) {
	m = dcl.dcl_make_mother()
	exog := make_exog()
	rng := dcl.dcl_rng_seed(0x2026_1222_D0C1)

	// DC1 + Bug 1 + Bug 2
	bz_mm: u32 = 0
	for _ in 0 ..< 64 {
		lut := dcl.dcl_rng_u64(&rng)
		for k in uint(0) ..< 6 {
			bf: u32 = 0
			for idx in uint(0) ..< 64 {
				if ((idx >> k) & 1) == 0 && (((lut >> idx) & 1) != ((lut >> (idx ~ (uint(1) << k))) & 1)) { bf += 1 }
			}
			if dcl.pins6_banzhaf_inf(lut, k) != bf { bz_mm += 1 }
		}
	}
	and_l := make_lut_and(); or3_l := make_lut_or3()
	vd_fixed := dcl.pins6_volterra_2nd(and_l, 0, 0)
	fc_or3, _, _ := dcl.pins6_minimal_flip_set_exact(or3_l, 7)

	// DC2 Confounder
	xc := make_lut_xc(); id := make_lut_id()
	gc := [2]dcl.Dcl_Gate_16{{lut = xc, srcs = {0, 1, 2, 3, 0, 0}}, {lut = id, srcs = {0, 6, 0, 0, 0, 0}}}
	ov, d0, d1, c0, c1: [8]u64; c1[6] = dcl.DCL_MASK64
	dcl.dag_eval_mutilate(exog[:], gc[:], 0, c0[:], ov[:])
	dcl.dag_eval_mutilate(exog[:], gc[:], 1 << 6, c0[:], d0[:])
	dcl.dag_eval_mutilate(exog[:], gc[:], 1 << 6, c1[:], d1[:])

	// DC3 Backup-Cause SCM
	amb := make_lut_amb()
	ga := [2]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = amb, srcs = {6, 1, 2, 0, 0, 0}}}
	act, ad0, ad1: [8]u64
	dcl.dag_eval_mutilate(exog[:], ga[:], 0, c0[:], act[:])
	dcl.dag_eval_mutilate(exog[:], ga[:], 1 << 6, c0[:], ad0[:])
	dcl.dag_eval_mutilate(exog[:], ga[:], 1 << 6, c1[:], ad1[:])
	pn_n, _, ps_n, _ := dcl.abduct_and_pn_ps(act[6], act[7], ad0[7], ad1[7])

	// Bug 3 Root Clamp
	gr := [1]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}}
	cr: [7]u64; cr[0] = dcl.DCL_MASK64; or_f: [7]u64
	dcl.dag_eval_mutilate(exog[:], gr[:], 1, cr[:], or_f[:])
	root_cnt := u32(intrinsics.count_ones(or_f[6]))

	// Bug 4 CUT dirty bit
	_, cut_f := dcl.cut_join_world_guard(dcl.Dcl_Cut_Guard_16{mask = 1 << 6, val = (1 << 6) | (1 << 7)}, dcl.Dcl_Cut_Guard_16{mask = 1 << 7, val = 0})

	// Balke-Pearl + Narcissus
	s_xor := [2]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = make_lut_xor(), srcs = {6, 1, 0, 0, 0, 0}}}
	s_ind := [2]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = id, srcs = {1, 0, 0, 0, 0, 0}}}
	comm := [2][]dcl.Dcl_Gate_16{s_xor[:], s_ind[:]}
	bp_lo, _, bp_hi, _, _ := dcl.balke_pearl_committee_pn_bounds(exog[:], comm[:], 0b11, 6, 7)

	fw: dcl.Dcl_Firewall
	for s in u64(0) ..< 100 { _, _, _ = dcl.dream_firewall_admit(&fw, .Dream_Witness, 1000 + s, false) }
	_, _, _ = dcl.dream_firewall_admit(&fw, .Actual_Witness, 42, false)
	_, _, _ = dcl.dream_firewall_admit(&fw, .Actual_Witness, 42, false)

	r = dcl.Dcl_Receipt_64{
		magic_ver = dcl.DCL_MAGIC, belnap = dcl.DCL_BELNAP_TRUE,
		banzhaf_mm = bz_mm, volterra_diag = vd_fixed, or3_card = fc_or3,
		root_do_cnt = root_cnt, cut_dirty_bit = u32((cut_f.val >> 7) & 1),
		dc2_obs_num = u32(intrinsics.count_ones(ov[6] & ov[7])),
		dc3_pn_num = pn_n, dc3_ps_num = ps_n,
		bp_lo_num = bp_lo, bp_hi_num = bp_hi,
		narc_actual = u32(fw.n_roots),
	}
	rb := ([^]u8)(&r)[:64]
	r.crc32 = dcl.dcl_crc32_bytes(rb[:60])
	st = dcl.Dcl_State_64{
		eval_count = 64 * 6, do_count = 7, actual_roots = u64(fw.n_roots),
		dream_props = fw.dream_props, tainted_props = fw.tainted_props,
		rng_state = rng.s, flags = m.flags, last_mode = 1,
	}
	snap = {u64(bz_mm), u64(vd_fixed), u64(fc_or3), u64(root_cnt), cut_f.val, u64(bp_lo), u64(bp_hi), u64(fw.n_roots)}
	return m, r, st, snap
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, _ := strconv.parse_uint(args[3], 10)
		m, r, st, snap := build_snapshot()
		if args[1] == "--cold-write" {
			res := dcl.dcl_cold_write(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(2) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		}
		if args[1] == "--cold-tamper" {
			snap[0] ~= 0xDEAD_BEEF
			res := dcl.dcl_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
			if res.snap_ok { os.exit(3) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d snap_ok=%v\n", res.horizon, res.snap_ok)
			os.exit(0)
		}
		res := dcl.dcl_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
		if !res.ok { os.exit(4) }
		fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n",
			res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
		os.exit(0)
	}

	out_dir := args[1] if len(args) >= 2 else "."
	_ = os.make_directory_all(out_dir)

	exog := make_exog()
	rng := dcl.dcl_rng_seed(0x2026_1222_D0C1)

	// DC1 + Bug 1 + Bug 2
	t0 := time.tick_now()
	bz_mm: u32 = 0
	for _ in 0 ..< 64 {
		lut := dcl.dcl_rng_u64(&rng)
		for k in uint(0) ..< 6 {
			bf: u32 = 0
			for idx in uint(0) ..< 64 {
				if ((idx >> k) & 1) == 0 && (((lut >> idx) & 1) != ((lut >> (idx ~ (uint(1) << k))) & 1)) { bf += 1 }
			}
			if dcl.pins6_banzhaf_inf(lut, k) != bf { bz_mm += 1 }
		}
	}
	xor3 := make_lut_xor3(); and_l := make_lut_and(); mux_l := make_lut_mux(); or_l := make_lut_or(); or3_l := make_lut_or3()
	vd_bug := dcl.pins6_volterra_2nd_buggy(and_l, 0, 0)
	vd_fix := dcl.pins6_volterra_2nd(and_l, 0, 0)
	v_xor := dcl.pins6_volterra_2nd(xor3, 0, 1)
	v_and := dcl.pins6_volterra_2nd(and_l, 0, 1)
	v_mux := dcl.pins6_volterra_2nd(mux_l, 0, 1)
	or11_c, _, _ := dcl.pins6_minimal_flip_set_exact(or_l, 3)
	or3_bug_c, _, _ := dcl.pins6_minimal_flip_set_buggy(or3_l, 7)
	or3_fix_c, or3_fix_n, or3_fix_m := dcl.pins6_minimal_flip_set_exact(or3_l, 7)
	dc1_ns := time.duration_nanoseconds(time.tick_since(t0))

	// DC2 Confounder + DC3 Backup-Cause
	id := make_lut_id()
	gc := [2]dcl.Dcl_Gate_16{{lut = make_lut_xc(), srcs = {0, 1, 2, 3, 0, 0}}, {lut = id, srcs = {0, 6, 0, 0, 0, 0}}}
	ov, d0, d1, c0, c1: [8]u64; c1[6] = dcl.DCL_MASK64
	dcl.dag_eval_mutilate(exog[:], gc[:], 0, c0[:], ov[:])
	dcl.dag_eval_mutilate(exog[:], gc[:], 1 << 6, c0[:], d0[:])
	dcl.dag_eval_mutilate(exog[:], gc[:], 1 << 6, c1[:], d1[:])

	ga := [2]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = make_lut_amb(), srcs = {6, 1, 2, 0, 0, 0}}}
	act, ad0, ad1: [8]u64
	dcl.dag_eval_mutilate(exog[:], ga[:], 0, c0[:], act[:])
	dcl.dag_eval_mutilate(exog[:], ga[:], 1 << 6, c0[:], ad0[:])
	dcl.dag_eval_mutilate(exog[:], ga[:], 1 << 6, c1[:], ad1[:])
	pn_n, pn_d, ps_n, ps_d := dcl.abduct_and_pn_ps(act[6], act[7], ad0[7], ad1[7])

	// Bug 3 Root Clamp
	gr := [1]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}}
	cr: [7]u64; cr[0] = dcl.DCL_MASK64; ob3, of3: [7]u64
	dcl.dag_eval_mutilate_buggy(exog[:], gr[:], 1, cr[:], ob3[:])
	dcl.dag_eval_mutilate(exog[:], gr[:], 1, cr[:], of3[:])

	// Bug 4 CUT dirty bit
	_, cb4 := dcl.cut_join_world_guard_buggy(dcl.Dcl_Cut_Guard_16{mask = 1 << 6, val = (1 << 6) | (1 << 7)}, dcl.Dcl_Cut_Guard_16{mask = 1 << 7, val = 0})
	_, cf4 := dcl.cut_join_world_guard(dcl.Dcl_Cut_Guard_16{mask = 1 << 6, val = (1 << 6) | (1 << 7)}, dcl.Dcl_Cut_Guard_16{mask = 1 << 7, val = 0})

	// Balke-Pearl + Narcissus
	s_xor := [2]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = make_lut_xor(), srcs = {6, 1, 0, 0, 0, 0}}}
	s_ind := [2]dcl.Dcl_Gate_16{{lut = id, srcs = {0, 0, 0, 0, 0, 0}}, {lut = id, srcs = {1, 0, 0, 0, 0, 0}}}
	comm := [2][]dcl.Dcl_Gate_16{s_xor[:], s_ind[:]}
	bp_mn, bp_md, bp_xn, bp_xd, _ := dcl.balke_pearl_committee_pn_bounds(exog[:], comm[:], 0b11, 6, 7)

	fw: dcl.Dcl_Firewall
	for s in u64(0) ..< 100 { _, _, _ = dcl.dream_firewall_admit(&fw, .Dream_Witness, 1000 + s, false) }
	_, _, _ = dcl.dream_firewall_admit(&fw, .Actual_Witness, 42, false)
	_, _, _ = dcl.dream_firewall_admit(&fw, .Actual_Witness, 42, false)

	// Eval parity & timing bench (4096 evals of 4 causal gates vs 4 random dense LUTs)
	t1 := time.tick_now()
	csum: u64 = 0
	cluts := [4]u64{and_l, xor3, mux_l, or3_l}
	canfs: [4]u64
	for i in 0 ..< 4 { canfs[i] = dcl.pins6_to_anf(cluts[i]) }
	for it in u64(0) ..< 4096 {
		p := [6]u64{exog[0] ~ it, exog[1], exog[2], exog[3], exog[4], exog[5]}
		csum ~= dcl.pins6_eval_64worlds(cluts[it & 3], p)
	}
	sc_ns := time.duration_nanoseconds(time.tick_since(t1))

	t2 := time.tick_now()
	csum2: u64 = 0
	for it in u64(0) ..< 4096 {
		p := [6]u64{exog[0] ~ it, exog[1], exog[2], exog[3], exog[4], exog[5]}
		csum2 ~= dcl.pins6_eval_64worlds_anf(canfs[it & 3], p)
	}
	anf_ns := time.duration_nanoseconds(time.tick_since(t2))
	if csum != csum2 { fmt.eprintln("ANF PARITY MISMATCH"); os.exit(9) }

	sb: strings.Builder; strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"docalc-a001-receipt-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"docalc-a001\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"zero_float\": true,\n  \"zero_div_core\": true,\n  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"dc1_banzhaf_mm_384\": %d,\n", bz_mm)
	fmt.sbprintf(&sb, "  \"dc1_volterra\": {{\"xor\": %d, \"and\": %d, \"mux_sa\": %d, \"or11_card\": %d}},\n", v_xor, v_and, v_mux, or11_c)
	fmt.sbprintf(&sb, "  \"bug1_self_volterra\": {{\"buggy\": %d, \"fixed\": %d}},\n", vd_bug, vd_fix)
	fmt.sbprintf(&sb, "  \"bug2_or3_flip\": {{\"buggy_card\": %d, \"fixed_card\": %d, \"fixed_count\": %d, \"fixed_mask\": %d}},\n", or3_bug_c, or3_fix_c, or3_fix_n, or3_fix_m)
	fmt.sbprintf(&sb, "  \"bug3_root_clamp\": {{\"buggy_popcnt\": %d, \"fixed_popcnt\": %d}},\n", intrinsics.count_ones(ob3[6]), intrinsics.count_ones(of3[6]))
	fmt.sbprintf(&sb, "  \"bug4_cut_dirty_bit\": {{\"buggy_bit7\": %d, \"fixed_bit7\": %d, \"fixed_bit6\": %d}},\n", (cb4.val >> 7) & 1, (cf4.val >> 7) & 1, (cf4.val >> 6) & 1)
	fmt.sbprintf(&sb, "  \"dc2_confounder\": {{\"obs_xy\": %d, \"obs_x\": %d, \"mutilate1\": %d, \"mutilate0\": %d}},\n", intrinsics.count_ones(ov[6] & ov[7]), intrinsics.count_ones(ov[6]), intrinsics.count_ones(d1[7]), intrinsics.count_ones(d0[7]))
	fmt.sbprintf(&sb, "  \"dc3_backup_cause_pn_ps\": [%d, %d, %d, %d],\n", pn_n, pn_d, ps_n, ps_d)
	fmt.sbprintf(&sb, "  \"balke_pearl_pn_bounds\": [%d, %d, %d, %d],\n", bp_mn, bp_md, bp_xn, bp_xd)
	fmt.sbprintf(&sb, "  \"narcissus_firewall\": {{\"dreams\": %d, \"actual_roots\": %d, \"dup_hits\": %d}}\n", fw.dream_props, fw.n_roots, fw.dup_hits)
	fmt.sbprintf(&sb, "}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\DCL-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bb: strings.Builder; strings.builder_init(&bb)
	fmt.sbprintf(&bb, "suite,elapsed_ns\n")
	fmt.sbprintf(&bb, "dc1_banzhaf_384,%d\n", dc1_ns)
	fmt.sbprintf(&bb, "eval4096_scalar_causal,%d\n", sc_ns)
	fmt.sbprintf(&bb, "eval4096_anf_causal,%d\n", anf_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\DCL-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bb))

	fmt.printf("DCL_A001_DONE bz_mm=%d b1=%d->%d b2=%d->%d b3=%d->%d b4=%d->%d bp=[%d/%d,%d/%d] narc=%d/%d\n",
		bz_mm, vd_bug, vd_fix, or3_bug_c, or3_fix_c, intrinsics.count_ones(ob3[6]), intrinsics.count_ones(of3[6]),
		(cb4.val >> 7) & 1, (cf4.val >> 7) & 1, bp_mn, bp_md, bp_xn, bp_xd, fw.n_roots, fw.dream_props)
}
