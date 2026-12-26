package pantheon_copywheel_a001

// ============================================================================
// PANTHEON-COPYWHEEL-a001: Cold-H CBWA_ABI_V2_5 Custody Seal & Verify
// Imports ../../../../cbwa-v2/src strictly read-only.
// ============================================================================

import cbwa "../../../../cbwa-v2/src"

Cw_Coldh_Result :: struct {
	abi_version      : u32,
	frontier_digest  : [32]u8,
	envelope_digest  : [32]u8,
	seal_verdict     : cbwa.Handoff_Verdict,
	verify_ok        : cbwa.Handoff_Verdict,
	verify_tamper    : cbwa.Handoff_Verdict,
	verify_broken    : cbwa.Handoff_Verdict,
	verified         : bool,
}

cw_seed_digest :: proc "contextless" (seed: u64, salt: u64) -> [32]u8 {
	out: [32]u8
	for i in 0 ..< 4 {
		v := cw_fnv1a_mix(seed ~ salt, u64(i) + 1)
		for b in 0 ..< 8 {
			out[i * 8 + b] = u8((v >> uint(b * 8)) & 0xFF)
		}
	}
	return out
}

cw_run_coldh_check :: proc(digest_seed: u64) -> Cw_Coldh_Result {
	res := Cw_Coldh_Result{
		abi_version = cbwa.CBWA_ABI_V2_5,
	}
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = 131076,
		max_causal_height            = 16,
		live_root_count              = 11,
		active_law_count             = 11,
		model_summary_digest         = cw_seed_digest(digest_seed, 0x11),
		proof_frontier_digest        = cw_seed_digest(digest_seed, 0x22),
		generation_state_digest      = cw_seed_digest(digest_seed, 0x33),
		declared_menu_digest         = cw_seed_digest(digest_seed, 0x44),
		cold_history_digest          = cw_seed_digest(digest_seed, 0x55),
	}
	parent_digest: [32]u8
	env: cbwa.Sealed_Gen_Envelope
	env, res.seal_verdict = cbwa.seal_generation_envelope(contract, 0, parent_digest)
	res.frontier_digest = env.frontier_summary_digest
	res.envelope_digest = env.envelope_digest

	// Valid verification
	res.verify_ok = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent_digest)

	// Tamper check (flip 1 byte of sealed envelope)
	tampered := env
	tampered.event_count += 1
	res.verify_tamper = cbwa.verify_gen_chain_handoff(&tampered, .Revision_Capable_Crystal, 0, parent_digest)

	// Broken chain check (wrong parent digest)
	bad_parent := parent_digest
	bad_parent[0] = 0xAA
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_parent)

	res.verified = (res.seal_verdict == .Ok &&
		res.verify_ok == .Ok &&
		res.verify_tamper == .Digest_Mismatch &&
		res.verify_broken == .Broken_Gen_Chain)
	return res
}
