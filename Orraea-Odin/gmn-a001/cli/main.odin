package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import gmn "../src"

main :: proc() {
	out_path := "C:/orraea-odin-target/gmn-a001/gmn_a001_results.json"
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_path = arg[len("--out="):] }
	}
	t0 := time.now()
	rep := new(gmn.Gmn_Bench_Report); defer free(rep)
	m   := new(gmn.Gmn_Mesh); defer free(m)
	gmn.run_gmn_a001_suite(rep, m)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	fmt.printf("==========================================================================\n")
	fmt.printf("GMN-A001 · Fault-Tolerant Autoscaling GOO Mesh Network (2D/3D + Live CAP)\n")
	fmt.printf("==========================================================================\n")
	fmt.printf("ops=%d | max_lerr=%d | neg_clamps=%d | cap_drifts=%d | elapsed=%d ms | root=0x%016x\n",
		rep.total_ops, rep.max_lerr, rep.total_neg_clamps, rep.total_cap_drifts, elapsed_ms, rep.root)
	fmt.printf("[B0 · STATIC DRC] valid=%v rej_stealth=%v rej_zbridge=%v rej_port=%v rej_loop=%v\n",
		rep.drc_valid_ok, rep.drc_rej_stealth_ok, rep.drc_rej_zbridge_ok, rep.drc_rej_port_ok, rep.drc_rej_loop_ok)
	fmt.printf("[B1 · WIRE-CUT FAULT] pre_rx=%d (scars=%d) -> cut_failover_rx=%d (backup=%v, healed=%d edges) -> post_heal_rx=%d | lerr=%d\n",
		rep.b1_pre_cut_rx, rep.b1_pre_cut_scars, rep.b1_cut_failover_rx, rep.b1_used_backup, rep.b1_healed_edges, rep.b1_post_heal_rx, rep.b1_lerr)
	fmt.printf("[B2 · 31-HOP RELAYS] cold: E=%d arr=%d -> warm(r=3): E=%d arr=%d -> dead_r12_bypass=%v (arr=%d, failovers=%d, autoscales=%d) | lerr=%d\n",
		rep.b2_cold_e_tot, rep.b2_cold_arr, rep.b2_warm_e_tot, rep.b2_warm_arr, rep.b2_dead_bypass_ok, rep.b2_dead_bypass_arr, rep.b2_relay_failovers, rep.b2_relay_autoscales, rep.b2_lerr)
	fmt.printf("[B3 · SLEEP/WAKE 2000t] 2D: %d -> %d -> %d | 3D(G3): %d -> %d -> %d | drifts=%d lerr=%d\n",
		rep.b3_2d_pre_rx, rep.b3_2d_famine_rx, rep.b3_2d_rehyd_rx,
		rep.b3_3d_pre_rx, rep.b3_3d_famine_rx, rep.b3_3d_rehyd_rx, rep.b3_cap_drifts, rep.b3_lerr)
	fmt.printf("[B4 · SECURITY] good=%d/16 crc_ref=%d/16 belnap_quar=%d/16 cap_noise_fb=%d\n",
		rep.b4_good_delivered, rep.b4_crc_refused, rep.b4_belnap_quar, rep.b4_cap_noise_fb)
	fmt.printf("[B5 · AUTOSCALING] 2D 8x8 -> %dx%d -> 3D(dim=%d) (autoscales=%d) | CAP_Z_BRIDGE rx=%d/2048 arr=%d | lerr=%d\n",
		rep.b5_scaled_2d_w, rep.b5_scaled_2d_w, rep.b5_promoted_dim, rep.b5_autoscales, rep.b5_zbridge_rx, rep.b5_zbridge_arr, rep.b5_lerr)
	fmt.printf("[B6 · 90-DEG FLIP H->V->H] ph0_H=%d -> ph1_V=%d -> ph2_H=%d | rev=%d wake=%d drifts=%d lerr=%d\n",
		rep.b6_ph0_h_rx, rep.b6_ph1_v_rx, rep.b6_ph2_h_rx, rep.b6_reversals, rep.b6_wakes, rep.b6_drifts, rep.b6_lerr)

	sb: strings.Builder
	strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n"+
		"  \"campaign\": \"physis-mycelium-v01\",\n"+
		"  \"attempt\": \"gmn-a001\",\n"+
		"  \"authority\": \"proposed\",\n"+
		"  \"qualification\": \"HOLD\",\n"+
		"  \"elapsed_ms\": %d,\n"+
		"  \"ops\": %d,\n"+
		"  \"max_lerr\": %d,\n"+
		"  \"neg_clamps\": %d,\n"+
		"  \"total_cap_drifts\": %d,\n"+
		"  \"origin_root\": \"0x%016x\",\n"+
		"  \"b0_drc\": {{\"valid\":%v,\"rej_stealth\":%v,\"rej_zbridge\":%v,\"rej_port\":%v,\"rej_loop\":%v}},\n"+
		"  \"b1_wirecut\": {{\"pre_rx\":%d,\"pre_scars\":%d,\"failover_rx\":%d,\"used_backup\":%v,\"healed_edges\":%d,\"post_heal_rx\":%d,\"lerr\":%d}},\n"+
		"  \"b2_relays\": {{\"cold_e\":%d,\"cold_arr\":%d,\"warm_e\":%d,\"warm_arr\":%d,\"dead_bypass_ok\":%v,\"dead_bypass_arr\":%d,\"failovers\":%d,\"autoscales\":%d,\"lerr\":%d}},\n"+
		"  \"b3_sleep\": {{\"d2_pre\":%d,\"d2_fam\":%d,\"d2_reh\":%d,\"d3_pre\":%d,\"d3_fam\":%d,\"d3_reh\":%d,\"drifts\":%d,\"lerr\":%d}},\n"+
		"  \"b4_security\": {{\"good\":%d,\"crc_ref\":%d,\"belnap_quar\":%d,\"cap_noise_fb\":%d}},\n"+
		"  \"b5_autoscale\": {{\"scaled_w\":%d,\"promoted_dim\":%d,\"autoscales\":%d,\"zbridge_rx\":%d,\"zbridge_arr\":%d,\"lerr\":%d}},\n"+
		"  \"b6_flip\": {{\"ph0_h\":%d,\"ph1_v\":%d,\"ph2_h\":%d,\"rev\":%d,\"wake\":%d,\"drifts\":%d,\"lerr\":%d}}\n"+
		"}}\n",
		elapsed_ms, rep.total_ops, rep.max_lerr, rep.total_neg_clamps, rep.total_cap_drifts, rep.root,
		rep.drc_valid_ok, rep.drc_rej_stealth_ok, rep.drc_rej_zbridge_ok, rep.drc_rej_port_ok, rep.drc_rej_loop_ok,
		rep.b1_pre_cut_rx, rep.b1_pre_cut_scars, rep.b1_cut_failover_rx, rep.b1_used_backup, rep.b1_healed_edges, rep.b1_post_heal_rx, rep.b1_lerr,
		rep.b2_cold_e_tot, rep.b2_cold_arr, rep.b2_warm_e_tot, rep.b2_warm_arr, rep.b2_dead_bypass_ok, rep.b2_dead_bypass_arr, rep.b2_relay_failovers, rep.b2_relay_autoscales, rep.b2_lerr,
		rep.b3_2d_pre_rx, rep.b3_2d_famine_rx, rep.b3_2d_rehyd_rx, rep.b3_3d_pre_rx, rep.b3_3d_famine_rx, rep.b3_3d_rehyd_rx, rep.b3_cap_drifts, rep.b3_lerr,
		rep.b4_good_delivered, rep.b4_crc_refused, rep.b4_belnap_quar, rep.b4_cap_noise_fb,
		rep.b5_scaled_2d_w, rep.b5_promoted_dim, rep.b5_autoscales, rep.b5_zbridge_rx, rep.b5_zbridge_arr, rep.b5_lerr,
		rep.b6_ph0_h_rx, rep.b6_ph1_v_rx, rep.b6_ph2_h_rx, rep.b6_reversals, rep.b6_wakes, rep.b6_drifts, rep.b6_lerr)
	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
}
