package main

import "core:fmt"
import "core:os"
import "core:strings"
import ms "../src"

fhab_name :: proc(h: ms.Ms_Field_Hab) -> string {
	switch h {
	case .H0A_NOISE:         return "H0a_NOISE"
	case .H0B_RANK1:         return "H0b_RANK1"
	case .H0B_XOR:           return "H0b_XOR"
	case .H0B_CIRC:          return "H0b_CIRC"
	case .H0B_2ADIC:         return "H0b_2ADIC"
	case .H0C_REDUND_ADD:    return "H0c_REDUND"
	case .H1A_R1_HAD_XOR:    return "H1a_R1_HAD_XO"
	case .H1B_R1_GATE_XOR:   return "H1b_R1_G_XO"
	case .H1C_XOR_GATE_CIRC: return "H1c_XO_G_CI"
	case .H1D_TENSOR_KRON:   return "H1d_TENSOR"
	case .H1E_ADD_COMM:      return "H1e_ADD_COMM"
	case .H1F_MAT_COMM:      return "H1f_MAT_COMM"
	case .H4A_GEN2_3GRP:     return "H4a_GEN2_3GRP"
	case .H7A_MOD17_MUL:     return "H7a_MOD17"
	case .H7B_QUAD_RES17:    return "H7b_QUAD17"
	}
	return "?"
}

thab_name :: proc(h: ms.Ms_Tr_Hab) -> string {
	switch h {
	case .H0D_STERILE_ID: return "H0d_STER_ID"
	case .H2A_AB_VS_BA:   return "H2a_COMPOSE"
	case .H2B_REV_COMM:   return "H2b_REV_COMM"
	case .H3A_CONJ_KEY:   return "H3a_CONJ_KEY"
	case .H3B_CONJ_RULE:  return "H3b_CONJ_RL"
	case .H3C_CONJ_COMP:  return "H3c_CONJ_CMP"
	case .H4C_CONJ_COMM:  return "H4c_CONJ_CMM"
	}
	return "?"
}

arm_name :: proc(a: ms.Ms_Arm) -> string {
	switch a {
	case .C0_STATIC_4:            return "C0_STATIC4"
	case .C1_MORPH_EVO:           return "C1_MEVO"
	case .C2_EXPANDED_NO_INHERIT: return "C2_EXP_NOINH"
	case .C3_RANDOM_REPRO:        return "C3_RAND"
	case .C4_RESIDUAL_DIRECTED:   return "C4_MEIOSIS"
	case .C5_INHERIT_FROZEN:      return "C5_INH_FRZ"
	case .C6_INHERIT_CONT:        return "C6_INH_CNT"
	case .C7_FLAT_SYMBOLIC:       return "C7_FLAT_SYM"
	}
	return "?"
}

fop_name :: proc(op: ms.Ms_Field_Op) -> string {
	switch op {
	case .PRIMITIVE:   return "PRIM"
	case .GATE_SGN:    return "GATE_SGN"
	case .PROMOTE:     return "PROMOTE"
	case .HADAMARD:    return "HADAMARD"
	case .ADD:         return "ADD"
	case .SUB:         return "SUB"
	case .TENSOR_KRON: return "TENSOR_KRON"
	case .ADD_COMM:    return "ADD_COMM"
	case .MAT_COMM:    return "MAT_COMM"
	}
	return "?"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

emit_frow :: proc(b: ^strings.Builder, r: ^ms.Ms_Field_Row, first: ^bool, stage: string) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"stage\":\"%s\",\"hab\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"un_ne_ok\":%d,\"un_ne_tot\":%d,\"un_ne_ae\":%d,",
		stage, fhab_name(r.hab), arm_name(r.arm), r.trials, r.un_ne_ok, r.un_ne_tot, r.un_ne_ae)
	fmt.sbprintf(b, "\"packed_b_sum\":%d,\"births_sum\":%d,\"gen1_sum\":%d,\"gen2_sum\":%d,\"gen3_sum\":%d,\"new_sp_sum\":%d,",
		r.packed_b_sum, r.births_sum, r.gen1_sum, r.gen2_sum, r.gen3_sum, r.new_sp_sum)
	fmt.sbprintf(b, "\"cand_evals_sum\":%d,\"fit_calls_sum\":%d,\"mod_em_sum\":%d,\"mdl_calls_sum\":%d,\"prim_ops_sum\":%d,",
		r.cand_evals_sum, r.fit_calls_sum, r.mod_em_sum, r.mdl_calls_sum, r.prim_ops_sum)
	fmt.sbprintf(b, "\"sterile_rej\":%d,\"equiv_dups\":%d,\"drifts_sum\":%d,\"rollbacks\":%d,\"rep_rb\":%d,\"rep_final\":%d,\"max_gen\":%d,\"origin_root\":\"0x%016x\"",
		r.sterile_rej_sum, r.equiv_dups_sum, r.drifts_sum, r.rollbacks_sum, r.rep_rb_sum, r.rep_final, r.max_gen, r.origin_root)
	fmt.sbprint(b, "}")
	fmt.printf("%-6s | %-13s | %-12s | %6.2f%% | %5.0f | %4.1f | %4.1f | %9.0f | %3d | %2d | %d\n",
		stage, fhab_name(r.hab), arm_name(r.arm),
		pct(r.un_ne_ok, r.un_ne_tot),
		f64(r.packed_b_sum) / f64(r.trials),
		f64(r.gen1_sum) / f64(r.trials),
		f64(r.gen2_sum) / f64(r.trials),
		f64(r.prim_ops_sum) / f64(r.trials),
		r.new_sp_sum,
		r.rep_rb_sum,
		r.drifts_sum)
}

emit_trow :: proc(b: ^strings.Builder, st: ^ms.Ms_Trans_Stats, hid: ms.Ms_Tr_Hab, arm: ms.Ms_Arm, stage: string, first: ^bool) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"stage\":\"%s\",\"hab\":\"%s\",\"arm\":\"%s\",\"exact_ok\":%d,\"test_tot\":%d,\"births\":%d,\"new_sp\":%d,\"cand_evals\":%d,\"pal_calls\":%d,\"sterile_rej\":%d",
		stage, thab_name(hid), arm_name(arm), st.exact_ok, st.test_tot, st.births, st.new_sp, st.cand_evals, st.pal_calls, st.sterile_rejects)
	fmt.sbprint(b, "}")
	fmt.printf("%-6s | %-13s | %-12s | %3d/%-3d | %5d | %6d | %4d | %3d\n",
		stage, thab_name(hid), arm_name(arm), st.exact_ok, st.test_tot, st.cand_evals, st.pal_calls, st.births, st.sterile_rejects)
}

main :: proc() {
	out_path := ""
	gen_path := ""
	use_fresh := false
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--genealogy" && i + 1 < len(os.args) { gen_path = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--fresh" { use_fresh = true }
	}
	salt_e1 := u64(0xF500_0001) if use_fresh else u64(0xD000_0001)
	salt_e2 := u64(0xF600_0001) if use_fresh else u64(0xD100_0001)
	mode_lbl := "FRESH" if use_fresh else "DEV"

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	gb: strings.Builder; strings.builder_init(&gb); defer strings.builder_destroy(&gb)
	root: u64 = 0x4D53_A001_0001

	fmt.sbprint(&b, "{\n  \"schema\": \"meiosis-a001-raw-v1\",\n  \"mode\": \"")
	fmt.sbprint(&b, mode_lbl)
	fmt.sbprint(&b, "\",\n  \"field_rows\": [\n")
	fmt.sbprint(&gb, "{\n  \"schema\": \"meiosis-a001-genealogy-v1\",\n  \"genes\": [\n")

	fmt.println("==============================================================================================================")
	fmt.printf("  MEIOSIS-A001 (%s) · PART 1: .FIELD Habitats (H0, H1, H4a, H5, H7) · 12 paired seeds/row\n", mode_lbl)
	fmt.println("==============================================================================================================")
	fmt.println("STAGE  | HABITAT       | ARM          | UnNEEx% | PackB | Gen1 | Gen2 | PrimClOps | New | RR | D")

	first_f := true
	first_g := true

	emit_rep_genes :: proc(gb: ^strings.Builder, label: string, rep: ^ms.Ms_Field_Rep, first_g: ^bool) {
		for gi in u8(4)..<rep.count {
			g := rep.genes[gi]
			if !g.active { continue }
			if !first_g^ { fmt.sbprint(gb, ",\n") }
			first_g^ = false
			fmt.sbprint(gb, "    {")
			fmt.sbprintf(gb, "\"source\":\"%s\",\"idx\":%d,\"subalg\":\"FIELD\",\"op\":\"%s\",\"gen\":%d,\"p1\":%d,\"p2\":%d,\"pack_b\":%d,\"flags\":%d,\"func_hash\":\"0x%016x\",\"mask_hash\":\"0x%016x\"",
				label, gi, fop_name(g.op), g.gen, g.p1, g.p2, g.pack_b, g.flags, g.func_hash, g.mask_hash)
			fmt.sbprint(gb, "}")
		}
	}

	// H0 Sterile & H7 Unknown Chemistry
	for hid in ([]ms.Ms_Field_Hab{.H0A_NOISE, .H0B_RANK1, .H0B_XOR, .H0B_CIRC, .H0B_2ADIC, .H0C_REDUND_ADD, .H7A_MOD17_MUL, .H7B_QUAD_RES17}) {
		r, rep := ms.ms_run_field_row(hid, .C4_RESIDUAL_DIRECTED, 2, salt_e1, nil, 0, root)
		root = r.origin_root
		emit_frow(&b, &r, &first_f, "H0_H7")
		emit_rep_genes(&gb, fhab_name(hid), &rep, &first_g)
	}

	// H1 Compound & H4a Deep Ancestry (Epoch 1 + Epoch 2 Inheritance + Matched C3/C7 controls!)
	h1_list := []ms.Ms_Field_Hab{.H1A_R1_HAD_XOR, .H1B_R1_GATE_XOR, .H1C_XOR_GATE_CIRC, .H1D_TENSOR_KRON, .H1E_ADD_COMM, .H1F_MAT_COMM, .H4A_GEN2_3GRP}
	for hid in h1_list {
		max_g: u8 = 2 if hid == .H4A_GEN2_3GRP else 1
		r0, _ := ms.ms_run_field_row(hid, .C0_STATIC_4, max_g, salt_e1, nil, 0, root)
		root = r0.origin_root; emit_frow(&b, &r0, &first_f, "EP1")

		r1, _ := ms.ms_run_field_row(hid, .C1_MORPH_EVO, 1, salt_e1, nil, 0, root)
		root = r1.origin_root; emit_frow(&b, &r1, &first_f, "EP1")

		r4, rep4 := ms.ms_run_field_row(hid, .C4_RESIDUAL_DIRECTED, max_g, salt_e1, nil, 0, root)
		root = r4.origin_root; emit_frow(&b, &r4, &first_f, "EP1")
		emit_rep_genes(&gb, fhab_name(hid), &rep4, &first_g)

		bud_e1 := r4.prim_ops_sum / u64(r4.trials)
		r3, _ := ms.ms_run_field_row(hid, .C3_RANDOM_REPRO, max_g, salt_e1, nil, bud_e1, root)
		root = r3.origin_root; emit_frow(&b, &r3, &first_f, "EP1")

		// Epoch 2 fresh parameters (H5 inheritance!)
		r2e, _ := ms.ms_run_field_row(hid, .C2_EXPANDED_NO_INHERIT, max_g, salt_e2, nil, 0, root)
		root = r2e.origin_root; emit_frow(&b, &r2e, &first_f, "EP2")

		r5, _ := ms.ms_run_field_row(hid, .C5_INHERIT_FROZEN, max_g, salt_e2, &rep4, 0, root)
		root = r5.origin_root; emit_frow(&b, &r5, &first_f, "EP2")

		r6, _ := ms.ms_run_field_row(hid, .C6_INHERIT_CONT, max_g, salt_e2, &rep4, 0, root)
		root = r6.origin_root; emit_frow(&b, &r6, &first_f, "EP2")

		bud_e2 := r5.prim_ops_sum / u64(r5.trials)
		r7, _ := ms.ms_run_field_row(hid, .C7_FLAT_SYMBOLIC, max_g, salt_e2, nil, bud_e2, root)
		root = r7.origin_root; emit_frow(&b, &r7, &first_f, "EP2")
	}

	// H6 Metamorphosis
	meta := ms.ms_run_h6_metamorphosis(salt_e1)
	fmt.println("\n=== H6 METAMORPHOSIS (4 Unannounced Phases: H1b -> H1a -> H1c -> Return H1b) ===")
	fmt.printf("  P1=%6.2f%%  P2=%6.2f%%  P3=%6.2f%%  P4(ret)=%6.2f%% | births=%d rev=%d wakes=%d drifts=%d rep=%d ops=%d\n",
		pct(meta.p1_acc_ok, meta.p1_acc_tot), pct(meta.p2_acc_ok, meta.p2_acc_tot),
		pct(meta.p3_acc_ok, meta.p3_acc_tot), pct(meta.p4_acc_ok, meta.p4_acc_tot),
		meta.births, meta.reversals, meta.wakes, meta.drifts, meta.rep_final, meta.prim_ops)

	// PART 2: .TRANSFORM Habitats (H0d, H2, H3, H4c, H5 — LIVE palindromia!)
	fmt.sbprint(&b, "\n  ],\n  \"h6_meta\": {")
	fmt.sbprintf(&b, "\"p1_ok\":%d,\"p1_tot\":%d,\"p2_ok\":%d,\"p2_tot\":%d,\"p3_ok\":%d,\"p3_tot\":%d,\"p4_ok\":%d,\"p4_tot\":%d,\"births\":%d,\"reversals\":%d,\"wakes\":%d,\"drifts\":%d,\"rep_final\":%d,\"prim_ops\":%d",
		meta.p1_acc_ok, meta.p1_acc_tot, meta.p2_acc_ok, meta.p2_acc_tot, meta.p3_acc_ok, meta.p3_acc_tot, meta.p4_acc_ok, meta.p4_acc_tot,
		meta.births, meta.reversals, meta.wakes, meta.drifts, meta.rep_final, meta.prim_ops)
	fmt.sbprint(&b, "},\n  \"transform_rows\": [\n")

	fmt.println("\n==============================================================================================================")
	fmt.printf("  MEIOSIS-A001 (%s) · PART 2: .TRANSFORM Habitats (LIVE palindromia/src) · 8 paired trials/row\n", mode_lbl)
	fmt.println("==============================================================================================================")
	fmt.println("STAGE  | HABITAT       | ARM          | Exact   | CandE | PalCls | Brth | StR")

	first_t := true
	th0 := ms.ms_run_tr_hab(.H0D_STERILE_ID, .C4_RESIDUAL_DIRECTED, salt_e1, -1, 0)
	emit_trow(&b, &th0, .H0D_STERILE_ID, .C4_RESIDUAL_DIRECTED, "H0d", &first_t)

	tr_list := []ms.Ms_Tr_Hab{.H2A_AB_VS_BA, .H2B_REV_COMM, .H3A_CONJ_KEY, .H3B_CONJ_RULE, .H3C_CONJ_COMP, .H4C_CONJ_COMM}
	for hid in tr_list {
		t0 := ms.ms_run_tr_hab(hid, .C0_STATIC_4, salt_e1, -1, 0)
		emit_trow(&b, &t0, hid, .C0_STATIC_4, "TR_E1", &first_t)

		t4 := ms.ms_run_tr_hab(hid, .C4_RESIDUAL_DIRECTED, salt_e1, -1, 0)
		emit_trow(&b, &t4, hid, .C4_RESIDUAL_DIRECTED, "TR_E1", &first_t)

		tbud := t4.pal_calls / 8
		t3 := ms.ms_run_tr_hab(hid, .C3_RANDOM_REPRO, salt_e1, -1, tbud)
		emit_trow(&b, &t3, hid, .C3_RANDOM_REPRO, "TR_E1", &first_t)

		// H5 Epoch 2 hidden-basis transfer for conjugation habitats (fixed basis_hint = 2 = ROT90 or 6 = KEY_2)!
		if hid == .H3A_CONJ_KEY || hid == .H3B_CONJ_RULE || hid == .H3C_CONJ_COMP || hid == .H4C_CONJ_COMM {
			bh: i8 = 6 if hid == .H3A_CONJ_KEY else 2
			t6 := ms.ms_run_tr_hab(hid, .C6_INHERIT_CONT, salt_e2, bh, 0)
			emit_trow(&b, &t6, hid, .C6_INHERIT_CONT, "TR_E2", &first_t)

			fbud := t6.pal_calls / 8
			t7 := ms.ms_run_tr_hab(hid, .C7_FLAT_SYMBOLIC, salt_e2, bh, fbud)
			emit_trow(&b, &t7, hid, .C7_FLAT_SYMBOLIC, "TR_E2", &first_t)
		}
	}

	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n}\n", root)
	fmt.sbprint(&gb, "\n  ]\n}\n")
	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)

	if len(out_path) > 0 {
		if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintf("write failed: %v\n", err); os.exit(1)
		}
	}
	if len(gen_path) > 0 {
		if err := os.write_entire_file(gen_path, transmute([]u8)strings.to_string(gb)); err != nil {
			fmt.eprintf("write genealogy failed: %v\n", err); os.exit(1)
		}
	}
}
