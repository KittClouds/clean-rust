package pantheon_equilibria_a002

// ============================================================================
// PANTHEON-EQUILIBRIA-a002: Complete Cold-H CBWA_ABI_V2_5 Continuation (R5)
// Seals ACTUAL acquired Eq2_Seed_State, restores it, and verifies
// uninterrupted execution parity against the live unsealed state!
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../../../cbwa-v2/src"

Eq2_Coldh_Result :: struct {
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

eq2_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

eq2_run_coldh_continuation :: proc(live: ^Eq2_Seed_State) -> Eq2_Coldh_Result {
	res := Eq2_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [EQ2_PACKED_BYTES]u8
	nb, ok := eq2_pack(live, buf[:])
	if !ok { return res }
	res.state_bytes = nb
	dig := eq2_sha256(buf[:nb])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(live.axon_gen),
		max_causal_height            = 64,
		live_root_count              = 6,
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
	bad_p[0] = 0x7F
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	rest, rok := eq2_unpack(buf[:nb])
	res.restore_exact = rok && rest.k_lut == live.k_lut && rest.h_lut == live.h_lut &&
		rest.h_active == live.h_active && rest.axon_gen == live.axon_gen &&
		rest.dendrite_mask == live.dendrite_mask && rest.q_phase == live.q_phase &&
		rest.r_expr == live.r_expr && rest.ev_k == live.ev_k && rest.ev_h == live.ev_h

	// Uninterrupted 64-tick continuation parity test!
	live_copy := live^
	rest.cell = live.cell
	cont_ok := true
	rng := eq2_rng_init(0xC071_9999)
	for _ in 0 ..< 64 {
		a := u8(eq2_rng_range(&rng, 64))
		y := u8(eq2_rng_range(&rng, 2))
		p1, w1, e1, m1 := eq2_seed_step(&live_copy, a, y, 2, 1, 6, 4, true)
		p2, w2, e2, m2 := eq2_seed_step(&rest, a, y, 2, 1, 6, 4, true)
		if p1 != p2 || w1 != w2 || e1 != e2 || m1 != m2 || live_copy.h_active != rest.h_active {
			cont_ok = false
			break
		}
	}
	res.cont_parity = cont_ok
	res.verified = (res.seal_verdict == .Ok && res.verify_ok == .Ok && res.verify_tamper == .Digest_Mismatch && res.verify_broken == .Broken_Gen_Chain && res.restore_exact && res.cont_parity)
	return res
}
