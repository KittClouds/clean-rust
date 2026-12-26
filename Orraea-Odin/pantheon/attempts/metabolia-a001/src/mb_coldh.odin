package pantheon_metabolia_a001

// ============================================================================
// PANTHEON-METABOLIA-a001: Cold-H CBWA_ABI_V2_5 Sealing of Champion Genome
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../../../cbwa-v2/src"

Mb_Coldh_Result :: struct {
	abi_version     : u32,
	payload_bytes   : int,
	frontier_digest : [32]u8,
	envelope_digest : [32]u8,
	seal_verdict    : cbwa.Handoff_Verdict,
	verify_ok       : cbwa.Handoff_Verdict,
	verify_tamper   : cbwa.Handoff_Verdict,
	verify_broken   : cbwa.Handoff_Verdict,
	restore_exact   : bool,
	verified        : bool,
}

mb_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

mb_genome_pack :: proc "contextless" (g: Mb_Genome, buf: []u8) -> int {
	buf[0] = u8(g.topology)
	buf[1] = g.order
	buf[2] = u8(g.a_gain)
	buf[3] = u8(g.b_decay)
	buf[4] = u8(g.theta_expr)
	buf[5] = u8(g.theta_rest)
	buf[6] = u8(g.fast_gain)
	buf[7] = u8(g.slow_thresh)
	buf[8] = g.skip_mode
	buf[9] = g.use_shelter
	buf[10] = g.use_lst
	buf[11] = 0
	return 12
}

mb_genome_unpack :: proc "contextless" (buf: []u8) -> Mb_Genome {
	return Mb_Genome{
		topology    = Mb_Topology(buf[0]),
		order       = buf[1],
		a_gain      = i16(buf[2]),
		b_decay     = i16(buf[3]),
		theta_expr  = i16(buf[4]),
		theta_rest  = i16(buf[5]),
		fast_gain   = i16(buf[6]),
		slow_thresh = i16(buf[7]),
		skip_mode   = buf[8],
		use_shelter = buf[9],
		use_lst     = buf[10],
	}
}

mb_run_coldh_check :: proc(g: Mb_Genome, genomes_eval: u64) -> Mb_Coldh_Result {
	res := Mb_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [12]u8
	nb := mb_genome_pack(g, buf[:])
	res.payload_bytes = nb
	dig := mb_sha256(buf[:nb])
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = genomes_eval,
		max_causal_height            = 6,
		live_root_count              = 6,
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

	tamp := env; tamp.event_count += 1
	res.verify_tamper = cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent_dig)

	bad_p := parent_dig; bad_p[0] = 0xD1
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	rest := mb_genome_unpack(buf[:nb])
	res.restore_exact = (rest == g)
	res.verified = (res.seal_verdict == .Ok && res.verify_ok == .Ok && res.verify_tamper == .Digest_Mismatch && res.verify_broken == .Broken_Gen_Chain && res.restore_exact)
	return res
}
