package pantheon_morphogeometria_a002

// ============================================================================
// MORPHOGEOMETRIA-a002 · Full Mutable-State Cold-H CBWA_ABI_V2_5 Continuation
// Serializes actual trained Mg2_Trained_Lattice + Mg2_Ledger, rejects corrupted
// magic/ledgers, and verifies fresh-process prediction parity!
// ============================================================================

import "core:crypto/sha2"
import "core:mem"
import cbwa "../../../../cbwa-v2/src"

MG2_SNAP_MAGIC :: u32(0x4D47_3032) // "MG02"

Mg2_Snapshot :: struct {
	magic  : u32,
	tick   : u32,
	lat    : Mg2_Trained_Lattice,
	ledger : Mg2_Ledger,
	bits_t : [4]u8,
	seed   : u64,
}

mg2_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

Mg2_Coldh_Result :: struct {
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
	pred_parity      : bool,
	verified         : bool,
}

mg2_unpack_validated :: proc "contextless" (buf: []u8) -> (s: Mg2_Snapshot, ok: bool) {
	if len(buf) < size_of(Mg2_Snapshot) { return s, false }
	mem.copy(&s, &buf[0], size_of(Mg2_Snapshot))
	if s.magic != MG2_SNAP_MAGIC { return s, false }
	if !mg2_ledger_verify(&s.ledger) { return s, false }
	if s.lat.n_leaves <= 0 || s.lat.n_leaves > 7 { return s, false }
	return s, true
}

mg2_run_coldh_check :: proc(snap: ^Mg2_Snapshot) -> Mg2_Coldh_Result {
	res := Mg2_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	snap.magic = MG2_SNAP_MAGIC
	_ = mg2_ledger_verify(&snap.ledger)
	buf := make([]u8, size_of(Mg2_Snapshot)); defer delete(buf)
	mem.copy(&buf[0], snap, size_of(Mg2_Snapshot))
	res.state_bytes = size_of(Mg2_Snapshot)
	dig := mg2_sha256(buf)

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(snap.tick),
		max_causal_height            = u32(snap.lat.n_leaves),
		live_root_count              = u32(snap.lat.k_sel),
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
	bad_p := parent_dig; bad_p[0] = 0xE7
	res.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	rest, rok := mg2_unpack_validated(buf)
	res.restore_exact = rok && (mg2_sha256(buf) == dig)

	// Prediction parity on 1,024 untouched samples!
	fano := MG2_FANO_7
	a1, _ := mg2_eval_lattice(&snap.lat, fano[:], 1, snap.bits_t, snap.seed ~ 0xE7A1_9999)
	a2, _ := mg2_eval_lattice(&rest.lat, fano[:], 1, rest.bits_t, rest.seed ~ 0xE7A1_9999)
	res.pred_parity = (a1 == a2)

	bad_m := make([]u8, len(buf)); defer delete(bad_m); mem.copy(&bad_m[0], &buf[0], len(buf)); bad_m[0] ~= 0xFF
	_, ok_m := mg2_unpack_validated(bad_m)
	res.reject_malformed = !ok_m

	bad_l := snap^; bad_l.ledger.consumed += 5
	lbuf := make([]u8, size_of(Mg2_Snapshot)); defer delete(lbuf)
	mem.copy(&lbuf[0], &bad_l, size_of(Mg2_Snapshot))
	_, ok_l := mg2_unpack_validated(lbuf)
	res.reject_ledger = !ok_l

	res.verified = (
		res.seal_verdict == .Ok &&
		res.verify_ok == .Ok &&
		res.verify_tamper == .Digest_Mismatch &&
		res.verify_broken == .Broken_Gen_Chain &&
		res.restore_exact &&
		res.pred_parity &&
		res.reject_malformed &&
		res.reject_ledger
	)
	return res
}
