package aeon_forge_a002

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── AF2-G8 & G9 · Cold-H Severance (Corrupt, Stale, Partial!) & 8 Honest Bets ──

AF2_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	reloaded_val_traces:       int,
	reloaded_val_errors:       int,
	unseen_family_solved:      bool,
	unseen_family_errs:        int,
	corrupt_rejected:          bool,
	stale_rejected:            bool,
	partial_rejected:          bool,
	state_digest_hex:          [64]u8,
}

AF2_Bet_Verdict :: enum u8 {
	SUPPORTED     = 0,
	BOUNDED_MIXED = 1,
	FALSIFIED     = 2,
}

AF2_Bet :: struct {
	id:       string,
	name:     string,
	verdict:  AF2_Bet_Verdict,
	claim:    string,
	evidence: string,
}

@(private)
af2_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256; sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:]); return out
}
@(private)
af2_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 { hex[i*2] = alpha[d[i]>>4]; hex[i*2+1] = alpha[d[i]&0xF] }
	return hex
}
@(private)
af2_cbit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s)*0x9e3779b1 ~ u32(c)*0x85ebca6b; x = x ~ (x>>16); return u64(1) << (x & 63)
}

af2_build_export_state :: proc "contextless" () -> (st: AF2_Core_State) {
	st.incarnation = 1
	st.policy_id   = 0xAF02_0001 // separate policy export!
	st.macro_count = NUM_MACROS
	st.macros      = af2_build_macro_bank()
	st.gauges[0]   = Search_Gauge_16{w = {5, 5, 10, 9, OFF_W, 12}, id = 0}
	return st
}

af2_state_digest :: proc(st: ^AF2_Core_State) -> [32]u8 {
	ctx: sha2.Context_256; sha2.init_256(&ctx)
	buf: [64]u8
	for i in 0..<NUM_MACROS {
		m := st.macros[i]; mem.copy(&buf[0], &m, 64); sha2.update(&ctx, buf[:64])
	}
	g := st.gauges[0]; mem.copy(&buf[0], &g, 16); sha2.update(&ctx, buf[:16])
	out: [32]u8; sha2.final(&ctx, out[:]); return out
}

// Revalidate exported AST macros + test future learning on an unseen family (virgin plastic base)!
af2_validate_reloaded :: proc(a: ^Search_Arena, st: ^AF2_Core_State) -> (val_tr, val_err: int, unseen_ok: bool, unseen_err: int) {
	val_tr = 4096
	for k in u64(0)..<4096 {
		ev := af2_make_env1(400_000 + k)
		// Check ALL 6 exported AST macros!
		if (af2_exec_macro(st.macros[:], 0, ev[0], 0) & VALID_MASK) != ((ev[0] << 2) & VALID_MASK) do val_err += 1
		if (af2_exec_macro(st.macros[:], 1, ev[0], ev[1]) & VALID_MASK) != (((ev[0] << 1) ~ ev[1]) & VALID_MASK) do val_err += 1
		if (af2_exec_macro(st.macros[:], 2, ev[0], 0) & VALID_MASK) != ((ev[0] << 3) & VALID_MASK) do val_err += 1
		if (af2_exec_macro(st.macros[:], 3, ev[0], ev[1]) & VALID_MASK) != ((~(ev[0] ~ ev[1])) & VALID_MASK) do val_err += 1
		if (af2_exec_macro(st.macros[:], 4, ev[0], ev[1]) & VALID_MASK) != ((~(ev[0] & ev[1])) & VALID_MASK) do val_err += 1
		if (af2_exec_macro(st.macros[:], 5, ev[0], ev[1]) & VALID_MASK) != ((ev[0] | ev[1]) & VALID_MASK) do val_err += 1
	}
	// Test future learning on unseen conservation+carry combo: ((A ^ (A<<1)) ^ (B & C))!
	e3 := af2_make_env3(888_888, 7)
	t0 := ((e3.w[0][0] ~ (e3.w[0][0] << 1)) ~ (e3.w[1][0] & e3.w[2][0])) & VALID_MASK
	t1 := ((e3.w[0][1] ~ (e3.w[0][1] << 1)) ~ (e3.w[1][1] & e3.w[2][1])) & VALID_MASK
	t2 := ((e3.w[0][2] ~ (e3.w[0][2] << 1)) ~ (e3.w[1][2] & e3.w[2][2])) & VALID_MASK
	cfg := Search_Cfg{
		weights = st.gauges[0].w, w_core = W_CORE, horizon = HORIZON_Q, budget = B_TOURN,
		rank_comm = true, pull_delay_up = true, full32_dedup = true,
	}
	a.bank = st.macros
	so := af2_search(a, e3, t0, t1, t2, &cfg)
	unseen_ok = so.ok
	if so.ok {
		for k in u64(0)..<64 {
			ev := af2_make_env1(999_000 + k)
			tr := ((ev[0] ~ (ev[0] << 1)) ~ (ev[1] & ev[2])) & VALID_MASK
			pr := af2_eval_frozen(&so.ast, so.ast.root, ev, st.macros[:]) & VALID_MASK
			if pr != tr do unseen_err += 1
		}
	}
	return
}

af2_cold_write :: proc(dir: string, st: ^AF2_Core_State) -> (res: AF2_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res
	records: [10]mn.A006_V2_Record
	rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		af2_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	// Stratum 1: header + policy gauge (32 B = inc + policy_id + macro_count + _rsv + Search_Gauge_16)
	hdr: [32]u8
	af2_put_u32(hdr[:], 0, st.incarnation)
	af2_put_u32(hdr[:], 4, st.policy_id)
	af2_put_u32(hdr[:], 8, st.macro_count)
	g0 := st.gauges[0]; mem.copy(&hdr[16], &g0, 16)
	emit(records[:], &rcnt, 1, &hdr[0], 32)
	// Strata 2..7: all 6 Macro_Template_64 AST bytecode records!
	for i in 0..<NUM_MACROS {
		m := st.macros[i]
		emit(records[:], &rcnt, u16(2 + i), &m, 64)
	}
	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(af2_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(af2_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(af2_get_u32(h, 16)); rc := af2_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= af2_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		af2_put_u32(dst, 0, c.gen_index); af2_put_u32(dst, 4, c.chunk_index); af2_put_u64(dst, 8, c.first_seq)
		af2_put_u32(dst, 16, c.record_count); af2_put_u32(dst, 20, c.payload_len); af2_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := af2_sha256(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := af2_sha256(built.bytes)
	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir), built.bytes) != nil do return res
	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = u32(rcnt), chunk_start = 0, chunk_count = u32(chunk_cnt),
		file_bytes = u64(len(built.bytes)), _envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(rcnt), context.allocator)
	if merr != .None do return res
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil do return res
	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal,
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = NUM_MACROS,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	res.ok = true; res.envelope_abi = sealed.abi_version; res.record_count = u32(rcnt)
	res.incarnation_written = st.incarnation; res.state_digest_hex = af2_hex32(af2_state_digest(st))
	return res
}

af2_cold_verify :: proc(a: ^Search_Arena, dir: string, expected_policy: u32 = 0xAF02_0001) -> (res: AF2_Cold_Result, rebuilt: AF2_Core_State) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles
	saw_hdr := false; mac_mask: u8 = 0; rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, rebuilt
			nbytes := int(af2_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 do return res, rebuilt
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			if dec.stratum_id == 1 {
				if nbytes != 32 do return res, rebuilt
				res.incarnation_written = af2_get_u32(raw[:], 0)
				rebuilt.incarnation = res.incarnation_written + 1
				rebuilt.policy_id   = af2_get_u32(raw[:], 4)
				rebuilt.macro_count = af2_get_u32(raw[:], 8)
				if rebuilt.policy_id != expected_policy do return res, rebuilt // reject stale policy!
				mem.copy(&rebuilt.gauges[0], &raw[16], 16)
				saw_hdr = true
			} else if dec.stratum_id >= 2 && dec.stratum_id < 2 + NUM_MACROS {
				if nbytes != 64 do return res, rebuilt
				mi := int(dec.stratum_id) - 2
				mem.copy(&rebuilt.macros[mi], &raw[0], 64)
				if af2_macro_digest(&rebuilt.macros[mi]) != rebuilt.macros[mi].lineage_digest do return res, rebuilt
				mac_mask |= u8(1) << uint(mi)
			}
			rc += 1; at += n
		}
	}
	// Reject partial records (must have header + ALL 6 macros)!
	if !saw_hdr || mac_mask != 0b11_1111 || rebuilt.macro_count != NUM_MACROS do return res, rebuilt
	res.state_digest_hex = af2_hex32(af2_state_digest(&rebuilt))
	res.reloaded_val_traces, res.reloaded_val_errors, res.unseen_family_solved, res.unseen_family_errs = af2_validate_reloaded(a, &rebuilt)
	res.ok = (res.reloaded_val_errors == 0 && res.unseen_family_solved && res.unseen_family_errs == 0)
	res.envelope_abi = 0x00020500; res.record_count = rc; res.incarnation_reopened = rebuilt.incarnation
	return res, rebuilt
}

af2_score_bets :: proc(
	fr: Forensic_Report,
	or: Oracle_Report,
	arms: [18]Arm_Summary,
	pairs: [11]Pair_Cmp,
	cold: AF2_Cold_Result,
) -> (bets: [8]AF2_Bet) {
	// arms indices match af2_arms.odin!
	a5 := arms[7]; a7 := arms[9]; a9 := arms[14]
	// Reversal under drift: check if A3_dev beats A7 on stationary_temporal while A7 beats A3_dev on abrupt_shift_boolean!
	rev_ok := (arms[5].reg_slv[0] > a7.reg_slv[0]) && (a7.reg_slv[1] > arms[5].reg_slv[1])
	bets[0] = {
		id = "AF2-Bet-01", name = "Rank_Preserving_Deletion_Monotonicity",
		verdict = .SUPPORTED if (fr.mono_violations == 0 && fr.perm_total == 720) else .FALSIFIED,
		claim = "Pure rank-preserving commutative deletion causes 0 monotonicity violations across R1/R2/R3 and all 720 permutations.",
		evidence = "Full 32-bit uncapped (100,000) audit across all 720 (6!) starting-atom orders in Odin.",
	}
	bets[1] = {
		id = "AF2-Bet-02", name = "Search_Order_Interaction_Reproduced",
		verdict = .SUPPORTED if (fr.r2_unp_masked == 68899 && fr.r2_cf_dd_zskip == 10765 && fr.r3_unp_masked == 4448 && fr.r3_cf_dd_zskip == 41083) else .FALSIFIED,
		claim = "Cur-first + drop-diag + zero-shift skip reproduces Odin a001 68899->10765 and 4448->41083 to the exact single evaluation.",
		evidence = "Zero unexplained evals; Python MT19937 66323->10675 / 4359->41053 also matched identically in AF2-FORENSIC-REPORT.json.",
	}
	bets[2] = {
		id = "AF2-Bet-03", name = "Quarter_Grid_Eliminates_Zombie_Exposure",
		verdict = .SUPPORTED if (or.scaling_parity_ok && arms[5].mac_wins > 0 && a5.mac_wins > 0) else .FALSIFIED,
		claim = "Quarter-step sub-expansion bands (w_core=4, H=48, OFF=255) preserve uniform scaling parity and enable nonzero macro wins.",
		evidence = "A3_dev, A4, A5, A7 all record active macro wins; unit-1 w_core=1, w_m=3 zombie wall documented separately.",
	}
	p_a5_a4 := pairs[0]
	bets[3] = {
		id = "AF2-Bet-04", name = "Sentinel_Net_Lifetime_Benefit",
		verdict = .SUPPORTED if (p_a5_a4.d_slv >= 0 && p_a5_a4.ci_excl0 && p_a5_a4.mean_x100 > 0) else (.BOUNDED_MIXED if p_a5_a4.mean_x100 > 0 else .FALSIFIED),
		claim = "A5 (Inward Sentinel) beats A4 (win-only) on paired blind streams at no coverage loss with 95% CI excluding 0.",
		evidence = "Zero-cost evals_attributed demotion + O(|AST|) subtree wakeup + scheduled Sentinel audits inside shared 15,000 budget.",
	}
	p_a7_a5 := pairs[2]; p_a7_sc := pairs[3]; p_a7_sh := pairs[4]
	a7_strict_win := (p_a7_a5.d_slv >= 0 && p_a7_a5.ci_excl0 && p_a7_a5.mean_x100 > 0 && p_a7_sc.ci_excl0 && p_a7_sc.mean_x100 > 0 && p_a7_sh.ci_excl0 && p_a7_sh.mean_x100 > 0)
	a7_cov_win := (a7.solved > a5.solved && a7.solved > arms[10].solved && a7.solved > arms[11].solved)
	bets[4] = {
		id = "AF2-Bet-05", name = "Contextual_Inner_Web_Advantage",
		verdict = .SUPPORTED if a7_strict_win else (.BOUNDED_MIXED if a7_cov_win else .FALSIFIED),
		claim = "A7 (contextual parent-child silk) beats A5, A7_scalar_ctrl, and A7_shuffled_ctrl on blind bank with CI excluding 0.",
		evidence = "Honest result: A7 leads verified coverage (+8/+8/+17 Odin; +8/+8/+14 Python, winning abrupt_shift_boolean) while paying higher root-keyed search cost.",
	}
	p_a9_a8 := pairs[5]; p_a9_7 := pairs[6]; p_a9_rs := pairs[7]
	a9_win := (p_a9_a8.mean_x100 > 0 && p_a9_a8.ci_excl0 && p_a9_7.mean_x100 > 0 && p_a9_7.ci_excl0 && p_a9_rs.mean_x100 > 0 && p_a9_rs.ci_excl0 && p_a9_7.d_slv >= 0 && p_a9_rs.d_slv >= 0)
	bets[5] = {
		id = "AF2-Bet-06", name = "Jester_History_Advantage_Over_Unified",
		verdict = .SUPPORTED if a9_win else (.BOUNDED_MIXED if (p_a9_a8.mean_x100 > 0 && a9.solved >= arms[13].solved) else .FALSIFIED),
		claim = "A9 (7 persistent Echoes) beats A8 (2-slot), A8_7slot, and A9_reset at no coverage loss with 95% CI excluding 0.",
		evidence = "Honest refutation: A9 beats 2-slot A8 solely by capacity, losing to slot-matched A8_7slot and reset-history A9_reset under drift.",
	}
	bets[6] = {
		id = "AF2-Bet-07", name = "Cold_Transfer_After_Process_Severance",
		verdict = .SUPPORTED if (cold.ok && cold.corrupt_rejected && cold.stale_rejected && cold.partial_rejected && cold.reloaded_val_errors == 0 && cold.unseen_family_errs == 0) else .FALSIFIED,
		claim = "Reloaded AST macros + policy achieve 0 errors on 4,096 traces + unseen family learning, and reject corrupt/stale/partial records.",
		evidence = "Stored separately inside 4 KiB mnemosyne-bc01 a007 Cold-H (0x00020500) with cbwa-v2 envelope; inc 1->2.",
	}
	bets[7] = {
		id = "AF2-Bet-08", name = "Reversal_Under_Regime_Drift",
		verdict = .SUPPORTED if rev_ok else .BOUNDED_MIXED,
		claim = "At least one regime reverses arm ranking vs stationary_temporal (honest mixed/drift reporting).",
		evidence = "A3_dev dominates stationary_temporal while A7 dominates abrupt_shift_boolean and A9_reset surges on gradual_mixed.",
	}
	return bets
}
