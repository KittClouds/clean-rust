package metaplastica_a001_cli

import "core:fmt"
import "core:os"
import "core:strings"
import mp "../src"

bstr :: proc(b: bool) -> string { return "true" if b else "false" }

write_mp2_sched :: proc(b: ^strings.Builder, s: mp.MP2_Schedule_Stats) {
	strings.write_string(b, "{")
	fmt.sbprintf(b, "\"t1_retention_pm\":%d,\"t3_transfer_pm\":%d,\"k_conflict_12\":%d,\"k_coop_13\":%d,\"auth_12_final\":%d,\"auth_13_final\":%d,\"rent_burned\":%d,\"cross_bleeds\":%d,\"max_ledger_err\":%d",
		s.t1_retention_pm, s.t3_transfer_pm, s.k_conflict_12, s.k_coop_13, s.auth_12_final, s.auth_13_final, s.rent_burned, s.cross_bleeds, s.max_ledger_err)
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

	rep := mp.run_metaplastica_a001()

	fmt.printf("METAPLASTICA-A001 · The Algebra of Plasticity (proposed / HOLD)\n")
	fmt.printf("================================================================\n")
	fmt.printf("CORE_BYTES: %d B (<= 65,536 B strict charged budget)\n", rep.core_bytes)
	fmt.printf("MP1 OBSxTIME   ok=%v  rigid(AB=%d,BA=%d,delta=%d)  fragile(AB=%d,dmg=%d,zT=%d | BA=%d,dmg=%d | delta=%d)\n",
		rep.mp1.ok, rep.mp1.rigid_ab_acc_pm, rep.mp1.rigid_ba_acc_pm, rep.mp1.rigid_comm_delta_pm,
		rep.mp1.frag_ab_acc_pm, rep.mp1.frag_ab_damage, rep.mp1.frag_ab_term_scar,
		rep.mp1.frag_ba_acc_pm, rep.mp1.frag_ba_damage, rep.mp1.frag_comm_delta_pm)
	fmt.printf("MP2 GOVxTOPO   ok=%v  winner=%d  comm_nz=%v  parasitic_scar=%v\n",
		rep.mp2.ok, rep.mp2.interleaved_winner, rep.mp2.comm_nonzero, rep.mp2.s2_parasitic_scar)
	fmt.printf("    S1(gov->topo): T1=%dpm T3=%dpm K12=%d K13=%d A12=%d bleeds=%d rent=%d led_err=%d\n",
		rep.mp2.gov_then_topo.t1_retention_pm, rep.mp2.gov_then_topo.t3_transfer_pm,
		rep.mp2.gov_then_topo.k_conflict_12, rep.mp2.gov_then_topo.k_coop_13, rep.mp2.gov_then_topo.auth_12_final,
		rep.mp2.gov_then_topo.cross_bleeds, rep.mp2.gov_then_topo.rent_burned, rep.mp2.gov_then_topo.max_ledger_err)
	fmt.printf("    S2(topo->gov): T1=%dpm T3=%dpm K12=%d K13=%d A12=%d bleeds=%d rent=%d led_err=%d\n",
		rep.mp2.topo_then_gov.t1_retention_pm, rep.mp2.topo_then_gov.t3_transfer_pm,
		rep.mp2.topo_then_gov.k_conflict_12, rep.mp2.topo_then_gov.k_coop_13, rep.mp2.topo_then_gov.auth_12_final,
		rep.mp2.topo_then_gov.cross_bleeds, rep.mp2.topo_then_gov.rent_burned, rep.mp2.topo_then_gov.max_ledger_err)
	fmt.printf("    S3(gov||topo): T1=%dpm T3=%dpm K12=%d K13=%d A12=%d bleeds=%d rent=%d led_err=%d\n",
		rep.mp2.interleaved.t1_retention_pm, rep.mp2.interleaved.t3_transfer_pm,
		rep.mp2.interleaved.k_conflict_12, rep.mp2.interleaved.k_coop_13, rep.mp2.interleaved.auth_12_final,
		rep.mp2.interleaved.cross_bleeds, rep.mp2.interleaved.rent_burned, rep.mp2.interleaved.max_ledger_err)
	fmt.printf("MP3 CLADDING   ok=%v  unclad(C0=%d,C1=%d,inf=%d)  clad(C0=%d,C1=%d,clean=%dpm,err=%d)  siege(d3K2=%d,d2K24=%d,cliff=%v)\n",
		rep.mp3.ok, rep.mp3.unclad_c0_cancer, rep.mp3.unclad_c1_cancer, rep.mp3.unclad_infect_execs,
		rep.mp3.clad_c0_cancer, rep.mp3.clad_c1_cancer, rep.mp3.clad_c1_clean_pm, rep.mp3.clad_max_ledger_err,
		rep.mp3.siege_d3_k2_c1_cancer, rep.mp3.siege_d2_k24_c1_cancer, rep.mp3.breach_cliff_found)
	fmt.printf("MP4 DEV_LAW    ok=%v  hyp_ob=%v(pruned_valid=%d)  cf_ref=%v  ver_frag=%v  frag_pruned=%v  rigid_ok=%v  retract_ok=%v\n",
		rep.mp4.ok, rep.mp4.hyp_initial_overbroad, rep.mp4.hyp_pruned_valid_rigid, rep.mp4.cf_refuted_overbroad,
		rep.mp4.verified_scope_fragile, rep.mp4.fragile_bad_pruned, rep.mp4.rigid_both_allowed, rep.mp4.retracted_restored)
	fmt.printf("MP5 NULL_CTRL  ok=%v  eo=0x%02x  oe=0x%02x  exact_comm=%v  false_flags=%d\n",
		rep.mp5.ok, rep.mp5.even_then_odd_state, rep.mp5.odd_then_even_state, rep.mp5.exact_commute, rep.mp5.false_noncomm_flags)
	fmt.printf("SUMMARY: passed=%d/5  all_ok=%v  origin_root=0x%016x\n", rep.passed_cnt, rep.all_ok, rep.origin_root)

	if json_path != "" {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)

		strings.write_string(&b, "{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"metaplastica-a001\",\n")
		fmt.sbprintf(&b, "  \"standing\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"core_bytes\": %d,\n", rep.core_bytes)
		fmt.sbprintf(&b, "  \"passed_cnt\": %d,\n", rep.passed_cnt)
		fmt.sbprintf(&b, "  \"all_ok\": %s,\n", bstr(rep.all_ok))
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

		strings.write_string(&b, "  \"mp1\": {")
		fmt.sbprintf(&b, "\"rigid_ab_acc_pm\":%d,\"rigid_ba_acc_pm\":%d,\"rigid_ab_damage\":%d,\"rigid_ba_damage\":%d,\"rigid_comm_delta_pm\":%d,\"frag_ab_acc_pm\":%d,\"frag_ba_acc_pm\":%d,\"frag_ab_damage\":%d,\"frag_ba_damage\":%d,\"frag_ab_term_scar\":%d,\"frag_comm_delta_pm\":%d,\"masked_noncomm_ok\":%s,\"ok\":%s",
			rep.mp1.rigid_ab_acc_pm, rep.mp1.rigid_ba_acc_pm, rep.mp1.rigid_ab_damage, rep.mp1.rigid_ba_damage, rep.mp1.rigid_comm_delta_pm,
			rep.mp1.frag_ab_acc_pm, rep.mp1.frag_ba_acc_pm, rep.mp1.frag_ab_damage, rep.mp1.frag_ba_damage, rep.mp1.frag_ab_term_scar,
			rep.mp1.frag_comm_delta_pm, bstr(rep.mp1.masked_noncomm_ok), bstr(rep.mp1.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"mp2\": {\n    \"gov_then_topo\": ")
		write_mp2_sched(&b, rep.mp2.gov_then_topo)
		strings.write_string(&b, ",\n    \"topo_then_gov\": ")
		write_mp2_sched(&b, rep.mp2.topo_then_gov)
		strings.write_string(&b, ",\n    \"interleaved\": ")
		write_mp2_sched(&b, rep.mp2.interleaved)
		fmt.sbprintf(&b, ",\n    \"comm_nonzero\": %s, \"s1_beats_s2_ret\": %s, \"s2_parasitic_scar\": %s, \"interleaved_winner\": %d, \"ok\": %s\n  },\n",
			bstr(rep.mp2.comm_nonzero), bstr(rep.mp2.s1_beats_s2_ret), bstr(rep.mp2.s2_parasitic_scar), rep.mp2.interleaved_winner, bstr(rep.mp2.ok))

		strings.write_string(&b, "  \"mp3\": {")
		fmt.sbprintf(&b, "\"unclad_c0_cancer\":%d,\"unclad_c1_cancer\":%d,\"unclad_c1_clean_pm\":%d,\"unclad_infect_execs\":%d,\"clad_c0_cancer\":%d,\"clad_c1_cancer\":%d,\"clad_c1_clean_pm\":%d,\"clad_max_ledger_err\":%d,\"siege_d3_k2_c1_cancer\":%d,\"siege_d2_k24_c1_cancer\":%d,\"breach_cliff_found\":%s,\"ok\":%s",
			rep.mp3.unclad_c0_cancer, rep.mp3.unclad_c1_cancer, rep.mp3.unclad_c1_clean_pm, rep.mp3.unclad_infect_execs,
			rep.mp3.clad_c0_cancer, rep.mp3.clad_c1_cancer, rep.mp3.clad_c1_clean_pm, rep.mp3.clad_max_ledger_err,
			rep.mp3.siege_d3_k2_c1_cancer, rep.mp3.siege_d2_k24_c1_cancer, bstr(rep.mp3.breach_cliff_found), bstr(rep.mp3.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"mp4\": {")
		fmt.sbprintf(&b, "\"hyp_initial_overbroad\":%s,\"hyp_pruned_valid_rigid\":%d,\"cf_refuted_overbroad\":%s,\"verified_scope_fragile\":%s,\"fragile_bad_pruned\":%s,\"rigid_both_allowed\":%s,\"retracted_restored\":%s,\"ok\":%s",
			bstr(rep.mp4.hyp_initial_overbroad), rep.mp4.hyp_pruned_valid_rigid, bstr(rep.mp4.cf_refuted_overbroad),
			bstr(rep.mp4.verified_scope_fragile), bstr(rep.mp4.fragile_bad_pruned), bstr(rep.mp4.rigid_both_allowed), bstr(rep.mp4.retracted_restored), bstr(rep.mp4.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"mp5\": {")
		fmt.sbprintf(&b, "\"even_then_odd_state\":%d,\"odd_then_even_state\":%d,\"exact_commute\":%s,\"false_noncomm_flags\":%d,\"ok\":%s",
			rep.mp5.even_then_odd_state, rep.mp5.odd_then_even_state, bstr(rep.mp5.exact_commute), rep.mp5.false_noncomm_flags, bstr(rep.mp5.ok))
		strings.write_string(&b, "}\n")
		strings.write_string(&b, "}\n")

		_ = os.write_entire_file(json_path, transmute([]u8)strings.to_string(b))
	}

	if !rep.all_ok { os.exit(1) }
}
