package main

// ============================================================================
// PANTHEON · HEREDITAS (`pantheon-hereditas-a001`) · Wave II CLI Runner
// Runs H03 (Synaptogenesis) + H04 (Homeostasis: GOO W5 + W6 Investigation).
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import sh "../../shared"
import w2 ".."

h4_pol_name :: proc(p: w2.H4_Maint_Policy) -> string {
	switch p {
	case .P0_FROZEN_V3_RELAX:         return "P0_FROZEN_V3_RELAX"
	case .P1_TRAFFIC_ONLY:            return "P1_TRAFFIC_ONLY"
	case .P2_BLIND_DECAY_NO_SHELTER:  return "P2_BLIND_DECAY_NO_SHELTER"
	case .P3_USEFUL_REINFORCED_HOMEO: return "P3_USEFUL_REINFORCED_HOMEO"
	}
	return "UNKNOWN"
}

h3_arm_name :: proc(a: w2.H3_Topo_Arm) -> string {
	switch a {
	case .T0_FIXED_DIAMOND:    return "T0_FIXED_DIAMOND"
	case .T1_DENSE_K4:         return "T1_DENSE_K4"
	case .T2_RANDOM_SPARSE:    return "T2_RANDOM_SPARSE"
	case .T3_ADAPTIVE_GOO_SYN: return "T3_ADAPTIVE_GOO_SYN"
	}
	return "UNKNOWN"
}

main :: proc() {
	out_path := "w2_results.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	ops: u64 = 0
	h3 := w2.run_h3_synaptogenesis(&ops)
	h4 := w2.run_h4_homeostasis(&ops)

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, `  "campaign": "pantheon-hereditas-v01",` + "\n")
	fmt.sbprintf(&sb, `  "attempt": "a001",` + "\n")
	fmt.sbprintf(&sb, `  "wave": "wave2",` + "\n")
	fmt.sbprintf(&sb, `  "standing": "proposed",` + "\n")
	fmt.sbprintf(&sb, `  "qualification": "HOLD",` + "\n")
	fmt.sbprintf(&sb, `  "total_ops": %d,` + "\n", ops)

	fmt.sbprintf(&sb, `  "h3": {{"gate":"%s","discovers_diamond":%s,"beats_fixed_on_shift":%s,"lower_energy_than_k4":%s,"rows":[`,
		sh.her_disp_str(h3.gate),
		"true" if h3.discovers_diamond else "false",
		"true" if h3.beats_fixed_on_shift else "false",
		"true" if h3.lower_energy_than_k4 else "false",
	)
	for r, i in h3.rows {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"arm":"%s","env0_pm":%d,"env1_pm":%d,"env2_pm":%d,"jaccard_pm":%d,"edges":%d,"energy":%d,"lerr":%d,"ops":%d}}`,
			h3_arm_name(r.arm), r.env0_acc_pm, r.env1_inv_acc_pm, r.env2_bypass_acc_pm,
			r.diamond_jaccard_pm, r.active_edges, r.total_energy_cost, r.max_abs_lerr, r.ops,
		)
	}
	strings.write_string(&sb, "]},\n")

	fmt.sbprintf(&sb, `  "h4": {{"gate":"%s","frozen_w5_evap_pkts":%d,"frozen_w6_pore_pkts":%d,"p3_beats_traffic_only":%s,"p3_beats_blind_decay":%s,"w5_rows":[`,
		sh.her_disp_str(h4.gate), h4.frozen_w5_evap_pkts, h4.frozen_w6_pore_pkts,
		"true" if h4.p3_beats_traffic_only else "false",
		"true" if h4.p3_beats_blind_decay else "false",
	)
	for r, i in h4.w5_rows {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"policy":"%s","quiet_k":%d,"quiet_deliv_pm":%d,"chatty_k":%d,"chatty_waste_pm":%d,"maint":%d,"lerr":%d,"quiet_ok":%s,"junk_pruned":%s}}`,
			h4_pol_name(r.policy), r.quiet_k_final, r.quiet_delivery_pm, r.chatty_k_final,
			r.chatty_waste_pm, r.maint_energy_spent, r.max_abs_lerr,
			"true" if r.quiet_preserved else "false", "true" if r.junk_pruned else "false",
		)
	}
	fmt.sbprintf(&sb, `],"w6":{{"frozen_deliv":%d,"frozen_stalled":%s,"homeo_deliv":%d,"noise_blk":%d,"false_alarms":%d,"inj_loss":%d,"det_loss":%d,"lerr":%d,"ok":%s}}` + "}\n",
		h4.w6.frozen_pore_deliv_64, "true" if h4.w6.frozen_pore_stalled else "false",
		h4.w6.homeo_pore_deliv_64, h4.w6.homeo_noise_blocked_16, h4.w6.homeo_false_loss_alarms,
		h4.w6.injected_loss_cnt, h4.w6.detected_real_loss_cnt, h4.w6.max_abs_lerr,
		"true" if h4.w6.separation_ok else "false",
	)
	strings.write_string(&sb, "}\n")

	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil { os.exit(1) }
	fmt.printf("HEREDITAS_W2: H3=%s(jacc=%d) H4=%s(w5=%d/64 w6=%d/64) ops=%d\n",
		sh.her_disp_str(h3.gate), h3.rows[3].diamond_jaccard_pm,
		sh.her_disp_str(h4.gate), h4.frozen_w5_evap_pkts, h4.frozen_w6_pore_pkts, ops)
}
