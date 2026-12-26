package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import hpr "../../hepar/src"
import styx "../src"

tier_name :: proc(t: u8) -> string {
	#partial switch hpr.Hpr_Tier(t) {
	case .Recycle:        return "Recycle"
	case .Archive_Recipe: return "Archive_Recipe"
	case .Pin_Active:     return "Pin_Active"
	}
	return "Unknown"
}

main :: proc() {
	t0 := time.now()
	r1 := styx.run_styx_archivist_a001()
	elapsed_ms := time.duration_milliseconds(time.since(t0))
	r2 := styx.run_styx_archivist_a001()
	det_ok := (r1.origin_root == r2.origin_root) &&
		(r1.total_exact_pairs == r2.total_exact_pairs) &&
		(r1.total_ak_saved_ops == r2.total_ak_saved_ops)

	fmt.printf("STYX-ARCHIVIST-A001 (NTT x FERRYMAN x ENTROPIA x ANAMNESIS_KODI x HEPAR) | elapsed=%.2f ms | det_ok=%v | root=0x%016x\n",
		elapsed_ms, det_ok, r1.origin_root)
	fmt.printf("  SCEN_A CLEAN:  fm_status=%d exact=%d/8 ambig=0x%x | ent_prot=%d decoh=%d | ak_skip=%d rep=%d ops=%d(vs %d blind) | fiber_uniq=%d open=%d(d=%d) | hepar=%s\n",
		r1.scen_a_clean.fm_status, r1.scen_a_clean.fm_exact_matched, r1.scen_a_clean.fm_ambiguous_mask,
		r1.scen_a_clean.ent_protected, r1.scen_a_clean.ent_decohered,
		r1.scen_a_clean.ak_skipped_by_ent, r1.scen_a_clean.ak_repaired_exact,
		r1.scen_a_clean.gated_ak_ops, r1.scen_a_clean.blind_ak_ops,
		r1.scen_a_clean.ak_fiber_unique, r1.scen_a_clean.ak_fiber_open, r1.scen_a_clean.ak_minimax_depth,
		tier_name(r1.scen_a_clean.hepar_tier_clean))
	fmt.printf("  SCEN_B AMBIG:  fm_status=%d exact=%d/8 ambig=0x%x | ent_prot=%d decoh=%d | waste=%d(vs %d blind) | hepar=%s\n",
		r1.scen_b_ambig.fm_status, r1.scen_b_ambig.fm_exact_matched, r1.scen_b_ambig.fm_ambiguous_mask,
		r1.scen_b_ambig.ent_protected, r1.scen_b_ambig.ent_decohered,
		r1.scen_b_ambig.gated_wasted_pins, r1.scen_b_ambig.blind_wasted_pins,
		tier_name(r1.scen_b_ambig.hepar_tier_ambig))
	fmt.printf("  SCEN_C HALL:   fm_status=%d exact=%d/8 hall_L=0x%x hall_R=0x%x | waste=%d(vs %d blind) | hepar=%s\n",
		r1.scen_c_hall.fm_status, r1.scen_c_hall.fm_exact_matched,
		r1.scen_c_hall.fm_hall_left_mask, r1.scen_c_hall.fm_hall_right_mask,
		r1.scen_c_hall.gated_wasted_pins, r1.scen_c_hall.blind_wasted_pins,
		tier_name(r1.scen_c_hall.hepar_tier_hall))
	fmt.printf("  64-TRIAL SWEEP: exact_pairs=%d | ambig_caught=%d/16 | hall_caught=%d/16 | ak_ops_saved=%d | wasted_pins=%d(vs %d blind) | hepar_echo_best=%d\n",
		r1.total_exact_pairs, r1.total_ambig_caught, r1.total_hall_caught,
		r1.total_ak_saved_ops, r1.total_gated_waste, r1.total_blind_waste, r1.hepar_echo_best)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"attempt\": \"styx-archivist-a001\",\n  \"elapsed_ms\": %.2f,\n  \"det_ok\": %v,\n  \"origin_root\": \"0x%016x\",\n",
		elapsed_ms, det_ok, r1.origin_root)
	fmt.sbprintf(&b, "  \"scen_a\": {{\"fm_exact\": %d, \"fm_ambig\": %d, \"ent_prot\": %d, \"ent_decoh\": %d, \"ak_skip\": %d, \"ak_rep\": %d, \"gated_ak_ops\": %d, \"blind_ak_ops\": %d, \"fiber_uniq\": %d, \"fiber_open\": %d, \"minimax_d\": %d, \"hepar_tier\": \"%s\"}},\n",
		r1.scen_a_clean.fm_exact_matched, r1.scen_a_clean.fm_ambiguous_mask,
		r1.scen_a_clean.ent_protected, r1.scen_a_clean.ent_decohered,
		r1.scen_a_clean.ak_skipped_by_ent, r1.scen_a_clean.ak_repaired_exact,
		r1.scen_a_clean.gated_ak_ops, r1.scen_a_clean.blind_ak_ops,
		r1.scen_a_clean.ak_fiber_unique, r1.scen_a_clean.ak_fiber_open, r1.scen_a_clean.ak_minimax_depth,
		tier_name(r1.scen_a_clean.hepar_tier_clean))
	fmt.sbprintf(&b, "  \"scen_b\": {{\"fm_exact\": %d, \"fm_ambig\": %d, \"blind_waste\": %d, \"gated_waste\": %d, \"hepar_tier\": \"%s\"}},\n",
		r1.scen_b_ambig.fm_exact_matched, r1.scen_b_ambig.fm_ambiguous_mask,
		r1.scen_b_ambig.blind_wasted_pins, r1.scen_b_ambig.gated_wasted_pins,
		tier_name(r1.scen_b_ambig.hepar_tier_ambig))
	fmt.sbprintf(&b, "  \"scen_c\": {{\"fm_exact\": %d, \"hall_L\": %d, \"hall_R\": %d, \"blind_waste\": %d, \"gated_waste\": %d, \"hepar_tier\": \"%s\"}},\n",
		r1.scen_c_hall.fm_exact_matched, r1.scen_c_hall.fm_hall_left_mask, r1.scen_c_hall.fm_hall_right_mask,
		r1.scen_c_hall.blind_wasted_pins, r1.scen_c_hall.gated_wasted_pins,
		tier_name(r1.scen_c_hall.hepar_tier_hall))
	fmt.sbprintf(&b, "  \"sweep_64\": {{\"exact_pairs\": %d, \"ambig_caught\": %d, \"hall_caught\": %d, \"ak_ops_saved\": %d, \"blind_waste\": %d, \"gated_waste\": %d, \"hepar_echo_best\": %d}}\n}}\n",
		r1.total_exact_pairs, r1.total_ambig_caught, r1.total_hall_caught,
		r1.total_ak_saved_ops, r1.total_blind_waste, r1.total_gated_waste, r1.hepar_echo_best)

	out_path := "C:/orraea-odin-target/styx-archivist-a001/styx_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
}
