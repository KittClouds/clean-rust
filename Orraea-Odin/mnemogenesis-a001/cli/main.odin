package main

import "core:fmt"
import "core:os"
import "core:strings"
import mn "../src"

write_report_json :: proc(path: string, rep: ^mn.Mn_Full_Report) -> bool {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"schema\": \"MNEMOGENESIS-A001-REPORT-V01\",\n")
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"sizes\": {{\"organism\": %d, \"generator\": %d, \"ticket\": %d, \"juvenile\": %d}},\n",
		rep.size_organism, rep.size_gen, rep.size_ticket, rep.size_juvenile)
	fmt.sbprintf(&b, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

	// A1
	fmt.sbprintf(&b, "  \"a1_forgotten_teacher\": {{\n")
	fmt.sbprintf(&b, "    \"ordering_infam_strict\": %v,\n", rep.a1.ordering_infam_strict)
	fmt.sbprintf(&b, "    \"apprentice_total_dom\": %v,\n", rep.a1.apprentice_total_dom)
	fmt.sbprintf(&b, "    \"scholar_oof_tax_observed\": %v,\n", rep.a1.scholar_oof_tax_observed)
	fmt.sbprintf(&b, "    \"ordering_probe_win\": %v,\n", rep.a1.ordering_probe_win)
	fmt.sbprintf(&b, "    \"apprentice_oof_honest\": %v,\n", rep.a1.apprentice_oof_honest)
	fmt.sbprintf(&b, "    \"apprentice_late_drop\": %v,\n", rep.a1.apprentice_late_drop)
	fmt.sbprintf(&b, "    \"zero_child_forgetting\": %v,\n", rep.a1.zero_child_forgetting)
	fmt.sbprintf(&b, "    \"arms\": [\n")
	for i := 0; i < 4; i += 1 {
		a := rep.a1.arms[i]
		comma := "," if i < 3 else ""
		fmt.sbprintf(&b, "      {{\"name\": \"%s\", \"childhood_ok\": %d, \"childhood_recalled\": %d, \"adult_in_fam_ok\": %d, \"adult_compose_ok\": %d, \"adult_oof_ok\": %d, \"adult_total_ok\": %d, \"adult_probes_total\": %d, \"adult_probes_infam\": %d, \"adult_probes_compose\": %d, \"adult_probes_oof\": %d, \"adult_probes_oof_late\": %d, \"adult_ops_total\": %d, \"adult_ops_infam\": %d, \"adult_ops_compose\": %d, \"adult_ops_oof\": %d, \"oof_detections\": %d, \"oof_silent_misses\": %d, \"generators_end\": %d, \"molt_count\": %d, \"premolt_fails\": %d, \"final_bytes\": %d}}%s\n",
			a.name, a.childhood_ok, a.childhood_recalled, a.adult_in_fam_ok, a.adult_compose_ok, a.adult_oof_ok, a.adult_total_ok,
			a.adult_probes_total, a.adult_probes_infam, a.adult_probes_compose, a.adult_probes_oof, a.adult_probes_oof_late,
			a.adult_ops_total, a.adult_ops_infam, a.adult_ops_compose, a.adult_ops_oof,
			a.oof_detections, a.oof_silent_misses, a.generators_end, a.molt_count, a.premolt_fails, a.final_bytes, comma)
	}
	fmt.sbprintf(&b, "    ]\n  }},\n")

	// A2
	fmt.sbprintf(&b, "  \"a2_capacity_64_worlds\": {{\n")
	fmt.sbprintf(&b, "    \"archivist_hit_wall\": %v,\n", rep.a2.archivist_hit_wall)
	fmt.sbprintf(&b, "    \"scholar_64_of_64\": %v,\n", rep.a2.scholar_64_of_64)
	fmt.sbprintf(&b, "    \"apprentice_64_of_64\": %v,\n", rep.a2.apprentice_64_of_64)
	fmt.sbprintf(&b, "    \"apprentice_cheaper\": %v,\n", rep.a2.apprentice_cheaper)
	fmt.sbprintf(&b, "    \"arms\": [\n")
	for i := 0; i < 3; i += 1 {
		a := rep.a2.arms[i]
		comma := "," if i < 2 else ""
		fmt.sbprintf(&b, "      {{\"name\": \"%s\", \"acquired_ok\": %d, \"reconstructed_ok\": %d, \"generators_minted\": %d, \"tickets_stored\": %d, \"juvenile_left\": %d, \"molt_count\": %d, \"premolt_fails\": %d, \"charged_bytes\": %d, \"worlds_per_kib_x100\": %d, \"early_16_ops\": %d, \"late_16_ops\": %d, \"early_16_probes\": %d, \"late_16_probes\": %d, \"regen_ops_total\": %d}}%s\n",
			a.name, a.acquired_ok, a.reconstructed_ok, a.generators_minted, a.tickets_stored, a.juvenile_left,
			a.molt_count, a.premolt_fails, a.charged_bytes, a.worlds_per_kib_x100,
			a.early_16_ops, a.late_16_ops, a.early_16_probes, a.late_16_probes, a.regen_ops_total, comma)
	}
	fmt.sbprintf(&b, "    ]\n  }},\n")

	// A3
	fmt.sbprintf(&b, "  \"a3_semantic_disguise\": {{\n")
	fmt.sbprintf(&b, "    \"worlds_total\": %d, \"naive_gens\": %d, \"naive_consolidated\": %d, \"naive_bytes\": %d, \"sem_gens\": %d, \"sem_consolidated\": %d, \"sem_bytes\": %d, \"sem_recalled_ok\": %d, \"semantic_wins\": %v\n",
		rep.a3.worlds_total, rep.a3.naive_gens, rep.a3.naive_consolidated, rep.a3.naive_bytes,
		rep.a3.sem_gens, rep.a3.sem_consolidated, rep.a3.sem_bytes, rep.a3.sem_recalled_ok, rep.a3.semantic_wins)
	fmt.sbprintf(&b, "  }},\n")

	// A4
	fmt.sbprintf(&b, "  \"a4_incompressible_control\": {{\n")
	fmt.sbprintf(&b, "    \"incomp_worlds\": %d, \"refused_honestly\": %d, \"fake_gen_promos\": %d, \"false_accepts\": %d, \"billed_lut_bytes\": %d, \"all_ok\": %v\n",
		rep.a4.incomp_worlds, rep.a4.refused_honestly, rep.a4.fake_gen_promos, rep.a4.false_accepts, rep.a4.billed_lut_bytes, rep.a4.all_ok)
	fmt.sbprintf(&b, "  }},\n")

	// A5
	fmt.sbprintf(&b, "  \"a5_corruption_and_shift\": {{\n")
	fmt.sbprintf(&b, "    \"bit1_injected\": %d, \"bit1_healed\": %d, \"bit2_injected\": %d, \"bit2_contested\": %d, \"cbwa_seal_ok\": %v, \"cbwa_tamper_caught\": %v, \"cbwa_broken_caught\": %v, \"shift_new_fam_ok\": %d, \"shift_gen_minted\": %v, \"shift_old_intact\": %d, \"all_ok\": %v\n",
		rep.a5.bit1_injected, rep.a5.bit1_healed, rep.a5.bit2_injected, rep.a5.bit2_contested,
		rep.a5.cbwa_seal_ok, rep.a5.cbwa_tamper_caught, rep.a5.cbwa_broken_caught,
		rep.a5.shift_new_fam_ok, rep.a5.shift_gen_minted, rep.a5.shift_old_intact, rep.a5.all_ok)
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	err := os.write_entire_file(path, transmute([]u8)strings.to_string(b))
	return err == nil
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\mnemogenesis-a001\\mnemogenesis_run.json"
	if len(os.args) >= 2 {
		out_path = os.args[1]
	}

	rep := mn.mn_run_all()
	ok := write_report_json(out_path, &rep)
	fmt.printf("MNEMOGENESIS_A001 all_ok=%v origin_root=0x%016x org_bytes=%d write_ok=%v\n",
		rep.all_ok, rep.origin_root, rep.size_organism, ok)
	fmt.printf("  A1 Forgotten Teacher: infam_strict=%v app_dom=%v sch_oof_tax=%v probe_win=%v oof_honest=%v late_drop=%v zero_forgetting=%v\n",
		rep.a1.ordering_infam_strict, rep.a1.apprentice_total_dom, rep.a1.scholar_oof_tax_observed,
		rep.a1.ordering_probe_win, rep.a1.apprentice_oof_honest,
		rep.a1.apprentice_late_drop, rep.a1.zero_child_forgetting)
	for i := 0; i < 4; i += 1 {
		a := rep.a1.arms[i]
		fmt.printf("    %-14s ok=%2d/24 child_rec=%d/8 probes=%3d (in=%2d cmp=%2d oof=%2d late=%2d) ops=%7d gens=%d bytes=%d\n",
			a.name, a.adult_total_ok, a.childhood_recalled, a.adult_probes_total,
			a.adult_probes_infam, a.adult_probes_compose, a.adult_probes_oof, a.adult_probes_oof_late,
			a.adult_ops_total, a.generators_end, a.final_bytes)
	}
	fmt.printf("  A2 64-World Capacity: arch_wall=%v sch64=%v app64=%v app_cheaper=%v\n",
		rep.a2.archivist_hit_wall, rep.a2.scholar_64_of_64, rep.a2.apprentice_64_of_64, rep.a2.apprentice_cheaper)
	for i := 0; i < 3; i += 1 {
		a := rep.a2.arms[i]
		fmt.printf("    %-14s rec=%2d/64 gens=%d tix=%2d juv=%d bytes=%4d early_ops=%7d late_ops=%7d early_p=%3d late_p=%3d\n",
			a.name, a.reconstructed_ok, a.generators_minted, a.tickets_stored, a.juvenile_left,
			a.charged_bytes, a.early_16_ops, a.late_16_ops, a.early_16_probes, a.late_16_probes)
	}
	fmt.printf("  A3 Semantic Disguise: naive(gens=%d cons=%d/7 B=%d) vs sem(gens=%d cons=%d/7 rec=%d/7 B=%d) win=%v\n",
		rep.a3.naive_gens, rep.a3.naive_consolidated, rep.a3.naive_bytes,
		rep.a3.sem_gens, rep.a3.sem_consolidated, rep.a3.sem_recalled_ok, rep.a3.sem_bytes, rep.a3.semantic_wins)
	fmt.printf("  A4 Incompressible:    refused=%d/%d fake_gens=%d fa=%d billed_B=%d ok=%v\n",
		rep.a4.refused_honestly, rep.a4.incomp_worlds, rep.a4.fake_gen_promos, rep.a4.false_accepts, rep.a4.billed_lut_bytes, rep.a4.all_ok)
	fmt.printf("  A5 Corrupt+Shift:     1b=%d/%d 2b=%d/%d cbwa=(%v,%v,%v) new=%d/4 gen=%v old=%d/4 ok=%v\n",
		rep.a5.bit1_healed, rep.a5.bit1_injected, rep.a5.bit2_contested, rep.a5.bit2_injected,
		rep.a5.cbwa_seal_ok, rep.a5.cbwa_tamper_caught, rep.a5.cbwa_broken_caught,
		rep.a5.shift_new_fam_ok, rep.a5.shift_gen_minted, rep.a5.shift_old_intact, rep.a5.all_ok)

	if !rep.all_ok || !ok {
		os.exit(1)
	}
}
