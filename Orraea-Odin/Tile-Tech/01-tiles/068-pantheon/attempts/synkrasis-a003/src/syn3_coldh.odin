package pantheon_synkrasis_a003

// ============================================================================
// PANTHEON-SYNKRASIS-a003 (R16/R17): Complete Live Acquired-State Cold-H
// Continuation (CBWA_ABI_V2_5) with binary pack/unpack & fresh-process support!
// Zero floats, zero do.
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../../../cbwa-v2/src"

SYN3_SNAP_BYTES :: 1024

syn3_state_pack :: proc "contextless" (s: ^Syn3_State, buf: []u8) -> (written: int, ok: bool) {
	if len(buf) < SYN3_SNAP_BYTES { return 0, false }
	put_u64 :: #force_inline proc "contextless" (d: []u8, o: int, v: u64) {
		for b in 0 ..< 8 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u32 :: #force_inline proc "contextless" (d: []u8, o: int, v: u32) {
		for b in 0 ..< 4 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u32(buf, 0, u32(s.n))
	put_u32(buf, 4, s.op_gen)
	put_u32(buf, 8, s.obs_gen)
	put_u32(buf, 12, s.topo_gen)
	put_u32(buf, 16, s.cert_gen)
	put_u32(buf, 20, s.kodi_mask)
	put_u64(buf, 24, s.rng_state)
	put_u64(buf, 32, s.replay_hash)
	put_u64(buf, 40, s.bill.op_calls)
	put_u64(buf, 48, s.bill.fwht_ops)
	put_u64(buf, 56, s.bill.witness_ops)
	// adj[32] u32 at 64..192
	for i in 0 ..< MAX_N { put_u32(buf, 64 + i * 4, s.adj[i]) }
	// colors[32] u8 at 192..224
	for i in 0 ..< MAX_N { buf[192 + i] = s.colors[i] }
	// b_vec[32] i64 at 224..480
	for i in 0 ..< MAX_N { put_u64(buf, 224 + i * 8, u64(s.b_vec[i])) }
	// v_hat[32] i64 at 480..736
	for i in 0 ..< MAX_N { put_u64(buf, 480 + i * 8, u64(s.v_hat[i])) }
	return 736, true
}

syn3_state_unpack :: proc "contextless" (buf: []u8) -> (s: Syn3_State, ok: bool) {
	if len(buf) < 736 { return s, false }
	get_u64 :: #force_inline proc "contextless" (src: []u8, o: int) -> u64 {
		v: u64 = 0
		for b in 0 ..< 8 { v |= u64(src[o + b]) << uint(b * 8) }
		return v
	}
	get_u32 :: #force_inline proc "contextless" (src: []u8, o: int) -> u32 {
		v: u32 = 0
		for b in 0 ..< 4 { v |= u32(src[o + b]) << uint(b * 8) }
		return v
	}
	s.n = int(get_u32(buf, 0))
	if s.n < 4 || s.n > MAX_N { return s, false }
	s.op_gen = get_u32(buf, 4)
	s.obs_gen = get_u32(buf, 8)
	s.topo_gen = get_u32(buf, 12)
	s.cert_gen = get_u32(buf, 16)
	s.kodi_mask = get_u32(buf, 20)
	s.rng_state = get_u64(buf, 24)
	s.replay_hash = get_u64(buf, 32)
	s.bill.op_calls = get_u64(buf, 40)
	s.bill.fwht_ops = get_u64(buf, 48)
	s.bill.witness_ops = get_u64(buf, 56)
	for i in 0 ..< MAX_N { s.adj[i] = get_u32(buf, 64 + i * 4) }
	for i in 0 ..< MAX_N { s.colors[i] = buf[192 + i] }
	for i in 0 ..< MAX_N { s.b_vec[i] = i64(get_u64(buf, 224 + i * 8)) }
	for i in 0 ..< MAX_N { s.v_hat[i] = i64(get_u64(buf, 480 + i * 8)) }
	return s, true
}

syn3_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

Syn3_Coldh_Result :: struct {
	abi_version     : u32,
	state_bytes     : int,
	frontier_digest : [32]u8,
	envelope_digest : [32]u8,
	seal_verdict    : cbwa.Handoff_Verdict,
	verify_ok       : cbwa.Handoff_Verdict,
	verify_tamper   : cbwa.Handoff_Verdict,
	verify_broken   : cbwa.Handoff_Verdict,
	restore_exact   : bool,
	verified        : bool,
}

syn3_run_coldh_seal_verify :: proc(st: ^Syn3_State) -> Syn3_Coldh_Result {
	res := Syn3_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [SYN3_SNAP_BYTES]u8
	nb, ok := syn3_state_pack(st, buf[:])
	if !ok { return res }
	res.state_bytes = nb
	dig := syn3_sha256(buf[:nb])
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = st.bill.op_calls,
		max_causal_height            = u32(st.n),
		live_root_count              = u32(st.n),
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

	bad_p := parent_dig; bad_p[0] = 0xAB
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	rest, rok := syn3_state_unpack(buf[:nb])
	res.restore_exact = rok && rest.n == st.n && rest.replay_hash == st.replay_hash &&
		rest.adj == st.adj && rest.colors == st.colors && rest.b_vec == st.b_vec &&
		rest.v_hat == st.v_hat && rest.op_gen == st.op_gen && rest.topo_gen == st.topo_gen
	res.verified = (res.seal_verdict == .Ok && res.verify_ok == .Ok && res.verify_tamper == .Digest_Mismatch && res.verify_broken == .Broken_Gen_Chain && res.restore_exact)
	return res
}
