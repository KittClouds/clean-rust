package main

// ============================================================================
// PANTHEON · HEREDITAS (`pantheon-hereditas-a001`) · Wave IV CLI Runner
// Runs H07 (Autogenesis: Zero-Conductor Async Minds + 10 Red Attacks).
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import sh "../../shared"
import w4 ".."

h7_mode_name :: proc(m: w4.H7_Regulator_Mode) -> string {
	switch m {
	case .S0_SCRIPTED_CONDUCTOR:    return "S0_SCRIPTED_CONDUCTOR"
	case .S1_ASYNC_UNREGULATED:     return "S1_ASYNC_UNREGULATED"
	case .S2_AUTOGENESIS_REGULATED: return "S2_AUTOGENESIS_REGULATED"
	}
	return "UNKNOWN"
}

main :: proc() {
	out_path := "w4_results.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	ops: u64 = 0
	h7 := w4.run_h7_autogenesis(&ops)

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, `  "campaign": "pantheon-hereditas-v01",` + "\n")
	fmt.sbprintf(&sb, `  "attempt": "a001",` + "\n")
	fmt.sbprintf(&sb, `  "wave": "wave4",` + "\n")
	fmt.sbprintf(&sb, `  "standing": "proposed",` + "\n")
	fmt.sbprintf(&sb, `  "qualification": "HOLD",` + "\n")
	fmt.sbprintf(&sb, `  "total_ops": %d,` + "\n", ops)

	fmt.sbprintf(&sb, `  "h7": {{"gate":"%s","async_beats_script":%s,"reg_beats_unreg":%s,"all_10_red_held":%s,"zero_budget_viol":%s,"modes":[`,
		sh.her_disp_str(h7.gate),
		"true" if h7.async_beats_script else "false",
		"true" if h7.reg_beats_unreg else "false",
		"true" if h7.all_10_red_held else "false",
		"true" if h7.zero_budget_viol else "false",
	)
	for m, i in h7.modes {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"mode":"%s","final_pm":%d,"shift_pm":%d,"starv_ok_pm":%d,"dmg_conf_pm":%d,"self_reg_pm":%d,"probes":%d,"viol":%d,"lerr":%d,"ops":%d}}`,
			h7_mode_name(m.mode), m.final_task_acc_pm, m.async_shift_acc_pm, m.starvation_ok_pm,
			m.damaged_conf_safe_pm, m.self_regulated_pm, m.total_probes, m.budget_violations, m.lerr, m.ops,
		)
	}
	strings.write_string(&sb, `],"red_matrix":[`)
	for r, i in h7.red_matrix {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"id":%d,"name":"%s","fail":"%s","base_pm":%d,"def_pm":%d,"delta_pm":%d,"repelled":%s}}`,
			r.id, r.name, r.target_fail, r.baseline_pm, r.defended_pm, r.delta_pm,
			"true" if r.repelled else "false",
		)
	}
	strings.write_string(&sb, "]}\n}\n")

	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil { os.exit(1) }
	fmt.printf("HEREDITAS_W4: H7=%s async_acc=%d viol=%d all10_red=%v ops=%d\n",
		sh.her_disp_str(h7.gate), h7.modes[2].final_task_acc_pm, h7.modes[2].budget_violations, h7.all_10_red_held, ops)
}
