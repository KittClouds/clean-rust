package cbwa_v2

import df "../../dragonfly-spanner/src"
import kf "kitsune:."
import kt "../../kitsune-trace/src"
import "core:testing"

servois_test_input_footprint :: proc(_: rawptr, r: rune) -> kt.Footprint {
	if r == 'a' do return kt.Footprint{writes = 1}
	if r == 'A' do return kt.Footprint{writes = 2}
	return kt.Footprint{writes = 3}
}

servois_test_conflicting_output :: proc(_: rawptr, _: rune) -> kt.Footprint {
	return kt.Footprint{writes = 1}
}

@(test)
test_servois_layer2_overlap_keeps_provenance_and_rejects_bad_law :: proc(t: ^testing.T) {
	// Kitsune proves these independent inputs have conflicting output effects.
	u := kf.universe_init()
	defer kf.universe_destroy(&u)
	lower := kf.expr_atom(&u, kf.pred_single('a'), kf.Output_Fn{kind = .Echo})
	upper := kf.expr_atom(&u, kf.pred_single('A'), kf.Output_Fn{kind = .Echo})
	root := kf.expr_star(&u, kf.expr_union(&u, lower, upper))
	diamond := kt.verify_diamond_confluence(
		&u,
		root,
		kt.Footprint_Oracle{fn = servois_test_input_footprint},
		kt.Footprint_Oracle{fn = servois_test_conflicting_output},
	)
	testing.expect(t, diamond.status == .Output_Divergence, "divergent trace is preserved as provenance")

	// Two actual Layer 2 rules match overlapping spans in Dragonfly.
	pa := df.pat_arena_init()
	defer df.pat_arena_destroy(&pa)
	rule_a := df.pat_seq(&pa, []df.Pat_Id{df.pat_literal(&pa, 1), df.pat_literal(&pa, 2)})
	rule_b := df.pat_seq(&pa, []df.Pat_Id{df.pat_literal(&pa, 2), df.pat_literal(&pa, 3)})
	rules := []df.Rule{{id = 10, pattern = rule_a}, {id = 20, pattern = rule_b}}
	program, compile_err := df.compile_program(rules, &pa)
	testing.expect(t, compile_err.status == .Ok, "compile real Dragonfly Layer 2 rules")
	defer df.program_destroy(&program)
	tokens := []df.Token{
		{id = 1, start = 0, end = 1},
		{id = 2, start = 1, end = 2},
		{id = 3, start = 2, end = 3},
	}
	input := df.Prepared_Input{tokens = tokens, regions = []df.Region{{first = 0, end = 3}}, generation = 7, normalization = 1}
	scratch := df.scratch_init()
	defer df.scratch_destroy(&scratch)
	matches := df.matches_init()
	defer df.matches_destroy(&matches)
	scan_err := df.scan(&program, &input, &scratch, &matches)
	testing.expect(t, scan_err.status == .Ok && df.matches_len(&matches) == 2,
		"Layer 2 scanner emits both overlapping candidate spans")
	first_match := df.matches_get(&matches, 0)
	second_match := df.matches_get(&matches, 1)
	testing.expect(t, first_match.token_start == 0 && first_match.token_end == 2 &&
		second_match.token_start == 1 && second_match.token_end == 3,
		"source match coordinates remain bound to each proposal")

	cs := cond_state_init(2)
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)
	x := f_var(&cs, 0)
	y := f_var(&cs, 1)
	templates := []Servois_Law_Template{
		{rule_id = 10, support_psi = Formula_Id(x), guard_psi = Formula_Id(f_true()), guard_mask = 1, measure_before = 4, measure_after = 3},
		// Deliberately bad induction candidate: termination measure increases.
		{rule_id = 20, support_psi = Formula_Id(y), guard_psi = Formula_Id(f_true()), guard_mask = 2, measure_before = 2, measure_after = 3},
	}
	proposals := make([dynamic]Servois_Proposal, 0, 4)
	defer delete(proposals)
	report := servois_feed_layer2(&reg, &cs, &matches, templates, diamond, &proposals)
	testing.expect(t, report.scanned_matches == 2 && report.template_matches == 2,
		"bridge accounts for every matched rule candidate")
	testing.expect(t, report.overlap_pairs == 1 && report.admitted == 1 && report.rejected == 1,
		"overlap is retained while the nonterminating proposal is rejected")
	testing.expect(t, len(proposals) == 2 && proposals[0].diamond_status == .Output_Divergence &&
		proposals[1].diamond_status == .Output_Divergence,
		"trace analysis is attached as provenance, not used to launder authority")
	testing.expect(t, reg.laws[0].status == .Empirical && reg.laws[0].routed,
		"accepted inductive proposal remains empirical and routed only under existing governor")
	testing.expect(t, proposals[1].error == .Non_Terminating_Rule_Rejected && !proposals[1].admitted,
		"bad rule is refused at the existing termination boundary")
	law_refute(&reg, &cs, proposals[0].law_id)
	testing.expect(t, reg.laws[0].status == .Refuted,
		"later counterevidence can refute the admitted empirical candidate")
}
