package looking_glass_db

import cbwa "../../cbwa-v2/src"

// Thin adapters intentionally preserve CBWA's generation, attestation,
// compare-and-swap, and protected-secret checks without reimplementing them.
disclosure_preview :: proc(
	state: ^cbwa.Conditioning_State,
	ledger: ^cbwa.Other_Mind_Ledger,
	events: []cbwa.Cbwa_Event,
	belief: ^cbwa.Observer_Belief_State,
	observations: []cbwa.Disclosure_Observation,
	feature_formulas, secret_formulas: []cbwa.Formula_Id,
	work_budget: u64 = 250_000,
) -> cbwa.Disclosure_Preview {
	return cbwa.ledger_preview_disclosure_chain(
		state, ledger, events, belief, observations, feature_formulas, secret_formulas, work_budget,
	)
}

disclosure_commit :: proc(belief: ^cbwa.Observer_Belief_State, preview: cbwa.Disclosure_Preview) -> bool {
	return cbwa.ledger_commit_disclosure_chain(belief, preview)
}

missing_distinction_synthesis :: proc(
	state: ^cbwa.Conditioning_State,
	feature_vars: []u16,
	feature_bits: []u8,
	successes: []cbwa.Observed_Outcome,
	counterexample: cbwa.Observed_Outcome,
	law_id: u32,
	work_budget: u64 = cbwa.DEFAULT_GUARD_WORK_BUDGET,
) -> cbwa.Guard_Synthesis {
	return cbwa.synthesize_counterexample_guard(
		state, feature_vars, feature_bits, successes, counterexample, law_id, work_budget,
	)
}

radius_at_vantage :: #force_inline proc (
	committed_tick, vantage_tick: u64,
	radius: cbwa.Irreversibility_Radius,
) -> cbwa.Irreversibility_Radius {
	return cbwa.radius_at_tick(committed_tick, vantage_tick, radius)
}
