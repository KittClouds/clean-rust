package pantheon_copywheel_a002

// ============================================================================
// PANTHEON-COPYWHEEL-a002: Real Cold-H CBWA_ABI_V2_5 Sealing & Restoration
// Seals an ACTUAL acquired Cw2_Poly_Model, verifies tamper & broken-chain
// refusal, restores it, and executes teacher-free predictions!
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../../../cbwa-v2/src"

Cw2_Coldh_Result :: struct {
	abi_version     : u32,
	model_bytes     : int,
	frontier_digest : [32]u8,
	envelope_digest : [32]u8,
	seal_verdict    : cbwa.Handoff_Verdict,
	verify_ok       : cbwa.Handoff_Verdict,
	verify_tamper   : cbwa.Handoff_Verdict,
	verify_broken   : cbwa.Handoff_Verdict,
	restore_exact   : bool,
	exec_after_ok   : bool,
	verified        : bool,
}

cw2_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

cw2_run_coldh_model_roundtrip :: proc(model: ^Cw2_Poly_Model, test_x: []u64) -> Cw2_Coldh_Result {
	res := Cw2_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [1024]u8
	nbytes, sok := cw2_model_serialize(model, buf[:])
	if !sok {
		return res
	}
	res.model_bytes = nbytes
	model_dig := cw2_sha256(buf[:nbytes])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(model.len),
		max_causal_height            = u32(model.n_dim),
		live_root_count              = u32(model.len),
		active_law_count             = 1,
		model_summary_digest         = model_dig,
		proof_frontier_digest        = model_dig,
		generation_state_digest      = model_dig,
		declared_menu_digest         = model_dig,
		cold_history_digest          = model_dig,
	}
	parent_dig: [32]u8
	env: cbwa.Sealed_Gen_Envelope
	env, res.seal_verdict = cbwa.seal_generation_envelope(contract, 0, parent_dig)
	res.frontier_digest = env.frontier_summary_digest
	res.envelope_digest = env.envelope_digest

	res.verify_ok = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent_dig)

	// Tamper refusal
	tamp := env
	tamp.event_count += 1
	res.verify_tamper = cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent_dig)

	// Broken chain refusal
	bad_p := parent_dig
	bad_p[0] = 0x5A
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	// Restore actual model from sealed bytes & verify teacher-free execution!
	restored, rok := cw2_model_deserialize(buf[:nbytes])
	res.restore_exact = rok && cw2_terms_equal(restored.terms[:restored.len], model.terms[:model.len])
	y_orig := cw2_model_eval(model, test_x)
	y_rest := cw2_model_eval(&restored, test_x)
	res.exec_after_ok = (y_orig == y_rest)

	res.verified = (res.seal_verdict == .Ok &&
		res.verify_ok == .Ok &&
		res.verify_tamper == .Digest_Mismatch &&
		res.verify_broken == .Broken_Gen_Chain &&
		res.restore_exact &&
		res.exec_after_ok)
	return res
}
