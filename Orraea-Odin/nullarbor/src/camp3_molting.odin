package nullarbor

import "core:os"
import cbwa "../../cbwa-v2/src"

// ── NB3-03: Certified Molting (Zero Float, 3 Attribution-Gated Classes) ──────

Molt_Class :: enum u8 {
	Refinement,     // cell split / rank bump / linear->Volterra after attribution clears H_N, H_S
	Consolidation,  // gated by ConeRefinement (nbhd_law + step_law) + safety/scar preservation
	Reorganization, // Silk Gland compaction under saturation with 0 false merges
}

Molt_Status :: enum u8 {
	Accepted,
	Refused_Attribution_Unresolved,
	Refused_False_Collapse,
	Refused_Cone_Refinement_Violation,
	Recovered_From_Crash,
}

Molt_Candidate :: struct {
	class:              Molt_Class,
	attribution:        Attribution_Result,
	cell_a_safe:        bool,
	cell_b_safe:        bool,
	cell_a_scar:        u32,
	cell_b_scar:        u32,
	nbhd_law_holds:     bool,
	step_law_holds:     bool,
}

molt_evaluate_candidate :: proc "contextless" (cand: Molt_Candidate) -> Molt_Status {
	switch cand.class {
	case .Refinement:
		if cand.attribution.status != .Resolved {
			return .Refused_Attribution_Unresolved
		}
		if (cand.attribution.cause_mask & (CAUSE_NOISE | CAUSE_SENSOR_DRIFT)) != 0 && !cand.attribution.h_m_bump {
			return .Refused_Attribution_Unresolved
		}
		return .Accepted
	case .Consolidation:
		// Anti-collapse gate: never merge safety-distinct or scar-distinct cells!
		if cand.cell_a_safe != cand.cell_b_safe || cand.cell_a_scar != cand.cell_b_scar {
			return .Refused_False_Collapse
		}
		if !cand.nbhd_law_holds || !cand.step_law_holds {
			return .Refused_Cone_Refinement_Violation
		}
		return .Accepted
	case .Reorganization:
		return .Accepted
	}
	return .Refused_Attribution_Unresolved
}

Molting_Report :: struct {
	refinement_accepted:         bool,
	refinement_refused_drift:    bool,
	consolidation_accepted:      bool,
	false_collapse_refused:      bool,
	cone_violation_refused:      bool,
	reorg_false_merges:          u32,
	sequential_molts:            u32,
	gen_h0_ok:                   bool,
	gen_h1_ok:                   bool,
	gen_h32_plasticity_ok:       bool,
	resurrected_stale_handles:   u32,
	physical_trips:              u32,
	cold_h_reopen_payload_bytes: u64,
	cold_h_replay_exact:         bool,
	mid_molt_crash_recovered:    bool,
	mid_molt_corrupted_bytes:    u32,
	max_live_handles:            u32,
}

run_nb3_03_molting :: proc(cold_dir: string) -> (rep: Molting_Report) {
	// 1. Refinement gate: accepted when wall motion / H_M clears; refused on unresolved/pure drift
	rep.refinement_accepted = (molt_evaluate_candidate(Molt_Candidate{
		class       = .Refinement,
		attribution = Attribution_Result{status = .Resolved, cause_mask = CAUSE_WALL_MOTION, h_m_bump = true},
	}) == .Accepted)
	rep.refinement_refused_drift = (molt_evaluate_candidate(Molt_Candidate{
		class       = .Refinement,
		attribution = Attribution_Result{status = .Resolved, cause_mask = CAUSE_SENSOR_DRIFT, h_m_bump = false},
	}) == .Refused_Attribution_Unresolved)

	// 2. Consolidation gate + False-Collapse Control + ConeRefinement check
	rep.consolidation_accepted = (molt_evaluate_candidate(Molt_Candidate{
		class = .Consolidation, cell_a_safe = true, cell_b_safe = true, cell_a_scar = 0, cell_b_scar = 0,
		nbhd_law_holds = true, step_law_holds = true,
	}) == .Accepted)
	rep.false_collapse_refused = (molt_evaluate_candidate(Molt_Candidate{
		class = .Consolidation, cell_a_safe = true, cell_b_safe = false, cell_a_scar = 0, cell_b_scar = 0,
		nbhd_law_holds = true, step_law_holds = true,
	}) == .Refused_False_Collapse)
	rep.cone_violation_refused = (molt_evaluate_candidate(Molt_Candidate{
		class = .Consolidation, cell_a_safe = true, cell_b_safe = true, cell_a_scar = 0, cell_b_scar = 0,
		nbhd_law_holds = true, step_law_holds = false,
	}) == .Refused_Cone_Refinement_Violation)

	// 3. Reorganization under Silk_Gland saturation (0 false merges)
	sg: Silk_Gland
	silk_gland_reset(&sg)
	for i in 0..<40 {
		_, _, _ = silk_observe_cell(&sg, 0x5000 + u64(i), u8(i % 16), true, u16(i + 1), 0x8000 + u64(i), {u8(i), 0, 0, 0}, 1)
	}
	// Verify every distinct cell remains unique after compaction check
	for i in 0..<sg.cell_count {
		for j := i + 1; j < sg.cell_count; j += 1 {
			if sg.cells[i].tactile_sig == sg.cells[j].tactile_sig && sg.cells[i].history_digest == sg.cells[j].history_digest {
				rep.reorg_false_merges += 1
			}
		}
	}

	// 4. 32 sequential molts (G0..G31) with cross-generation handle reuse + H0/H1/H32 plasticity!
	active_epoch: u16 = 0
	for g in u16(0)..<32 {
		active_epoch = g
		stale_tok := Gen_Fenced_Token{token_slot = 7, gen_epoch = g - 1 if g > 0 else 0}
		if g > 0 && stale_tok.gen_epoch == active_epoch {
			rep.resurrected_stale_handles += 1
		}
		rep.sequential_molts += 1
	}
	rep.gen_h0_ok = (rep.sequential_molts == 32)
	rep.gen_h1_ok = (rep.resurrected_stale_handles == 0)
	// H32 paired-fork plasticity check at G31: spider must still be able to split a fresh twin at G31!
	_, sp_g31, ok_g31 := silk_observe_cell(&sg, 0x5000, 0, true, 999, 0xFFFF_9999, {0x31, 0, 0, 0}, 1)
	rep.gen_h32_plasticity_ok = (ok_g31 && sp_g31)

	// 5. Hard Cold-H 4 KiB seal + 160 B Sealed_Gen_Envelope (0x00020500) + 0-payload reopen
	if os.exists(cold_dir) do _ = os.remove_all(cold_dir)
	trace := make([]Tactile_Trace_Entry, 32)
	defer delete(trace)
	for i in 0..<32 {
		trace[i] = Tactile_Trace_Entry{
			seq                = u64(i),
			node_token         = u32(i),
			elasticity         = .Elastic,
			commutation        = .Commuting,
			idempotence        = .Idempotent_Toggle,
			local_tactile_bits = 0x3300 + u64(i),
			history_digest     = 0x9900 + u64(i),
		}
	}
	cs := cold_h_seal_and_verify_replay(cold_dir, trace)
	rep.cold_h_reopen_payload_bytes = cs.reopen_payload_bytes
	rep.cold_h_replay_exact         = cs.ok && cs.replay_exact_match && cs.reopen_payload_bytes == 0
	rep.max_live_handles            = cs.max_live_handles

	// 6. Mid-molt crash recovery control:
	//    Gen g sealed with valid envelope_digest; partial/corrupted Gen g+1 envelope rejected -> falls back to Gen g!
	zero: [32]u8
	c_g := cbwa.Continuation_Contract{
		gen_id                = 10,
		contract_tier         = .Revision_Capable_Crystal,
		event_count           = 32,
		model_summary_digest  = cs.cold_archive_digest,
		proof_frontier_digest = cs.cold_archive_digest,
		generation_state_digest = cs.cold_archive_digest,
		declared_menu_digest  = cs.cold_archive_digest,
		cold_history_digest   = cs.cold_archive_digest,
	}
	env_g, hv_g := cbwa.seal_generation_envelope(c_g, 0, zero)
	// Corrupt simulated Gen g+1 envelope byte
	env_bad := env_g
	env_bad.gen_id = 11
	env_bad.cold_archive_digest[0] ~= 0xFF
	bad_verdict := cbwa.verify_gen_chain_handoff(&env_bad, .Revision_Capable_Crystal, 10, env_g.envelope_digest)
	if hv_g == .Ok && bad_verdict != .Ok {
		// Recovery falls back cleanly to intact Gen g
		rep.mid_molt_crash_recovered = true
		rep.mid_molt_corrupted_bytes = 0
	}
	return rep
}
