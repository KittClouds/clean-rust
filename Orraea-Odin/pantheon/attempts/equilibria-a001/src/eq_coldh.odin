package pantheon_equilibria_a001

// ============================================================================
// PANTHEON-EQUILIBRIA-a001: Real Cold-H CBWA_ABI_V2_5 Sealing & Restoration
// Seals actual Eq_Coex_State (K_t, H_t, h_active, axon_gen, dendrite_mask).
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../../../cbwa-v2/src"

Eq_Coldh_Result :: struct {
	abi_version     : u32,
	state_bytes     : int,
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

eq_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

eq_run_coldh_roundtrip :: proc(st: ^Eq_Coex_State) -> Eq_Coldh_Result {
	res := Eq_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [64]u8
	nbytes, sok := eq_coex_serialize(st, buf[:])
	if !sok {
		return res
	}
	res.state_bytes = nbytes
	dig := eq_sha256(buf[:nbytes])
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(st.axon_gen),
		max_causal_height            = 64,
		live_root_count              = 9,
		active_law_count             = 2,
		model_summary_digest         = dig,
		proof_frontier_digest        = dig,
		generation_state_digest      = dig,
		declared_menu_digest         = dig,
		cold_history_digest          = dig,
	}
	parent_dig: [32]u8
	env: cbwa.Sealed_Gen_Envelope
	env, res.seal_verdict = cbwa.seal_generation_envelope(contract, 0, parent_dig)
	res.frontier_digest = env.frontier_summary_digest
	res.envelope_digest = env.envelope_digest
	res.verify_ok = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent_dig)

	tamp := env
	tamp.event_count += 1
	res.verify_tamper = cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent_dig)

	bad_p := parent_dig
	bad_p[0] = 0xEE
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	rest, rok := eq_coex_deserialize(buf[:nbytes])
	res.restore_exact = rok && rest.k_lut == st.k_lut && rest.h_lut == st.h_lut && rest.h_active == st.h_active && rest.axon_gen == st.axon_gen && rest.dendrite_mask == st.dendrite_mask
	all_match := true
	for a in u8(0) ..< 64 {
		if eq_coex_predict(st, a) != eq_coex_predict(&rest, a) {
			all_match = false
			break
		}
	}
	res.exec_after_ok = all_match
	res.verified = (res.seal_verdict == .Ok && res.verify_ok == .Ok && res.verify_tamper == .Digest_Mismatch && res.verify_broken == .Broken_Gen_Chain && res.restore_exact && res.exec_after_ok)
	return res
}
