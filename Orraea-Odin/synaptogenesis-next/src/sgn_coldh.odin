package synaptogenesis_next

// ============================================================================
// SYNAPTOGENESIS-NEXT (PALINGENESIS): Validated Cold-H Continuation
// Full Sgn_State serialization under CBWA_ABI_V2_5 with corruption rejection
// and 128-tick resumed execution parity!
// ============================================================================

import "core:crypto/sha2"
import "core:mem"
import cbwa "../../cbwa-v2/src"

SGN_SNAP_BYTES :: size_of(Sgn_State)

sgn_state_pack :: proc "contextless" (st: ^Sgn_State, buf: []u8) -> (written: int, ok: bool) {
	need := 4 + SGN_SNAP_BYTES
	if len(buf) < need { return 0, false }
	m := SGN_MAGIC
	buf[0] = u8(m & 0xFF); buf[1] = u8((m >> 8) & 0xFF)
	buf[2] = u8((m >> 16) & 0xFF); buf[3] = u8((m >> 24) & 0xFF)
	mem.copy(&buf[4], st, SGN_SNAP_BYTES)
	return need, true
}

sgn_state_unpack_validated :: proc "contextless" (buf: []u8) -> (st: Sgn_State, err: Sgn_Val_Err) {
	need := 4 + SGN_SNAP_BYTES
	if len(buf) < need { return st, .BAD_SIZE }
	m := u32(buf[0]) | (u32(buf[1]) << 8) | (u32(buf[2]) << 16) | (u32(buf[3]) << 24)
	if m != SGN_MAGIC { return st, .BAD_MAGIC }
	mem.copy(&st, &buf[4], SGN_SNAP_BYTES)
	if st.used_slots == 0 || int(st.used_slots) > SGN_BANK_K { return st, .BAD_USED_SLOTS }
	if int(st.active_c) >= int(st.used_slots) { return st, .BAD_ACTIVE_IDX }
	if !sgn_cyto_verify(&st.cyto) { return st, .BAD_CYTO_LEDGER }
	return st, .OK
}

sgn_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

sgn_state_digest :: proc(st: ^Sgn_State) -> [32]u8 {
	buf := make([]u8, 4 + SGN_SNAP_BYTES)
	defer delete(buf)
	nb, _ := sgn_state_pack(st, buf)
	return sgn_sha256(buf[:nb])
}

Sgn_Coldh_Result :: struct {
	abi_version      : u32,
	state_bytes      : int,
	frontier_digest  : [32]u8,
	envelope_digest  : [32]u8,
	seal_verdict     : cbwa.Handoff_Verdict,
	verify_ok        : cbwa.Handoff_Verdict,
	verify_tamper    : cbwa.Handoff_Verdict,
	verify_broken    : cbwa.Handoff_Verdict,
	restore_exact    : bool,
	resume_parity    : bool,
	reject_malformed : bool,
	reject_bad_idx   : bool,
	reject_bad_cyto  : bool,
	verified         : bool,
}

sgn_run_coldh_check :: proc(st: ^Sgn_State, g: Sgn_Genome) -> Sgn_Coldh_Result {
	res := Sgn_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf := make([]u8, 4 + SGN_SNAP_BYTES); defer delete(buf)
	nb, ok := sgn_state_pack(st, buf)
	if !ok { return res }
	res.state_bytes = nb
	dig := sgn_sha256(buf[:nb])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(st.tick),
		max_causal_height            = u32(st.used_slots),
		live_root_count              = u32(st.cap_model.births + 1),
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

	rest, rerr := sgn_state_unpack_validated(buf[:nb])
	res.restore_exact = (rerr == .OK) && (sgn_state_digest(&rest) == dig)

	// Negative corruption tests
	bm := make([]u8, len(buf)); defer delete(bm); mem.copy(&bm[0], &buf[0], len(buf)); bm[0] ~= 0xFF
	_, e1 := sgn_state_unpack_validated(bm)
	res.reject_malformed = (e1 == .BAD_MAGIC)

	st_bi := st^; st_bi.active_c = 9
	bi_buf := make([]u8, 4 + SGN_SNAP_BYTES); defer delete(bi_buf)
	bi_nb, _ := sgn_state_pack(&st_bi, bi_buf)
	_, e2 := sgn_state_unpack_validated(bi_buf[:bi_nb])
	res.reject_bad_idx = (e2 == .BAD_ACTIVE_IDX)

	st_bc := st^; st_bc.cyto.consumed += 99
	bc_buf := make([]u8, 4 + SGN_SNAP_BYTES); defer delete(bc_buf)
	bc_nb, _ := sgn_state_pack(&st_bc, bc_buf)
	_, e3 := sgn_state_unpack_validated(bc_buf[:bc_nb])
	res.reject_bad_cyto = (e3 == .BAD_CYTO_LEDGER)

	// 128-tick resumed execution parity!
	cont := st^
	mc, mr: Sgn_Metrics
	for t in 0 ..< 128 {
		k := (t * 5 + 3) & 15
		w := (t * 3 + 1) & 7
		p1 := sgn_predict_pre(&cont, g, k)
		p2 := sgn_predict_pre(&rest, g, k)
		if p1 != p2 { return res }
		sgn_update(&cont, g, k, p1, w, &mc)
		sgn_update(&rest, g, k, p2, w, &mr)
	}
	res.resume_parity = (sgn_state_digest(&cont) == sgn_state_digest(&rest))

	res.verified = (
		res.seal_verdict == .Ok &&
		res.verify_ok == .Ok &&
		res.verify_tamper == .Digest_Mismatch &&
		res.verify_broken == .Broken_Gen_Chain &&
		res.restore_exact &&
		res.resume_parity &&
		res.reject_malformed &&
		res.reject_bad_idx &&
		res.reject_bad_cyto
	)
	return res
}
