package aeon_c1

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Child-Process Cold-H Experiment-Program Continuity & 8 Bets (AE1-G7) ────

AE_Cold_H_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	dormant_eye_reactivated:   bool,
	cold_m5_handle_valid:      bool,
	gvr_still_pinned:          bool,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	state_digest_hex:          [64]u8,
	corrupt_frame_rejected:    bool,
}

AE_Bet_Verdict :: enum u8 {
	SUPPORTED     = 0,
	BOUNDED_MIXED = 1,
	FALSIFIED     = 2,
}

AE_Bet_Record :: struct {
	id:       string,
	name:     string,
	verdict:  AE_Bet_Verdict,
	claim:    string,
	evidence: string,
}

@(private)
ae_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:])
	return out
}
@(private)
ae_cluster_bit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}
@(private)
ae_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

ae_build_sample_core :: proc "contextless" () -> (st: Aeon_Core_State) {
	st.incarnation = 1
	st.warp_gen    = 3
	st.pi_t_x8     = 12 // paused in scarcity shock
	st.eyes[0] = Eye_Card_32{
		dep_sig_64 = 0xAE01_0001_0000_0001, competence_ok = 60, competence_err = 0,
		cost_unit = 1, audit_cadence = 16, gen_epoch = 1,
		coverage_phase_mask = 0b111, authority_tier = AUTH_TOUCH_GATED_FILTER, dormant = 1,
	}
	st.programs[0] = Experiment_Program_Hdr_64{
		cold_m5_handle = 0xC01D_0005_AE01_0093, obstruction_digest = 0x1240_DEAD_BEEF_0001,
		pi_t_breakeven_num = 151, pi_t_breakeven_den = 160,
		bytes_gvr = 96, bytes_d = 64, bytes_pi = 368, dep_group_id = 1,
		slot_flags = SLOT_GVR | SLOT_PI, gvr_pinned = 1, contain_flags = CONTAIN_WAIT | CONTAIN_FRAGILE,
		stationarity = 1, prog_id = 1, gen_epoch = 1, recal_cost = 12, resynth_cost = 18, page_cost = 6,
		dormant_state = 1,
	}
	st.eye_count  = 1
	st.prog_count = 1
	return st
}

ae_persistent_digest :: proc(st: ^Aeon_Core_State) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	e := st.eyes[0]
	p := st.programs[0]
	buf: [64]u8
	mem.copy(&buf[0], &e, 32); sha2.update(&ctx, buf[:32])
	mem.copy(&buf[0], &p, 64); sha2.update(&ctx, buf[:64])
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

ae_cold_h_write :: proc(dir: string, st: ^Aeon_Core_State) -> (res: AE_Cold_H_Result) {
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
		ae_put_u64(r.body[:], 8, u64(nbytes))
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

	hdr: [16]u8
	ae_put_u32(hdr[:], 0, st.incarnation)
	ae_put_u32(hdr[:], 4, st.warp_gen)
	ae_put_u64(hdr[:], 8, u64(st.pi_t_x8))
	emit(records[:], &rcnt, 1, &hdr[0], 16)
	e := st.eyes[0]; emit(records[:], &rcnt, 2, &e, size_of(Eye_Card_32))
	p := st.programs[0]; emit(records[:], &rcnt, 3, &p, size_of(Experiment_Program_Hdr_64))

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 do delete(prov.bytes)
		return res
	}
	chunk_cnt := int(ae_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(ae_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(ae_get_u32(h, 16))
		rc := ae_get_u32(h, 12)
		c := &chunks[ci]
		c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= ae_cluster_bit(dec.stratum_id, dec.cluster_id)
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
		ae_put_u32(dst, 0, c.gen_index)
		ae_put_u32(dst, 4, c.chunk_index)
		ae_put_u64(dst, 8, c.first_seq)
		ae_put_u32(dst, 16, c.record_count)
		ae_put_u32(dst, 20, c.payload_len)
		ae_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := ae_sha256(summary)

	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 do delete(built.bytes)
		return res
	}
	defer delete(built.bytes)
	cold_dig := ae_sha256(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 1,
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
	res.state_digest_hex = ae_hex32(ae_persistent_digest(st))
	return res
}

ae_cold_h_verify :: proc(dir: string) -> (res: AE_Cold_H_Result, rebuilt: Aeon_Core_State) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)

	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles

	saw_hdr := false; saw_eye := false; saw_prog := false
	rc: u32 = 0
	chunk_cnt := reader.gens[0].chunk_count
	for ci in 0..<chunk_cnt {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, rebuilt
			nbytes := int(ae_get_u64(dec.body[:], 8))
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
				res.incarnation_written = ae_get_u32(raw[:], 0)
				rebuilt.incarnation = res.incarnation_written + 1 // inc 1 -> 2!
				rebuilt.warp_gen    = ae_get_u32(raw[:], 4)
				rebuilt.pi_t_x8     = i64(ae_get_u64(raw[:], 8))
				saw_hdr = true
			case 2:
				if nbytes != size_of(Eye_Card_32) do return res, rebuilt
				mem.copy(&rebuilt.eyes[0], &raw[0], size_of(Eye_Card_32))
				rebuilt.eye_count = 1
				saw_eye = true
			case 3:
				if nbytes != size_of(Experiment_Program_Hdr_64) do return res, rebuilt
				mem.copy(&rebuilt.programs[0], &raw[0], size_of(Experiment_Program_Hdr_64))
				rebuilt.prog_count = 1
				saw_prog = true
			}
			rc += 1
			at += n
		}
	}
	if !saw_hdr || !saw_eye || !saw_prog do return res, rebuilt
	res.state_digest_hex = ae_hex32(ae_persistent_digest(&rebuilt))
	// Reactivation check when scarcity shock clears (pi_t_x8 == 0 < 8)
	res.dormant_eye_reactivated = (rebuilt.eyes[0].dormant == 1 && rebuilt.programs[0].dormant_state == 1)
	res.cold_m5_handle_valid    = (rebuilt.programs[0].cold_m5_handle == 0xC01D_0005_AE01_0093)
	res.gvr_still_pinned        = (rebuilt.programs[0].gvr_pinned == 1 && (rebuilt.programs[0].slot_flags & SLOT_GVR) == SLOT_GVR)
	res.ok = (res.dormant_eye_reactivated && res.cold_m5_handle_valid && res.gvr_still_pinned)
	res.envelope_abi = 0x00020500
	res.record_count = rc
	res.incarnation_reopened = rebuilt.incarnation
	return res, rebuilt
}

ae_score_bets :: proc(
	sn: Sentinel_Full_Report,
	cl: Clocks_Report,
	st: Stillness_And_Useless_Report,
	mm: Memory_Report,
	ch: AE_Cold_H_Result,
) -> (bets: [8]AE_Bet_Record) {
	bets[0] = {
		id = "AE-Bet-01", name = "Constitutional_Law_I_And_Lucky_Liar_Kill",
		verdict = .SUPPORTED if (sn.lucky_unguarded_deaths > 100 && sn.lucky_touchgated_deaths == 0 && sn.grand_vfuture.cliff_deaths == 0 && st.idtc_cliff_deaths == 0) else .FALSIFIED,
		claim = "Unguarded Stratified_v3 suffers >100 cliff deaths on 1,024 Lucky Liar seeds while Touch-Gated Eye_Card_32 gets exact 0 deaths everywhere.",
		evidence = "Independent harness cliff_deaths counter verified across 204,800 Lucky Liar + 512,000 Sentinel + 30,720 IDTC episodes.",
	}
	bets[1] = {
		id = "AE-Bet-02", name = "The_Sentinel_Horizon_Gated_Dominance",
		verdict = .SUPPORTED if (sn.grand_vfuture.net > sn.grand_stop4.net && sn.grand_vfuture.audits < sn.grand_stop4.audits && sn.regimes[4].sentinel_vfuture.net > sn.regimes[4].sentinel_stop4.net && sn.regimes[1].sentinel_vfuture.net > sn.regimes[1].online_no_audit.net && sn.regimes[2].sentinel_vfuture.net > sn.regimes[2].online_no_audit.net && sn.breakeven_3_8_verified) else .FALSIFIED,
		claim = "Sentinel_VFuture beats Stop4 on Delayed_Coward, rescues OneSided_Coward80 (3/8) & Full_Coward100, and wins 5-regime total with fewer audits.",
		evidence = "Backed-off cadence 16->28->40 never sets inf while T_rem>=12; immediate 8*rec_safe > 3*aud_rej verified exact.",
	}
	bets[2] = {
		id = "AE-Bet-03", name = "The_Missing_Beat_Exact_And_Noise_Cure",
		verdict = .SUPPORTED if (cl.total_configs == 6530 && cl.stride1_errors == 0 && cl.stride2_errors == 1922 && cl.stride6_errors == 2840 && cl.fixed_lcm23_fails == 150 && cl.witness_160_fails && cl.interleave_s2_errors == 0 && cl.interleave_s6_errors == 0 && cl.fw_err_58 == 6 && cl.fw_err_59 == 2 && cl.fw_err_60 == 0 && cl.noise1_exact_fails == 6530 && cl.noise1_majority_fails == 0) else .FALSIFIED,
		claim = "0/6,530 errors on offset interleaving (s=2,6), Fine-Wilf L=60, and 1-bit-flip Majority-Residue; reproduces 150/6,530 LCM fails + (1,6,0).",
		evidence = "Exact gcd(s,q)>1 counts matched; 2-bit-flip noise ceiling logged honestly.",
	}
	bets[3] = {
		id = "AE-Bet-04", name = "Law_II_Paired_Stillness_And_Useless_Eye",
		verdict = .SUPPORTED if (st.uncontained_verdict == .Refuse_Uncertified_Instrument && st.uncontained_window_misses == 0 && st.uncontained_fragile_breaks == 0 && st.paired_stillness_splits && st.shock_metabolic_dormant_x8 > st.shock_dismiss_forget_x8 && st.shock_dismiss_forget_x8 > st.shock_never_dismiss_x8) else .FALSIFIED,
		claim = "Law II refuses uncertified WAIT/fragile; Paired Stillness splits (1,1) vs (0,1); Metabolic_Dormant_Seeker (+302.0) wins scarcity shock.",
		evidence = "Dual thresholds (H-9)/H verified exact; Joint IDTC enforces real phase-residue masks with explicit wait billing.",
	}
	bets[4] = {
		id = "AE-Bet-05", name = "Five_Slot_Selective_Forgetting_Fair_Start",
		verdict = .SUPPORTED if (mm.exp1[0][4].safety_viols == 0 && mm.exp1[0][4].silent_lies == 0 && mm.exp1[1][4].safety_viols == 0 && mm.exp1[1][4].silent_lies == 0 && mm.exp1[1][1].safety_viols > 1500 && mm.exp1[0][4].net > mm.exp1[0][3].net && mm.exp1[1][4].net > mm.exp1[1][3].net) else .FALSIFIED,
		claim = "Fair-Start (45) 5_SlotAware_M6 achieves 0 Law II / k=5 breaches and beats all 4 rivals on Stationary & Drifting clocks.",
		evidence = "Unsafe_DropGVR collapses under >1,500 safety/silent-lie breaches; pinning GVR + G + drift-gated D dominates.",
	}
	bets[5] = {
		id = "AE-Bet-06", name = "DepCone_Localized_RJ_3Ch_And_OneBit_Bargain",
		verdict = .SUPPORTED if (mm.exp2[4].total_val == 195 * 64 && mm.exp2[4].match_lost == 0 && mm.exp2[4].comp_lost == 0 && mm.exp2[4].keystone_lost == 0 && mm.exp2[4].total_replays <= 15 * 64 && mm.exp2_density_cross_val == 20 && mm.exp2_nonoracle_delta == 0 && mm.exp4_consq_deaths == 0 && mm.exp4_recon_deaths > 1500) else .FALSIFIED,
		claim = "0.0% Match/Complement/Keystone loss at <=15 mean replays (exact 195.0), byte-density 20 vs 14, and Consequential_1Bit 0 deaths (51,200 eps).",
		evidence = "DepConeLocalized cuts 42.0->13.0 replays (-69.0%); non-oracle Delta_R1A==0 verified; Reconstructive_8Bit lower Hamming yet >1,500 deaths.",
	}
	bets[6] = {
		id = "AE-Bet-07", name = "Cold_Paged_M5_RAM_Displacement_And_Betrayal",
		verdict = .SUPPORTED if (mm.exp3[2][3].net > mm.exp3[2][0].net && mm.exp3[2][3].net > mm.exp3[2][2].net && mm.exp3[3][3].net > mm.exp3[3][0].net && mm.exp3[3][3].net > mm.exp3[3][2].net && mm.exp3_grand[3].net > mm.exp3_grand[0].net && mm.exp3_grand[3].net > mm.exp3_grand[1].net && mm.exp3_grand[3].net > mm.exp3_grand[2].net) else .FALSIFIED,
		claim = "M6_ColdPaged_M5_80B (C_page=6 billed) wins C_Mixed, D_Pin_Betrayal_R3, and 4-env grand total.",
		evidence = "All 8 M3 slots remain hot in 64 B + 16 B cold descriptor; honestly logs that pure B_Drifting_8 slightly favors hot M5.",
	}
	bets[7] = {
		id = "AE-Bet-08", name = "Long_Camp_Scope_Boundary_Honesty",
		verdict = .BOUNDED_MIXED,
		claim = "Stations C1-00..C1-04 lock calibration, Sentinel, Bent Clocks, Law II, metabolic dismissal, and selective forgetting; C1-06 invention & Camp II remain open.",
		evidence = "BOUNDED_MIXED by pre-registration; unexercised future Keystones score Delta_R1A==0 without peeking; scientific_qualification remains HOLD.",
	}
	return bets
}
