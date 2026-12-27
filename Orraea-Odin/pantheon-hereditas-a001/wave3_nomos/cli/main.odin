package main

import "core:fmt"
import "core:os"
import "core:strings"
import sh "../../shared"
import w3n ".."

h6_law_name :: proc(l: w3n.H6_Law_Id) -> string {
	switch l {
	case .L0_SYNAPSE_LAW: return "L0_SYNAPSE_LAW"
	case .L1_ATTN_LAW:    return "L1_ATTN_LAW"
	case .L2_ACT_LAW:     return "L2_ACT_LAW"
	case .L3_HOLO_LAW:    return "L3_HOLO_LAW"
	case .L4_HOMEO_LAW:   return "L4_HOMEO_LAW"
	case .L5_CREDIT_LAW:  return "L5_CREDIT_LAW"
	case .L6_FORAGE_LAW:  return "L6_FORAGE_LAW"
	}
	return "UNKNOWN"
}

main :: proc() {
	out_path := "w3_nomos_results.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	ops: u64 = 0
	h6 := w3n.run_h6_nomos(&ops)

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, `  "campaign": "pantheon-hereditas-v01",` + "\n")
	fmt.sbprintf(&sb, `  "attempt": "a001",` + "\n")
	fmt.sbprintf(&sb, `  "wave": "wave3_nomos",` + "\n")
	fmt.sbprintf(&sb, `  "standing": "proposed",` + "\n")
	fmt.sbprintf(&sb, `  "qualification": "HOLD",` + "\n")
	fmt.sbprintf(&sb, `  "total_ops": %d,` + "\n", ops)
	fmt.sbprintf(&sb, `  "h6": {{"gate":"%s","n_useful_laws":%d,"credit_identifies_k":%s,"forage_saves_probes":%s,"attn_selects_anc":%s,"holo_liar_caught":%s,"laws":[`,
		sh.her_disp_str(h6.gate), h6.n_useful_laws,
		"true" if h6.credit_identifies_k else "false",
		"true" if h6.forage_saves_probes else "false",
		"true" if h6.attn_selects_anc else "false",
		"true" if h6.holo_liar_caught else "false",
	)
	for l, i in h6.laws {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"law":"%s","with_pm":%d,"wo_pm":%d,"delta_pm":%d,"bytes":%d,"probes_saved":%d,"useful":%s,"ops":%d}}`,
			h6_law_name(l.law), l.ablation_with_pm, l.ablation_wo_pm, l.delta_pm,
			l.bytes_used, l.probes_saved, "true" if l.independent_utility else "false", l.ops,
		)
	}
	strings.write_string(&sb, `],"reactions":[`)
	for r, i in h6.reactions {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, `{{"name":"%s","metric_pm":%d,"base_pm":%d,"gain_pm":%d,"passed":%s}}`,
			r.name, r.metric_pm, r.baseline_pm, r.gain_pm, "true" if r.passed else "false",
		)
	}
	strings.write_string(&sb, "]}\n}\n")

	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil { os.exit(1) }
	fmt.printf("HEREDITAS_W3_NOMOS: H6=%s useful=%d/7 saved=%d ops=%d\n",
		sh.her_disp_str(h6.gate), h6.n_useful_laws, h6.laws[6].probes_saved, ops)
}
