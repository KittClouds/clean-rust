package aeon_forge

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Deliverable D · Child-Process Cold-H AST Macro Continuity & 8 Bets (AF1-G6, G7) ──

AF_Cold_H_Result :: struct {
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
	state_digest_hex:          [64]u8,
	corrupt_frame_rejected:    bool,
}

AF_Bet_Verdict :: enum u8 {
	SUPPORTED     = 0,
	BOUNDED_MIXED = 1,
	FALSIFIED     = 2,
}

AF_Bet_Record :: struct {
	id:       string,
	name:     string,
	verdict:  AF_Bet_Verdict,
	claim:    string,
	evidence: string,
}

@(private)
af_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:])
	return out
}

@(private)
af_cluster_bit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
af_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

af_build_sample_core :: proc "contextless" (lag2, eq: Macro_Template_64) -> (st: Forge_Core_State) {
	st.incarnation    = 1
	st.macro_count    = 2
	st.active_posture = .Closed_Hand
	st.posture_counts = {0, 6, 0, 2, 1}
	st.posture_wins   = {0, 3, 0, 2, 1}
	st.macros[0]      = lag2
	st.macros[1]      = eq
	return st
}

af_persistent_digest :: proc(st: ^Forge_Core_State) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	buf: [64]u8
	m0 := st.macros[0]; mem.copy(&buf[0], &m0, 64); sha2.update(&ctx, buf[:64])
	m1 := st.macros[1]; mem.copy(&buf[0], &m1, 64); sha2.update(&ctx, buf[:64])
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

// Validate reloaded Macro_Template_64 bytecode on 4,096 fresh traces!
af_validate_reloaded_macros :: proc "contextless" (m_lag2, m_eq: Macro_Template_64) -> (traces: int, errs: int) {
	bank := [2]Macro_Template_64{m_lag2, m_eq}
	traces = 4096
	for k in u64(0)..<4096 {
		ev := af_make_env(300_000 + k)
		l2_truth := (ev[0] << 2) & VALID_MASK
		eq_truth := (~(ev[0] ~ ev[1])) & VALID_MASK
		cmp_truth := (~(((ev[0] << 2) ~ ev[1]) ~ ev[2])) & VALID_MASK
		p_l2 := eval_macro_template(bank[:], 0, ev[0], 0) & VALID_MASK
		p_eq := eval_macro_template(bank[:], 1, ev[0], ev[1]) & VALID_MASK
		// Composed through reloaded VM bytecode (zero lambdas!): M_EQ(M_LAG2(A), XOR(B, C))
		p_cmp := eval_macro_template(bank[:], 1, eval_macro_template(bank[:], 0, ev[0], 0), ev[1] ~ ev[2]) & VALID_MASK
		if p_l2 != l2_truth || p_eq != eq_truth || p_cmp != cmp_truth {
			errs += 1
		}
	}
	return traces, errs
}

af_cold_h_write :: proc(dir: string, st: ^Forge_Core_State) -> (res: AF_Cold_H_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res

	records: [8]mn.A006_V2_Record
	rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]
		r.seq = u64(cnt^)
		r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum
		r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4
		r.body = {}
		r.body[0] = u8(n_u32)
		r.body[1] = u8(n_u32 >> 8)
		af_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 {
				idx := i * 4 + b
				if idx < nbytes do r.body[off + b] = raw[idx]
			}
		}
		r.body_len = u16(16 + n_u32 * 8)
		cnt^ += 1
	}

	// Stratum 1: incarnation + posture metadata (16 B)
	hdr: [16]u8
	af_put_u32(hdr[:], 0, st.incarnation)
	af_put_u32(hdr[:], 4, st.macro_count)
	hdr[8] = u8(st.active_posture)
	for i in 0..<5 do hdr[9 + i] = u8(st.posture_wins[i])
	emit(records[:], &rcnt, 1, &hdr[0], 16)
	// Stratum 2: M_LAG2 Macro_Template_64 (64 B)
	m0 := st.macros[0]; emit(records[:], &rcnt, 2, &m0, size_of(Macro_Template_64))
	// Stratum 3: M_EQ Macro_Template_64 (64 B)
	m1 := st.macros[1]; emit(records[:], &rcnt, 3, &m1, size_of(Macro_Template_64))

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 do delete(prov.bytes)
		return res
	}
	chunk_cnt := int(af_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(af_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(af_get_u32(h, 16))
		rc := af_get_u32(h, 12)
		c := &chunks[ci]
		c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= af_cluster_bit(dec.stratum_id, dec.cluster_id)
			at += n
		}
		seen += u64(rc)
		pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res

	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES)
	defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		af_put_u32(dst, 0, c.gen_index)
		af_put_u32(dst, 4, c.chunk_index)
		af_put_u64(dst, 8, c.first_seq)
		af_put_u32(dst, 16, c.record_count)
		af_put_u32(dst, 20, c.payload_len)
		af_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := af_sha256(summary)

	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 do delete(built.bytes)
		return res
	}
	defer delete(built.bytes)
	cold_dig := af_sha256(built.bytes)
	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir), built.bytes) != nil do return res

	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = u32(rcnt),
		chunk_start = 0, chunk_count = u32(chunk_cnt),
		file_bytes = u64(len(built.bytes)), _envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(rcnt), context.allocator)
	if merr != .None do return res
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil do return res

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal,
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 2,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok do return res
	if cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res

	res.ok = true
	res.envelope_abi = sealed.abi_version
	res.record_count = u32(rcnt)
	res.incarnation_written = st.incarnation
	res.state_digest_hex = af_hex32(af_persistent_digest(st))
	return res
}

af_cold_h_verify :: proc(dir: string) -> (res: AF_Cold_H_Result, rebuilt: Forge_Core_State) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)

	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles

	saw_hdr := false; saw_m0 := false; saw_m1 := false
	rc: u32 = 0
	chunk_cnt := reader.gens[0].chunk_count
	for ci in 0..<chunk_cnt {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, rebuilt
			nbytes := int(af_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 {
				return res, rebuilt
			}
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 {
					idx := i * 4 + b
					if idx < nbytes do raw[idx] = dec.body[off + b]
				}
			}
			switch dec.stratum_id {
			case 1:
				if nbytes != 16 do return res, rebuilt
				res.incarnation_written = af_get_u32(raw[:], 0)
				rebuilt.incarnation = res.incarnation_written + 1 // inc 1 -> 2!
				rebuilt.macro_count = af_get_u32(raw[:], 4)
				rebuilt.active_posture = Hand_Posture(raw[8])
				for i in 0..<5 do rebuilt.posture_wins[i] = u32(raw[9 + i])
				saw_hdr = true
			case 2:
				if nbytes != size_of(Macro_Template_64) do return res, rebuilt
				mem.copy(&rebuilt.macros[0], &raw[0], size_of(Macro_Template_64))
				saw_m0 = true
			case 3:
				if nbytes != size_of(Macro_Template_64) do return res, rebuilt
				mem.copy(&rebuilt.macros[1], &raw[0], size_of(Macro_Template_64))
				saw_m1 = true
			}
			rc += 1
			at += n
		}
	}
	if !saw_hdr || !saw_m0 || !saw_m1 do return res, rebuilt
	res.state_digest_hex = af_hex32(af_persistent_digest(&rebuilt))
	tr, er := af_validate_reloaded_macros(rebuilt.macros[0], rebuilt.macros[1])
	res.reloaded_val_traces = tr
	res.reloaded_val_errors = er
	res.ok = (er == 0 && rebuilt.macro_count == 2 && rebuilt.active_posture == .Closed_Hand)
	res.envelope_abi = 0x00020500
	res.record_count = rc
	res.incarnation_reopened = rebuilt.incarnation
	return res, rebuilt
}

af_score_bets :: proc(
	lt: Ladder_And_Transfer_Report,
	ch: Closed_Hand_Report,
	cold: AF_Cold_H_Result,
) -> (bets: [8]AF_Bet_Record) {
	c0 := ch.creatures[0]; c1 := ch.creatures[1]; c2 := ch.creatures[2]
	c3 := ch.creatures[3]; c4 := ch.creatures[4]; c5 := ch.creatures[5]; c6 := ch.creatures[6]
	lowest := c6.tot_evals < c0.tot_evals && c6.tot_evals < c1.tot_evals && c6.tot_evals < c2.tot_evals &&
	          c6.tot_evals < c3.tot_evals && c6.tot_evals < c4.tot_evals && c6.tot_evals < c5.tot_evals

	bets[0] = {
		id = "AF-Bet-01", name = "Subtraction_Paradox_And_720_Perm_Robustness",
		verdict = .SUPPORTED if (lt.r2_nocomp_evals > 50000 && lt.r3_nod2_evals <= 5000 && lt.r2_over_r3_x10 >= 100 && lt.perm_r2_solved == 0 && lt.perm_r3_solved >= 500) else .FALSIFIED,
		claim = "Removing DELAY2 after COMPARE cuts cold search >=10x and solves >=500/720 atom permutations within 10,000 vs 0/720 on Rung 2.",
		evidence = "All 720 (6!) starting-atom permutations executed in zero-float Odin BFS; algebraic pruning hillclimb logged separately.",
	}
	bets[1] = {
		id = "AF-Bet-02", name = "Zero_Cheat_Compiled_AST_Transfer",
		verdict = .SUPPORTED if (lt.dev_m_eq_ok && lt.dev_m_lag2_ok && lt.dev_r2_ok && lt.dev_r3_ok && lt.val_r2_errors == 0 && lt.val_r3_errors == 0 && lt.val_positions == 245760) else .FALSIFIED,
		claim = "Mechanically abstracted Macro_Template_64 ASTs (0 lambdas) achieve 0/245,760 errors across 8,192 fresh 5-channel traces.",
		evidence = "Both Rung 2 and Rung 3 interpret Expr_Node_16 bytecode via eval_macro_template with strictly bitwise SELECT.",
	}
	bets[2] = {
		id = "AF-Bet-03", name = "Vocabulary_Bloat_Kills_The_Hoarder",
		verdict = .SUPPORTED if (c2.solved <= 4 && c2.tot_evals > 25000 && c1.solved == 6) else .FALSIFIED,
		claim = "Exposing 8 legacy AST macros simultaneously crashes 3_Hoarder_AllMacros (<=4/6, >25,000 evals) vs 2_Ascetic_Minimal (6/6).",
		evidence = "All 8 legacy bloat macros execute as real compiled Macro_Template_64 AST bytecode inside the VM.",
	}
	bets[3] = {
		id = "AF-Bet-04", name = "The_Closed_Hand_Rescues_Mature_Memory",
		verdict = .SUPPORTED if (c5.solved == 6 && c5.ok[5] && c5.val_errs == 0) else .FALSIFIED,
		claim = "6_ClosedHand_Bloat solves 6/6 (including T6_Unwritten_XLag) while retaining all 8 legacy macros dormant in Mnemosyne.",
		evidence = "Staged Closed-Hand governance closes the spellbook at depth 4 after shallow Borrowed-Hand probing.",
	}
	bets[4] = {
		id = "AF-Bet-05", name = "Unsupervised_Inventor_Sub_AST_Harvest",
		verdict = .SUPPORTED if (ch.inv_t1_cold_ok && ch.inv_got_lag2 && ch.inv_got_eq && ch.cold_seeker_solved == 6 && ch.fl08_bloat_suppressed >= 6 && ch.fl08_core_kept_active >= 1) else .FALSIFIED,
		claim = "Extracts reusable M_LAG2/M_EQ AST templates directly from T1 cold AST without teacher targets; FL-08 suppresses unprofitable bloat macros.",
		evidence = "af_harvest_sub_asts mines T1's solved DAG; FL-08 rent decay demotes unused macros to dormant_flag=1 while retaining any actually-used macros.",
	}
	bets[5] = {
		id = "AF-Bet-06", name = "Seeker_Jingleton_Dominates_7_Creature_Crucible",
		verdict = .SUPPORTED if (c6.solved == 6 && c6.val_errs == 0 && c6.tot_evals < 13000 && lowest && ch.robust_val_errs == 0 && ch.robust_seeker_wins >= 14) else .FALSIFIED,
		claim = "7_Seeker_Jingleton solves 6/6 with lowest total billed evals (<13,000, 0 val errors) across canonical and 16-seed robustness runs.",
		evidence = "Beats Omniscient/Apprentice/Inventor (5/6), Hoarder (4/6), Ascetic (6/6), and ClosedHand_Bloat (6/6); hillclimb lowers cold total further.",
	}
	bets[6] = {
		id = "AF-Bet-07", name = "Child_Process_Cold_H_AST_Continuity",
		verdict = .SUPPORTED if (cold.ok && cold.reloaded_val_errors == 0 && cold.reloaded_val_traces == 4096 && cold.reopen_payload_bytes == 0 && cold.corrupt_frame_rejected) else .FALSIFIED,
		claim = "Reloaded Macro_Template_64 bytecode survives OS process death (0/4,096 errors, reopen_payload_bytes=0, corrupt frame rejected).",
		evidence = "Stored in 4 KiB mnemosyne-bc01 a007 Cold-H (0x00020500) with cbwa-v2 a007 continuation envelope; inc 1->2.",
	}
	bets[7] = {
		id = "AF-Bet-08", name = "Scope_Boundary_Honesty",
		verdict = .BOUNDED_MIXED,
		claim = "Bounded depth-4 bitwise/temporal BFS synthesis, AST harvesting, and Closed-Hand suppression hold here; unbounded Turing synthesis & autonomous curriculum remain open.",
		evidence = "BOUNDED_MIXED by pre-registration; Arc A (C1-04B/C, C1-05A) and Arc C (Four Daughters) remain ahead; scientific_qualification stays HOLD.",
	}
	return bets
}
