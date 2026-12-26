package pantheon_metabolia_a002

// ============================================================================
// PANTHEON-METABOLIA-a002 (M09): Complete Acquired-State Cold-H Continuation
// Serializes full Mb2_State (296 B) into CBWA_ABI_V2_5 with tamper/chain checks.
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../../../cbwa-v2/src"

MB2_SNAP_BYTES :: 296

mb2_state_pack :: proc "contextless" (s: ^Mb2_State, buf: []u8) -> (written: int, ok: bool) {
	if len(buf) < MB2_SNAP_BYTES { return 0, false }
	put_u64 :: #force_inline proc "contextless" (d: []u8, o: int, v: u64) {
		for b in 0 ..< 8 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u32 :: #force_inline proc "contextless" (d: []u8, o: int, v: u32) {
		for b in 0 ..< 4 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_i16 :: #force_inline proc "contextless" (d: []u8, o: int, v: i16) {
		u := u16(v); d[o] = u8(u & 0xFF); d[o + 1] = u8((u >> 8) & 0xFF)
	}
	put_u64(buf, 0, s.k_lut)
	put_u64(buf, 8, s.h_lut)
	put_u64(buf, 16, s.h_active)
	put_u64(buf, 24, s.rng_state)
	put_u32(buf, 32, s.tick)
	buf[36] = s.donor_mask
	buf[37] = 0; buf[38] = 0; buf[39] = 0
	for i in 0 ..< 64 { put_i16(buf, 40 + i * 2, s.ev_k[i]) }
	for i in 0 ..< 64 { put_i16(buf, 168 + i * 2, s.ev_h[i]) }
	return MB2_SNAP_BYTES, true
}

mb2_state_unpack :: proc "contextless" (buf: []u8) -> (s: Mb2_State, ok: bool) {
	if len(buf) < MB2_SNAP_BYTES { return s, false }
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
	get_i16 :: #force_inline proc "contextless" (src: []u8, o: int) -> i16 {
		return i16(u16(src[o]) | (u16(src[o + 1]) << 8))
	}
	s.k_lut = get_u64(buf, 0)
	s.h_lut = get_u64(buf, 8)
	s.h_active = get_u64(buf, 16)
	s.rng_state = get_u64(buf, 24)
	s.tick = get_u32(buf, 32)
	s.donor_mask = buf[36]
	for i in 0 ..< 64 { s.ev_k[i] = get_i16(buf, 40 + i * 2) }
	for i in 0 ..< 64 { s.ev_h[i] = get_i16(buf, 168 + i * 2) }
	return s, true
}

mb2_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

Mb2_Coldh_Result :: struct {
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

mb2_run_coldh_check :: proc(st: ^Mb2_State) -> Mb2_Coldh_Result {
	res := Mb2_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [MB2_SNAP_BYTES]u8
	nb, ok := mb2_state_pack(st, buf[:])
	if !ok { return res }
	res.state_bytes = nb
	dig := mb2_sha256(buf[:nb])
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(st.tick),
		max_causal_height            = 64,
		live_root_count              = 8,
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
	rest, rok := mb2_state_unpack(buf[:nb])
	res.restore_exact = rok && rest == st^
	res.verified = (res.seal_verdict == .Ok && res.verify_ok == .Ok && res.verify_tamper == .Digest_Mismatch && res.verify_broken == .Broken_Gen_Chain && res.restore_exact)
	return res
}
