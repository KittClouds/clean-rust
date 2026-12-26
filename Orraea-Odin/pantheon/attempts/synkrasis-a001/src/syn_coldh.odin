package pantheon_synkrasis_a001

// ============================================================================
// PANTHEON-SYNKRASIS-a001: Real Cold-H CBWA_ABI_V2_5 Certificate Continuation
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../../../cbwa-v2/src"

Syn_Coldh_Result :: struct {
	abi_version     : u32,
	state_bytes     : int,
	frontier_digest : [32]u8,
	envelope_digest : [32]u8,
	seal_verdict    : cbwa.Handoff_Verdict,
	verify_ok       : cbwa.Handoff_Verdict,
	verify_tamper   : cbwa.Handoff_Verdict,
	verify_broken   : cbwa.Handoff_Verdict,
	restore_exact   : bool,
	cont_parity     : bool,
	verified        : bool,
}

syn_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

syn_run_coldh_roundtrip :: proc(cert: ^Syn_Cert) -> Syn_Coldh_Result {
	res := Syn_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [SYN_CERT_BYTES]u8
	nb, ok := syn_cert_pack(cert, buf[:])
	if !ok { return res }
	res.state_bytes = nb
	dig := syn_sha256(buf[:nb])
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(cert.epoch),
		max_causal_height            = 32,
		live_root_count              = 5,
		active_law_count             = 1,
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
	bad_p[0] = 0x3C
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	rest, rok := syn_cert_unpack(buf[:nb])
	res.restore_exact = rok && rest == cert^
	res.cont_parity = syn_cert_valid_for(&rest, cert.epoch) && !syn_cert_valid_for(&rest, cert.epoch + 1)
	res.verified = (res.seal_verdict == .Ok && res.verify_ok == .Ok && res.verify_tamper == .Digest_Mismatch && res.verify_broken == .Broken_Gen_Chain && res.restore_exact && res.cont_parity)
	return res
}
