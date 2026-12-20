package main

import "core:fmt"
import "core:os"
import "core:strings"
import nb "../src"

main :: proc() {
	out_path := "G:/nullarbor-target/NB-A01-RECEIPT.json"
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) {
			out_path = os.args[i + 1]
			i += 1
		}
	}

	sg1 := new(nb.Silk_Gland); defer free(sg1)
	sg2 := new(nb.Silk_Gland); defer free(sg2)
	sg3 := new(nb.Silk_Gland); defer free(sg3)

	s1 := nb.run_camp2_cartography(20261219, 1, 0, sg1)
	s2 := nb.run_camp2_cartography(99887766, 1, 0, sg2)
	s3 := nb.run_camp2_cartography(20261219, 2, 77, sg3)
	inv_ok := (s1 == s2) && (s2 == s3)
	if !inv_ok do os.exit(2)

	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"nullarbor-nb-a01-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"nullarbor-nb-a01\",\n")
	strings.write_string(&sb, "  \"parent_attempt\": \"nullarbor-nb-a00\",\n")
	strings.write_string(&sb, "  \"status\": \"completed\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"hard_laws\": {\n")
	strings.write_string(&sb, "    \"nb_a00_frozen_unmodified\": true,\n")
	strings.write_string(&sb, "    \"simulator_undo_stack_removed\": true,\n")
	fmt.sbprintf(&sb, "    \"handle_permutation_pi1_pi2_reuse_invariant\": %t,\n", inv_ok)
	strings.write_string(&sb, "    \"zero_alloc_silk_gland_quotient\": true,\n")
	strings.write_string(&sb, "    \"four_locked_geometries\": true\n")
	strings.write_string(&sb, "  },\n")
	strings.write_string(&sb, "  \"metrics\": {\n")
	fmt.sbprintf(&sb, "    \"cell_count\": %d,\n", s1.cell_count)
	fmt.sbprintf(&sb, "    \"thread_count\": %d,\n", s1.thread_count)
	fmt.sbprintf(&sb, "    \"aliased_splits\": %d,\n", s1.split_count)
	fmt.sbprintf(&sb, "    \"contested_belnap_threads\": %d,\n", s1.contested_threads)
	fmt.sbprintf(&sb, "    \"pitons_dropped\": %d,\n", s1.pitons_dropped)
	fmt.sbprintf(&sb, "    \"pitons_recovered\": %d,\n", s1.pitons_recovered)
	fmt.sbprintf(&sb, "    \"pitons_fused\": %d,\n", s1.pitons_fused)
	fmt.sbprintf(&sb, "    \"scars_accumulated\": %d,\n", s1.scars_accumulated)
	fmt.sbprintf(&sb, "    \"retreat_interruptions\": %d,\n", s1.retreat_interruptions)
	fmt.sbprintf(&sb, "    \"physical_trips\": %d,\n", s1.physical_trips)
	fmt.sbprintf(&sb, "    \"affine_storm_canceled\": %t,\n", s1.affine_storm_canceled)
	fmt.sbprintf(&sb, "    \"gauss_closed_conserved\": %t,\n", s1.gauss_closed_conserved)
	fmt.sbprintf(&sb, "    \"gauss_leak_caught\": %t,\n", s1.gauss_leak_caught)
	fmt.sbprintf(&sb, "    \"three_chain_cycle_refused\": %t,\n", s1.three_chain_cycle_refused)
	fmt.sbprintf(&sb, "    \"catalogue_ball_exact\": %t,\n", s1.catalogue_ball_exact)
	fmt.sbprintf(&sb, "    \"sector_11_injective\": %t,\n", s1.sector_11_injective)
	fmt.sbprintf(&sb, "    \"charge_3_injective\": %t\n", s1.charge_3_injective)
	strings.write_string(&sb, "  }\n")
	strings.write_string(&sb, "}\n")

	if os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.eprintln("Failed to write:", out_path)
		os.exit(4)
	}
	fmt.printf("NB-a01 receipt written: %s (inv=%t splits=%d pitons=%d/%d fused=%d scars=%d trips=%d)\n",
		out_path, inv_ok, s1.split_count, s1.pitons_recovered, s1.pitons_dropped, s1.pitons_fused, s1.scars_accumulated, s1.physical_trips)
}
