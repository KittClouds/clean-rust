package main

// ============================================================================
// SYNAPTOGENESIS-a002 CLI · Great Debate X Follow-Up
// Reports:
//   1. Catch 1: Physical size_of(Gda2_Sparse_32/64) vs Dense + exact L1 parity
//   2. Catch 2: Live read-only donor imports (attention, credit, homeostasis, qst/v2, lst-a003)
//   3. Catch 3: Cryostasis decay witness (b=w=0, alpha<1) vs bitwise pin (b=w=0, alpha=1)
//   4. Three Plasticities (8 seeds x 5 unannounced ABA-BA phases, ctx=0 everywhere!)
//   5. ALKAHEST Challenger: C_t = D_Q^T D_K + E_t autonomous rank-1 law crystallization
// Zero `do`. Strictly deterministic JSON output.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import attn "../../attention/src"
import sg2 "../src"

SEEDS :: 8

main :: proc() {
	out_path := `C:\orraea-odin-target\synaptogenesis-a002\sg2_raw.json`
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { i += 1; out_path = os.args[i] }
	}

	// Catch 1: exact sparse-vs-dense parity over 200 steps
	dense_s: [sg2.CR_M * sg2.CR_CLS]i64
	sp_s: sg2.Gda2_Sparse_64
	k_val := [sg2.CR_ACT]i64{sg2.Q20_HALF, sg2.Q20_HALF, sg2.Q20_HALF, sg2.Q20_HALF}
	rng := u64(0x5A25_0001)
	q_buf: [sg2.CR_M]i64; k_buf: [sg2.CR_M]i64; v_buf: [sg2.CR_CLS]i64
	a_buf: [sg2.CR_M]i64; b_buf: [sg2.CR_M]i64; w_buf: [sg2.CR_CLS]i64
	e_buf: [sg2.CR_M]i64; r_buf: [sg2.CR_CLS]i64; z_buf: [sg2.CR_CLS]i64; o_buf: [sg2.CR_CLS]i64
	sp_parity_mm: u64 = 0
	for _ in 0..<200 {
		kid := int(sg2.sg2_sm64(&rng) & 1)
		ki := sg2.sg2_key_indices(kid)
		want := int(sg2.sg2_sm64(&rng) & 7)
		for i in 0..<sg2.CR_M { q_buf[i] = 0; k_buf[i] = 0; a_buf[i] = sg2.Q20_ONE - (sg2.Q20_ONE >> 5); b_buf[i] = sg2.Q20_ONE }
		for c in 0..<sg2.CR_CLS { v_buf[c] = sg2.Q20_ONE if c == want else 0; w_buf[c] = sg2.Q20_ONE }
		for j in 0..<sg2.CR_ACT { q_buf[int(ki[j])] = sg2.Q20_HALF; k_buf[int(ki[j])] = sg2.Q20_HALF }
		inp := attn.GDA2_Step_Inputs{q = q_buf[:], k = k_buf[:], v = v_buf[:], alpha = a_buf[:], b = b_buf[:], w = w_buf[:]}
		_ = attn.attn_gda2_step_q20(dense_s[:], sg2.CR_M, sg2.CR_CLS, inp, e_buf[:], r_buf[:], z_buf[:], o_buf[:])
		_ = sg2.sg2_gda2_sparse_step_q20(&sp_s, ki[:], k_val[:], &v_buf, &a_buf, &b_buf, &w_buf, false)
		_, mm := sg2.sg2_sp_diff_dense(&sp_s, &dense_s)
		sp_parity_mm += mm
	}

	// Catch 3: Cryostasis Invariance
	dec_drift, pin_drift := sg2.sg2_verify_cryostasis_invariance()
	fmt.printf("CATCH1_SPARSE dense_B=%d sp32_B=%d sp64_B=%d parity_mm=%d\n",
		sg2.CR_M * sg2.CR_CLS * 8, size_of(sg2.Gda2_Sparse_32), size_of(sg2.Gda2_Sparse_64), sp_parity_mm)
	fmt.printf("CATCH3_CRYOSTASIS b=w=0_alpha<1_drift100=%d b=w=0_alpha=1_drift1000=%d\n", dec_drift, pin_drift)

	ch := sg2.Sg2_Chain{}
	_ = sg2.sg2_emit(&ch, 1, 1, 0, 0, sp_parity_mm, dec_drift, u64(size_of(sg2.Gda2_Sparse_64)), u64(sp_s.cnt), pin_drift, 0, 0)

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
	fmt.sbprint(&b, "  \"schema\": \"synaptogenesis-a002-raw-v1\",\n")
	fmt.sbprint(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprint(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"dense_bytes\": %d,\n", sg2.CR_M * sg2.CR_CLS * 8)
	fmt.sbprintf(&b, "  \"sp32_bytes\": %d,\n", size_of(sg2.Gda2_Sparse_32))
	fmt.sbprintf(&b, "  \"sp64_bytes\": %d,\n", size_of(sg2.Gda2_Sparse_64))
	fmt.sbprintf(&b, "  \"sparse_parity_mismatches\": %d,\n", sp_parity_mm)
	fmt.sbprintf(&b, "  \"cryo_decay_drift_100\": %d,\n", dec_drift)
	fmt.sbprintf(&b, "  \"cryo_pinned_drift_1000\": %d,\n", pin_drift)
	fmt.sbprint(&b, "  \"tri_arms\": [\n")

	fmt.println("\n=== THREE PLASTICITIES (8 seeds x 5 unannounced phases: A -> B10% -> A -> B10% -> A, ctx=0) ===")
	fmt.println("ARM              | A1_End  | B1_10%  | Ret1_A  | Ret_B2  | Ret2_A  | PhysB | NZ  | Wakes | Births")
	fmt.println("-----------------+---------+---------+---------+---------+---------+-------+-----+-------+-------")
	for ai in 0..<7 {
		arm := sg2.Tri_Arm(ai)
		r := sg2.sg2_run_tri_arm(arm, SEEDS)
		_ = sg2.sg2_emit(&ch, 2, 1, 0, 0, u64(r.ret1_ok), u64(r.ret2_ok), r.phys_bytes, r.nz_entries, u64(r.wakes), u16(r.b1_ok), u16(r.ret1_ok))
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

	fmt.sbprint(&b, "  ],\n  \"residual_arms\": [\n")
	res_names := [4]string{"RES_FACTORIZED_ONLY", "RES_DIRECT_SPARSE_ONLY", "RES_FACTOR_PLUS_SPARSE", "RES_CRYSTALLIZE"}
	fmt.println("\n=== ALKAHEST CHALLENGER: C_t = D_Q^T D_K + E_t (8 seeds, rank-2 shared law + 8 exceptions, 25% held-out) ===")
	fmt.println("ARM                    | TrainMAE | UnseenMAE | ExcMAE  | NZ_Bef | NZ_Aft | FacCryst | L1_Drop")
	fmt.println("-----------------------+----------+-----------+---------+--------+--------+----------+--------")
	for ai in 0..<4 {
		arm := sg2.Res_Arm(ai)
		tr_s, un_s, ex_s, tr_n, un_n, ex_n, nzb, nza, fc: u64
		l1d: i64
		for s in 0..<SEEDS {
			seed := u64(0xA1CA_0001 + s * 997)
			rr := sg2.sg2_run_residual_crucible(arm, seed)
			tn, un, en := sg2.sg2_res_world_counts(seed)
			tr_s += rr.train_mae_x100; tr_n += tn
			un_s += rr.unseen_mae_x100; un_n += un
			ex_s += rr.exc_mae_x100; ex_n += en
			nzb += rr.res_nz_before; nza += rr.res_nz_after
			fc += u64(rr.factors_cryst); l1d += rr.l1_drop
		}
		_ = sg2.sg2_emit(&ch, 3, 1, 0, 0, un_s, ex_s, 0, nza, u64(l1d), u16(fc), 0)
		fmt.printf("%-22s | %8.3f | %9.3f | %7.3f | %6.1f | %6.1f | %8.2f | %7.1f\n",
			res_names[ai],
			f64(tr_s)/f64(tr_n), f64(un_s)/f64(un_n), f64(ex_s)/f64(ex_n),
			f64(nzb)/f64(SEEDS), f64(nza)/f64(SEEDS), f64(fc)/f64(SEEDS), f64(l1d)/f64(SEEDS))
		comma := "," if ai + 1 < 4 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"arm\": \"%s\", \"train\": [%d, %d], \"unseen\": [%d, %d], \"exc\": [%d, %d], \"nz_before\": %d, \"nz_after\": %d, \"factors\": %d, \"l1_drop\": %d}%s\n",
			res_names[ai], tr_s, tr_n, un_s, un_n, ex_s, ex_n, nzb, nza, fc, l1d, comma)
	}
	fmt.sbprint(&b, "  ],\n")
	fmt.sbprintf(&b, "  \"receipt_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipt_bytes\": %d\n", size_of(sg2.Sg2_Receipt_64))
	fmt.sbprint(&b, "}\n")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	fmt.printf("\nSG2_OK receipt_root=0x%016x out=%s\n", ch.root, out_path)
	if sp_parity_mm != 0 || dec_drift == 0 || pin_drift != 0 { os.exit(1) }
}
