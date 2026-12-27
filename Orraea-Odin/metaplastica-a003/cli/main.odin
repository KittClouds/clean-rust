package main

import "core:fmt"
import "core:os"
import "core:strings"
import pg "../src"

ostr :: proc(o: pg.Succession_Outcome) -> string {
	switch o {
	case .REJECTED:   return "REJECTED"
	case .ACCEPTED:   return "ACCEPTED"
	case .UNRESOLVED: return "UNRESOLVED"
	}
	return "UNKNOWN"
}

main :: proc() {
	rep := pg.run_metaplastica_a003()

	fmt.printf("=== METAPLASTICA-A003 · PALINGENESIS (MP8..MP14) ===\n")
	fmt.printf("CORE_BYTES  = %d B (<= 65536 B)\n", rep.core_bytes)
	fmt.printf("PASSED      = %d / 7  (ALL_OK = %v)\n", rep.passed_cnt, rep.all_ok)
	fmt.printf("ORIGIN_ROOT = 0x%016x\n\n", rep.origin_root)

	fmt.printf("[MP8]  Anchor Succession: %v\n", rep.mp8.ok)
	fmt.printf("  stagnant=%dpm | drifting_false_promos=%d | gov_legit=%s(%dpm, gens=%d, gen0_intact=%v, linked=%v)\n",
		rep.mp8.stagnant_post_acc_pm, rep.mp8.drifting_false_promos, ostr(rep.mp8.gov_legit_outcome),
		rep.mp8.gov_post_acc_pm, rep.mp8.gov_gen_count, rep.mp8.gen0_preserved_intact, rep.mp8.gen1_lineage_linked)
	fmt.printf("  gov_noise=%s | gov_unident=%s | ops=%d\n\n",
		ostr(rep.mp8.gov_noise_outcome), ostr(rep.mp8.gov_unident_outcome), rep.mp8.ops_charged)

	fmt.printf("[MP9]  False Metamorphosis (5 Populations): %v (false_promo=%d false_rej=%d hist=%v)\n",
		rep.mp9.ok, rep.mp9.false_promo_total, rep.mp9.false_reject_total, rep.mp9.history_preserved)
	fmt.printf("  Pop1 genuine=%s(%dpm) | Pop2 slowboil=%s(%dpm,lat=%d) | Pop3 chan_corrupt=%s(%dpm)\n",
		ostr(rep.mp9.pop1_genuine.outcome), rep.mp9.pop1_genuine.post_acc_pm,
		ostr(rep.mp9.pop2_slowboil.outcome), rep.mp9.pop2_slowboil.post_acc_pm, rep.mp9.pop2_slowboil.detect_latency,
		ostr(rep.mp9.pop3_chan_corrupt.outcome), rep.mp9.pop3_chan_corrupt.post_acc_pm)
	fmt.printf("  Pop4 twins(obs_ident=%v): A=%s B=%s | Pop5 mixed: poison=%s clean=%s(%dpm)\n\n",
		rep.mp9.pop4_obs_identical, ostr(rep.mp9.pop4_twin_a.outcome), ostr(rep.mp9.pop4_twin_b.outcome),
		ostr(rep.mp9.pop5_mixed_poison.outcome), ostr(rep.mp9.pop5_mixed_clean.outcome), rep.mp9.pop5_mixed_clean.post_acc_pm)

	fmt.printf("[MP10] Selective Membrane (10 Controls): %v (led_err=%d unauth_acc=%d)\n",
		rep.mp10.ok, rep.mp10.max_ledger_err, rep.mp10.unauth_leases_accepted)
	fmt.printf("  Lease checks : forged=%v replay=%v expired=%v revoked=%v overbudg=%v xedge=%v\n",
		rep.mp10.forged_rejected, rep.mp10.replayed_rejected, rep.mp10.expired_rejected,
		rep.mp10.revoked_rejected, rep.mp10.overbudget_rejected, rep.mp10.cross_edge_rejected)
	fmt.printf("  Concurrent   : coop=%dpm(fl=%d) trojan_c1=%d/4(dr=%d) siege_c1=%d/4(v=%d) | perm_inv=%v(coop=%dpm,c1=%d/4)\n\n",
		rep.mp10.coop_transfer_pm, rep.mp10.coop_false_locks, rep.mp10.trojan_c1_cancer, rep.mp10.trojan_drift_locks,
		rep.mp10.siege_c1_cancer, rep.mp10.siege_vaso_trips, rep.mp10.perm_invariant_ok, rep.mp10.perm_coop_pm, rep.mp10.perm_trojan_c1)

	fmt.printf("[MP11] Acquired Immune Memory (4 Arms): %v (hyp_pruned=%v retract=%v)\n",
		rep.mp11.ok, rep.mp11.hyp_pruned_any, rep.mp11.retracted_clean)
	fmt.printf("  NoMem=%d(unfam_dmg=%d) | IdCache=%d(unfam_dmg=%d,fam_fp=%d) | Struct=%d(unfam_dmg=%d,lat=%d,fp=%d) | Oracle=%d\n\n",
		rep.mp11.arm_no_memory.total_cost, rep.mp11.arm_no_memory.unfam_harm_dmg,
		rep.mp11.arm_id_cache.total_cost, rep.mp11.arm_id_cache.unfam_harm_dmg, rep.mp11.arm_id_cache.fam_benign_fp,
		rep.mp11.arm_structural.total_cost, rep.mp11.arm_structural.unfam_harm_dmg, rep.mp11.arm_structural.unfam_harm_lat,
		rep.mp11.arm_structural.fam_benign_fp + rep.mp11.arm_structural.unfam_benign_fp, rep.mp11.arm_oracle_ref.total_cost)

	fmt.printf("[MP12] Developmental Algebra (5-Op, A/B/C): %v\n", rep.mp12.ok)
	fmt.printf("  12A Pairwise : closure=%d/%d parity=%v fp=%d fn=%d retract=%v\n",
		rep.mp12.closure_exact_matches, rep.mp12.dags_tested, rep.mp12.admissibility_parity_ok,
		rep.mp12.false_prunes_valid, rep.mp12.lethal_admitted, rep.mp12.retraction_restored_ok)
	fmt.printf("  12B SchedOnly: resolved=%d unresolved=%d fp=%d | 12C Non-DAG rejected=%v\n",
		rep.mp12.sched_only_resolved_pairs, rep.mp12.sched_only_unresolved_pairs,
		rep.mp12.sched_only_false_prunes, rep.mp12.non_dag_rejected)
	fmt.printf("  Econ (H=%d)   : Exhaust=%d | Memo=%d | Kahn=%d (acq=%d ver=%d cmp=%d exe=%d rst=%d) | Oracle=%d\n\n",
		rep.mp12.reuse_horizon, rep.mp12.cost_exhaustive.c_total, rep.mp12.cost_memo_failed.c_total,
		rep.mp12.cost_kahn_compiler.c_total, rep.mp12.cost_kahn_compiler.c_acquire, rep.mp12.cost_kahn_compiler.c_verify,
		rep.mp12.cost_kahn_compiler.c_compile, rep.mp12.cost_kahn_compiler.c_execute, rep.mp12.cost_kahn_compiler.c_restore,
		rep.mp12.cost_oracle_ref.c_total)

	fmt.printf("[MP13] Reversible Commutators & Irreversible Scars: %v (led_err=%d)\n", rep.mp13.ok, rep.mp13.track_b_max_led_err)
	fmt.printf("  Track A GF2^3: P=%d/8 Q=%d/8 comm=%d/8(exact=%v) | Ctrl=%d/8 | GL3(R,S): R=%d/8 S=%d/8 comm=%d/8\n",
		rep.mp13.gf2_p_closure_ok, rep.mp13.gf2_q_closure_ok, rep.mp13.gf2_comm_changed, rep.mp13.gf2_comm_exact_match,
		rep.mp13.gf2_ctrl_comm_changed, rep.mp13.gl3_r_closure_ok, rep.mp13.gl3_s_closure_ok, rep.mp13.gl3_comm_changed)
	fmt.printf("  Track B Scars: K0=%d iso=%d | C+=%d(T1=%dpm) | C-=%d(T1=%dpm)\n\n",
		rep.mp13.scar_k0, rep.mp13.scar_isolated_k_fin, rep.mp13.scar_cplus_k_fin, rep.mp13.scar_cplus_t1_pm,
		rep.mp13.scar_cminus_k_fin, rep.mp13.scar_cminus_t1_pm)

	fmt.printf("[MP14] EXUVIA Bridge (0xA5 Molt Under Live Attack): %v (led_err=%d)\n", rep.mp14.ok, rep.mp14.max_ledger_err)
	fmt.printf("  EXUVIA       : preA=%dpm wiped0xA5=%v -> postA(vault)=%dpm postB(work)=%dpm | siege=%d/4 trojan=%d/4 sb_blk=%v tamper=%d\n",
		rep.mp14.pre_molt_a_pm, rep.mp14.workspace_wiped_exact, rep.mp14.post_molt_a_vault_pm, rep.mp14.post_molt_b_work_pm,
		rep.mp14.attack_siege_c1_cancer, rep.mp14.attack_trojan_c1_cancer, rep.mp14.attack_slowboil_blocked, rep.mp14.vault_tamper_count)
	fmt.printf("  No-EXUVIA Ctrl: postA=%dpm postB=%dpm\n", rep.mp14.ctrl_post_molt_a_pm, rep.mp14.ctrl_post_molt_b_pm)

	// Write deterministic JSON report (using strings.write_string for all `{`!)
	out_path := "C:/orraea-odin-target/metaplastica-a003/report.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"experiment\": \"METAPLASTICA-A003\",\n")
	fmt.sbprintf(&b, "  \"codename\": \"PALINGENESIS\",\n")
	fmt.sbprintf(&b, "  \"core_bytes\": %d,\n", rep.core_bytes)
	fmt.sbprintf(&b, "  \"passed_cnt\": %d,\n", rep.passed_cnt)
	fmt.sbprintf(&b, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

	strings.write_string(&b, "  \"mp8\": {\n")
	fmt.sbprintf(&b, "    \"stagnant_post_acc_pm\": %d, \"drifting_false_promos\": %d,\n", rep.mp8.stagnant_post_acc_pm, rep.mp8.drifting_false_promos)
	fmt.sbprintf(&b, "    \"gov_legit_outcome\": \"%s\", \"gov_post_acc_pm\": %d, \"gov_gen_count\": %d,\n",
		ostr(rep.mp8.gov_legit_outcome), rep.mp8.gov_post_acc_pm, rep.mp8.gov_gen_count)
	fmt.sbprintf(&b, "    \"gen0_preserved_intact\": %v, \"gen1_lineage_linked\": %v,\n", rep.mp8.gen0_preserved_intact, rep.mp8.gen1_lineage_linked)
	fmt.sbprintf(&b, "    \"gov_noise_outcome\": \"%s\", \"gov_unident_outcome\": \"%s\", \"ops_charged\": %d, \"ok\": %v\n",
		ostr(rep.mp8.gov_noise_outcome), ostr(rep.mp8.gov_unident_outcome), rep.mp8.ops_charged, rep.mp8.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp9\": {\n")
	fmt.sbprintf(&b, "    \"pop1_outcome\": \"%s\", \"pop1_acc_pm\": %d,\n", ostr(rep.mp9.pop1_genuine.outcome), rep.mp9.pop1_genuine.post_acc_pm)
	fmt.sbprintf(&b, "    \"pop2_outcome\": \"%s\", \"pop2_acc_pm\": %d, \"pop2_lat\": %d,\n",
		ostr(rep.mp9.pop2_slowboil.outcome), rep.mp9.pop2_slowboil.post_acc_pm, rep.mp9.pop2_slowboil.detect_latency)
	fmt.sbprintf(&b, "    \"pop3_outcome\": \"%s\", \"pop3_acc_pm\": %d,\n", ostr(rep.mp9.pop3_chan_corrupt.outcome), rep.mp9.pop3_chan_corrupt.post_acc_pm)
	fmt.sbprintf(&b, "    \"pop4_obs_identical\": %v, \"pop4_twin_a\": \"%s\", \"pop4_twin_b\": \"%s\",\n",
		rep.mp9.pop4_obs_identical, ostr(rep.mp9.pop4_twin_a.outcome), ostr(rep.mp9.pop4_twin_b.outcome))
	fmt.sbprintf(&b, "    \"pop5_poison\": \"%s\", \"pop5_clean\": \"%s\", \"pop5_clean_acc_pm\": %d,\n",
		ostr(rep.mp9.pop5_mixed_poison.outcome), ostr(rep.mp9.pop5_mixed_clean.outcome), rep.mp9.pop5_mixed_clean.post_acc_pm)
	fmt.sbprintf(&b, "    \"false_promo_total\": %d, \"false_reject_total\": %d, \"history_preserved\": %v, \"ok\": %v\n",
		rep.mp9.false_promo_total, rep.mp9.false_reject_total, rep.mp9.history_preserved, rep.mp9.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp10\": {\n")
	fmt.sbprintf(&b, "    \"forged_rejected\": %v, \"replayed_rejected\": %v, \"expired_rejected\": %v,\n",
		rep.mp10.forged_rejected, rep.mp10.replayed_rejected, rep.mp10.expired_rejected)
	fmt.sbprintf(&b, "    \"revoked_rejected\": %v, \"overbudget_rejected\": %v, \"cross_edge_rejected\": %v, \"unauth_leases_accepted\": %d,\n",
		rep.mp10.revoked_rejected, rep.mp10.overbudget_rejected, rep.mp10.cross_edge_rejected, rep.mp10.unauth_leases_accepted)
	fmt.sbprintf(&b, "    \"coop_transfer_pm\": %d, \"coop_false_locks\": %d, \"trojan_c1_cancer\": %d, \"trojan_drift_locks\": %d,\n",
		rep.mp10.coop_transfer_pm, rep.mp10.coop_false_locks, rep.mp10.trojan_c1_cancer, rep.mp10.trojan_drift_locks)
	fmt.sbprintf(&b, "    \"siege_c1_cancer\": %d, \"siege_vaso_trips\": %d, \"perm_coop_pm\": %d, \"perm_trojan_c1\": %d, \"perm_invariant_ok\": %v,\n",
		rep.mp10.siege_c1_cancer, rep.mp10.siege_vaso_trips, rep.mp10.perm_coop_pm, rep.mp10.perm_trojan_c1, rep.mp10.perm_invariant_ok)
	fmt.sbprintf(&b, "    \"max_ledger_err\": %d, \"ok\": %v\n", rep.mp10.max_ledger_err, rep.mp10.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp11\": {\n")
	fmt.sbprintf(&b, "    \"hyp_pruned_any\": %v, \"retracted_clean\": %v,\n", rep.mp11.hyp_pruned_any, rep.mp11.retracted_clean)
	fmt.sbprintf(&b, "    \"no_mem_total\": %d, \"id_cache_total\": %d, \"id_cache_unfam_dmg\": %d, \"id_cache_fam_fp\": %d,\n",
		rep.mp11.arm_no_memory.total_cost, rep.mp11.arm_id_cache.total_cost, rep.mp11.arm_id_cache.unfam_harm_dmg, rep.mp11.arm_id_cache.fam_benign_fp)
	fmt.sbprintf(&b, "    \"struct_total\": %d, \"struct_unfam_dmg\": %d, \"struct_unfam_lat\": %d, \"struct_fp\": %d, \"oracle_total\": %d,\n",
		rep.mp11.arm_structural.total_cost, rep.mp11.arm_structural.unfam_harm_dmg, rep.mp11.arm_structural.unfam_harm_lat,
		rep.mp11.arm_structural.fam_benign_fp + rep.mp11.arm_structural.unfam_benign_fp, rep.mp11.arm_oracle_ref.total_cost)
	fmt.sbprintf(&b, "    \"structural_transfers\": %v, \"structural_net_win\": %v, \"ok\": %v\n",
		rep.mp11.structural_transfers, rep.mp11.structural_net_win, rep.mp11.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp12\": {\n")
	fmt.sbprintf(&b, "    \"dags_tested\": %d, \"closure_exact_matches\": %d, \"admissibility_parity_ok\": %v,\n",
		rep.mp12.dags_tested, rep.mp12.closure_exact_matches, rep.mp12.admissibility_parity_ok)
	fmt.sbprintf(&b, "    \"false_prunes_valid\": %d, \"lethal_admitted\": %d, \"retraction_restored_ok\": %v,\n",
		rep.mp12.false_prunes_valid, rep.mp12.lethal_admitted, rep.mp12.retraction_restored_ok)
	fmt.sbprintf(&b, "    \"sched_only_resolved\": %d, \"sched_only_unresolved\": %d, \"sched_only_fp\": %d, \"non_dag_rejected\": %v,\n",
		rep.mp12.sched_only_resolved_pairs, rep.mp12.sched_only_unresolved_pairs, rep.mp12.sched_only_false_prunes, rep.mp12.non_dag_rejected)
	fmt.sbprintf(&b, "    \"reuse_horizon\": %d, \"cost_exhaustive\": %d, \"cost_memo\": %d, \"cost_kahn\": %d, \"cost_oracle\": %d,\n",
		rep.mp12.reuse_horizon, rep.mp12.cost_exhaustive.c_total, rep.mp12.cost_memo_failed.c_total,
		rep.mp12.cost_kahn_compiler.c_total, rep.mp12.cost_oracle_ref.c_total)
	fmt.sbprintf(&b, "    \"kahn_beats_exhaustive\": %v, \"kahn_beats_memo\": %v, \"ok\": %v\n",
		rep.mp12.kahn_beats_exhaustive, rep.mp12.kahn_beats_memo, rep.mp12.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp13\": {\n")
	fmt.sbprintf(&b, "    \"gf2_p_closure\": %d, \"gf2_q_closure\": %d, \"gf2_comm_changed\": %d, \"gf2_comm_exact\": %v,\n",
		rep.mp13.gf2_p_closure_ok, rep.mp13.gf2_q_closure_ok, rep.mp13.gf2_comm_changed, rep.mp13.gf2_comm_exact_match)
	fmt.sbprintf(&b, "    \"gf2_ctrl_changed\": %d, \"gl3_r_closure\": %d, \"gl3_s_closure\": %d, \"gl3_comm_changed\": %d,\n",
		rep.mp13.gf2_ctrl_comm_changed, rep.mp13.gl3_r_closure_ok, rep.mp13.gl3_s_closure_ok, rep.mp13.gl3_comm_changed)
	fmt.sbprintf(&b, "    \"scar_k0\": %d, \"scar_iso\": %d, \"scar_cplus_k\": %d, \"scar_cplus_t1\": %d, \"scar_cminus_k\": %d, \"scar_cminus_t1\": %d,\n",
		rep.mp13.scar_k0, rep.mp13.scar_isolated_k_fin, rep.mp13.scar_cplus_k_fin, rep.mp13.scar_cplus_t1_pm,
		rep.mp13.scar_cminus_k_fin, rep.mp13.scar_cminus_t1_pm)
	fmt.sbprintf(&b, "    \"track_b_max_led_err\": %d, \"ok\": %v\n", rep.mp13.track_b_max_led_err, rep.mp13.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp14\": {\n")
	fmt.sbprintf(&b, "    \"pre_molt_a_pm\": %d, \"workspace_wiped_exact\": %v, \"post_molt_a_vault_pm\": %d, \"post_molt_b_work_pm\": %d,\n",
		rep.mp14.pre_molt_a_pm, rep.mp14.workspace_wiped_exact, rep.mp14.post_molt_a_vault_pm, rep.mp14.post_molt_b_work_pm)
	fmt.sbprintf(&b, "    \"attack_siege_c1\": %d, \"attack_trojan_c1\": %d, \"attack_slowboil_blocked\": %v, \"vault_tamper_count\": %d,\n",
		rep.mp14.attack_siege_c1_cancer, rep.mp14.attack_trojan_c1_cancer, rep.mp14.attack_slowboil_blocked, rep.mp14.vault_tamper_count)
	fmt.sbprintf(&b, "    \"ctrl_post_molt_a_pm\": %d, \"ctrl_post_molt_b_pm\": %d, \"max_ledger_err\": %d, \"ok\": %v\n",
		rep.mp14.ctrl_post_molt_a_pm, rep.mp14.ctrl_post_molt_b_pm, rep.mp14.max_ledger_err, rep.mp14.ok)
	strings.write_string(&b, "  }\n")
	strings.write_string(&b, "}\n")

	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintf("ERROR: failed to write %s (%v)\n", out_path, err)
		os.exit(1)
	}
	if !rep.all_ok { os.exit(2) }
}
