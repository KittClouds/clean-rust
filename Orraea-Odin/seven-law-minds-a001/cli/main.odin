package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import slm "../src"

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
	r1 := slm.run_seven_law_minds_a001()
	dt_ms := time.duration_milliseconds(time.tick_since(t0))
	r2 := slm.run_seven_law_minds_a001()
	det_ok := (r1.origin_root == r2.origin_root && r1.r08.provenance_root == r2.r08.provenance_root)

	fmt.printf("=== SEVEN-LAW-MINDS-A001: 7-Organ Autonomous Scientist Crucible ===\n")
	fmt.printf("Standing: proposed | Qualification: HOLD | Review: ai_only_self_audit\n")
	fmt.printf("Reactions OK: %d/10 | det_ok=%v | all_ok=%v | elapsed=%.2f ms | origin_root=0x%016x\n\n",
		r1.reactions_ok, det_ok, r1.all_ok, dt_ms, r1.origin_root)

	fmt.printf("[R01] FORAGE->ACT            ok=%v  fl_st=%d win=%d spent=%d cost=%d quar=%d | act_clean: st=%d laws=%d res=%d vs raw_res=%d\n",
		r1.r01.ok, r1.r01.forage_status, r1.r01.forage_winner, r1.r01.forage_spent, r1.r01.forage_cost, r1.r01.forage_quarantined, r1.r01.act_clean_status, r1.r01.act_clean_laws, r1.r01.act_clean_resid, r1.r01.act_raw_resid)
	fmt.printf("[R02] ACT<->MIMESIS          ok=%v  fwd: act_laws=%d res=%d -> mm_sure=%v err=%d pokes=%d | rev: mm_sure=%v transmute=%v laws=%d res=%d\n",
		r1.r02.ok, r1.r02.act_laws, r1.r02.act_resid, r1.r02.fwd_mm_sure, r1.r02.fwd_mm_mistakes, r1.r02.fwd_mm_pokes, r1.r02.rev_mm_sure, r1.r02.rev_transmute_ok, r1.r02.rev_transmute_laws, r1.r02.rev_transmute_res)
	fmt.printf("[R03] GW x ACT (A->B->A)     ok=%v  gw_vault: ON=%dpm vs OFF=%dpm (hits=%d) | act: sh=%d woken=%d res=%d | gw_transmute=%v(st=%d)\n",
		r1.r03.ok, r1.r03.gw_vault_on_res_pm, r1.r03.gw_vault_off_res_pm, r1.r03.gw_vault_hits, r1.r03.act_b_sheltered, r1.r03.act_a2_woken, r1.r03.act_a2_resid, r1.r03.gw_transmute_ok, r1.r03.gw_transmute_st)
	fmt.printf("[R04] CREDIT Shapley (4-org) ok=%v  phi=[ACT:%d, MM:%d, GW:%d, DUMMY:%d] grand_v=%d eff_exact=%v\n",
		r1.r04.ok, r1.r04.phi_act, r1.r04.phi_mm, r1.r04.phi_gw, r1.r04.phi_dummy, r1.r04.grand_coalition_v, r1.r04.efficiency_exact)
	fmt.printf("[R05] CREDIT->FORAGE Repair  ok=%v  graph: fc=%d %d->%d | rev_tp: st=%d stage=%d err=%d | forage_verify: st=%d win=%d\n",
		r1.r05.ok, r1.r05.graph_fault_code, r1.r05.graph_base_l1, r1.r05.graph_repaired_l1, r1.r05.rev_tp_status, r1.r05.rev_tp_stage_idx, r1.r05.rev_tp_repaired_err, r1.r05.forage_verify_st, r1.r05.forage_verify_win)
	fmt.printf("[R06] CBWA x QMIND Bridge    ok=%v  pm5=%d pm6=%d(sat=%v) dedup=%d->%d nuis=%d | mm_oe=%v cbwa_valid=%d contra=%d\n",
		r1.r06.ok, r1.r06.pm5_models, r1.r06.pm6_models, r1.r06.pm6_xor_sat, r1.r06.unbound_worlds, r1.r06.bound_worlds, r1.r06.nuis_projected, r1.r06.mm_odd_even_sure, r1.r06.cbwa_valid_models, r1.r06.cbwa_contra_models)
	fmt.printf("[R07] Forensic GW+MM+CREDIT  ok=%v  gw=%dpm mm_sure=%v err=%d | phi=[MM:%d, GW:%d, SAB:%d] eff=%v\n",
		r1.r07.ok, r1.r07.gw_noisy_acc_pm, r1.r07.mm_sure, r1.r07.mm_mistakes, r1.r07.phi_clean_mm, r1.r07.phi_gw_live, r1.r07.phi_sabotaged, r1.r07.efficiency_exact)
	fmt.printf("[R08] FULL 7-ORGAN LOOP      ok=%v  fl=%d(q=%d) act=%d(res=%d,w=%d) gw=%dpm mm=%v(e=%d) cr=%d cbwa=%d/%d prov=0x%016x\n",
		r1.r08.ok, r1.r08.forage_st, r1.r08.forage_quar, r1.r08.act_laws, r1.r08.act_resid, r1.r08.act_woken, r1.r08.gw_acc_pm, r1.r08.mm_sure, r1.r08.mm_mistakes, r1.r08.credit_repaired_l1, r1.r08.cbwa_consistent_m, r1.r08.cbwa_adversarial_m, r1.r08.provenance_root)
	fmt.printf("[R09] ORGAN ABLATIONS        ok=%v  forage_res: %d->%d | cbwa_worlds: %d->%d | credit_l1: %d->%d\n",
		r1.r09.ok, r1.r09.abl_forage_on_res, r1.r09.abl_forage_off_res, r1.r09.abl_cbwa_bound, r1.r09.abl_cbwa_unbound, r1.r09.abl_credit_base, r1.r09.abl_credit_repaired)
	fmt.printf("[R10] FIVE HONEST WALLS      ok=%v  W1(noise): act=%d mm=%v | W2(jam): fl=%d | W3(clamp): str=%d sel=%d | W4(pm6): %d(sat=%v) | W5(bent): ok=%v(st=%d)\n",
		r1.r10.ok, r1.r10.w1_act_status, r1.r10.w1_mm_sure, r1.r10.w2_forage_status, r1.r10.w3_strict_status, r1.r10.w3_selective_st, r1.r10.w4_cbwa_models, r1.r10.w4_cbwa_sat, r1.r10.w5_transmute_ok, r1.r10.w5_transmute_st)

	if json_path != "" {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)

		strings.write_string(&b, "{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"seven-law-minds-v01\",\n")
		fmt.sbprintf(&b, "  \"attempt\": \"a001\",\n")
		fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"review\": \"ai_only_self_audit\",\n")
		fmt.sbprintf(&b, "  \"reactions_ok\": %d,\n", r1.reactions_ok)
		fmt.sbprintf(&b, "  \"det_ok\": %v,\n", det_ok)
		fmt.sbprintf(&b, "  \"all_ok\": %v,\n", r1.all_ok)
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", r1.origin_root)

		strings.write_string(&b, "  \"r01\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"forage_status\": %d, \"forage_winner\": %d, \"forage_spent\": %d, \"forage_cost\": %d, \"forage_quarantined\": %d, \"act_clean_status\": %d, \"act_clean_laws\": %d, \"act_clean_resid\": %d, \"act_raw_status\": %d, \"act_raw_resid\": %d",
			r1.r01.ok, r1.r01.forage_status, r1.r01.forage_winner, r1.r01.forage_spent, r1.r01.forage_cost, r1.r01.forage_quarantined, r1.r01.act_clean_status, r1.r01.act_clean_laws, r1.r01.act_clean_resid, r1.r01.act_raw_status, r1.r01.act_raw_resid)
		strings.write_string(&b, "},\n  \"r02\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"act_laws\": %d, \"act_resid\": %d, \"fwd_mm_sure\": %v, \"fwd_mm_mistakes\": %d, \"fwd_mm_pokes\": %d, \"fwd_mm_face\": \"0x%016x\", \"rev_mm_sure\": %v, \"rev_transmute_ok\": %v, \"rev_transmute_laws\": %d, \"rev_transmute_res\": %d",
			r1.r02.ok, r1.r02.act_laws, r1.r02.act_resid, r1.r02.fwd_mm_sure, r1.r02.fwd_mm_mistakes, r1.r02.fwd_mm_pokes, r1.r02.fwd_mm_face, r1.r02.rev_mm_sure, r1.r02.rev_transmute_ok, r1.r02.rev_transmute_laws, r1.r02.rev_transmute_res)
		strings.write_string(&b, "},\n  \"r03\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"gw_a1_pm\": %d, \"gw_b_pm\": %d, \"gw_vault_on_res_pm\": %d, \"gw_vault_off_res_pm\": %d, \"gw_vault_hits\": %d, \"act_a1_laws\": %d, \"act_b_sheltered\": %d, \"act_b_born\": %d, \"act_a2_woken\": %d, \"act_a2_resid\": %d, \"gw_transmute_ok\": %v, \"gw_transmute_st\": %d",
			r1.r03.ok, r1.r03.gw_a1_pm, r1.r03.gw_b_pm, r1.r03.gw_vault_on_res_pm, r1.r03.gw_vault_off_res_pm, r1.r03.gw_vault_hits, r1.r03.act_a1_laws, r1.r03.act_b_sheltered, r1.r03.act_b_born, r1.r03.act_a2_woken, r1.r03.act_a2_resid, r1.r03.gw_transmute_ok, r1.r03.gw_transmute_st)
		strings.write_string(&b, "},\n  \"r04\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"phi_act\": %d, \"phi_mm\": %d, \"phi_gw\": %d, \"phi_dummy\": %d, \"grand_coalition_v\": %d, \"efficiency_exact\": %v",
			r1.r04.ok, r1.r04.phi_act, r1.r04.phi_mm, r1.r04.phi_gw, r1.r04.phi_dummy, r1.r04.grand_coalition_v, r1.r04.efficiency_exact)
		strings.write_string(&b, "},\n  \"r05\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"graph_fault_code\": %d, \"graph_status\": %d, \"graph_base_l1\": %d, \"graph_repaired_l1\": %d, \"rev_tp_status\": %d, \"rev_tp_stage_idx\": %d, \"rev_tp_repaired_err\": %d, \"forage_verify_st\": %d, \"forage_verify_win\": %d",
			r1.r05.ok, r1.r05.graph_fault_code, r1.r05.graph_status, r1.r05.graph_base_l1, r1.r05.graph_repaired_l1, r1.r05.rev_tp_status, r1.r05.rev_tp_stage_idx, r1.r05.rev_tp_repaired_err, r1.r05.forage_verify_st, r1.r05.forage_verify_win)
		strings.write_string(&b, "},\n  \"r06\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"pm5_models\": %d, \"pm6_models\": %d, \"pm6_xor_sat\": %v, \"unbound_worlds\": %d, \"bound_worlds\": %d, \"nuis_projected\": %d, \"mm_odd_even_sure\": %v, \"cbwa_valid_models\": %d, \"cbwa_contra_models\": %d",
			r1.r06.ok, r1.r06.pm5_models, r1.r06.pm6_models, r1.r06.pm6_xor_sat, r1.r06.unbound_worlds, r1.r06.bound_worlds, r1.r06.nuis_projected, r1.r06.mm_odd_even_sure, r1.r06.cbwa_valid_models, r1.r06.cbwa_contra_models)
		strings.write_string(&b, "},\n  \"r07\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"gw_noisy_acc_pm\": %d, \"mm_sure\": %v, \"mm_mistakes\": %d, \"mm_pokes\": %d, \"mm_face\": \"0x%016x\", \"phi_clean_mm\": %d, \"phi_gw_live\": %d, \"phi_sabotaged\": %d, \"efficiency_exact\": %v",
			r1.r07.ok, r1.r07.gw_noisy_acc_pm, r1.r07.mm_sure, r1.r07.mm_mistakes, r1.r07.mm_pokes, r1.r07.mm_face, r1.r07.phi_clean_mm, r1.r07.phi_gw_live, r1.r07.phi_sabotaged, r1.r07.efficiency_exact)
		strings.write_string(&b, "},\n  \"r08\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"forage_st\": %d, \"forage_quar\": %d, \"act_laws\": %d, \"act_resid\": %d, \"act_woken\": %d, \"gw_acc_pm\": %d, \"mm_sure\": %v, \"mm_mistakes\": %d, \"credit_repaired_l1\": %d, \"credit_shapley_ok\": %v, \"cbwa_consistent_m\": %d, \"cbwa_adversarial_m\": %d, \"provenance_root\": \"0x%016x\"",
			r1.r08.ok, r1.r08.forage_st, r1.r08.forage_quar, r1.r08.act_laws, r1.r08.act_resid, r1.r08.act_woken, r1.r08.gw_acc_pm, r1.r08.mm_sure, r1.r08.mm_mistakes, r1.r08.credit_repaired_l1, r1.r08.credit_shapley_ok, r1.r08.cbwa_consistent_m, r1.r08.cbwa_adversarial_m, r1.r08.provenance_root)
		strings.write_string(&b, "},\n  \"r09\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"abl_forage_on_res\": %d, \"abl_forage_off_res\": %d, \"abl_cbwa_bound\": %d, \"abl_cbwa_unbound\": %d, \"abl_credit_base\": %d, \"abl_credit_repaired\": %d",
			r1.r09.ok, r1.r09.abl_forage_on_res, r1.r09.abl_forage_off_res, r1.r09.abl_cbwa_bound, r1.r09.abl_cbwa_unbound, r1.r09.abl_credit_base, r1.r09.abl_credit_repaired)
		strings.write_string(&b, "},\n  \"r10\": {")
		fmt.sbprintf(&b, "\"ok\": %v, \"w1_act_status\": %d, \"w1_mm_sure\": %v, \"w2_forage_status\": %d, \"w3_strict_status\": %d, \"w3_selective_st\": %d, \"w4_cbwa_models\": %d, \"w4_cbwa_sat\": %v, \"w5_transmute_ok\": %v, \"w5_transmute_st\": %d",
			r1.r10.ok, r1.r10.w1_act_status, r1.r10.w1_mm_sure, r1.r10.w2_forage_status, r1.r10.w3_strict_status, r1.r10.w3_selective_st, r1.r10.w4_cbwa_models, r1.r10.w4_cbwa_sat, r1.r10.w5_transmute_ok, r1.r10.w5_transmute_st)
		strings.write_string(&b, "}\n}\n")

		err := os.write_entire_file(json_path, transmute([]u8)strings.to_string(b))
		if err != nil {
			fmt.eprintf("ERROR writing JSON to %s: %v\n", json_path, err)
			os.exit(2)
		}
	}

	if !det_ok || !r1.all_ok { os.exit(1) }
}
