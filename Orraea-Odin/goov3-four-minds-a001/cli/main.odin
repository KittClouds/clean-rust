package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import g4 "../src"

main :: proc() {
	json_path := ""
	args := os.args
	for i := 1; i < len(args); i += 1 {
		if args[i] == "--json" && i + 1 < len(args) {
			json_path = args[i + 1]
			i += 1
		}
	}

	t0 := time.tick_now()
	r1 := g4.run_goov3_four_minds_a001()
	dt_ms := time.duration_milliseconds(time.tick_since(t0))
	r2 := g4.run_goov3_four_minds_a001()
	det_ok := (r1.origin_root == r2.origin_root && r1.c11.v3_root == r2.c11.v3_root)

	fmt.printf("=== GOOV3-FOUR-MINDS-A001: 15-Combo Combinatorial Crucible ===\n")
	fmt.printf("Standing: proposed | Qualification: HOLD | Review: ai_only_self_audit\n")
	fmt.printf("Combos OK: %d/15 | max_abs_lerr=%d | det_ok=%v | all_ok=%v | elapsed=%.2f ms | origin_root=0x%016x\n\n",
		r1.combos_ok, r1.max_abs_lerr, det_ok, r1.all_ok, dt_ms, r1.origin_root)

	fmt.printf("[C01] GW->GOO_CLAD->PW       ok=%v  gw_bank=%d  pw_clean_err=%d  pw_pois_err=%d  deliv=%d  scars=%d  lerr=%d\n",
		r1.c01.ok, r1.c01.gw_bank_n, r1.c01.pw_clean_err, r1.c01.pw_poison_err, r1.c01.goo_delivered, r1.c01.goo_scars, r1.c01.goo_max_lerr)
	fmt.printf("[C02] GW->GOO_PORE->MM       ok=%v  deliv=%d  blocked=%d  sure=%d/2  mistakes=%d  pokes=%d  lerr=%d\n",
		r1.c02.ok, r1.c02.pore_delivered, r1.c02.pore_blocked, r1.c02.mim_sure_wires, r1.c02.mim_mistakes, r1.c02.mim_pokes, r1.c02.goo_max_lerr)
	fmt.printf("[C03] GW->GOO_CLAD->SL       ok=%v  raw_sl_st=%d (err=%d/%d)  gw_xor_acc=%dpm  xor_sl_st=%d  fresh=%dpm  scars=%d\n",
		r1.c03.ok, r1.c03.raw_sl_status, r1.c03.raw_sl_holdout_err, r1.c03.raw_sl_holdout_base, r1.c03.gw_xor_train_acc_pm, r1.c03.xor_sl_status, r1.c03.xor_sl_fresh_acc_pm, r1.c03.goo_scars)
	fmt.printf("[C04] PW<->GOO<->MM          ok=%v  fwd_err=%d  trunk_deliv=%d  warm=%d  rev_err=%d  sym=%v  face=0x%016x\n",
		r1.c04.ok, r1.c04.fwd_pw_err, r1.c04.trunk_delivered, r1.c04.trunk_warm_promos, r1.c04.rev_pw_err, r1.c04.symmetry_exact, r1.c04.fwd_mim_face)
	fmt.printf("[C05] PW->GOO_CLAD->SL       ok=%v  xor_err=%d -> sl_st=%d fresh=%dpm box=[%d,%d] | bent4_err=%d -> sl_st=%d fresh=%dpm\n",
		r1.c05.ok, r1.c05.pw_xor_err, r1.c05.sl_xor_status, r1.c05.sl_xor_fresh_acc_pm, r1.c05.sl_xor_box_lo, r1.c05.sl_xor_box_hi, r1.c05.pw_bent4_err, r1.c05.sl_bent4_status, r1.c05.sl_bent4_fresh_pm)
	fmt.printf("[C06] MM<->GOO_CLAD<->SL     ok=%v  fwd_xor=%dpm  fwd_ob=%dpm  cmp=%d->%d  lora=%d->%d | rev_SL->MM sure=%v err=%d rt=%v\n",
		r1.c06.ok, r1.c06.fwd_sl_xor_fresh_pm, r1.c06.fwd_sl_ob_fresh_pm, r1.c06.compact_before, r1.c06.compact_after, r1.c06.lora_before, r1.c06.lora_after, r1.c06.rev_mm_sure, r1.c06.rev_mm_mistakes, r1.c06.roundtrip_exact)
	fmt.printf("[C07] (GW+PW)->GOO->MM       ok=%v  pokes: cold=%d -> warm=%d  borrowed=%d  sure=%d/2  err=%d  scars=%d\n",
		r1.c07.ok, r1.c07.pokes_no_borrow, r1.c07.pokes_with_borrow, r1.c07.wires_borrowed, r1.c07.sure_wires, r1.c07.mistakes, r1.c07.goo_scars)
	fmt.printf("[C08] GW(12%%)->PORE->MM->SL  ok=%v  gw_acc=%dpm  pore_blk=%d  mm_sure=%v  sl_st=%d  fresh=%dpm  lerr=%d\n",
		r1.c08.ok, r1.c08.gw_noisy_acc_pm, r1.c08.pore_blocked, r1.c08.mm_sure, r1.c08.sl_status, r1.c08.sl_fresh_acc_pm, r1.c08.goo_max_lerr)
	fmt.printf("[C09] PW->MM->SL vs NO-PW    ok=%v  with_pw: err=%d fresh=%dpm | no_pw: mm_err=%d sl_st=%d fresh=%dpm\n",
		r1.c09.ok, r1.c09.with_pw_err, r1.c09.with_pw_sl_fresh_pm, r1.c09.no_pw_mm_mistakes, r1.c09.no_pw_sl_status, r1.c09.no_pw_sl_fresh_pm)
	fmt.printf("[C10] (GW+PW)->GOO->SL_MoE   ok=%v  exact=%d/%d  planes=%d/%d (saved=%dpm)  iv_ok=%v\n",
		r1.c10.ok, r1.c10.exact_matches, r1.c10.queries, r1.c10.planes_used, r1.c10.planes_total, r1.c10.plane_saved_pm, r1.c10.interval_audit_ok)
	fmt.printf("[C11] 4-TILE DIAMOND GOO V3  ok=%v  deliv=%d  pore_blk=%d  clad_scars=%d  trunk_carves=%d  borrow=%d  xor=%dpm  ob=%dpm  cmp=%d->%d  feist=%v  fb=%v\n",
		r1.c11.ok, r1.c11.chip_delivered, r1.c11.pore_blocked, r1.c11.clad_scars, r1.c11.trunk_carves, r1.c11.mm_borrowed, r1.c11.sl_xor_fresh_pm, r1.c11.sl_ob_fresh_pm, r1.c11.sl_compact_before, r1.c11.sl_compact_after, r1.c11.sl_feistel_ok, r1.c11.feedback_verified)
	fmt.printf("[C12] ORDER REVERSAL         ok=%v  canon: st=%d fresh=%dpm | rev: st=%d fresh=%dpm  delta=%+dpm  non_comm=%v\n",
		r1.c12.ok, r1.c12.canon_sl_status, r1.c12.canon_fresh_pm, r1.c12.rev_sl_status, r1.c12.rev_fresh_pm, r1.c12.rev_delta_pm, r1.c12.non_commutative)
	fmt.printf("[C13] OUROBOROS LOOP         ok=%v  teacher=%dpm(st=%d,tt=0x%04x)  raw_student=%dpm -> sl_student=%dpm (gain=%+dpm)  trunk=%d  warm=%d\n",
		r1.c13.ok, r1.c13.teacher_acc_pm, r1.c13.teacher_sl_status, r1.c13.cert_tt, r1.c13.raw_student_acc_pm, r1.c13.sl_student_acc_pm, r1.c13.gain_pm, r1.c13.trunk_delivered, r1.c13.trunk_warm_promos)
	fmt.printf("[C14] V3 MEDIA & FAULTS      ok=%v  v2=%d clad=%d(s=%d) pore=%d(b=%d) trunk=%d(fo=%d) chi=%d(d=%d) hol=%d(h=%d) feist_id=%d\n",
		r1.c14.ok, r1.c14.axon_v2_delivered, r1.c14.clad_delivered, r1.c14.clad_scars, r1.c14.pore_delivered, r1.c14.pore_blocked, r1.c14.trunk_fault_deliv, r1.c14.trunk_failovers, r1.c14.chiral_fault_deliv, r1.c14.chiral_crater_d, r1.c14.gauge_fault_deliv, r1.c14.gauge_healed, r1.c14.feistel_repaired_id)
	fmt.printf("[C15] SIX HONEST WALLS/SEAMS ok=%v  W1(noise): mm=%v sl_st=%d | W2(mealy): mm=%v(k=%d) sl_st=%d | W3(bent4): pw=%d mm=%v sl_st=%d(%dpm) | W4(drc): %d/3 | W5(evap): %d/64 | W6(pore_win): %d/64\n",
		r1.c15.ok, r1.c15.wall1_noise_mm_sure, r1.c15.wall1_noise_sl_status, r1.c15.wall2_mealy_mm_sure, r1.c15.wall2_mealy_mm_kind, r1.c15.wall2_mealy_sl_status, r1.c15.wall3_bent4_pw_err, r1.c15.wall3_bent4_mm_sure, r1.c15.wall3_bent4_sl_status, r1.c15.wall3_bent4_sl_fresh_pm, r1.c15.wall4_drc_rejected_cnt, r1.c15.wall5_stealth_evap_pkts, r1.c15.wall6_pore_window_deliv)

	if json_path != "" {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)

		strings.write_string(&b, "{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"goov3-four-minds-v01\",\n")
		fmt.sbprintf(&b, "  \"attempt\": \"a001\",\n")
		fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"review\": \"ai_only_self_audit\",\n")
		fmt.sbprintf(&b, "  \"combos_ok\": %d,\n", r1.combos_ok)
		fmt.sbprintf(&b, "  \"max_abs_lerr\": %d,\n", r1.max_abs_lerr)
		fmt.sbprintf(&b, "  \"det_ok\": %v,\n", det_ok)
		fmt.sbprintf(&b, "  \"all_ok\": %v,\n", r1.all_ok)
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", r1.origin_root)

		strings.write_string(&b, "  \"c01\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"gw_bank_n\": %d, \"gw_true_tt\": \"0x%016x\", \"pw_clean_err\": %d, \"pw_poison_err\": %d, \"goo_delivered\": %d, \"goo_scars\": %d, \"goo_max_lerr\": %d",
			r1.c01.ok, r1.c01.gw_bank_n, r1.c01.gw_true_tt, r1.c01.pw_clean_err, r1.c01.pw_poison_err, r1.c01.goo_delivered, r1.c01.goo_scars, r1.c01.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c02\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"pore_delivered\": %d, \"pore_blocked\": %d, \"mim_sure_wires\": %d, \"mim_mistakes\": %d, \"mim_pokes\": %d, \"mim_face\": \"0x%016x\", \"goo_max_lerr\": %d",
			r1.c02.ok, r1.c02.pore_delivered, r1.c02.pore_blocked, r1.c02.mim_sure_wires, r1.c02.mim_mistakes, r1.c02.mim_pokes, r1.c02.mim_face, r1.c02.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c03\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"raw_sl_status\": %d, \"raw_sl_holdout_base\": %d, \"raw_sl_holdout_err\": %d, \"gw_xor_train_acc_pm\": %d, \"xor_sl_status\": %d, \"xor_sl_fresh_acc_pm\": %d, \"goo_delivered\": %d, \"goo_scars\": %d, \"goo_max_lerr\": %d",
			r1.c03.ok, r1.c03.raw_sl_status, r1.c03.raw_sl_holdout_base, r1.c03.raw_sl_holdout_err, r1.c03.gw_xor_train_acc_pm, r1.c03.xor_sl_status, r1.c03.xor_sl_fresh_acc_pm, r1.c03.goo_delivered, r1.c03.goo_scars, r1.c03.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c04\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"bent_true_tt\": \"0x%016x\", \"fwd_pw_err\": %d, \"fwd_mim_sure\": %v, \"fwd_mim_mistakes\": %d, \"fwd_mim_pokes\": %d, \"fwd_mim_face\": \"0x%016x\", \"trunk_delivered\": %d, \"trunk_warm_promos\": %d, \"trunk_max_lerr\": %d, \"rev_mim_sure\": %v, \"rev_mim_face\": \"0x%016x\", \"rev_pw_err\": %d, \"clad_delivered\": %d, \"clad_scars\": %d, \"symmetry_exact\": %v",
			r1.c04.ok, r1.c04.bent_true_tt, r1.c04.fwd_pw_err, r1.c04.fwd_mim_sure, r1.c04.fwd_mim_mistakes, r1.c04.fwd_mim_pokes, r1.c04.fwd_mim_face, r1.c04.trunk_delivered, r1.c04.trunk_warm_promos, r1.c04.trunk_max_lerr, r1.c04.rev_mim_sure, r1.c04.rev_mim_face, r1.c04.rev_pw_err, r1.c04.clad_delivered, r1.c04.clad_scars, r1.c04.symmetry_exact)
		strings.write_string(&b, "},\n  \"c05\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"pw_xor_err\": %d, \"sl_xor_status\": %d, \"sl_xor_fresh_acc_pm\": %d, \"sl_xor_box_lo\": %d, \"sl_xor_box_hi\": %d, \"pw_bent4_err\": %d, \"sl_bent4_status\": %d, \"sl_bent4_fresh_pm\": %d, \"goo_delivered\": %d, \"goo_scars\": %d, \"goo_max_lerr\": %d",
			r1.c05.ok, r1.c05.pw_xor_err, r1.c05.sl_xor_status, r1.c05.sl_xor_fresh_acc_pm, r1.c05.sl_xor_box_lo, r1.c05.sl_xor_box_hi, r1.c05.pw_bent4_err, r1.c05.sl_bent4_status, r1.c05.sl_bent4_fresh_pm, r1.c05.goo_delivered, r1.c05.goo_scars, r1.c05.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c06\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"fwd_mm_xor_sure\": %v, \"fwd_sl_xor_status\": %d, \"fwd_sl_xor_fresh_pm\": %d, \"fwd_sl_ob_status\": %d, \"fwd_sl_ob_fresh_pm\": %d, \"compact_before\": %d, \"compact_after\": %d, \"lora_before\": %d, \"lora_after\": %d, \"rev_mm_sure\": %v, \"rev_mm_mistakes\": %d, \"rev_mm_pokes\": %d, \"rev_mm_face\": \"0x%016x\", \"roundtrip_exact\": %v, \"goo_max_lerr\": %d",
			r1.c06.ok, r1.c06.fwd_mm_xor_sure, r1.c06.fwd_sl_xor_status, r1.c06.fwd_sl_xor_fresh_pm, r1.c06.fwd_sl_ob_status, r1.c06.fwd_sl_ob_fresh_pm, r1.c06.compact_before, r1.c06.compact_after, r1.c06.lora_before, r1.c06.lora_after, r1.c06.rev_mm_sure, r1.c06.rev_mm_mistakes, r1.c06.rev_mm_pokes, r1.c06.rev_mm_face, r1.c06.roundtrip_exact, r1.c06.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c07\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"pokes_no_borrow\": %d, \"pokes_with_borrow\": %d, \"wires_borrowed\": %d, \"sure_wires\": %d, \"mistakes\": %d, \"goo_delivered\": %d, \"goo_scars\": %d, \"goo_max_lerr\": %d",
			r1.c07.ok, r1.c07.pokes_no_borrow, r1.c07.pokes_with_borrow, r1.c07.wires_borrowed, r1.c07.sure_wires, r1.c07.mistakes, r1.c07.goo_delivered, r1.c07.goo_scars, r1.c07.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c08\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"gw_noisy_acc_pm\": %d, \"pore_blocked\": %d, \"mm_sure\": %v, \"mm_mistakes\": %d, \"sl_status\": %d, \"sl_fresh_acc_pm\": %d, \"goo_max_lerr\": %d",
			r1.c08.ok, r1.c08.gw_noisy_acc_pm, r1.c08.pore_blocked, r1.c08.mm_sure, r1.c08.mm_mistakes, r1.c08.sl_status, r1.c08.sl_fresh_acc_pm, r1.c08.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c09\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"with_pw_err\": %d, \"with_pw_sl_status\": %d, \"with_pw_sl_fresh_pm\": %d, \"no_pw_mm_mistakes\": %d, \"no_pw_sl_status\": %d, \"no_pw_sl_fresh_pm\": %d, \"goo_max_lerr\": %d",
			r1.c09.ok, r1.c09.with_pw_err, r1.c09.with_pw_sl_status, r1.c09.with_pw_sl_fresh_pm, r1.c09.no_pw_mm_mistakes, r1.c09.no_pw_sl_status, r1.c09.no_pw_sl_fresh_pm, r1.c09.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c10\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"queries\": %d, \"exact_matches\": %d, \"planes_used\": %d, \"planes_total\": %d, \"plane_saved_pm\": %d, \"interval_audit_ok\": %v, \"goo_max_lerr\": %d",
			r1.c10.ok, r1.c10.queries, r1.c10.exact_matches, r1.c10.planes_used, r1.c10.planes_total, r1.c10.plane_saved_pm, r1.c10.interval_audit_ok, r1.c10.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c11\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"drc_ok\": %v, \"chip_delivered\": %d, \"pore_blocked\": %d, \"clad_scars\": %d, \"trunk_carves\": %d, \"goo_max_lerr\": %d, \"gw_acc_pm\": %d, \"pw_repaired_err\": %d, \"mm_sure\": %v, \"mm_borrowed\": %d, \"mm_face\": \"0x%016x\", \"sl_xor_status\": %d, \"sl_xor_fresh_pm\": %d, \"sl_ob_status\": %d, \"sl_ob_fresh_pm\": %d, \"sl_compact_before\": %d, \"sl_compact_after\": %d, \"sl_feistel_ok\": %v, \"feedback_verified\": %v, \"v3_root\": \"0x%016x\"",
			r1.c11.ok, r1.c11.drc_ok, r1.c11.chip_delivered, r1.c11.pore_blocked, r1.c11.clad_scars, r1.c11.trunk_carves, r1.c11.goo_max_lerr, r1.c11.gw_acc_pm, r1.c11.pw_repaired_err, r1.c11.mm_sure, r1.c11.mm_borrowed, r1.c11.mm_face, r1.c11.sl_xor_status, r1.c11.sl_xor_fresh_pm, r1.c11.sl_ob_status, r1.c11.sl_ob_fresh_pm, r1.c11.sl_compact_before, r1.c11.sl_compact_after, r1.c11.sl_feistel_ok, r1.c11.feedback_verified, r1.c11.v3_root)
		strings.write_string(&b, "},\n  \"c12\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"canon_sl_status\": %d, \"canon_fresh_pm\": %d, \"rev_sl_status\": %d, \"rev_fresh_pm\": %d, \"rev_delta_pm\": %d, \"non_commutative\": %v",
			r1.c12.ok, r1.c12.canon_sl_status, r1.c12.canon_fresh_pm, r1.c12.rev_sl_status, r1.c12.rev_fresh_pm, r1.c12.rev_delta_pm, r1.c12.non_commutative)
		strings.write_string(&b, "},\n  \"c13\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"teacher_acc_pm\": %d, \"teacher_sl_status\": %d, \"cert_tt\": \"0x%04x\", \"raw_student_acc_pm\": %d, \"sl_student_acc_pm\": %d, \"gain_pm\": %d, \"trunk_delivered\": %d, \"trunk_warm_promos\": %d, \"goo_max_lerr\": %d",
			r1.c13.ok, r1.c13.teacher_acc_pm, r1.c13.teacher_sl_status, r1.c13.cert_tt, r1.c13.raw_student_acc_pm, r1.c13.sl_student_acc_pm, r1.c13.gain_pm, r1.c13.trunk_delivered, r1.c13.trunk_warm_promos, r1.c13.goo_max_lerr)
		strings.write_string(&b, "},\n  \"c14\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"axon_v2_delivered\": %d, \"clad_delivered\": %d, \"clad_scars\": %d, \"pore_delivered\": %d, \"pore_blocked\": %d, \"trunk_fault_deliv\": %d, \"trunk_failovers\": %d, \"chiral_fault_deliv\": %d, \"chiral_crater_d\": %d, \"gauge_fault_deliv\": %d, \"gauge_healed\": %d, \"feistel_repair_ok\": %v, \"feistel_repaired_id\": %d, \"max_abs_lerr\": %d",
			r1.c14.ok, r1.c14.axon_v2_delivered, r1.c14.clad_delivered, r1.c14.clad_scars, r1.c14.pore_delivered, r1.c14.pore_blocked, r1.c14.trunk_fault_deliv, r1.c14.trunk_failovers, r1.c14.chiral_fault_deliv, r1.c14.chiral_crater_d, r1.c14.gauge_fault_deliv, r1.c14.gauge_healed, r1.c14.feistel_repair_ok, r1.c14.feistel_repaired_id, r1.c14.max_abs_lerr)
		strings.write_string(&b, "},\n  \"c15\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"wall1_noise_mm_sure\": %v, \"wall1_noise_sl_status\": %d, \"wall2_mealy_mm_sure\": %v, \"wall2_mealy_mm_kind\": %d, \"wall2_mealy_sl_status\": %d, \"wall2_mealy_sl_fresh_pm\": %d, \"wall3_bent4_pw_err\": %d, \"wall3_bent4_mm_sure\": %v, \"wall3_bent4_sl_status\": %d, \"wall3_bent4_sl_fresh_pm\": %d, \"wall4_drc_rejected_cnt\": %d, \"wall5_stealth_evap_pkts\": %d, \"wall6_pore_window_deliv\": %d",
			r1.c15.ok, r1.c15.wall1_noise_mm_sure, r1.c15.wall1_noise_sl_status, r1.c15.wall2_mealy_mm_sure, r1.c15.wall2_mealy_mm_kind, r1.c15.wall2_mealy_sl_status, r1.c15.wall2_mealy_sl_fresh_pm, r1.c15.wall3_bent4_pw_err, r1.c15.wall3_bent4_mm_sure, r1.c15.wall3_bent4_sl_status, r1.c15.wall3_bent4_sl_fresh_pm, r1.c15.wall4_drc_rejected_cnt, r1.c15.wall5_stealth_evap_pkts, r1.c15.wall6_pore_window_deliv)
		strings.write_string(&b, "}\n}\n")

		err := os.write_entire_file(json_path, transmute([]u8)strings.to_string(b))
		if err != nil {
			fmt.eprintf("ERROR writing JSON to %s: %v\n", json_path, err)
			os.exit(2)
		}
	}

	if !det_ok || !r1.all_ok {
		os.exit(1)
	}
}
