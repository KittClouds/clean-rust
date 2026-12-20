package main

// thist-space-cli: runs the Sprint 3 gate chamber and writes a deterministic JSON receipt plus
// its .sha256. No timings, no timestamps. Sprint 1 and Sprint 2 receipt paths are write-protected.

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import ts "../src"

W :: struct {
	b:     strings.Builder,
	first: bool,
}

key :: proc(w: ^W, k: string) {
	if !w.first do strings.write_string(&w.b, ",")
	w.first = false
	fmt.sbprintf(&w.b, "\n  \"%s\": ", k)
}

jf :: proc(w: ^W, k: string, v: f64) {
	key(w, k)
	if ts.is_finite_f64(v) {
		fmt.sbprintf(&w.b, "%.17g", v)
	} else {
		strings.write_string(&w.b, "null")
	}
}
ji :: proc(w: ^W, k: string, v: i64) {
	key(w, k)
	fmt.sbprintf(&w.b, "%d", v)
}
jb :: proc(w: ^W, k: string, v: bool) {
	key(w, k)
	strings.write_string(&w.b, v ? "true" : "false")
}
js :: proc(w: ^W, k: string, v: string) {
	key(w, k)
	fmt.sbprintf(&w.b, "\"%s\"", v)
}
jfa :: proc(w: ^W, k: string, v: []f64) {
	key(w, k)
	strings.write_string(&w.b, "[")
	for x, i in v {
		if i > 0 do strings.write_string(&w.b, ", ")
		if ts.is_finite_f64(x) {
			fmt.sbprintf(&w.b, "%.17g", x)
		} else {
			strings.write_string(&w.b, "null")
		}
	}
	strings.write_string(&w.b, "]")
}
jba :: proc(w: ^W, k: string, v: []bool) {
	key(w, k)
	strings.write_string(&w.b, "[")
	for x, i in v {
		if i > 0 do strings.write_string(&w.b, ", ")
		strings.write_string(&w.b, x ? "true" : "false")
	}
	strings.write_string(&w.b, "]")
}
jia :: proc(w: ^W, k: string, v: []int) {
	key(w, k)
	strings.write_string(&w.b, "[")
	for x, i in v {
		if i > 0 do strings.write_string(&w.b, ", ")
		fmt.sbprintf(&w.b, "%d", x)
	}
	strings.write_string(&w.b, "]")
}
hex32 :: proc(d: [32]u8) -> string {
	return fmt.tprintf("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x",
		d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7], d[8], d[9], d[10], d[11], d[12], d[13], d[14], d[15],
		d[16], d[17], d[18], d[19], d[20], d[21], d[22], d[23], d[24], d[25], d[26], d[27], d[28], d[29], d[30], d[31])
}

main :: proc() {
	args := os.args
	out := ""
	for i := 1; i < len(args); i += 1 {
		if args[i] == "--out" && i + 1 < len(args) do out = args[i + 1]
	}
	if out == "" {
		fmt.eprintln("usage: thist-space-cli --out <receipt.json>")
		os.exit(2)
	}
	out_dir := filepath.dir(out)
	_ = os.make_directory_all(out_dir)

	m1 := new(ts.M1_Result)
	m2 := new(ts.M2_Result)
	m3 := new(ts.M3_Result)
	m4 := new(ts.M4_Result)
	m4v2 := new(ts.M4V2_Result)
	m5 := new(ts.M5_Result)
	if filepath.base(out) == "THIST-SPACE-SPRINT1-RECEIPT.json" ||
	   filepath.base(out) == "THIST-SPACE-SPRINT2-RECEIPT.json" {
		fmt.eprintln("refusing to overwrite an inherited Sprint 1 or Sprint 2 receipt")
		os.exit(2)
	}
	ts.run_m1(m1)
	ts.run_m2(m2)
	m3_out_dir := fmt.tprintf("%s\\sprint3-m3", out_dir)
	_ = os.make_directory_all(m3_out_dir)
	ts.run_m3(m3, m3_out_dir)
	ts.run_m4(m4)
	ts.run_m4_v2(m4v2)
	ts.run_m5(m5)
	all := m1.pass && m2.pass && m3.pass && m4.pass && m4v2.pass && m5.pass

	w := W{first = true}
	strings.builder_init(&w.b)
	strings.write_string(&w.b, "{")
	js(&w, "schema", "thist-space-sprint3-receipt-v1")
	js(&w, "campaign", "ginger-kitsune-odin-lab-v01")
	js(&w, "attempt", "thist-space-a003")
	js(&w, "inherits", "thist-space-a001 sha256 6b69fe9b4d6b265f039692cff78a75952287de352e6e34b30f179a4c66df1186; thist-space-a002 sha256 b9a2f3d0b0fe5d640b04b32fb838d818b834b51bffe8883ea6bec5ea8d9277c3")
	js(&w, "package", "Orraea-Odin/thist-space (package thist_space)")
	js(&w, "authority", "proposed")
	js(&w, "qualification", "HOLD")
	js(&w, "review", "AI-only, not human-adjudicated, not independently verified")
	js(&w, "status", all ? "completed" : "partial")
	jb(&w, "all_gates_pass", all)

	jb(&w, "M1_pass", m1.pass)
	jf(&w, "M1_ladder_reference", ts.REF_LADDER_DISTANCE)
	jf(&w, "M1_ladder_reference_formula", m1.ladder_ref_formula)
	jf(&w, "M1_ladder_reference_delta", m1.ladder_ref_delta)
	lh := ts.LADDER_H
	jfa(&w, "M1_ladder_h", lh[:])
	jfa(&w, "M1_ladder_symbolic_abs_err", m1.ladder_sym_err[:])
	jfa(&w, "M1_ladder_symbolic_error_bound", m1.ladder_sym_bound[:])
	jba(&w, "M1_ladder_symbolic_fallback", m1.ladder_sym_fallback[:])
	jf(&w, "M1_ladder_symbolic_max_abs_err", m1.ladder_max_sym_err)
	jfa(&w, "M1_ladder_naive_abs_err_(-1=non-finite)", m1.ladder_naive_err[:])
	jba(&w, "M1_ladder_naive_finite", m1.ladder_naive_finite[:])
	jf(&w, "M1_naive_first_fail_h_(err>1e-6)", m1.naive_first_fail_h)
	jb(&w, "M1_ladder_pass", m1.ladder_pass)
	ji(&w, "M1_ternary_nodes", i64(m1.ternary_nodes))
	ji(&w, "M1_ternary_pairs", i64(m1.ternary_pairs))
	sc := ts.TERNARY_SCALES
	jfa(&w, "M1_ternary_scales", sc[:])
	jfa(&w, "M1_ternary_distortion_max_over_min_rho", m1.distortion[:])
	jf(&w, "M1_ternary_scale4_prior_reference", ts.REF_SCALE4_DISTORTION)
	jfa(&w, "M1_ternary_edge_length_max_abs_err", m1.edge_err[:])
	jfa(&w, "M1_ternary_sibling_formula_max_abs_err", m1.sibling_err[:])
	jia(&w, "M1_ternary_fallback_pairs", m1.ternary_fallback_pairs[:])
	jb(&w, "M1_ternary_monotone_drop", m1.monotone)
	jb(&w, "M1_ternary_pass", m1.ternary_pass)
	ji(&w, "M1_reloc_nodes", i64(m1.reloc_nodes))
	ji(&w, "M1_reloc_trials", i64(m1.reloc_trials))
	ji(&w, "M1_reloc_internal_pairs", i64(m1.reloc_internal_pairs))
	jf(&w, "M1_reloc_internal_max_abs_diff", m1.reloc_internal_max)
	ji(&w, "M1_reloc_stationary_pairs", i64(m1.reloc_stationary_pairs))
	jf(&w, "M1_reloc_stationary_max_abs_diff", m1.reloc_stationary_max)
	jf(&w, "M1_reloc_root_err", m1.reloc_root_err)
	ji(&w, "M1_reloc_trials_exactly_one_edge_mutated", i64(m1.reloc_single_edge))
	ji(&w, "M1_reloc_trials_transport_rev_bumped_once", i64(m1.reloc_rev_ok))
	ji(&w, "M1_cycle_trials", i64(m1.cycle_trials))
	ji(&w, "M1_cycle_rejected_zero_mutation", i64(m1.cycle_rejected_clean))
	jb(&w, "M1_root_move_rejected_zero_mutation", m1.root_move_clean)
	ji(&w, "M1_gauge_nodes", i64(m1.gauge_nodes))
	ji(&w, "M1_gauge_pairs", i64(m1.gauge_pairs))
	jf(&w, "M1_gauge_max_abs_diff", m1.gauge_max)
	jb(&w, "M1_relocation_pass", m1.reloc_pass)
	ji(&w, "M1_leaks", i64(m1.acct.leaks))
	ji(&w, "M1_bad_frees", i64(m1.acct.bad_frees))

	jb(&w, "M2_pass", m2.pass)
	ji(&w, "M2_points", i64(m2.n))
	jf(&w, "M2_K", m2.K)
	js(&w, "M2_policy", "Strict, eps 0 (cos Xi > cos psi)")
	ji(&w, "M2_relations", i64(m2.relations))
	ji(&w, "M2_two_step_paths", i64(m2.two_step_paths))
	ji(&w, "M2_missing_closures", i64(m2.missing_closures))
	ji(&w, "M2_reverse_pairs", i64(m2.reverse_pairs))
	ji(&w, "M2_sample_points_in_exclusion_ball", i64(m2.sample_exclusion))
	ji(&w, "M2_self_pairs_coincident", i64(m2.coincident_self))
	ji(&w, "M2_exclusion_probes", i64(m2.exclusion_probe))
	ji(&w, "M2_exclusion_failed_closed", i64(m2.exclusion_failed_closed))
	ji(&w, "M2_ancestor_descendant_mismatch", i64(m2.asym_mismatch))
	jb(&w, "M2_cross_relation_chain_guard", m2.chain_guard_ok)
	ji(&w, "M2_legacy_origin_angle_relations", i64(m2.legacy_relations))
	ji(&w, "M2_legacy_origin_angle_two_step_paths", i64(m2.legacy_paths))
	ji(&w, "M2_legacy_origin_angle_missing_closures", i64(m2.legacy_missing))
	jb(&w, "M2_cone_pass", m2.cone_pass)
	js(&w, "M2_cross_hierarchy_status", fmt.tprint(m2.cross_status))
	js(&w, "M2_absent_entity_status", fmt.tprint(m2.absent_status))
	js(&w, "M2_absent_revision_status", fmt.tprint(m2.absent_rev_status))
	ji(&w, "M2_dag_entity_handles", i64(m2.dag_handles))
	js(&w, "M2_dag_entity_distance_status", fmt.tprint(m2.dag_distance_status))
	ji(&w, "M2_weighted_lca_pairs", i64(m2.lca_pairs))
	ji(&w, "M2_weighted_lca_bfs_bitwise_matches", i64(m2.lca_matches))
	ji(&w, "M2_weighted_lca_bfs_matches_via_registry", i64(m2.lca_hier_matches))
	ji(&w, "M2_triangle_triples", i64(m2.triangle_triples))
	ji(&w, "M2_triangle_violations", i64(m2.triangle_violations))
	jf(&w, "M2_triangle_max_excess", m2.triangle_max_excess)
	js(&w, "M2_missing_factor_status", fmt.tprint(m2.missing_factor_status))
	js(&w, "M2_masked_out_factor_status", fmt.tprint(m2.masked_factor_status))
	js(&w, "M2_undeclared_mask_bit_status", fmt.tprint(m2.bad_mask_status))
	jb(&w, "M2_zero_weight_rejected", m2.zero_weight_rejected)
	jb(&w, "M2_isolation_pass", m2.isolation_pass)
	ji(&w, "M2_leaks", i64(m2.acct.leaks))
	ji(&w, "M2_bad_frees", i64(m2.acct.bad_frees))

	jb(&w, "M3_pass", m3.pass)
	ji(&w, "M3_dots", i64(m3.dots))
	ji(&w, "M3_dots_match_independent_oracle", i64(m3.dots_ok))
	ji(&w, "M3_l1_deltas", i64(m3.l1))
	ji(&w, "M3_l1_deltas_match_independent_oracle", i64(m3.l1_ok))
	ji(&w, "M3_transport_checks", i64(m3.transport))
	ji(&w, "M3_transport_joint_query_vector_moves", i64(m3.transport_joint))
	ji(&w, "M3_transport_ok_(holds_hex_reload_outward_f64)", i64(m3.transport_ok))
	ji(&w, "M3_hex_roundtrips", i64(m3.hex_roundtrips))
	ji(&w, "M3_hex_ok", i64(m3.hex_ok))
	ji(&w, "M3_edge_encodings", i64(m3.edge_encodings))
	ji(&w, "M3_edge_ok", i64(m3.edge_ok))
	jb(&w, "M3_plus_minus_zero_hex_distinct", m3.zero_hex_distinct)
	ji(&w, "M3_non_finite_inputs", i64(m3.non_finite))
	ji(&w, "M3_non_finite_refused", i64(m3.non_finite_refused))
	js(&w, "M3_witness_stored_bits", fmt.tprintf("0x%08x", m3.witness_stored_bits))
	jf(&w, "M3_witness_realized_over_requested", m3.witness_ratio)
	jb(&w, "M3_witness_exact_4_over_3", m3.witness_exact)
	jb(&w, "M3_bci_pass", m3.bci_pass)
	sd := &m3.side
	ji(&w, "M3_rne_named_cases", i64(sd.rne_named))
	ji(&w, "M3_rne_named_ok", i64(sd.rne_named_ok))
	ji(&w, "M3_rne_exhaustive_checks", i64(sd.rne_exhaustive))
	ji(&w, "M3_rne_exhaustive_ok", i64(sd.rne_exhaustive_ok))
	ji(&w, "M3_rne_overflow_nonfinite_cases", i64(sd.overflow_cases))
	ji(&w, "M3_rne_overflow_nonfinite_refused", i64(sd.overflow_refused))
	js(&w, "M3_double_rounding_witness_x", "1 + 2^-11 + 2^-40")
	js(&w, "M3_double_rounding_witness_direct_bits", fmt.tprintf("0x%04x", sd.witness_direct))
	js(&w, "M3_double_rounding_witness_via_f32_bits", fmt.tprintf("0x%04x", sd.witness_legacy))
	ji(&w, "M3_sidecar_items", i64(sd.items))
	ji(&w, "M3_sidecar_row_bytes", 16)
	ji(&w, "M3_sidecar_payload_bytes", i64(sd.payload_bytes))
	ji(&w, "M3_sidecar_file_bytes", i64(sd.file_bytes))
	js(&w, "M3_sidecar_blake3", hex32(sd.digest))
	ji(&w, "M3_queries", i64(sd.queries))
	ji(&w, "M3_enclosure_evaluations", i64(sd.enclosure_evals))
	ji(&w, "M3_enclosure_violations", i64(sd.enclosure_violations))
	ji(&w, "M3_certified_topk_k", i64(ts.M3_TOPK))
	ji(&w, "M3_top1_flips_vs_exact_f64", i64(sd.top1_flips))
	ji(&w, "M3_topk_mismatches_vs_exact_f64", i64(sd.topk_mismatches))
	jf(&w, "M3_shortlist_mean", sd.shortlist_mean)
	ji(&w, "M3_shortlist_max", i64(sd.shortlist_max))
	jf(&w, "M3_skip_ratio_mean", sd.skip_mean)
	jf(&w, "M3_skip_ratio_min", sd.skip_min)
	jb(&w, "M3_thsp02_roundtrip", sd.roundtrip_ok)
	jb(&w, "M3_thsp01_image_refused", sd.thsp01_refused)
	ji(&w, "M3_corruptions", i64(sd.corruptions))
	ji(&w, "M3_corruptions_failed_closed", i64(sd.corruptions_closed))
	jb(&w, "M3_disk_corruption_failed_closed", sd.disk_corruption_closed)
	ji(&w, "M3_warm_calls_each", i64(sd.warm_calls))
	ji(&w, "M3_warm_certified_searches", i64(sd.warm_searches))
	ji(&w, "M3_warm_allocations", sd.warm_allocations)
	jb(&w, "M3_sidecar_pass", sd.pass)
	ji(&w, "M3_leaks", i64(m3.acct.leaks))
	ji(&w, "M3_bad_frees", i64(m3.acct.bad_frees))

	jb(&w, "M4_pass", m4.pass)
	ji(&w, "M4_c1_trials", i64(m4.c1_trials))
	jf(&w, "M4_c1_max_rel_value_jump", m4.c1_max_rel_value_jump)
	jf(&w, "M4_c1_max_slope_jump", m4.c1_max_slope_jump)
	ji(&w, "M4_single_well_dominance_trials", i64(m4.dominance_trials))
	ji(&w, "M4_single_well_dominance_violations", i64(m4.dominance_violations))
	ji(&w, "M4_triangle_triples_tree_lca", i64(m4.tri_tree))
	ji(&w, "M4_triangle_violations_tree_lca", i64(m4.tri_tree_violations))
	ji(&w, "M4_triangle_triples_hyperbolic_hub", i64(m4.tri_hub))
	ji(&w, "M4_triangle_violations_hyperbolic_hub", i64(m4.tri_hub_violations))
	jf(&w, "M4_triangle_max_excess", m4.tri_max_excess)
	ji(&w, "M4_chain_tree_nodes", i64(m4.chain_nodes))
	ji(&w, "M4_chain_pairs", i64(m4.chain_pairs))
	jf(&w, "M4_chain_vs_exhaustive_max_abs_diff", m4.chain_max_abs_diff)
	ji(&w, "M4_clairaut_pairs", i64(m4.clairaut_pairs))
	ji(&w, "M4_clairaut_levels_(N=1..128)", i64(m4.clairaut_levels))
	ji(&w, "M4_clairaut_order_violations", i64(m4.clairaut_order_violations))
	ji(&w, "M4_clairaut_lower_above_kernel_violations", i64(m4.clairaut_kernel_violations))
	jf(&w, "M4_clairaut_gap_N1_max", m4.clairaut_gap_first_max)
	jf(&w, "M4_clairaut_gap_N128_max", m4.clairaut_gap_final_max)
	jf(&w, "M4_clairaut_gap_N128_mean", m4.clairaut_gap_final_mean)
	ji(&w, "M4_pareto_linear_weights", i64(m4.pareto_linear_weights))
	ji(&w, "M4_pareto_linear_weights_where_t_wins", i64(m4.pareto_linear_t_wins))
	jf(&w, "M4_pareto_t_m085", m4.pareto_t_085)
	jf(&w, "M4_pareto_d1_m085", m4.pareto_d1_085)
	jf(&w, "M4_pareto_d1_m060", m4.pareto_d1_060)
	jf(&w, "M4_pareto_t_m060", m4.pareto_t_060)
	jf(&w, "M4_pareto_tan_phi_c_m085", m4.pareto_tan_phi_c_085)
	jb(&w, "M4_pareto_ok", m4.pareto_ok)
	jb(&w, "M4_two_anchor_min_ok", m4.anchors_ok)
	js(&w, "M4_absent_anchor_status", fmt.tprint(m4.absent_status))
	js(&w, "M4_absent_semantic_status", fmt.tprint(m4.absent_semantic_status))
	js(&w, "M4_entity_absent_status", fmt.tprint(m4.entity_absent_status))
	js(&w, "M4_entity_other_frame_status", fmt.tprint(m4.entity_cross_status))
	jb(&w, "M4_entity_dag_min_ok", m4.entity_dag_ok)
	ji(&w, "M4_joint_moves", i64(m4.moves))
	ji(&w, "M4_trap_moves", i64(m4.trap_moves))
	ji(&w, "M4_certified_wins", i64(m4.certified))
	ji(&w, "M4_uncertified_route_switch", i64(m4.route_switch))
	ji(&w, "M4_uncertified_margin", i64(m4.margin_uncertified))
	ji(&w, "M4_false_certificates", i64(m4.false_certificates))
	ji(&w, "M4_dwell_shared_well_moves", i64(m4.dwell_shared_moves))
	jf(&w, "M4_dwell_shared_well_max_slack", m4.dwell_shared_max_slack)
	ji(&w, "M4_increment_above_naive_2d", i64(m4.naive_violations))
	ji(&w, "M4_increment_sharper_than_naive_2d", i64(m4.sharper_than_naive))
	ji(&w, "M4_certified_where_naive_margin_fails", i64(m4.naive_would_fail))
	jb(&w, "M4_gauge_preserves_certificate", m4.gauge_preserved)
	jb(&w, "M4_cut_and_link_invalidates_certificate", m4.cut_invalidates)
	ji(&w, "M4_group_queries_tree_lca", i64(m4.group_queries_tree))
	ji(&w, "M4_group_exact_top10_tree_lca", i64(m4.group_exact_tree))
	ji(&w, "M4_group_false_exclusions_tree_lca", i64(m4.group_false_excl_tree))
	jf(&w, "M4_group_skip_ratio_tree_lca", m4.group_skip_tree)
	ji(&w, "M4_group_queries_hyperbolic_hub", i64(m4.group_queries_hub))
	ji(&w, "M4_group_exact_top10_hyperbolic_hub", i64(m4.group_exact_hub))
	ji(&w, "M4_group_false_exclusions_hyperbolic_hub", i64(m4.group_false_excl_hub))
	jf(&w, "M4_group_skip_ratio_hyperbolic_hub", m4.group_skip_hub)
	ji(&w, "M4_warm_calls_each", i64(m4.warm_calls))
	ji(&w, "M4_warm_allocations", m4.warm_allocations)
	ji(&w, "M4_leaks", i64(m4.acct.leaks))
	ji(&w, "M4_bad_frees", i64(m4.acct.bad_frees))

	jb(&w, "M4v2_pass", m4v2.pass)
	jia(&w, "M4v2_structured_tree_exact_queries_by_ablation", m4v2.structured_exact[0][:])
	jia(&w, "M4v2_structured_tree_false_exclusions_by_ablation", m4v2.structured_false[0][:])
	jfa(&w, "M4v2_structured_tree_skip_ratio_by_ablation", m4v2.structured_skip[0][:])
	jia(&w, "M4v2_structured_hub_exact_queries_by_ablation", m4v2.structured_exact[1][:])
	jia(&w, "M4v2_structured_hub_false_exclusions_by_ablation", m4v2.structured_false[1][:])
	jfa(&w, "M4v2_structured_hub_skip_ratio_by_ablation", m4v2.structured_skip[1][:])
	jia(&w, "M4v2_uniform_tree_exact_queries_baseline_final", m4v2.uniform_exact[0][:])
	jia(&w, "M4v2_uniform_tree_false_exclusions_baseline_final", m4v2.uniform_false[0][:])
	jfa(&w, "M4v2_uniform_tree_skip_ratio_baseline_final", m4v2.uniform_skip[0][:])
	jia(&w, "M4v2_uniform_hub_exact_queries_baseline_final", m4v2.uniform_exact[1][:])
	jia(&w, "M4v2_uniform_hub_false_exclusions_baseline_final", m4v2.uniform_false[1][:])
	jfa(&w, "M4v2_uniform_hub_skip_ratio_baseline_final", m4v2.uniform_skip[1][:])
	ji(&w, "M4v2_enclosure_query_group_pairs", i64(m4v2.enclosure_pairs))
	ji(&w, "M4v2_theta_enclosure_violations", i64(m4v2.theta_violations))
	ji(&w, "M4v2_direct_structural_enclosure_violations", i64(m4v2.direct_violations))
	ji(&w, "M4v2_full_pathfinder_enclosure_violations", i64(m4v2.full_violations))
	ji(&w, "M4v2_box_bound_strictly_tighter_pairs", i64(m4v2.box_strict_better))
	ji(&w, "M4v2_cap_bound_strictly_tighter_pairs", i64(m4v2.cap_strict_better))
	jb(&w, "M4v2_tree_gauge_preserved_stamp", m4v2.tree_gauge_preserved)
	jb(&w, "M4v2_tree_cut_invalidated_stamp", m4v2.tree_stamp_invalidated)
	ji(&w, "M4v2_tree_rebuilt_exact_queries", i64(m4v2.tree_rebuild_exact))
	ji(&w, "M4v2_tree_rebuild_false_exclusions", i64(m4v2.tree_rebuild_false))
	ji(&w, "M4v2_warm_group_bound_calls", i64(m4v2.warm_group_bound_calls))
	ji(&w, "M4v2_warm_branch_and_bound_calls", i64(m4v2.warm_bnb_calls))
	ji(&w, "M4v2_warm_branch_and_bound_successes", i64(m4v2.warm_bnb_successes))
	jia(&w, "M4v2_warm_branch_and_bound_successes_per_base", m4v2.warm_calls_per_base[:])
	ji(&w, "M4v2_search_counter_violations", i64(m4v2.counter_violations))
	ji(&w, "M4v2_warm_allocations", m4v2.warm_allocations)
	ji(&w, "M4v2_leaks", i64(m4v2.acct.leaks))
	ji(&w, "M4v2_bad_frees", i64(m4v2.acct.bad_frees))

	jb(&w, "M5_pass", m5.pass)
	js(&w, "M5_fixture_note", "fixtures reconstructed from the GO's stated properties; the original ARGUS specimen file was not located")
	jb(&w, "M5_fx01_specimen", m5.fx_specimen)
	jba(&w, "M5_fx01_certified_rect_rel_cond_coll_oracle", m5.fx_specimen_cert[:])
	jia(&w, "M5_fx01_excluded_rect_rel_cond_coll", m5.fx_specimen_excluded[:])
	jb(&w, "M5_fx02_mutual_exclusion", m5.fx_mutex)
	jba(&w, "M5_fx02_certified_rect_rel_cond_coll_oracle", m5.fx_mutex_cert[:])
	jb(&w, "M5_fx03_zero_margin_id_tie", m5.fx_id_tie)
	jb(&w, "M5_fx04_underfill", m5.fx_underfill)
	jb(&w, "M5_fx05_empty_world_set", m5.fx_empty)
	jb(&w, "M5_fx06_duplicate_alias_refusal", m5.fx_dup_alias)
	jb(&w, "M5_fx07_omitted_id_refusal", m5.fx_omitted)
	jb(&w, "M5_fx08_score_order_delivery_separation", m5.fx_separation)
	jb(&w, "M5_fx09_unordered_set_certainty", m5.fx_unordered)
	jb(&w, "M5_fx10_continuation_probes", m5.fx_probes)
	ji(&w, "M5_probe_change_k_tie_worlds", i64(m5.probe_k2_tie_count))
	ji(&w, "M5_probe_change_k_tie_t", m5.probe_k2_tie_tags[0])
	ji(&w, "M5_probe_change_k_underfill_worlds", i64(m5.probe_k2_underfill_count))
	ji(&w, "M5_probe_change_k_underfill_t_lo", m5.probe_k2_underfill_lo)
	ji(&w, "M5_probe_change_k_underfill_t_hi", m5.probe_k2_underfill_hi)
	pdf: [10]int
	for i in 0 ..< 5 {
		pdf[2 * i] = m5.probe_deficits[i][0]
		pdf[2 * i + 1] = m5.probe_deficits[i][1]
	}
	jia(&w, "M5_probe_deficits_before_after_(K,shift,tighten,admit,exact)", pdf[:])
	ji(&w, "M5_fixtures_passed", i64(m5.fixtures_passed))
	ji(&w, "M5_battery_tables", i64(m5.battery_tables))
	ji(&w, "M5_battery_decisions", i64(m5.battery_decisions))
	jia(&w, "M5_battery_certified_rect_rel_cond_coll_oracle", m5.cert_counts[:])
	ji(&w, "M5_false_certainties", i64(m5.false_certainties))
	ji(&w, "M5_monotone_violations", i64(m5.monotone_violations))
	ji(&w, "M5_collective_oracle_mismatches", i64(m5.coll_oracle_mismatch))
	ji(&w, "M5_k1_margin_vs_count_mismatches", i64(m5.margin_count_mismatch))
	ji(&w, "M5_chiasma_seed", 20261215)
	ji(&w, "M5_chiasma_cases", i64(m5.ch_cases))
	jia(&w, "M5_chiasma_rank_cases", m5.ch_rank_cases[:])
	ji(&w, "M5_chiasma_union_agree_with_polygon_image_reference", i64(m5.ch_agree))
	ji(&w, "M5_chiasma_component_checks", i64(m5.ch_component_checks))
	ji(&w, "M5_chiasma_component_agree", i64(m5.ch_component_agree))
	ji(&w, "M5_chiasma_empty_unions", i64(m5.ch_empty_unions))
	ji(&w, "M5_chiasma_true_claims_accepted", i64(m5.ch_true_claims_accepted))
	ji(&w, "M5_chiasma_wrong_claims_rejected", i64(m5.ch_wrong_claims_rejected))
	jb(&w, "M5_chiasma_nc_hull_value_differs", m5.ch_nc_hull_value_differs)
	jb(&w, "M5_chiasma_nc_hull_receipt_refused", m5.ch_nc_hull_refused)
	jb(&w, "M5_chiasma_nc_shared_symbol_alias_refused", m5.ch_nc_alias_refused)
	ji(&w, "M5_layer_b_instances", i64(m5.lb_instances))
	ji(&w, "M5_layer_b_decisions", i64(m5.lb_decisions))
	ji(&w, "M5_layer_b_certified", i64(m5.lb_certified))
	ji(&w, "M5_layer_b_false_certificates", i64(m5.lb_false))
	ji(&w, "M5_layer_b_conversion_violations", i64(m5.lb_conversion_violations))
	ji(&w, "M5_warm_calls_each", i64(m5.warm_calls))
	ji(&w, "M5_warm_allocations", m5.warm_allocations)
	ji(&w, "M5_leaks", i64(m5.acct.leaks))
	ji(&w, "M5_bad_frees", i64(m5.acct.bad_frees))
	strings.write_string(&w.b, "\n}\n")

	text := strings.to_string(w.b)
	if os.write_entire_file(out, transmute([]u8)text) != nil {
		fmt.eprintln("cannot write", out)
		os.exit(1)
	}
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, transmute([]u8)text)
	dig: [32]u8
	sha2.final(&ctx, dig[:])
	line := fmt.tprintf("%s  %s\n", hex32(dig), filepath.base(out))
	if os.write_entire_file(fmt.tprintf("%s.sha256", out), transmute([]u8)line) != nil {
		fmt.eprintln("cannot write sha256")
		os.exit(1)
	}
	fmt.print(text)
	fmt.printf("receipt sha256 %s\n", hex32(dig))
	strings.builder_destroy(&w.b)
	free(m1)
	free(m2)
	free(m3)
	free(m4)
	free(m4v2)
	free(m5)
}
