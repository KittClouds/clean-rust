package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import slm2 "../src"

write_org_json :: proc(b: ^strings.Builder, r: ^slm2.Organism_Report) {
	strings.write_string(b, "{")
	fmt.sbprintf(b, "\"name\":\"%s\",\"forage_a1_status\":%d,\"forage_a1_winner\":%d,\"forage_a1_spent\":%d,\"forage_a1_cost\":%d,\"forage_a1_quar\":%d,\"forage_a1_trace_obs\":%d,\"forage_a1_poison_leaked\":%d,\"act_a1_laws\":%d,\"act_a1_resid\":%d,\"act_a1_unseen_l1\":%d,\"act_b_sheltered\":%d,\"act_b_unseen_l1\":%d,\"act_a2_woken\":%d,\"act_a2_ops\":%d,\"act_a2_unseen_l1\":%d,\"gw_a1_acc_pm\":%d,\"gw_b_acc_pm\":%d,\"gw_a2_resurr_pm\":%d,\"gw_vault_hits\":%d,\"mm_gw_a_sure_wires\":%d,\"mm_gw_a_mistakes\":%d,\"mm_gw_a_face\":\"0x%016x\",\"mm_gw_b_sure_wires\":%d,\"mm_gw_b_mistakes\":%d,\"mm_gw_b_face\":\"0x%016x\",\"mm_act_sure\":%v,\"mm_act_mistakes\":%d,\"cbwa_extracted_eqs\":%d,\"cbwa_reg_a_models\":%d,\"cbwa_mixed_ab_models\":%d,\"cbwa_mixed_ab_sat\":%v,\"cbwa_sensor_worlds\":%d,\"shapley_phi_act\":%d,\"shapley_phi_mm\":%d,\"shapley_phi_gw\":%d,\"shapley_phi_forage\":%d,\"shapley_grand_v\":%d,\"shapley_eff_exact\":%v,\"graph_built_from_act\":%v,\"graph_corrupted_l1\":%d,\"graph_post_repair_l1\":%d,\"graph_fault_code\":%d,\"forage_post_verify_st\":%d,\"forage_post_verify_ok\":%v,\"origin_root\":\"0x%016x\"",
		r.name, r.forage_a1_status, r.forage_a1_winner, r.forage_a1_spent, r.forage_a1_cost, r.forage_a1_quar, r.forage_a1_trace_obs, r.forage_a1_poison_leaked,
		r.act_a1_laws, r.act_a1_resid, r.act_a1_unseen_l1, r.act_b_sheltered, r.act_b_unseen_l1, r.act_a2_woken, r.act_a2_ops, r.act_a2_unseen_l1,
		r.gw_a1_acc_pm, r.gw_b_acc_pm, r.gw_a2_resurr_pm, r.gw_vault_hits,
		r.mm_gw_a_sure_wires, r.mm_gw_a_mistakes, r.mm_gw_a_face, r.mm_gw_b_sure_wires, r.mm_gw_b_mistakes, r.mm_gw_b_face, r.mm_act_sure, r.mm_act_mistakes,
		r.cbwa_extracted_eqs, r.cbwa_reg_a_models, r.cbwa_mixed_ab_models, r.cbwa_mixed_ab_sat, r.cbwa_sensor_worlds,
		r.shapley_phi_act, r.shapley_phi_mm, r.shapley_phi_gw, r.shapley_phi_forage, r.shapley_grand_v, r.shapley_eff_exact,
		r.graph_built_from_act, r.graph_corrupted_l1, r.graph_post_repair_l1, r.graph_fault_code, r.forage_post_verify_st, r.forage_post_verify_ok, r.origin_root)
	strings.write_string(b, "}")
}

print_org :: proc(r: ^slm2.Organism_Report) {
	fmt.printf("  %-18s | FL(q=%d,leak=%d,obs=%d) | ACT(A1_L1=%d,sh=%d,wok=%d,ops=%d,A2_L1=%d) | GW(A1=%d,B=%d,A2=%d,vh=%d) | MM(A=%d/3,B=%d/3) | CBWA(eq=%d,A=%d,mix=%d,w=%d) | CRED(L1:%d->%d,fv=%v)\n",
		r.name, r.forage_a1_quar, r.forage_a1_poison_leaked, r.forage_a1_trace_obs,
		r.act_a1_unseen_l1, r.act_b_sheltered, r.act_a2_woken, r.act_a2_ops, r.act_a2_unseen_l1,
		r.gw_a1_acc_pm, r.gw_b_acc_pm, r.gw_a2_resurr_pm, r.gw_vault_hits,
		r.mm_gw_a_sure_wires, r.mm_gw_b_sure_wires,
		r.cbwa_extracted_eqs, r.cbwa_reg_a_models, r.cbwa_mixed_ab_models, r.cbwa_sensor_worlds,
		r.graph_corrupted_l1, r.graph_post_repair_l1, r.forage_post_verify_ok)
}

main :: proc() {
	json_path := ""
	handoff_path := ""
	args := os.args
	for i := 1; i < len(args); i += 1 {
		if args[i] == "--json" && i + 1 < len(args) {
			json_path = args[i + 1]; i += 1
		} else if args[i] == "--handoff" && i + 1 < len(args) {
			handoff_path = args[i + 1]; i += 1
		}
	}

	t0 := time.tick_now()
	s1 := slm2.run_seven_law_minds_a002()
	dt_ms := time.duration_milliseconds(time.tick_since(t0))
	s2 := slm2.run_seven_law_minds_a002()
	det_ok := (s1.origin_root == s2.origin_root && s1.a0_full.origin_root == s2.a0_full.origin_root)

	fmt.printf("=== SEVEN-LAW-MINDS-A002: Single-World Autonomous Organism + 6 Causal Ablations ===\n")
	fmt.printf("Standing: proposed | Qualification: HOLD | Review: ai_only_self_audit\n")
	fmt.printf("Gates OK: %d/7 | det_ok=%v | all_ok=%v | elapsed=%.2f ms | origin_root=0x%016x\n\n",
		s1.gates_ok, det_ok, s1.all_ok, dt_ms, s1.origin_root)

	print_org(&s1.a0_full)
	print_org(&s1.a1_no_quar)
	print_org(&s1.a2_no_shlt)
	print_org(&s1.a3_no_vlt)
	print_org(&s1.a4_no_mim)
	print_org(&s1.a5_no_cred)
	print_org(&s1.a6_no_bind)

	fmt.printf("\n  A0 Live Shapley on World W: phi=[ACT:%d, MM:%d, GW:%d, FORAGE:%d] grand_v=%d eff_exact=%v\n",
		s1.a0_full.shapley_phi_act, s1.a0_full.shapley_phi_mm, s1.a0_full.shapley_phi_gw, s1.a0_full.shapley_phi_forage,
		s1.a0_full.shapley_grand_v, s1.a0_full.shapley_eff_exact)
	fmt.printf("  A0 Live Mimesis-Extracted GF(2) Eqs -> CBWA/Eye: A=[(%d,%d),(%d,%d),(%d,%d)] MIX=[(%d,%d,h=%d),(%d,%d,h=%d),(%d,%d,h=%d)]\n",
		s1.a0_full.handoff.rows_a[0], s1.a0_full.handoff.rhs_a[0],
		s1.a0_full.handoff.rows_a[1], s1.a0_full.handoff.rhs_a[1],
		s1.a0_full.handoff.rows_a[2], s1.a0_full.handoff.rhs_a[2],
		s1.a0_full.handoff.rows_mix[0], s1.a0_full.handoff.rhs_mix[0], s1.a0_full.handoff.hist_mix[0],
		s1.a0_full.handoff.rows_mix[1], s1.a0_full.handoff.rhs_mix[1], s1.a0_full.handoff.hist_mix[1],
		s1.a0_full.handoff.rows_mix[2], s1.a0_full.handoff.rhs_mix[2], s1.a0_full.handoff.hist_mix[2])

	// Write serialized live Mimesis-extracted GF(2) handoff for companion Quantum Mind Eye!
	if handoff_path != "" {
		hb: strings.Builder
		strings.builder_init(&hb)
		defer strings.builder_destroy(&hb)
		ho := &s1.a0_full.handoff
		fmt.sbprintf(&hb, "%d %d %d\n", ho.n_vars, ho.n_eq_a, ho.n_eq_mix)
		for i in 0 ..< int(ho.n_eq_a) {
			fmt.sbprintf(&hb, "A %d %d 1\n", ho.rows_a[i], ho.rhs_a[i])
		}
		for i in 0 ..< int(ho.n_eq_mix) {
			fmt.sbprintf(&hb, "M %d %d %d\n", ho.rows_mix[i], ho.rhs_mix[i], ho.hist_mix[i])
		}
		err_h := os.write_entire_file(handoff_path, transmute([]u8)strings.to_string(hb))
		if err_h != nil {
			fmt.eprintf("ERROR writing handoff to %s: %v\n", handoff_path, err_h)
			os.exit(2)
		}
	}

	if json_path != "" {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)
		strings.write_string(&b, "{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"seven-law-minds-v01\",\n")
		fmt.sbprintf(&b, "  \"attempt\": \"a002\",\n")
		fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"review\": \"ai_only_self_audit\",\n")
		fmt.sbprintf(&b, "  \"gates_ok\": %d,\n", s1.gates_ok)
		fmt.sbprintf(&b, "  \"det_ok\": %v,\n", det_ok)
		fmt.sbprintf(&b, "  \"all_ok\": %v,\n", s1.all_ok)
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", s1.origin_root)
		strings.write_string(&b, "  \"a0_full\": ");    write_org_json(&b, &s1.a0_full);    strings.write_string(&b, ",\n")
		strings.write_string(&b, "  \"a1_no_quar\": "); write_org_json(&b, &s1.a1_no_quar); strings.write_string(&b, ",\n")
		strings.write_string(&b, "  \"a2_no_shlt\": "); write_org_json(&b, &s1.a2_no_shlt); strings.write_string(&b, ",\n")
		strings.write_string(&b, "  \"a3_no_vlt\": ");  write_org_json(&b, &s1.a3_no_vlt);  strings.write_string(&b, ",\n")
		strings.write_string(&b, "  \"a4_no_mim\": ");  write_org_json(&b, &s1.a4_no_mim);  strings.write_string(&b, ",\n")
		strings.write_string(&b, "  \"a5_no_cred\": "); write_org_json(&b, &s1.a5_no_cred); strings.write_string(&b, ",\n")
		strings.write_string(&b, "  \"a6_no_bind\": "); write_org_json(&b, &s1.a6_no_bind); strings.write_string(&b, "\n}\n")
		err := os.write_entire_file(json_path, transmute([]u8)strings.to_string(b))
		if err != nil {
			fmt.eprintf("ERROR writing JSON to %s: %v\n", json_path, err)
			os.exit(2)
		}
	}

	if !det_ok || !s1.all_ok { os.exit(1) }
}
