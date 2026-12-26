package pantheon_metabolia_a004

// ============================================================================
// PANTHEON-METABOLIA-a004 (VIVARIUM): Validated Full-Network Cold-H
// Rejects malformed snapshots, invalid indices, incompatible sharing, bad
// configs, and corrupted pending signals before execution!
// Seals & verifies under CBWA_ABI_V2_5 + 128-tick resumed execution parity.
// ============================================================================

import "core:crypto/sha2"
import "core:mem"
import cbwa "../../../../cbwa-v2/src"

MB4_SNAP_MAGIC :: u32(0x4D42_3441) // "MB4A"
MB4_SNAP_BYTES :: size_of(Mb4_Runtime)

mb4_runtime_pack :: proc "contextless" (rt: ^Mb4_Runtime, buf: []u8) -> (written: int, ok: bool) {
	need := 4 + MB4_SNAP_BYTES
	if len(buf) < need { return 0, false }
	m := u32(MB4_SNAP_MAGIC)
	buf[0] = u8(m & 0xFF)
	buf[1] = u8((m >> 8) & 0xFF)
	buf[2] = u8((m >> 16) & 0xFF)
	buf[3] = u8((m >> 24) & 0xFF)
	mem.copy(&buf[4], rt, MB4_SNAP_BYTES)
	return need, true
}

mb4_runtime_unpack_validated :: proc "contextless" (buf: []u8) -> (rt: Mb4_Runtime, err: Mb4_Val_Err) {
	need := 4 + MB4_SNAP_BYTES
	if len(buf) < need { return rt, .BAD_SIZE }
	m := u32(buf[0]) | (u32(buf[1]) << 8) | (u32(buf[2]) << 16) | (u32(buf[3]) << 24)
	if m != MB4_SNAP_MAGIC { return rt, .BAD_MAGIC }
	mem.copy(&rt, &buf[4], MB4_SNAP_BYTES)

	gerr := mb4_validate_graph(&rt.graph)
	if gerr != .OK { return rt, gerr }
	if int(rt.delay_cursor) >= MAX_DELAY { return rt, .BAD_DELAY }
	// Validate pending signal buffers!
	for e in 0 ..< MAX_EDGES {
		for d in 0 ..< MAX_DELAY {
			if rt.edge_valid[e][d] > 1 { return rt, .BAD_PENDING_SIGNAL }
			if rt.edge_valid[e][d] == 1 && e >= int(rt.graph.n_edges) {
				return rt, .BAD_PENDING_SIGNAL
			}
		}
	}
	return rt, .OK
}

mb4_sha256 :: proc(bytes: []u8) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, bytes)
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

mb4_runtime_digest :: proc(rt: ^Mb4_Runtime) -> [32]u8 {
	buf := make([]u8, 4 + MB4_SNAP_BYTES)
	defer delete(buf)
	nb, _ := mb4_runtime_pack(rt, buf)
	return mb4_sha256(buf[:nb])
}

Mb4_Coldh_Result :: struct {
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
	reject_bad_share : bool,
	reject_bad_pend  : bool,
	verified         : bool,
}

mb4_run_coldh_check :: proc(rt: ^Mb4_Runtime) -> Mb4_Coldh_Result {
	res := Mb4_Coldh_Result{abi_version = cbwa.CBWA_ABI_V2_5}
	buf := make([]u8, 4 + MB4_SNAP_BYTES)
	defer delete(buf)
	nb, ok := mb4_runtime_pack(rt, buf)
	if !ok { return res }
	res.state_bytes = nb
	dig := mb4_sha256(buf[:nb])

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

	rest, rerr := mb4_runtime_unpack_validated(buf[:nb])
	res.restore_exact = (rerr == .OK) && (mb4_runtime_digest(&rest) == dig)

	// Negative validation tests!
	bad_m := make([]u8, len(buf)); defer delete(bad_m); mem.copy(&bad_m[0], &buf[0], len(buf)); bad_m[0] ~= 0xFF
	_, e1 := mb4_runtime_unpack_validated(bad_m)
	res.reject_malformed = (e1 == .BAD_MAGIC)

	rt_bs := rt^
	if rt_bs.graph.n_nodes >= 2 {
		rt_bs.graph.nodes[0].tile_kind = .LST; rt_bs.graph.nodes[0].share_group = 1
		rt_bs.graph.nodes[1].tile_kind = .WV;  rt_bs.graph.nodes[1].share_group = 1
	}
	bs_buf := make([]u8, 4 + MB4_SNAP_BYTES); defer delete(bs_buf)
	bs_nb, _ := mb4_runtime_pack(&rt_bs, bs_buf)
	_, e2 := mb4_runtime_unpack_validated(bs_buf[:bs_nb])
	res.reject_bad_share = (e2 == .BAD_SHARE_CONTRACT)

	rt_bp := rt^; rt_bp.edge_valid[0][0] = 9
	bp_buf := make([]u8, 4 + MB4_SNAP_BYTES); defer delete(bp_buf)
	bp_nb, _ := mb4_runtime_pack(&rt_bp, bp_buf)
	_, e3 := mb4_runtime_unpack_validated(bp_buf[:bp_nb])
	res.reject_bad_pend = (e3 == .BAD_PENDING_SIGNAL)

	// 128-tick resumed execution parity check!
	cont := rt^
	sc_a, sc_b: Mb4_Query_Scratch
	for t in 0 ..< 128 {
		a := u8((t * 11 + 5) & 63)
		c := u8(t & 1)
		y := u8((t * 7 + 1) & 1)
		p1 := mb4_query_pre(&cont, a, c, &sc_a, -1)
		p2 := mb4_query_pre(&rest, a, c, &sc_b, -1)
		if p1 != p2 { res.resume_parity = false; return res }
		mb4_adapt_step(&cont, a, c, y, p1, nil, -1)
		mb4_adapt_step(&rest, a, c, y, p2, nil, -1)
	}
	res.resume_parity = (mb4_runtime_digest(&cont) == mb4_runtime_digest(&rest))

	res.verified = (
		res.seal_verdict == .Ok &&
		res.verify_ok == .Ok &&
		res.verify_tamper == .Digest_Mismatch &&
		res.verify_broken == .Broken_Gen_Chain &&
		res.restore_exact &&
		res.resume_parity &&
		res.reject_malformed &&
		res.reject_bad_share &&
		res.reject_bad_pend
	)
	return res
}
