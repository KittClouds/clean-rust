package main

import "core:fmt"
import "core:os"
import "core:strings"
import mn2 "../src"

write_json :: proc(path: string, rep: ^mn2.Mn2_Full_Report) -> bool {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"schema\": \"MNEMOGENESIS-A002-INVESTIGATION-V01\",\n")
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

	fmt.sbprintf(&b, "  \"i1_coordinate_migration\": {{\n")
	fmt.sbprintf(&b, "    \"a001_repro_f1_ok\": %v, \"a001_repro_f2_ok\": %v, \"right_lift_ok\": %d, \"right_lift_migrated\": %d, \"left_lift_ok\": %d, \"left_lift_migrated\": %d, \"quad_3stage_ok\": %d, \"quad_3stage_migrated\": %d, \"poison_rolled_back\": %v, \"poison_old_preserved\": %d, \"all_ok\": %v\n",
		rep.i1.a001_repro_f1_ok, rep.i1.a001_repro_f2_ok,
		rep.i1.right_lift_ok, rep.i1.right_lift_migrated,
		rep.i1.left_lift_ok, rep.i1.left_lift_migrated,
		rep.i1.quad_3stage_ok, rep.i1.quad_3stage_migrated,
		rep.i1.poison_rolled_back, rep.i1.poison_old_preserved, rep.i1.all_ok)
	fmt.sbprintf(&b, "  }},\n")

	fmt.sbprintf(&b, "  \"i2_seal_boundary\": {{\n")
	fmt.sbprintf(&b, "    \"a001_body_tampers_caught\": %d, \"a002_clean_ok\": %v, \"a002_env_tamper_caught\": %v, \"a002_parent_caught\": %v, \"a002_ast_op_caught\": %v, \"a002_ast_const_caught\": %v, \"a002_ticket_param_caught\": %v, \"a002_juvenile_ast_caught\": %v, \"a002_total_caught\": %d, \"all_ok\": %v\n",
		rep.i2.a001_body_tampers_caught, rep.i2.a002_clean_ok,
		rep.i2.a002_env_tamper_caught, rep.i2.a002_parent_caught,
		rep.i2.a002_ast_op_caught, rep.i2.a002_ast_const_caught,
		rep.i2.a002_ticket_param_caught, rep.i2.a002_juvenile_ast_caught,
		rep.i2.a002_total_caught, rep.i2.all_ok)
	fmt.sbprintf(&b, "  }},\n")

	fmt.sbprintf(&b, "  \"i3_bias_tax_and_erotesis\": {{\n")
	fmt.sbprintf(&b, "    \"scholar_B_positive\": %v, \"apprentice_B_negative\": %v, \"erotesis_beats_app\": %v, \"all_decomp_exact\": %v, \"all_ok\": %v,\n",
		rep.i3.scholar_B_positive, rep.i3.apprentice_B_negative, rep.i3.erotesis_beats_app, rep.i3.all_decomp_exact, rep.i3.all_ok)
	fmt.sbprintf(&b, "    \"arms\": [\n")
	for i := 0; i < 5; i += 1 {
		a := rep.i3.arms[i]
		comma := "," if i < 4 else ""
		fmt.sbprintf(&b, "      {{\"name\": \"%s\", \"exact_ok\": %d, \"child_rec\": %d, \"probes_total\": %d, \"ops_total\": %d, \"c_recruit\": %d, \"c_reject\": %d, \"c_solve\": %d, \"delta_c_solve\": %d, \"bias_tax_B\": %d, \"decomp_exact\": %v}}%s\n",
			a.name, a.exact_ok, a.child_rec, a.probes_total, a.ops_total,
			a.c_recruit, a.c_reject, a.c_solve, a.delta_c_solve, a.bias_tax_B, a.decomp_exact, comma)
	}
	fmt.sbprintf(&b, "    ]\n  }},\n")

	fmt.sbprintf(&b, "  \"i4_lifecycle_breakeven\": {{\n")
	fmt.sbprintf(&b, "    \"prod_start_tier\": %d, \"prod_promo_at_world\": %d, \"prod_final_tier\": %d, \"prod_net_gain\": %d, \"dead_start_tier\": %d, \"dead_evicted\": %v, \"dead_worlds_intact\": %d, \"all_ok\": %v\n",
		rep.i4.prod_start_tier, rep.i4.prod_promo_at_world, rep.i4.prod_final_tier, rep.i4.prod_net_gain,
		rep.i4.dead_start_tier, rep.i4.dead_evicted, rep.i4.dead_worlds_intact, rep.i4.all_ok)
	fmt.sbprintf(&b, "  }},\n")

	fmt.sbprintf(&b, "  \"i5_autonomous_compose\": {{\n")
	fmt.sbprintf(&b, "    \"pairs_tested\": %d, \"involutions_found\": %d, \"redundant_rejected\": %d, \"novel_discovered\": %d, \"unseen_composed_ok\": %d, \"all_ok\": %v\n",
		rep.i5.pairs_tested, rep.i5.involutions_found, rep.i5.redundant_rejected, rep.i5.novel_discovered, rep.i5.unseen_composed_ok, rep.i5.all_ok)
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	err := os.write_entire_file(path, transmute([]u8)strings.to_string(b))
	return err == nil
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\mnemogenesis-a002\\mnemogenesis_a002_run.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	rep := mn2.mn2_run_all()
	ok := write_json(out_path, &rep)
	fmt.printf("MNEMOGENESIS_A002 all_ok=%v origin_root=0x%016x write_ok=%v\n", rep.all_ok, rep.origin_root, ok)
	fmt.printf("  I1 Coord Migration: a001_bug_repro=(f1=%v,f2=%v) right=%d/3(mig=%d) left=%d/3(mig=%d) quad3=%d/4(mig=%d) poison_rb=(%v,%d/2) ok=%v\n",
		rep.i1.a001_repro_f1_ok, rep.i1.a001_repro_f2_ok,
		rep.i1.right_lift_ok, rep.i1.right_lift_migrated,
		rep.i1.left_lift_ok, rep.i1.left_lift_migrated,
		rep.i1.quad_3stage_ok, rep.i1.quad_3stage_migrated,
		rep.i1.poison_rolled_back, rep.i1.poison_old_preserved, rep.i1.all_ok)
	fmt.printf("  I2 Seal Boundary:   a001_body_caught=%d/3 vs a002_full_caught=%d/6 ok=%v\n",
		rep.i2.a001_body_tampers_caught, rep.i2.a002_total_caught, rep.i2.all_ok)
	fmt.printf("  I3 Bias Tax + Ero:  sch_B>0=%v app_B<0=%v ero_wins=%v decomp_ok=%v ok=%v\n",
		rep.i3.scholar_B_positive, rep.i3.apprentice_B_negative, rep.i3.erotesis_beats_app, rep.i3.all_decomp_exact, rep.i3.all_ok)
	for i := 0; i < 5; i += 1 {
		a := rep.i3.arms[i]
		fmt.printf("    %-22s ok=%2d/24 ch=%d/8 probes=%3d ops=%7d (rec=%3d rej=%5d slv=%7d dSlv=%7d B=%+8d) wall=%dus\n",
			a.name, a.exact_ok, a.child_rec, a.probes_total, a.ops_total,
			a.c_recruit, a.c_reject, a.c_solve, a.delta_c_solve, a.bias_tax_B, a.wall_us)
	}
	fmt.printf("  I4 Break-Even:      prod(start=%d promo@W%d end=%d net=%+d) dead(start=%d evict=%v intact=%d/2) ok=%v\n",
		rep.i4.prod_start_tier, rep.i4.prod_promo_at_world, rep.i4.prod_final_tier, rep.i4.prod_net_gain,
		rep.i4.dead_start_tier, rep.i4.dead_evicted, rep.i4.dead_worlds_intact, rep.i4.all_ok)
	fmt.printf("  I5 Auto Compose:    pairs=%d inv=%d red_rej=%d novel=%d cmp_ok=%d/6 ok=%v\n",
		rep.i5.pairs_tested, rep.i5.involutions_found, rep.i5.redundant_rejected, rep.i5.novel_discovered, rep.i5.unseen_composed_ok, rep.i5.all_ok)

	if !rep.all_ok || !ok { os.exit(1) }
}
