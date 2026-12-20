package cbwa_v2

import df "../../dragonfly-spanner/src"
import kt "../../kitsune-trace/src"

// Narrow Servois intake bridge: Layer 2 observations become empirical law
// candidates. Diamond confluence is retained as provenance and never grants
// discharge, proof, or routing authority.
Servois_Law_Template :: struct {
	rule_id:        u32,
	support_psi:    Formula_Id,
	guard_psi:      Formula_Id,
	guard_mask:     u64,
	collapsed_mask: u64,
	measure_before: u32,
	measure_after:  u32,
	acq_cost:       i64,
	admission_cost: i64,
	attempt_cost:   i64,
}

Servois_Proposal :: struct {
	law_id:            u32, // max(u32) when termination guard rejects the candidate
	source_rule:       u32,
	token_start:       u32,
	token_end:         u32,
	input_generation:  u64,
	input_normalization: u32,
	diamond_status:    kt.Confluence_Status,
	admitted:          bool,
	error:             Law_Error,
}

Servois_Feed_Report :: struct {
	scanned_matches:  int,
	template_matches: int,
	admitted:         int,
	rejected:         int,
	overlap_pairs:    int,
	diamond_status:   kt.Confluence_Status,
}

Servois_Counterexample_Report :: struct {
	source_rule:        u32,
	proposal_generation: u64,
	proposal_normalization: u32,
	update:             Counterexample_Update,
}

servois_feed_layer2 :: proc(
	reg:         ^Law_Registry,
	cs:          ^Conditioning_State,
	matches:     ^df.Matches,
	templates:   []Servois_Law_Template,
	diamond:     kt.Confluence_Report,
	proposals:   ^[dynamic]Servois_Proposal,
) -> Servois_Feed_Report {
	first_proposal := len(proposals^)
	rep := Servois_Feed_Report{
		scanned_matches = df.matches_len(matches),
		diamond_status = diamond.status,
	}

	for match_idx in 0..<df.matches_len(matches) {
		observed := df.matches_get(matches, match_idx)
		template: ^Servois_Law_Template = nil
		for &candidate in templates {
			if candidate.rule_id == observed.rule {
				template = &candidate
				break
			}
		}
		if template == nil do continue
		rep.template_matches += 1

		law_id, law_err := law_admit_empirical(
			reg,
			cs,
			template.support_psi,
			template.guard_psi,
			template.guard_mask,
			template.collapsed_mask,
			template.measure_before,
			template.measure_after,
			acq_cost = template.acq_cost,
			attempt_cost = template.attempt_cost,
			admission_cost = template.admission_cost,
		)
		accepted := law_err == .None
		if accepted { rep.admitted += 1 } else { rep.rejected += 1 }
		append(proposals, Servois_Proposal{
			law_id = law_id if accepted else max(u32),
			source_rule = observed.rule,
			token_start = observed.token_start,
			token_end = observed.token_end,
			input_generation = matches.generation,
			input_normalization = matches.normalization,
			diamond_status = diamond.status,
			admitted = accepted,
			error = law_err,
		})
	}

	// Preserve overlap structure explicitly; a conflict is not silently
	// deduplicated into a single candidate.
	for i in first_proposal..<len(proposals^) {
		for j in i + 1..<len(proposals^) {
			a := proposals[i]
			b := proposals[j]
			if a.source_rule != b.source_rule && a.token_start < b.token_end && b.token_start < a.token_end {
				rep.overlap_pairs += 1
			}
		}
	}
	return rep
}

// Live learning seam for an admitted Servois candidate. A counterexample
// retires the candidate and either admits an exact guarded rewrite or emits a
// Missing_Distinction witness. It never treats confluence as truth authority.
servois_counterexample_loop :: proc(
	reg: ^Law_Registry,
	cs: ^Conditioning_State,
	evidence: ^Outcome_Evidence_Registry,
	proposal: Servois_Proposal,
	feature_vars: []u16,
	feature_bits: []u8,
	successes: []Observed_Outcome,
	counterexample: Observed_Outcome,
	measure_before: u32,
	measure_after: u32,
	work_budget: u64 = DEFAULT_GUARD_WORK_BUDGET,
) -> Servois_Counterexample_Report {
	if !proposal.admitted || proposal.law_id == max(u32) {
		return Servois_Counterexample_Report{
			source_rule = proposal.source_rule,
			proposal_generation = proposal.input_generation,
			proposal_normalization = proposal.input_normalization,
			update = Counterexample_Update{status = .Invalid_Input, parent_law_id = proposal.law_id, new_law_id = max(u32)},
		}
	}
	update := learn_from_verified_counterexample(
		reg,
		cs,
		evidence,
		proposal.law_id,
		feature_vars,
		feature_bits,
		successes,
		counterexample,
		measure_before,
		measure_after,
		work_budget,
	)
	return Servois_Counterexample_Report{
		source_rule = proposal.source_rule,
		proposal_generation = proposal.input_generation,
		proposal_normalization = proposal.input_normalization,
		update = update,
	}
}
