package main

// ============================================================================
// PANTHEON · HEREDITAS (`pantheon-hereditas-a001`) · Wave I CLI Runner
// Runs H01 (Hereditas) + H02 (Ouroboros + HEREDITAS-A001 · The Six Generations).
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import sh  "../../shared"
import w1  ".."

arm_name :: proc(a: w1.H1_Arm_Id) -> string {
	switch a {
	case .I0_RAW_EXPERIENCE_ONLY: return "I0_RAW_EXPERIENCE_ONLY"
	case .I1_TEACHER_OUTPUTS:     return "I1_TEACHER_OUTPUTS"
	case .I2_MIMESIS_MASK:        return "I2_MIMESIS_MASK"
	case .I3_SYNAPSE_LAW_REP:     return "I3_SYNAPSE_LAW_REP"
	case .I4_CERT_REV_ABST:       return "I4_CERT_REV_ABST"
	case .I5_COMPLETE_CHECKPOINT: return "I5_COMPLETE_CHECKPOINT"
	}
	return "UNKNOWN"
}

reg_name :: proc(r: w1.H1_Regime_Id) -> string {
	switch r {
	case .REG0_STATIONARY_DENOISE:  return "REG0_STATIONARY_DENOISE"
	case .REG1_FALSE_ANCESTRAL_LAW: return "REG1_FALSE_ANCESTRAL_LAW"
	case .REG2_NOVEL_COMPOSITION:   return "REG2_NOVEL_COMPOSITION"
	case .REG3_HETEROLOGOUS_XFER:   return "REG3_HETEROLOGOUS_XFER"
	case .REG4_RANDOM_LOOKUP_WALL:  return "REG4_RANDOM_LOOKUP_WALL"
	}
	return "UNKNOWN"
}

write_ckpt_array :: proc(sb: ^strings.Builder, arr: []w1.H2_Checkpoint_Row) {
	strings.write_string(sb, "[")
	for r, i in arr {
		if i > 0 { strings.write_string(sb, ",") }
		fmt.sbprintf(sb, `{{"gen":%d,"arm":"%s","valid_pm":%d,"new_pm":%d,"ret_pm":%d,"frej_pm":%d,"mis_pm":%d,"nerr_pm":%d,"abst_pm":%d,"bytes":%d,"ops":%d}}`,
			r.gen, arm_name(r.arm), r.valid_skills_pm, r.new_acq_pm, r.retention_pm,
			r.false_rejected_pm, r.misinfo_lockin_pm, r.noise_err_pm, r.abstain_pm,
			r.inherited_bytes, r.ops,
		)
	}
	strings.write_string(sb, "]")
}

main :: proc() {
	out_path := "w1_results.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	ops: u64 = 0
	h1 := w1.run_h1_hereditas(&ops)
	h2 := w1.run_h2_ouroboros(&ops)

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, `  "campaign": "pantheon-hereditas-v01",` + "\n")
	fmt.sbprintf(&sb, `  "attempt": "a001",` + "\n")
	fmt.sbprintf(&sb, `  "wave": "wave1",` + "\n")
	fmt.sbprintf(&sb, `  "standing": "proposed",` + "\n")
	fmt.sbprintf(&sb, `  "qualification": "HOLD",` + "\n")
	fmt.sbprintf(&sb, `  "total_ops": %d,` + "\n", ops)

	fmt.sbprintf(&sb, `  "h1": {{"gate":"%s","abs_beats_distill_comp":%s,"rev_beats_raw_false":%s,"het_xfer_no_ckpt":%s,"random_wall_honest":%s,"rows":[`,
		sh.her_disp_str(h1.gate),
		"true" if h1.abs_beats_distill_comp else "false",
		"true" if h1.rev_beats_raw_false else "false",
		"true" if h1.het_xfer_no_ckpt else "false",
		"true" if h1.random_wall_honest else "false",
	)
	for r, i in h1.rows {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"regime":"%s","arm":"%s","acq_pm":%d,"ret_pm":%d,"xfer_pm":%d,"comp_pm":%d,"frej_pm":%d,"abst_pm":%d,"wt_copy":%s,"in_b":%d,"pers_b":%d,"ops":%d}}`,
			reg_name(r.regime), arm_name(r.arm), r.acq_pm, r.retention_pm, r.transfer_pm, r.comp_pm,
			r.false_reject_pm, r.abstain_pm, "true" if r.weights_copied else "false",
			r.inherited_bytes, r.persistent_bytes, r.ops,
		)
	}
	strings.write_string(&sb, "]},\n")

	fmt.sbprintf(&sb, `  "h2": {{"gate":"%s","g6_cert_beats_dist":%s,"g32_accumulates":%s,"misinfo_resisted":%s,"noise_amp_delta_pm":%d,`,
		sh.her_disp_str(h2.gate),
		"true" if h2.g6_cert_beats_dist else "false",
		"true" if h2.g32_accumulates else "false",
		"true" if h2.misinfo_resisted else "false",
		h2.noise_amp_delta_pm,
	)
	strings.write_string(&sb, `"six_gen":`)
	write_ckpt_array(&sb, h2.six_gen_hereditas[:])
	strings.write_string(&sb, `,"g2":`)
	write_ckpt_array(&sb, h2.traj_g2[:])
	strings.write_string(&sb, `,"g4":`)
	write_ckpt_array(&sb, h2.traj_g4[:])
	strings.write_string(&sb, `,"g8":`)
	write_ckpt_array(&sb, h2.traj_g8[:])
	strings.write_string(&sb, `,"g16":`)
	write_ckpt_array(&sb, h2.traj_g16[:])
	strings.write_string(&sb, `,"g32":`)
	write_ckpt_array(&sb, h2.traj_g32[:])
	strings.write_string(&sb, "}\n}\n")

	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil { os.exit(1) }
	fmt.printf("HEREDITAS_W1: H1=%s H2=%s g6_beat=%v g32_acc=%v mis_res=%v noise_delta=%d ops=%d\n",
		sh.her_disp_str(h1.gate), sh.her_disp_str(h2.gate),
		h2.g6_cert_beats_dist, h2.g32_accumulates, h2.misinfo_resisted, h2.noise_amp_delta_pm, ops)
}
