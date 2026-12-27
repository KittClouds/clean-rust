package episteme_a001_cli

import "core:fmt"
import "core:os"
import "core:strings"
import ep "../src"

bstr :: proc(b: bool) -> string {
	return "true" if b else "false"
}

write_lw_json :: proc(b: ^strings.Builder, r: ep.Lying_World_Run) {
	strings.write_string(b, "{")
	fmt.sbprintf(b, "\"name\":\"%s\",\"n_cbwa\":%d,\"n_qst\":%d,", r.name, r.n_cbwa, r.n_qst)
	fmt.sbprintf(b, "\"l1_lying_pins_quar\":%d,\"l1_act_unseen_l1\":%d,", r.l1_lying_pins_quar, r.l1_act_unseen_l1)
	fmt.sbprintf(b, "\"l1_poison_blocked\":%s,\"l1_gw_post_poison_pm\":%d,", bstr(r.l1_poison_blocked), r.l1_gw_post_poison_pm)
	fmt.sbprintf(b, "\"l1_auto_revoked\":%s,\"l1_auto_reauthed\":%s,\"l1_homeo_drift\":%d,", bstr(r.l1_auto_revoked), bstr(r.l1_auto_reauthed), r.l1_homeo_drift)
	fmt.sbprintf(b, "\"l1_qst_deception_pm\":%d,\"l1_retro_worlds_start\":%d,\"l1_retro_worlds_end\":%d,", r.l1_qst_deception_pm, r.l1_retro_worlds_start, r.l1_retro_worlds_end)
	fmt.sbprintf(b, "\"l2_tied_worlds_seen\":%d,\"l2_abstained_honestly\":%s,\"l2_false_cert\":%s,\"l2_belnap_verdict\":%d,", r.l2_tied_worlds_seen, bstr(r.l2_abstained_honestly), bstr(r.l2_false_cert), r.l2_belnap_verdict)
	fmt.sbprintf(b, "\"live_activations\":%d", r.live_activations)
	strings.write_string(b, "}")
}

main :: proc() {
	json_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--json" && i + 1 < len(os.args) {
			json_path = os.args[i + 1]
			i += 1
		}
	}

	rep := ep.run_episteme_a001()

	fmt.printf("EPISTEME-A001 · 8-Campaign Epistemic & Counterfactual Architecture (proposed / HOLD)\n")
	fmt.printf("======================================================================================\n")
	fmt.printf("E01 ACULEUS      ok=%v  init_st=%d  jester_diff=%d  qseed_ok=%v(dim=%d)  post_st=%d(w=%d)  act_resid=%d->%d\n",
		rep.e01.ok, rep.e01.init_forage_status, rep.e01.jester_diff_witness, rep.e01.qseed_verified, rep.e01.qseed_dim_tag,
		rep.e01.post_forage_status, rep.e01.post_forage_winner, rep.e01.act_resid_before, rep.e01.act_resid_after)
	fmt.printf("E02 PROGNOSIS    ok=%v  never=%dpm  naive=%dpm(ambush=%v)  robust=%dpm(rb=%d,extra=%d)  shapley_echo=%d(eff=%v)\n",
		rep.e02.ok, rep.e02.never_echo_acc_pm, rep.e02.naive_echo_acc_pm, rep.e02.naive_sleep_ambush,
		rep.e02.robust_echo_acc_pm, rep.e02.robust_rollbacks, rep.e02.robust_evals_extra, rep.e02.shapley_phi_echo, rep.e02.shapley_eff_exact)
	fmt.printf("E03 RETROGNOSIS  ok=%v  fiber=%d(st=%d)  minimax=%d(g=%d,f=%d)  cbwa1x=%d  cbwa2x=%d->%d  unres_st=%d\n",
		rep.e03.ok, rep.e03.fiber_count, rep.e03.fiber_status, rep.e03.minimax_exact_d, rep.e03.minimax_greedy_d, rep.e03.minimax_fixed_d,
		rep.e03.cbwa_1x_worlds, rep.e03.cbwa_2x_before_q, rep.e03.cbwa_2x_after_q, rep.e03.unresolvable_status)
	fmt.printf("E04 MENDACIUM    ok=%v  qst_noise=%dpm(v2=%dpm,saved=%d)  shift=%dpm  tied4=%d  cbwa=%d  v3_wrong=%d  shield_wrong=%d\n",
		rep.e04.ok, rep.e04.qst_noise_acc_pm, rep.e04.qst_v2_noise_acc_pm, rep.e04.qst_transforms_saved,
		rep.e04.qst_shift_acc_pm, rep.e04.apate_tied_keys, rep.e04.cbwa_ambig_worlds, rep.e04.v3_attack_wrong_sides, rep.e04.shield_attack_wrong)
	fmt.printf("E05 CHRONOTOPIA  ok=%v  ising_nc=%v(rev=%v)  q8_ab=%d,ba=%d(camo=%d,inv=%v)  z256_lost=%v  mm_sure=%v(err=%d,pokes=%d)\n",
		rep.e05.ok, rep.e05.ising_ab_ne_ba, rep.e05.ising_reverse_exact, rep.e05.q8_ab_holonomy, rep.e05.q8_ba_holonomy,
		rep.e05.q8_camo_mutated, rep.e05.q8_gauge_inv_ok, rep.e05.comm_ctrl_lost_order, rep.e05.mm_order_sure, rep.e05.mm_order_mistakes, rep.e05.mm_order_pokes)
	fmt.printf("E06 JURISDICTION ok=%v  revoke_t=%d  reauth_t=%d  ret_b=%v  auth_b=%v  auth_a2=%v  drift=%d  mw_alarms=%d  a2_acc=%dpm\n",
		rep.e06.ok, rep.e06.revoke_tick, rep.e06.reauth_tick, rep.e06.retained_during_b, rep.e06.authorized_during_b,
		rep.e06.authorized_after_a2, rep.e06.homeo_drift_max, rep.e06.mw_alarms, rep.e06.a2_zero_relearn_acc)
	fmt.printf("E07 ECONOMIA     ok=%v  jn2_B=%d  always=%d  never=%d  pqd=%d(skip=%d,int=%d,abs=%d)  forage_saved=%d\n",
		rep.e07.ok, rep.e07.jn2_core_bytes, rep.e07.always_net_utility, rep.e07.never_net_utility, rep.e07.pqd_net_utility,
		rep.e07.pqd_calm_skipped, rep.e07.pqd_storm_intervened, rep.e07.pqd_trap_abstained, rep.e07.forage_cost_saved)
	fmt.printf("E08 LYING WORLD  ok=%v  n2_beats_n1=%v\n", rep.e08.ok, rep.e08.n2_beats_n1)
	fmt.printf("    N1 (%s): quar=%d act_l1=%d gw=%dpm qst=%dpm retro=%d->%d | L2 tied=%d abstain=%v false_cert=%v belnap=%d acts=%d\n",
		rep.e08.n1_minimal.name, rep.e08.n1_minimal.l1_lying_pins_quar, rep.e08.n1_minimal.l1_act_unseen_l1,
		rep.e08.n1_minimal.l1_gw_post_poison_pm, rep.e08.n1_minimal.l1_qst_deception_pm,
		rep.e08.n1_minimal.l1_retro_worlds_start, rep.e08.n1_minimal.l1_retro_worlds_end,
		rep.e08.n1_minimal.l2_tied_worlds_seen, rep.e08.n1_minimal.l2_abstained_honestly,
		rep.e08.n1_minimal.l2_false_cert, rep.e08.n1_minimal.l2_belnap_verdict, rep.e08.n1_minimal.live_activations)
	fmt.printf("    N2 (%s): quar=%d act_l1=%d gw=%dpm qst=%dpm retro=%d->%d | L2 tied=%d abstain=%v false_cert=%v belnap=%d acts=%d\n",
		rep.e08.n2_multi_tile.name, rep.e08.n2_multi_tile.l1_lying_pins_quar, rep.e08.n2_multi_tile.l1_act_unseen_l1,
		rep.e08.n2_multi_tile.l1_gw_post_poison_pm, rep.e08.n2_multi_tile.l1_qst_deception_pm,
		rep.e08.n2_multi_tile.l1_retro_worlds_start, rep.e08.n2_multi_tile.l1_retro_worlds_end,
		rep.e08.n2_multi_tile.l2_tied_worlds_seen, rep.e08.n2_multi_tile.l2_abstained_honestly,
		rep.e08.n2_multi_tile.l2_false_cert, rep.e08.n2_multi_tile.l2_belnap_verdict, rep.e08.n2_multi_tile.live_activations)
	fmt.printf("SUMMARY: passed=%d/8  all_ok=%v  origin_root=0x%016x\n", rep.passed_cnt, rep.all_ok, rep.origin_root)

	if json_path != "" {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)

		strings.write_string(&b, "{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"episteme-a001\",\n")
		fmt.sbprintf(&b, "  \"standing\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"passed_cnt\": %d,\n", rep.passed_cnt)
		fmt.sbprintf(&b, "  \"all_ok\": %s,\n", bstr(rep.all_ok))
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

		strings.write_string(&b, "  \"e01\": {")
		fmt.sbprintf(&b, "\"init_forage_status\":%d,\"jester_diff_witness\":%d,\"qseed_verified\":%s,\"qseed_dim_tag\":%d,\"post_forage_status\":%d,\"post_forage_winner\":%d,\"act_resid_before\":%d,\"act_resid_after\":%d,\"act_laws_after\":%d,\"ok\":%s",
			rep.e01.init_forage_status, rep.e01.jester_diff_witness, bstr(rep.e01.qseed_verified), rep.e01.qseed_dim_tag,
			rep.e01.post_forage_status, rep.e01.post_forage_winner, rep.e01.act_resid_before, rep.e01.act_resid_after, rep.e01.act_laws_after, bstr(rep.e01.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"e02\": {")
		fmt.sbprintf(&b, "\"never_echo_acc_pm\":%d,\"naive_sleep_ambush\":%s,\"naive_echo_acc_pm\":%d,\"robust_echo_acc_pm\":%d,\"robust_rollbacks\":%d,\"robust_evals_extra\":%d,\"shapley_phi_echo\":%d,\"shapley_eff_exact\":%s,\"ok\":%s",
			rep.e02.never_echo_acc_pm, bstr(rep.e02.naive_sleep_ambush), rep.e02.naive_echo_acc_pm, rep.e02.robust_echo_acc_pm,
			rep.e02.robust_rollbacks, rep.e02.robust_evals_extra, rep.e02.shapley_phi_echo, bstr(rep.e02.shapley_eff_exact), bstr(rep.e02.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"e03\": {")
		fmt.sbprintf(&b, "\"true_origin\":%d,\"erased_bits\":%d,\"fiber_count\":%d,\"fiber_status\":%d,\"minimax_exact_d\":%d,\"minimax_greedy_d\":%d,\"minimax_fixed_d\":%d,\"cbwa_1x_worlds\":%d,\"cbwa_2x_before_q\":%d,\"cbwa_2x_after_q\":%d,\"unresolvable_status\":%d,\"ok\":%s",
			rep.e03.true_origin, rep.e03.erased_bits, rep.e03.fiber_count, rep.e03.fiber_status,
			rep.e03.minimax_exact_d, rep.e03.minimax_greedy_d, rep.e03.minimax_fixed_d,
			rep.e03.cbwa_1x_worlds, rep.e03.cbwa_2x_before_q, rep.e03.cbwa_2x_after_q, rep.e03.unresolvable_status, bstr(rep.e03.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"e04\": {")
		fmt.sbprintf(&b, "\"qst_noise_acc_pm\":%d,\"qst_v2_noise_acc_pm\":%d,\"qst_shift_acc_pm\":%d,\"qst_transforms_saved\":%d,\"apate_four_ways_mask\":%d,\"apate_tied_keys\":%d,\"cbwa_ambig_worlds\":%d,\"jester_indist_blocked\":%s,\"v3_attack_wrong_sides\":%d,\"shield_attack_wrong\":%d,\"ok\":%s",
			rep.e04.qst_noise_acc_pm, rep.e04.qst_v2_noise_acc_pm, rep.e04.qst_shift_acc_pm, rep.e04.qst_transforms_saved,
			rep.e04.apate_four_ways_mask, rep.e04.apate_tied_keys, rep.e04.cbwa_ambig_worlds, bstr(rep.e04.jester_indist_blocked),
			rep.e04.v3_attack_wrong_sides, rep.e04.shield_attack_wrong, bstr(rep.e04.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"e05\": {")
		fmt.sbprintf(&b, "\"ising_ab_ne_ba\":%s,\"ising_unit_norm_ok\":%s,\"ising_reverse_exact\":%s,\"q8_ab_holonomy\":%d,\"q8_ba_holonomy\":%d,\"q8_non_abelian_ok\":%s,\"q8_camo_mutated\":%d,\"q8_gauge_inv_ok\":%s,\"comm_ctrl_lost_order\":%s,\"mm_order_sure\":%s,\"mm_order_mistakes\":%d,\"mm_order_pokes\":%d,\"ok\":%s",
			bstr(rep.e05.ising_ab_ne_ba), bstr(rep.e05.ising_unit_norm_ok), bstr(rep.e05.ising_reverse_exact),
			rep.e05.q8_ab_holonomy, rep.e05.q8_ba_holonomy, bstr(rep.e05.q8_non_abelian_ok),
			rep.e05.q8_camo_mutated, bstr(rep.e05.q8_gauge_inv_ok), bstr(rep.e05.comm_ctrl_lost_order),
			bstr(rep.e05.mm_order_sure), rep.e05.mm_order_mistakes, rep.e05.mm_order_pokes, bstr(rep.e05.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"e06\": {")
		fmt.sbprintf(&b, "\"revoke_tick\":%d,\"reauth_tick\":%d,\"retained_during_b\":%s,\"authorized_during_b\":%s,\"authorized_after_a2\":%s,\"homeo_drift_max\":%d,\"mw_alarms\":%d,\"a2_zero_relearn_acc\":%d,\"ok\":%s",
			rep.e06.revoke_tick, rep.e06.reauth_tick, bstr(rep.e06.retained_during_b), bstr(rep.e06.authorized_during_b),
			bstr(rep.e06.authorized_after_a2), rep.e06.homeo_drift_max, rep.e06.mw_alarms, rep.e06.a2_zero_relearn_acc, bstr(rep.e06.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"e07\": {")
		fmt.sbprintf(&b, "\"jn2_core_bytes\":%d,\"always_net_utility\":%d,\"never_net_utility\":%d,\"pqd_net_utility\":%d,\"pqd_calm_skipped\":%d,\"pqd_storm_intervened\":%d,\"pqd_trap_abstained\":%d,\"forage_cost_saved\":%d,\"shapley_eff_exact\":%s,\"ok\":%s",
			rep.e07.jn2_core_bytes, rep.e07.always_net_utility, rep.e07.never_net_utility, rep.e07.pqd_net_utility,
			rep.e07.pqd_calm_skipped, rep.e07.pqd_storm_intervened, rep.e07.pqd_trap_abstained, rep.e07.forage_cost_saved, bstr(rep.e07.shapley_eff_exact), bstr(rep.e07.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"e08\": {\n    \"n1_minimal\": ")
		write_lw_json(&b, rep.e08.n1_minimal)
		strings.write_string(&b, ",\n    \"n2_multi_tile\": ")
		write_lw_json(&b, rep.e08.n2_multi_tile)
		fmt.sbprintf(&b, ",\n    \"n2_beats_n1\": %s,\n    \"ok\": %s\n  }\n", bstr(rep.e08.n2_beats_n1), bstr(rep.e08.ok))
		strings.write_string(&b, "}\n")

		_ = os.write_entire_file(json_path, transmute([]u8)strings.to_string(b))
	}

	if !rep.all_ok {
		os.exit(1)
	}
}
