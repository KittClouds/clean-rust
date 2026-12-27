package main

// ============================================================================
// EPISTEME-A003 · Main CLI Runner
// Runs all 7 N-Tile configurations, emits JSON report + serializes live
// 6-var `Mx ^ y = c` + Anamnesis-Kodi inferred history handoff to Quantum Mind Eye.
// Zero floats, zero `do`, zero `/` or `%` in `cli/main.odin`.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import epi "../src"

main :: proc() {
	out_json := "episteme_report.json"
	out_ho   := "episteme_handoff.txt"
	if len(os.args) >= 2 { out_json = os.args[1] }
	if len(os.args) >= 3 { out_ho   = os.args[2] }

	suite := epi.run_episteme_suite()

	// Emit main JSON
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, `  "campaign": "seven-law-minds-episteme-v01",` + "\n")
	fmt.sbprintf(&sb, `  "attempt": "a003",` + "\n")
	fmt.sbprintf(&sb, `  "standing": "proposed",` + "\n")
	fmt.sbprintf(&sb, `  "qualification": "HOLD",` + "\n")
	fmt.sbprintf(&sb, `  "total_ops": %d,` + "\n", suite.total_ops)
	fmt.sbprintf(&sb, `  "full_beats_baseline": %s,` + "\n", "true" if suite.full_beats_baseline else "false")
	fmt.sbprintf(&sb, `  "empty_court_proven": %s,` + "\n",  "true" if suite.empty_court_proven else "false")
	fmt.sbprintf(&sb, `  "mx_y_c_stratified": %s,` + "\n",   "true" if suite.mx_y_c_stratified else "false")
	fmt.sbprintf(&sb, `  "zero_priv_credit_ok": %s,` + "\n", "true" if suite.zero_priv_credit_ok else "false")
	fmt.sbprintf(&sb, `  "multi_cbwa_gain_ok": %s,` + "\n",  "true" if suite.multi_cbwa_gain_ok else "false")
	strings.write_string(&sb, `  "configs": [` + "\n")

	for c, i in suite.configs {
		if i > 0 { strings.write_string(&sb, ",\n") }
		fmt.sbprintf(&sb, `    {{"name":"%s","tiles":%d,"cbwas":%d,"cbwa_percept":%s,"cbwa_court":%s,"cbwa_credit":%s,"qst_tick":%d,"qst_lag":%d,"dyn_budget":%d,"forage_spent":%d,"poison_leaked":%d,"apate_caught":%d,"holo_found":%s,"act_a1_l1":%d,"act_b_l1":%d,"act_a2_l1":%d,"act_a2_woken":%d,"gw_a1_pm":%d,"gw_b_pm":%d,"gw_a2_pm":%d,"empty_abstain":%s,"empty_false_locks":%d,"echo_renew":%d,"echo_deny":%d,"cbwa_percept_w":%d,"cbwa_a_6v":%d,"cbwa_same_j_sat":%s,"cbwa_strat_12v":%d,"cbwa_cred_ok":%s,"anam_ok":%s,"anyonica_diff":%s,"cred_corr_l1":%d,"cred_rep_l1":%d,"post_real_ok":%s,"phi_act":%d,"phi_for":%d,"phi_gw":%d,"phi_mm":%d,"pass":%s}}`,
			c.name, c.active_tiles_n, c.cbwa_count,
			"true" if c.cbwa_percept else "false",
			"true" if c.cbwa_court else "false",
			"true" if c.cbwa_credit else "false",
			c.qst_detected_shift_tick, c.qst_shift_lag, c.jesternomics_dyn_budget,
			c.forage_a1_spent, c.poison_leaked_to_act, c.apate_liars_caught,
			"true" if c.holo_zero_priv_found else "false",
			c.act_a1_unseen_l1, c.act_b_unseen_l1, c.act_a2_unseen_l1, c.act_a2_woken,
			c.gw_a1_acc_pm, c.gw_b_acc_pm, c.gw_a2_resurr_pm,
			"true" if c.empty_court_abstained else "false", c.empty_court_false_locks,
			c.echo_lease_renewals, c.echo_lease_denials,
			c.cbwa_percept_worlds, c.cbwa_court_a_models,
			"true" if c.cbwa_court_same_j_sat else "false", c.cbwa_court_strat_models,
			"true" if c.cbwa_credit_worlds_ok else "false",
			"true" if c.anamnesis_inferred_ok else "false",
			"true" if c.anyonica_order_diff else "false",
			c.credit_corr_l1, c.credit_repaired_l1,
			"true" if c.post_verify_real_world else "false",
			c.shapley_phi_act, c.shapley_phi_forage, c.shapley_phi_gw, c.shapley_phi_mm,
			"true" if c.overall_pass else "false",
		)
	}
	strings.write_string(&sb, "\n  ]\n}\n")

	if os.write_entire_file(out_json, transmute([]u8)strings.to_string(sb)) != nil { os.exit(1) }

	// Emit full 6-var Mx ^ y = c handoff from CFG_6_FULL_EPISTEME_ECOLOGY
	ho := suite.configs[6].handoff
	hsb: strings.Builder
	strings.builder_init(&hsb)
	defer strings.builder_destroy(&hsb)
	fmt.sbprintf(&hsb, "%d %d %d\n", ho.n_vars, ho.n_rel_a, ho.n_rel_a + 1)
	for i in 0 ..< int(ho.n_rel_a) {
		fmt.sbprintf(&hsb, "A %d %d %d\n", ho.rows_a[i], ho.rhs_a[i], ho.jur_a[i])
	}
	// Mixed system on 6 vars: all 3 full relations of A (inferred hist=1) + conflicting row 2 of B (inferred hist=2)!
	for i in 0 ..< int(ho.n_rel_a) {
		fmt.sbprintf(&hsb, "M %d %d %d\n", ho.rows_a[i], ho.rhs_a[i], ho.inferred_hist[0])
	}
	fmt.sbprintf(&hsb, "M %d %d %d\n", ho.rows_b[2], ho.rhs_b[2], ho.inferred_hist[2])

	if os.write_entire_file(out_ho, transmute([]u8)strings.to_string(hsb)) != nil { os.exit(1) }

	r6 := suite.configs[6]
	fmt.printf("EPISTEME_A003: full_pass=%v empty_court=%v mx_y_c_strat=%v cbwas=%d tiles=%d ops=%d\n",
		r6.overall_pass, suite.empty_court_proven, suite.mx_y_c_stratified, r6.cbwa_count, r6.active_tiles_n, suite.total_ops)
}
