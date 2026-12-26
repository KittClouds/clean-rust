package pantheon_metabolia_a003

// ============================================================================
// PANTHEON-METABOLIA-a003: Complete Multi-Instance Network Cold-H Continuation
// Preserves instance IDs, configs, acquired states (full Mb3_Slot including
// LST, QST2, mem_word, obs_word, hist), state-sharing groups, multigraph edges,
// pending signals & feedback delay buffers, and scheduler state under
// CBWA_ABI_V2_5 with tamper and broken-chain verification.
// ============================================================================

import "core:crypto/sha2"
import "core:mem"
import cbwa "../../../../cbwa-v2/src"

MB3_SNAP_MAGIC :: u32(0x4D42_3341) // "MB3A"
MB3_SNAP_BYTES :: size_of(Mb3_Runtime)

mb3_runtime_pack :: proc "contextless" (rt: ^Mb3_Runtime, buf: []u8) -> (written: int, ok: bool) {
	need := 4 + MB3_SNAP_BYTES
	if len(buf) < need { return 0, false }
	m := u32(MB3_SNAP_MAGIC)
	buf[0] = u8(m & 0xFF)
	buf[1] = u8((m >> 8) & 0xFF)
	buf[2] = u8((m >> 16) & 0xFF)
	buf[3] = u8((m >> 24) & 0xFF)
	mem.copy(&buf[4], rt, MB3_SNAP_BYTES)
	return need, true
}

mb3_runtime_unpack :: proc "contextless" (buf: []u8) -> (rt: Mb3_Runtime, ok: bool) {
	need := 4 + MB3_SNAP_BYTES
	if len(buf) < need { return rt, false }
	m := u32(buf[0]) | (u32(buf[1]) << 8) | (u32(buf[2]) << 16) | (u32(buf[3]) << 24)
	if m != MB3_SNAP_MAGIC { return rt, false }
	mem.copy(&rt, &buf[4], MB3_SNAP_BYTES)
	return rt, true
}

mb3_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

mb3_runtime_digest :: proc(rt: ^Mb3_Runtime) -> [32]u8 {
	buf := make([]u8, 4 + MB3_SNAP_BYTES)
	defer delete(buf)
	nb, _ := mb3_runtime_pack(rt, buf)
	return mb3_sha256(buf[:nb])
}

Mb3_Coldh_Result :: struct {
	abi_version     : u32,
	state_bytes     : int,
	frontier_digest : [32]u8,
	envelope_digest : [32]u8,
	seal_verdict    : cbwa.Handoff_Verdict,
	verify_ok       : cbwa.Handoff_Verdict,
	verify_tamper   : cbwa.Handoff_Verdict,
	verify_broken   : cbwa.Handoff_Verdict,
	restore_exact   : bool,
	resume_parity   : bool,
	verified        : bool,
}

mb3_run_coldh_check :: proc(rt: ^Mb3_Runtime) -> Mb3_Coldh_Result {
	res := Mb3_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf := make([]u8, 4 + MB3_SNAP_BYTES)
	defer delete(buf)
	nb, ok := mb3_runtime_pack(rt, buf)
	if !ok { return res }
	res.state_bytes = nb
	dig := mb3_sha256(buf[:nb])
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(rt.tick),
		max_causal_height            = u32(rt.graph.n_nodes),
		live_root_count              = u32(rt.graph.n_edges),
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
	tamp := env; tamp.event_count += 1
	res.verify_tamper = cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent_dig)
	bad_p := parent_dig; bad_p[0] = 0xE7
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	rest, rok := mb3_runtime_unpack(buf[:nb])
	res.restore_exact = rok && (mb3_runtime_digest(&rest) == dig)

	// Verify exact resumed execution parity over 64 additional ticks!
	cont := rt^
	for t in 0 ..< 64 {
		a := u8((t * 7 + 3) & 63)
		y := u8((t * 13) & 1)
		mb3_step_tick(&cont, a, u8(t & 1), y, true, nil, -1)
		mb3_step_tick(&rest, a, u8(t & 1), y, true, nil, -1)
	}
	res.resume_parity = (mb3_runtime_digest(&cont) == mb3_runtime_digest(&rest))

	res.verified = (
		res.seal_verdict == .Ok &&
		res.verify_ok == .Ok &&
		res.verify_tamper == .Digest_Mismatch &&
		res.verify_broken == .Broken_Gen_Chain &&
		res.restore_exact &&
		res.resume_parity
	)
	return res
}
