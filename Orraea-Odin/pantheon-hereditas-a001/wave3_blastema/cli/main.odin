package main

import "core:fmt"
import "core:os"
import "core:strings"
import sh "../../shared"
import w3b ".."

h5_cond_name :: proc(c: w3b.H5_Condition_Id) -> string {
	switch c {
	case .C0_FULL_CHECKPOINT_COPY:  return "C0_FULL_CHECKPOINT_COPY"
	case .C1_NO_K_VIRGIN_CONTROL:   return "C1_NO_K_VIRGIN_CONTROL"
	case .C2_BLASTEMA_ISO_REGEN:    return "C2_BLASTEMA_ISO_REGEN"
	case .C3_BLASTEMA_NONISO_REGEN: return "C3_BLASTEMA_NONISO_REGEN"
	case .C4_REPEATED_REGEN_3GEN:   return "C4_REPEATED_REGEN_3GEN"
	}
	return "UNKNOWN"
}

main :: proc() {
	out_path := "w3_blastema_results.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	ops: u64 = 0
	h5 := w3b.run_h5_blastema(&ops)

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, `  "campaign": "pantheon-hereditas-v01",` + "\n")
	fmt.sbprintf(&sb, `  "attempt": "a001",` + "\n")
	fmt.sbprintf(&sb, `  "wave": "wave3_blastema",` + "\n")
	fmt.sbprintf(&sb, `  "standing": "proposed",` + "\n")
	fmt.sbprintf(&sb, `  "qualification": "HOLD",` + "\n")
	fmt.sbprintf(&sb, `  "total_ops": %d,` + "\n", ops)
	fmt.sbprintf(&sb, `  "h5": {{"gate":"%s","k_drives_noniso":%s,"k_beats_no_k":%s,"repeated_holds_3gen":%s,"rows":[`,
		sh.her_disp_str(h5.gate),
		"true" if h5.k_drives_noniso else "false",
		"true" if h5.k_beats_no_k else "false",
		"true" if h5.repeated_holds_3gen else "false",
	)
	for r, i in h5.rows {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"cond":"%s","pre_pm":%d,"post_pm":%d,"gen3_pm":%d,"alt_pm":%d,"canon_ovl_pm":%d,"snap_b":%d,"k_b":%d,"lerr":%d,"ops":%d}}`,
			h5_cond_name(r.cond), r.pre_acc_pm, r.post_acc_pm, r.gen3_acc_pm,
			r.alt_topo_acc_pm, r.canonical_overlap_pm, r.snapshot_bytes, r.k_bytes, r.lerr, r.reg_ops,
		)
	}
	strings.write_string(&sb, "]}\n}\n")

	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil { os.exit(1) }
	fmt.printf("HEREDITAS_W3_BLASTEMA: H5=%s noniso=%v ops=%d\n", sh.her_disp_str(h5.gate), h5.k_drives_noniso, ops)
}
