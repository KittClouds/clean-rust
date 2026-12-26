package main

// ============================================================================
// SYNAPTOGENESIS-FROZEN CLI · Pure Best SYNAPTOGENESIS (No CAP / ALKAHEST)
// Reports:
//   1. Catch 1: Physical size_of(Gda2_Sparse_32/64) vs Dense + exact L1 parity
//   2. Catch 2: Live read-only donor imports (attention, credit, homeostasis, qst/v2, lst-a003)
//   3. Catch 3: Cryostasis decay witness (b=w=0, alpha<1) vs bitwise pin (b=w=0, alpha=1)
//   4. Three Plasticities (8 seeds x 5 unannounced phases: A -> B10% -> A -> B10% -> A, ctx=0)
// Zero `do`. Strictly deterministic JSON output.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import attn "../../attention/src"
import sg "../src"

SEEDS :: 8

main :: proc() {
	out_path := `C:\orraea-odin-target\synaptogenesis-frozen\sg_frozen_raw.json`
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { i += 1; out_path = os.args[i] }
	}

	dense_s: [sg.CR_M * sg.CR_CLS]i64
	sp_s: sg.Gda2_Sparse_64
	k_val := [sg.CR_ACT]i64{sg.Q20_HALF, sg.Q20_HALF, sg.Q20_HALF, sg.Q20_HALF}
	rng := u64(0x5A25_0001)
	q_buf: [sg.CR_M]i64; k_buf: [sg.CR_M]i64; v_buf: [sg.CR_CLS]i64
	a_buf: [sg.CR_M]i64; b_buf: [sg.CR_M]i64; w_buf: [sg.CR_CLS]i64
	e_buf: [sg.CR_M]i64; r_buf: [sg.CR_CLS]i64; z_buf: [sg.CR_CLS]i64; o_buf: [sg.CR_CLS]i64
	sp_parity_mm: u64 = 0
	for _ in 0..<200 {
		kid := int(sg.sg2_sm64(&rng) & 1)
		ki := sg.sg2_key_indices(kid)
		want := int(sg.sg2_sm64(&rng) & 7)
		for i in 0..<sg.CR_M { q_buf[i] = 0; k_buf[i] = 0; a_buf[i] = sg.Q20_ONE - (sg.Q20_ONE >> 5); b_buf[i] = sg.Q20_ONE }
		for c in 0..<sg.CR_CLS { v_buf[c] = sg.Q20_ONE if c == want else 0; w_buf[c] = sg.Q20_ONE }
		for j in 0..<sg.CR_ACT { q_buf[int(ki[j])] = sg.Q20_HALF; k_buf[int(ki[j])] = sg.Q20_HALF }
		inp := attn.GDA2_Step_Inputs{q = q_buf[:], k = k_buf[:], v = v_buf[:], alpha = a_buf[:], b = b_buf[:], w = w_buf[:]}
		_ = attn.attn_gda2_step_q20(dense_s[:], sg.CR_M, sg.CR_CLS, inp, e_buf[:], r_buf[:], z_buf[:], o_buf[:])
		_ = sg.sg2_gda2_sparse_step_q20(&sp_s, ki[:], k_val[:], &v_buf, &a_buf, &b_buf, &w_buf, false)
		_, mm := sg.sg2_sp_diff_dense(&sp_s, &dense_s)
		sp_parity_mm += mm
	}

	dec_drift, pin_drift := sg.sg2_verify_cryostasis_invariance()
	fmt.printf("CATCH1_SPARSE dense_B=%d sp32_B=%d sp64_B=%d parity_mm=%d\n",
		sg.CR_M * sg.CR_CLS * 8, size_of(sg.Gda2_Sparse_32), size_of(sg.Gda2_Sparse_64), sp_parity_mm)
	fmt.printf("CATCH3_CRYOSTASIS b=w=0_alpha<1_drift100=%d b=w=0_alpha=1_drift1000=%d\n", dec_drift, pin_drift)

	ch := sg.Sg2_Chain{}
	_ = sg.sg2_emit(&ch, 1, 1, 0, 0, sp_parity_mm, dec_drift, u64(size_of(sg.Gda2_Sparse_64)), u64(sp_s.cnt), pin_drift, 0, 0)

	tri_names := [7]string{
		"GDA2_FIXED",
		"GDA2_HOMEO",
		"GDA2_QST_DECAY",
		"GDA2_QST_PINNED",
		"GDA2_PHYS_SPARSE",
		"GDA2_CTX_SHELTER",
		"GDA2_TRI_PLASTIC",
	}

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n")
	fmt.sbprint(&b, "  \"schema\": \"synaptogenesis-frozen-v1\",\n")
	fmt.sbprint(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprint(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"dense_bytes\": %d,\n", sg.CR_M * sg.CR_CLS * 8)
	fmt.sbprintf(&b, "  \"sp32_bytes\": %d,\n", size_of(sg.Gda2_Sparse_32))
	fmt.sbprintf(&b, "  \"sp64_bytes\": %d,\n", size_of(sg.Gda2_Sparse_64))
	fmt.sbprintf(&b, "  \"sparse_parity_mismatches\": %d,\n", sp_parity_mm)
	fmt.sbprintf(&b, "  \"cryo_decay_drift_100\": %d,\n", dec_drift)
	fmt.sbprintf(&b, "  \"cryo_pinned_drift_1000\": %d,\n", pin_drift)
	fmt.sbprint(&b, "  \"tri_arms\": [\n")

	fmt.println("\n=== SYNAPTOGENESIS-FROZEN: THREE PLASTICITIES (8 seeds x 5 phases: A -> B10% -> A -> B10% -> A, ctx=0) ===")
	fmt.println("ARM              | A1_End  | B1_10%  | Ret1_A  | Ret_B2  | Ret2_A  | PhysB | NZ  | Wakes | Births")
	fmt.println("-----------------+---------+---------+---------+---------+---------+-------+-----+-------+-------")
	for ai in 0..<7 {
		arm := sg.Tri_Arm(ai)
		r := sg.sg2_run_tri_arm(arm, SEEDS)
		_ = sg.sg2_emit(&ch, 2, 1, 0, 0, u64(r.ret1_ok), u64(r.ret2_ok), r.phys_bytes, r.nz_entries, u64(r.wakes), u16(r.b1_ok), u16(r.ret1_ok))
		fmt.printf("%-16s | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %5d | %3d | %5d | %6d\n",
			tri_names[ai],
			100.0 * f64(r.a1_ok) / f64(r.a1_tot),
			100.0 * f64(r.b1_ok) / f64(r.b1_tot),
			100.0 * f64(r.ret1_ok) / f64(r.ret1_tot),
			100.0 * f64(r.b2_ok) / f64(r.b2_tot),
			100.0 * f64(r.ret2_ok) / f64(r.ret2_tot),
			r.phys_bytes, r.nz_entries, r.wakes, r.births)
		comma := "," if ai + 1 < 7 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"arm\": \"%s\", \"a1\": [%d, %d], \"b1\": [%d, %d], \"ret1\": [%d, %d], \"b2\": [%d, %d], \"ret2\": [%d, %d], \"phys_bytes\": %d, \"nz\": %d, \"wakes\": %d, \"births\": %d}%s\n",
			tri_names[ai], r.a1_ok, r.a1_tot, r.b1_ok, r.b1_tot, r.ret1_ok, r.ret1_tot, r.b2_ok, r.b2_tot, r.ret2_ok, r.ret2_tot, r.phys_bytes, r.nz_entries, r.wakes, r.births, comma)
	}
	fmt.sbprint(&b, "  ],\n")
	fmt.sbprintf(&b, "  \"receipt_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipt_bytes\": %d\n", size_of(sg.Sg2_Receipt_64))
	fmt.sbprint(&b, "}\n")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	fmt.printf("\nSG_FROZEN_OK receipt_root=0x%016x out=%s\n", ch.root, out_path)
	if sp_parity_mm != 0 || dec_drift == 0 || pin_drift != 0 { os.exit(1) }
}
