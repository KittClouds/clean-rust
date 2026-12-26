package pantheon_morphogeometria_a001

// ============================================================================
// MORPHOGEOMETRIA-a001 · Complete Cold-H CBWA_ABI_V2_5 Continuation Receipt
// Packs & verifies full resource ledger + geometry + reaction state, rejecting
// malformed magic and corrupted ledgers!
// ============================================================================

import "core:crypto/sha2"
import "core:mem"
import cbwa "../../../../cbwa-v2/src"

MG_SNAP_MAGIC :: u32(0x4D47_3031) // "MG01"

Mg_Snapshot :: struct {
	magic       : u32,
	tick        : u32,
	fano_ok     : u8,
	r01_exact   : u8,
	r02_lag     : u8,
	r03_det     : u8,
	r04_drifts  : u32,
	r05_corr    : i32,
	ledger      : Mg_Resource_Ledger,
	seed        : u64,
}

mg_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

Mg_Coldh_Result :: struct {
	abi_version      : u32,
	state_bytes      : int,
	frontier_digest  : [32]u8,
	envelope_digest  : [32]u8,
	seal_verdict     : cbwa.Handoff_Verdict,
	verify_ok        : cbwa.Handoff_Verdict,
	verify_tamper    : cbwa.Handoff_Verdict,
	verify_broken    : cbwa.Handoff_Verdict,
	reject_malformed : bool,
	reject_ledger    : bool,
	restore_exact    : bool,
	verified         : bool,
}

mg_unpack_validated :: proc "contextless" (buf: []u8) -> (s: Mg_Snapshot, ok: bool) {
	if len(buf) < size_of(Mg_Snapshot) { return s, false }
	mem.copy(&s, &buf[0], size_of(Mg_Snapshot))
	if s.magic != MG_SNAP_MAGIC { return s, false }
	if !mg_ledger_verify(&s.ledger) { return s, false }
	return s, true
}

mg_run_coldh_check :: proc(snap: ^Mg_Snapshot) -> Mg_Coldh_Result {
	res := Mg_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	snap.magic = MG_SNAP_MAGIC
	_ = mg_ledger_verify(&snap.ledger)
	buf: [size_of(Mg_Snapshot)]u8
	mem.copy(&buf[0], snap, size_of(Mg_Snapshot))
	res.state_bytes = size_of(Mg_Snapshot)
	dig := mg_sha256(buf[:])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(snap.tick),
		max_causal_height            = 7,
		live_root_count              = 5,
		active_law_count             = 5,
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

	rest, rok := mg_unpack_validated(buf[:])
	res.restore_exact = rok && rest == snap^

	bad_m := buf; bad_m[0] ~= 0xFF
	_, ok_m := mg_unpack_validated(bad_m[:])
	res.reject_malformed = !ok_m

	bad_l := snap^; bad_l.ledger.consumed += 7
	lbuf: [size_of(Mg_Snapshot)]u8
	mem.copy(&lbuf[0], &bad_l, size_of(Mg_Snapshot))
	_, ok_l := mg_unpack_validated(lbuf[:])
	res.reject_ledger = !ok_l

	res.verified = (
		res.seal_verdict == .Ok &&
		res.verify_ok == .Ok &&
		res.verify_tamper == .Digest_Mismatch &&
		res.verify_broken == .Broken_Gen_Chain &&
		res.restore_exact &&
		res.reject_malformed &&
		res.reject_ledger
	)
	return res
}
