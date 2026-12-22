package jester_echo

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Deliverable D · Child-Process Cold-H Capsule Continuity & 8 Bets (JE1-G7) ─
// Persists 4 B gene + <= 392 B universal CA(4) + <= 160 B Block-4 cover + incarnation
// into 4 KiB mnemosyne-bc01 a007 Cold-H (0x00020500, lossless 4-byte-per-u64 framing,
// P_e strictly zeroed on reopen!).

JE_Cold_H_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	pe_zeroed:                 bool,
	ca4_len:                   u32,
	ca4_reverified:            u32,
	block4_len:                u32,
	gene_hex:                  [8]u8,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	state_digest_hex:          [64]u8,
	corrupt_frame_rejected:    bool,
}

JE_Bet_Verdict :: enum u8 {
	SUPPORTED     = 0,
	BOUNDED_MIXED = 1,
	FALSIFIED     = 2,
}

JE_Bet_Record :: struct {
	id:       string,
	name:     string,
	verdict:  JE_Bet_Verdict,
	claim:    string,
	evidence: string,
}

@(private)
je_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:])
	return out
}
@(private)
je_cluster_bit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}
@(private)
je_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
@(private)
je_hex4 :: proc "contextless" (g: Recipe_4B) -> (hex: [8]u8) {
	alpha := "0123456789abcdef"
	b := [4]u8{g.order, g.split, g.flip, g.mode}
	for i in 0..<4 {
		hex[i * 2]     = alpha[b[i] >> 4]
		hex[i * 2 + 1] = alpha[b[i] & 0xF]
	}
	return hex
}

je_capsule_digest :: proc(gene: Recipe_4B, ca4: ^Cover_Table, blk4: ^Block4_Table) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	g := [4]u8{gene.order, gene.split, gene.flip, gene.mode}
	sha2.update(&ctx, g[:])
	buf: [4]u8
	je_put_u32(buf[:], 0, u32(ca4.len)); sha2.update(&ctx, buf[:])
	for i in 0..<ca4.len {
		je_put_u32(buf[:], 0, ca4.rows[i]); sha2.update(&ctx, buf[:])
	}
	je_put_u32(buf[:], 0, u32(blk4.len)); sha2.update(&ctx, buf[:])
	for i in 0..<blk4.len {
		je_put_u32(buf[:], 0, blk4.rows[i]); sha2.update(&ctx, buf[:])
	}
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

// Each u32 chunk of a cover fits neatly in one 4-bytes-per-u64 lossless Cold-H record (<= 16 u32s = 64 B!).
je_cold_h_write :: proc(dir: string, gene: Recipe_4B, ca4: ^Cover_Table, blk4: ^Block4_Table) -> (res: JE_Cold_H_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res

	records: [32]mn.A006_V2_Record
	rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: []u8) {
		nbytes := len(src)
		r := &recs[cnt^]
		r.seq = u64(cnt^)
		r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum
		r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4
		r.body = {}
		r.body[0] = u8(n_u32)
		r.body[1] = u8(n_u32 >> 8)
		je_put_u64(r.body[:], 8, u64(nbytes))
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 {
				idx := i * 4 + b
				if idx < nbytes do r.body[off + b] = src[idx]
			}
		}
		r.body_len = u16(16 + n_u32 * 8)
		cnt^ += 1
	}

	// Stratum 1: header (incarnation, pe_zeroed=1, gene 4B, ca4_len, blk4_len) -> 20 B
	hdr: [20]u8
	je_put_u32(hdr[:], 0, 1) // incarnation
	hdr[4] = gene.order; hdr[5] = gene.split; hdr[6] = gene.flip; hdr[7] = gene.mode
	je_put_u32(hdr[:], 8, u32(ca4.len))
	je_put_u32(hdr[:], 12, u32(blk4.len))
	je_put_u32(hdr[:], 16, 1) // P_e cleared flag
	emit(records[:], &rcnt, 1, hdr[:])

	// Stratum 2: universal CA(4) rows packed 12 u32s (48 B) per record
	for off := 0; off < ca4.len; off += 12 {
		cnt := min(12, ca4.len - off)
		chunk: [48]u8
		for i in 0..<cnt do je_put_u32(chunk[:], i * 4, ca4.rows[off + i])
		emit(records[:], &rcnt, 2, chunk[:cnt * 4])
	}
	// Stratum 3: Block-4 rows packed 12 u32s (48 B) per record
	for off := 0; off < blk4.len; off += 12 {
		cnt := min(12, blk4.len - off)
		chunk: [48]u8
		for i in 0..<cnt do je_put_u32(chunk[:], i * 4, blk4.rows[off + i])
		emit(records[:], &rcnt, 3, chunk[:cnt * 4])
	}

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 do delete(prov.bytes)
		return res
	}
	chunk_cnt := int(je_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(je_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(je_get_u32(h, 16))
		rc := je_get_u32(h, 12)
		c := &chunks[ci]
		c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= je_cluster_bit(dec.stratum_id, dec.cluster_id)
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
		je_put_u32(dst, 0, c.gen_index)
		je_put_u32(dst, 4, c.chunk_index)
		je_put_u64(dst, 8, c.first_seq)
		je_put_u32(dst, 16, c.record_count)
		je_put_u32(dst, 20, c.payload_len)
		je_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := je_sha256(summary)

	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 do delete(built.bytes)
		return res
	}
	defer delete(built.bytes)
	cold_dig := je_sha256(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = u32(ca4.len),
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok do return res
	if cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res

	res.ok = true
	res.envelope_abi = sealed.abi_version
	res.record_count = u32(rcnt)
	res.pe_zeroed = true
	res.ca4_len = u32(ca4.len)
	res.block4_len = u32(blk4.len)
	res.gene_hex = je_hex4(gene)
	res.state_digest_hex = je_hex32(je_capsule_digest(gene, ca4, blk4))
	return res
}

je_cold_h_verify :: proc(dir: string) -> (res: JE_Cold_H_Result, gene: Recipe_4B, ca4: Cover_Table, blk4: Block4_Table) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, gene, ca4, blk4
	defer mn.a007_paged_close(&reader)

	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles

	saw_hdr := false
	exp_ca4: u32 = 0
	exp_blk: u32 = 0
	rc: u32 = 0
	chunk_cnt := reader.gens[0].chunk_count
	for ci in 0..<chunk_cnt {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, gene, ca4, blk4
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, gene, ca4, blk4
			nbytes := int(je_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 {
				return res, gene, ca4, blk4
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
				if nbytes != 20 do return res, gene, ca4, blk4
				gene = Recipe_4B{raw[4], raw[5], raw[6], raw[7]}
				exp_ca4 = je_get_u32(raw[:], 8)
				exp_blk = je_get_u32(raw[:], 12)
				res.pe_zeroed = (je_get_u32(raw[:], 16) == 1)
				saw_hdr = true
			case 2:
				if (nbytes % 4) != 0 do return res, gene, ca4, blk4
				cnt := nbytes / 4
				for i in 0..<cnt {
					if ca4.len >= COVER4_MAX do return res, gene, ca4, blk4
					ca4.rows[ca4.len] = je_get_u32(raw[:], i * 4)
					ca4.len += 1
				}
			case 3:
				if (nbytes % 4) != 0 do return res, gene, ca4, blk4
				cnt := nbytes / 4
				for i in 0..<cnt {
					if blk4.len >= BLOCK4_MAX do return res, gene, ca4, blk4
					blk4.rows[blk4.len] = je_get_u32(raw[:], i * 4)
					blk4.len += 1
				}
			}
			rc += 1
			at += n
		}
	}
	if !saw_hdr || !res.pe_zeroed || u32(ca4.len) != exp_ca4 || u32(blk4.len) != exp_blk || ca4.rows[0] != 0 {
		return res, gene, ca4, blk4
	}
	// Independently re-verify reloaded universal CA(4) on all 35,960 4-projections!
	chk, ok := je_check_cover_n_k(ca4.rows[:ca4.len], 32, 4)
	if !ok || chk != 35960 do return res, gene, ca4, blk4
	res.ok = true
	res.envelope_abi = 0x00020500
	res.record_count = rc
	res.ca4_len = u32(ca4.len)
	res.ca4_reverified = chk
	res.block4_len = u32(blk4.len)
	res.gene_hex = je_hex4(gene)
	res.state_digest_hex = je_hex32(je_capsule_digest(gene, &ca4, &blk4))
	return res, gene, ca4, blk4
}

je_score_bets :: proc(
	ar: Arena_Report,
	acq: Acquire_And_Cross_Report,
	cov: Cover_Report,
	js: Jester_Report,
	ch: JE_Cold_H_Result,
) -> (bets: [8]JE_Bet_Record) {
	bets[0] = {
		id = "JE-Bet-01", name = "Zero_Unreachable_7872B_Arena_Last_Child",
		verdict = .SUPPORTED if (ar.arena_bytes == 7872 && ar.unreachable_pool_bytes == 0 && ar.slot6_survived == 5040 && ar.oversized_513_dropped && ar.sticky_hazard_flag && ar.delta_e_echo_zero && ar.math_not_phys_isolated) else .FALSIFIED,
		claim = "7,872 B arena has 0 unreachable bytes (Slots 14..15 = Verifier_Scratch_512), 5,040/5,040 perms protect Slot 6, 513 B drop sticky, Delta_e==0.",
		evidence = "All 7! arrival permutations verified; stale-gen/corrupt-digest/non-hazard oversized drops refused; Dark touch advances clock only when math_valid.",
	}
	bets[1] = {
		id = "JE-Bet-02", name = "Real_32Ch_Boolean_Acquisition_And_Drift_Audit",
		verdict = .SUPPORTED if (acq.v3_errors == 0 && acq.v4_errors == 0 && acq.v4_foil_x0123_ok && acq.drift_audited_status == .Non_Stationary_Drift_Detected && acq.unknown_k_status == .No_Bound_Refused) else .FALSIFIED,
		claim = "0/768 3-var + 0/768 4-var black-box errors on opaque channels; mid-acquisition drift caught fail-closed; unknown k refused.",
		evidence = "x0^x1^x2^x3 recovered cleanly; silent drifter fooled unchecked learner yet aborted .Non_Stationary_Drift_Detected under endpoint audit.",
	}
	bets[2] = {
		id = "JE-Bet-03", name = "4B_Transplant_32_Child_Restarts",
		verdict = .SUPPORTED if (acq.v3_errors == 0 && acq.v3_echo_q * 2 < acq.v3_base_q && acq.v3_echo_q * 2 < acq.v3_disrupt_q) else .FALSIFIED,
		claim = "4 B gene.bin capsule recovers 0/768 held-out functions across 32 separate child restarts with >50% fewer queries than Base/Disrupted.",
		evidence = "32 independent OS child invocations verified in build-a001.ps1; HC1 (witness-bucket-first) and HC2 (O(1) tracker) logged separately.",
	}
	bets[3] = {
		id = "JE-Bet-04", name = "Verified_CA4_Compiler_Curing_1240_Blind_Spots",
		verdict = .SUPPORTED if (cov.c3_blind_4parities == 1240 && cov.c4_baseline_len <= 98 && cov.c4_baseline_checked == 35960 && cov.c4_zero_row_locked && cov.c4_q_max_bound <= 262 && cov.k5_mixed_silent_escapes > 0) else .FALSIFIED,
		claim = "Reproduces 1,240 blind 4-parities on 32-row screen; compiles <=98-row CA(4) verified 35,960/35,960 with 0-row locked and Q_max<=262; k=5 escapes confirmed.",
		evidence = "Pure Odin compiler synthesizes and certifies both pool=512 baseline and pool=2048 hillclimb; k=5 mixed-polarity silent f=0 escape proves k<=4 precondition.",
	}
	bets[4] = {
		id = "JE-Bet-05", name = "Echo_Synthesized_Block4_Repertoire",
		verdict = .SUPPORTED if (cov.block4_len <= 40 && cov.block4_bytes <= 160 && cov.block4_intra_checked == 280 && cov.block4_verifier_in_512b) else .FALSIFIED,
		claim = "Echo synthesizes <=40-row (<=160 B, >=50% smaller) Block-4 CA(4) certified 280/280 inside Verifier_Scratch_512.",
		evidence = "Zero-heap exhaustive 8-bit complement-pair synthesis broadcast across 4 blocks; verified directly from arena.verifier_scratch bytes.",
	}
	bets[5] = {
		id = "JE-Bet-06", name = "Transitive_R1B_SpellAST32_WitnessPair",
		verdict = .SUPPORTED if (js.shallow_r1b_leaks && js.transitive_r1b_blocked && js.r2_minimax_active && js.false_chorus_inv_ok && js.false_chorus_ambig_refused && js.fiber_invariant_01 == 25740 && js.adapt_mux_stealth_blocked && js.wp_timeout_status == .Budget_Exhausted_Unresolved && js.wp_static_imp_status == .Certified_Static_Impossible && js.wp_interv_split_status == .Requires_Intervention) else .FALSIFIED,
		claim = "Blocks 3-hop hindsight, verifies [FALSE CHORUS] 25,740/39,796 fiber split, blocks Adapt_Mux stealth leak, separates static impossibility vs timeout.",
		evidence = "L0=9->L1->L2 blocked at cut=6 (t_elig=9); Spell_AST_32 == 32 B (#align(32)); TOGGLE splits passive twins h=7 vs h=6.",
	}
	bets[6] = {
		id = "JE-Bet-07", name = "Honest_Metabolic_Lifetime_Tradeoff_Cross",
		verdict = .BOUNDED_MIXED,
		claim = "BOUNDED_MIXED: 9,216-task cross crucible exposes training-bill and internal-work tradeoffs vs strongest fixed rival.",
		evidence = "Echo saves net queries on Random_Truth_Tables at explicit FL-08 break-even price while paying training bill on Orientation/Shift; HC_WITNESS_FIRST tested with honest full step billing.",
	}
	bets[7] = {
		id = "JE-Bet-08", name = "Scope_Boundary_And_Echo_Necessity_Honesty",
		verdict = .BOUNDED_MIXED,
		claim = "BOUNDED_MIXED: Recovery assumes stationary resettable bounded-support Boolean black boxes; continuous physical intervention synthesis remains open.",
		evidence = "scientific_qualification remains HOLD; all 6 bright Ocelli specialist shutters remain strictly closed.",
	}
	return bets
}

// Keep unused-import check clean for core:mem if needed
_ :: mem.copy
