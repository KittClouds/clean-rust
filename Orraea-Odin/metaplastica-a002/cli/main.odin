package main

import "core:fmt"
import "core:os"
import "core:strings"
import mp "../src"

main :: proc() {
	rep := mp.run_metaplastica_a002()

	fmt.printf("=== METAPLASTICA-A002 · Hillclimb Attack & Unified Developmental Compiler ===\n")
	fmt.printf("CORE_BYTES  = %d B (<= 65536 B)\n", rep.core_bytes)
	fmt.printf("PASSED      = %d / 4  (ALL_OK = %v)\n", rep.passed_cnt, rep.all_ok)
	fmt.printf("ORIGIN_ROOT = 0x%016x\n\n", rep.origin_root)

	// MP2V2
	fmt.printf("[MP2V2] Curing Identity-Capture Paralysis & Damkohler Boundary: %v (led_err=%d)\n",
		rep.mp2v2.ok, rep.mp2v2.max_ledger_err)
	fmt.printf("  Marginal (A001) : T1=%dpm T3=%dpm K12=%d A12=%d bleeds=%d\n",
		rep.mp2v2.marginal_baseline.t1_retention_pm, rep.mp2v2.marginal_baseline.t3_transfer_pm,
		rep.mp2v2.marginal_baseline.k_conflict_12, rep.mp2v2.marginal_baseline.auth_12_final,
		rep.mp2v2.marginal_baseline.cross_bleeds)
	fmt.printf("  Anchor-Slow (v2): T1=%dpm T3=%dpm K12=%d A12=%d bleeds=%d\n",
		rep.mp2v2.anchor_slow.t1_retention_pm, rep.mp2v2.anchor_slow.t3_transfer_pm,
		rep.mp2v2.anchor_slow.k_conflict_12, rep.mp2v2.anchor_slow.auth_12_final,
		rep.mp2v2.anchor_slow.cross_bleeds)
	fmt.printf("  Anchor-Slam (v5): T1=%dpm T3=%dpm K12=%d A12=%d bleeds=%d\n",
		rep.mp2v2.anchor_fast_slam.t1_retention_pm, rep.mp2v2.anchor_fast_slam.t3_transfer_pm,
		rep.mp2v2.anchor_fast_slam.k_conflict_12, rep.mp2v2.anchor_fast_slam.auth_12_final,
		rep.mp2v2.anchor_fast_slam.cross_bleeds)
	fmt.printf("  Damkohler 6x4   : clean=%d fail=%d monotone=%v\n",
		rep.mp2v2.damkohler_clean_cnt, rep.mp2v2.damkohler_fail_cnt, rep.mp2v2.damkohler_monotone)
	for gi in 0 ..< 6 {
		fmt.printf("    v_gov=%d :", rep.mp2v2.damkohler_grid[gi][0].v_gov)
		for ti in 0 ..< 4 {
			c := rep.mp2v2.damkohler_grid[gi][ti]
			tag := "CLEAN" if c.survived_clean else "FAIL "
			fmt.printf("  [v_t=%2d: %s b=%d K=%3d]", c.v_topo, tag, c.bleeds, c.k_conflict_12)
		}
		fmt.printf("\n")
	}
	fmt.printf("  Slow-Boil Attack: drifting_EMA=%dpm vs immutable_anchor=%dpm (cliff_ok=%v)\n\n",
		rep.mp2v2.slowboil_ema_t1_pm, rep.mp2v2.slowboil_imm_t1_pm, rep.mp2v2.slowboil_cliff_ok)

	// MP3V2
	fmt.printf("[MP3V2] Active Bayliss Vasoconstriction vs Siege & Stealth Trojan: %v (led_err=%d)\n",
		rep.mp3v2.ok, rep.mp3v2.max_ledger_err)
	fmt.printf("  Healthy E=2048  : false_vaso_trips=%d\n", rep.mp3v2.healthy_false_vaso_trips)
	fmt.printf("  Thin K=24,d=2   : passive=%d/4 | Local1E=%d/4(t=%d) | Long1D=%d/4(t=%d) | Sphincter2D=%d/4(t=%d)\n",
		rep.mp3v2.thin_passive_c1_cancer, rep.mp3v2.thin_local_vaso_c1, rep.mp3v2.thin_local_vaso_trips,
		rep.mp3v2.thin_long_vaso_c1, rep.mp3v2.thin_long_vaso_trips,
		rep.mp3v2.thin_sphincter_c1, rep.mp3v2.thin_sphincter_trips)
	fmt.printf("  4-Node 65K Siege: passive K=2,d=3 C1=%d/4 vs Bayliss-Vaso C1=%d/4 (vaso_trips=%d)\n",
		rep.mp3v2.coherent_passive_c1, rep.mp3v2.coherent_vaso_c1, rep.mp3v2.coherent_vaso_trips)
	fmt.printf("  Stealth Trojan  : Vaso-Only C1=%d/4 (vaso_trips=%d!) vs Dual-Layer C1=%d/4 (drift_trips=%d)\n\n",
		rep.mp3v2.trojan_vaso_only_c1, rep.mp3v2.trojan_vaso_only_trips,
		rep.mp3v2.trojan_dual_c1, rep.mp3v2.trojan_dual_drift_trips)

	// MP6
	fmt.printf("[MP6]   Unified 24-Schedule Autonomous Developmental Compiler: %v (led_err=%d)\n",
		rep.mp6.ok, rep.mp6.max_ledger_err)
	fmt.printf("  Discovery       : hyp=%d hyp_benign_pruned=%d cf_refuted=%d verified=%d\n",
		rep.mp6.hyp_overbroad_proposed, rep.mp6.hyp_pruned_valid_benign,
		rep.mp6.cf_refuted_count, rep.mp6.verified_laws_count)
	fmt.printf("  Hostile Filter  : pruned=%d/24 admitted=%d/24 false_neg=%d false_pos=%d\n",
		rep.mp6.hostile_pruned_cnt, rep.mp6.hostile_admitted_cnt,
		rep.mp6.hostile_false_neg_lethal, rep.mp6.hostile_false_pos_safe)
	fmt.printf("  Compiled Run    : perm=%d frag_acc=%dpm T1=%dpm T3=%dpm bleeds=%d cost=%d\n",
		rep.mp6.compiled_perm_idx, rep.mp6.compiled_frag_acc_pm,
		rep.mp6.compiled_t1_ret_pm, rep.mp6.compiled_t3_trans_pm,
		rep.mp6.compiled_bleeds, rep.mp6.hostile_cautious_cost)
	fmt.printf("  Benign Flip     : pruned=%d/24 fast_cost=%d (< %d: %v) | retracted_pruned=%d\n\n",
		rep.mp6.benign_pruned_cnt, rep.mp6.benign_fast_cost,
		rep.mp6.hostile_cautious_cost, rep.mp6.benign_speedup_ok, rep.mp6.retracted_pruned_cnt)

	// MP7
	fmt.printf("[MP7]   Plasticity Holonomy (Closed-Loop Chiral Developmental Scar): %v (led_err=%d)\n",
		rep.mp7.ok, rep.mp7.max_ledger_err)
	fmt.printf("  Null Loop (GF2) : mismatches=%d/16\n", rep.mp7.null_loop_mismatches)
	fmt.printf("  C+ (topo->gov)  : K0=%d -> K_fin=%d (scar=%d) T1=%dpm\n",
		rep.mp7.k0_init, rep.mp7.cplus_k_final, rep.mp7.cplus_scar_k, rep.mp7.cplus_t1_pm)
	fmt.printf("  C- (gov->topo)  : K0=%d -> K_fin=%d (scar=%d) T1=%dpm\n",
		rep.mp7.k0_init, rep.mp7.cminus_k_final, rep.mp7.cminus_scar_k, rep.mp7.cminus_t1_pm)
	fmt.printf("  Holonomy Flags  : nonclosure=%v chirality=%v\n",
		rep.mp7.loop_nonclosure, rep.mp7.loop_chirality)

	// Write deterministic JSON report
	out_path := "C:/orraea-odin-target/metaplastica-a002/report.json"
	if len(os.args) >= 2 {
		out_path = os.args[1]
	}
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"experiment\": \"METAPLASTICA-A002\",\n")
	fmt.sbprintf(&b, "  \"core_bytes\": %d,\n", rep.core_bytes)
	fmt.sbprintf(&b, "  \"passed_cnt\": %d,\n", rep.passed_cnt)
	fmt.sbprintf(&b, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

	strings.write_string(&b, "  \"mp2v2\": {\n")
	fmt.sbprintf(&b, "    \"marginal_t1_pm\": %d, \"marginal_a12\": %d, \"marginal_k12\": %d, \"marginal_bleeds\": %d,\n",
		rep.mp2v2.marginal_baseline.t1_retention_pm, rep.mp2v2.marginal_baseline.auth_12_final,
		rep.mp2v2.marginal_baseline.k_conflict_12, rep.mp2v2.marginal_baseline.cross_bleeds)
	fmt.sbprintf(&b, "    \"anchor_slow_t1_pm\": %d, \"anchor_slow_t3_pm\": %d, \"anchor_slow_a12\": %d, \"anchor_slow_k12\": %d, \"anchor_slow_bleeds\": %d,\n",
		rep.mp2v2.anchor_slow.t1_retention_pm, rep.mp2v2.anchor_slow.t3_transfer_pm,
		rep.mp2v2.anchor_slow.auth_12_final, rep.mp2v2.anchor_slow.k_conflict_12, rep.mp2v2.anchor_slow.cross_bleeds)
	fmt.sbprintf(&b, "    \"anchor_slam_t1_pm\": %d, \"anchor_slam_t3_pm\": %d, \"anchor_slam_a12\": %d, \"anchor_slam_k12\": %d, \"anchor_slam_bleeds\": %d,\n",
		rep.mp2v2.anchor_fast_slam.t1_retention_pm, rep.mp2v2.anchor_fast_slam.t3_transfer_pm,
		rep.mp2v2.anchor_fast_slam.auth_12_final, rep.mp2v2.anchor_fast_slam.k_conflict_12, rep.mp2v2.anchor_fast_slam.cross_bleeds)
	fmt.sbprintf(&b, "    \"damkohler_clean_cnt\": %d, \"damkohler_fail_cnt\": %d, \"damkohler_monotone\": %v,\n",
		rep.mp2v2.damkohler_clean_cnt, rep.mp2v2.damkohler_fail_cnt, rep.mp2v2.damkohler_monotone)
	strings.write_string(&b, "    \"damkohler_grid\": [\n")
	for gi in 0 ..< 6 {
		strings.write_string(&b, "      [")
		for ti in 0 ..< 4 {
			c := rep.mp2v2.damkohler_grid[gi][ti]
			sep := ", " if ti < 3 else ""
			strings.write_string(&b, "{")
			fmt.sbprintf(&b, "\"v_gov\":%d,\"v_topo\":%d,\"clean\":%v,\"bleeds\":%d,\"k12\":%d",
				c.v_gov, c.v_topo, c.survived_clean, c.bleeds, c.k_conflict_12)
			fmt.sbprintf(&b, "}%s", sep)
		}
		row_sep := "," if gi < 5 else ""
		fmt.sbprintf(&b, "]%s\n", row_sep)
	}
	strings.write_string(&b, "    ],\n")
	fmt.sbprintf(&b, "    \"slowboil_ema_t1_pm\": %d, \"slowboil_imm_t1_pm\": %d, \"slowboil_cliff_ok\": %v, \"max_ledger_err\": %d, \"ok\": %v\n",
		rep.mp2v2.slowboil_ema_t1_pm, rep.mp2v2.slowboil_imm_t1_pm,
		rep.mp2v2.slowboil_cliff_ok, rep.mp2v2.max_ledger_err, rep.mp2v2.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp3v2\": {\n")
	fmt.sbprintf(&b, "    \"healthy_false_vaso_trips\": %d,\n", rep.mp3v2.healthy_false_vaso_trips)
	fmt.sbprintf(&b, "    \"thin_passive_c1\": %d, \"thin_local_vaso_c1\": %d, \"thin_local_vaso_trips\": %d, \"thin_long_vaso_c1\": %d, \"thin_long_vaso_trips\": %d, \"thin_sphincter_c1\": %d, \"thin_sphincter_trips\": %d,\n",
		rep.mp3v2.thin_passive_c1_cancer, rep.mp3v2.thin_local_vaso_c1, rep.mp3v2.thin_local_vaso_trips,
		rep.mp3v2.thin_long_vaso_c1, rep.mp3v2.thin_long_vaso_trips,
		rep.mp3v2.thin_sphincter_c1, rep.mp3v2.thin_sphincter_trips)
	fmt.sbprintf(&b, "    \"coherent_passive_c1\": %d, \"coherent_vaso_c1\": %d, \"coherent_vaso_trips\": %d,\n",
		rep.mp3v2.coherent_passive_c1, rep.mp3v2.coherent_vaso_c1, rep.mp3v2.coherent_vaso_trips)
	fmt.sbprintf(&b, "    \"trojan_vaso_only_c1\": %d, \"trojan_vaso_only_trips\": %d,\n",
		rep.mp3v2.trojan_vaso_only_c1, rep.mp3v2.trojan_vaso_only_trips)
	fmt.sbprintf(&b, "    \"trojan_dual_c1\": %d, \"trojan_dual_drift_trips\": %d,\n",
		rep.mp3v2.trojan_dual_c1, rep.mp3v2.trojan_dual_drift_trips)
	fmt.sbprintf(&b, "    \"max_ledger_err\": %d, \"ok\": %v\n", rep.mp3v2.max_ledger_err, rep.mp3v2.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp6\": {\n")
	fmt.sbprintf(&b, "    \"hyp_overbroad_proposed\": %d, \"hyp_pruned_valid_benign\": %d, \"cf_refuted_count\": %d, \"verified_laws_count\": %d,\n",
		rep.mp6.hyp_overbroad_proposed, rep.mp6.hyp_pruned_valid_benign,
		rep.mp6.cf_refuted_count, rep.mp6.verified_laws_count)
	fmt.sbprintf(&b, "    \"hostile_pruned_cnt\": %d, \"hostile_admitted_cnt\": %d, \"hostile_false_neg_lethal\": %d, \"hostile_false_pos_safe\": %d,\n",
		rep.mp6.hostile_pruned_cnt, rep.mp6.hostile_admitted_cnt,
		rep.mp6.hostile_false_neg_lethal, rep.mp6.hostile_false_pos_safe)
	fmt.sbprintf(&b, "    \"compiled_perm_idx\": %d, \"compiled_frag_acc_pm\": %d, \"compiled_t1_ret_pm\": %d, \"compiled_t3_trans_pm\": %d, \"compiled_bleeds\": %d,\n",
		rep.mp6.compiled_perm_idx, rep.mp6.compiled_frag_acc_pm,
		rep.mp6.compiled_t1_ret_pm, rep.mp6.compiled_t3_trans_pm, rep.mp6.compiled_bleeds)
	fmt.sbprintf(&b, "    \"benign_pruned_cnt\": %d, \"benign_fast_cost\": %d, \"hostile_cautious_cost\": %d, \"benign_speedup_ok\": %v,\n",
		rep.mp6.benign_pruned_cnt, rep.mp6.benign_fast_cost,
		rep.mp6.hostile_cautious_cost, rep.mp6.benign_speedup_ok)
	fmt.sbprintf(&b, "    \"retracted_pruned_cnt\": %d, \"max_ledger_err\": %d, \"ok\": %v\n",
		rep.mp6.retracted_pruned_cnt, rep.mp6.max_ledger_err, rep.mp6.ok)
	strings.write_string(&b, "  },\n")

	strings.write_string(&b, "  \"mp7\": {\n")
	fmt.sbprintf(&b, "    \"null_loop_mismatches\": %d, \"k0_init\": %d,\n",
		rep.mp7.null_loop_mismatches, rep.mp7.k0_init)
	fmt.sbprintf(&b, "    \"cplus_k_final\": %d, \"cplus_t1_pm\": %d, \"cplus_scar_k\": %d,\n",
		rep.mp7.cplus_k_final, rep.mp7.cplus_t1_pm, rep.mp7.cplus_scar_k)
	fmt.sbprintf(&b, "    \"cminus_k_final\": %d, \"cminus_t1_pm\": %d, \"cminus_scar_k\": %d,\n",
		rep.mp7.cminus_k_final, rep.mp7.cminus_t1_pm, rep.mp7.cminus_scar_k)
	fmt.sbprintf(&b, "    \"loop_nonclosure\": %v, \"loop_chirality\": %v, \"max_ledger_err\": %d, \"ok\": %v\n",
		rep.mp7.loop_nonclosure, rep.mp7.loop_chirality, rep.mp7.max_ledger_err, rep.mp7.ok)
	strings.write_string(&b, "  }\n")
	strings.write_string(&b, "}\n")

	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintf("ERROR: failed to write %s (%v)\n", out_path, err)
		os.exit(1)
	}
	if !rep.all_ok {
		os.exit(2)
	}
}
