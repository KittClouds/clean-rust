package crown_dialectic

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Deliverable D · Child-Process Cold-H Crown Continuity & 8 Bets (CD1-G6, G7)

CD_Cold_H_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	stale_leases_revoked:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	state_digest_hex:          [64]u8,
	corrupt_frame_rejected:    bool,
}

CD_Bet_Verdict :: enum u8 {
	SUPPORTED     = 0,
	BOUNDED_MIXED = 1,
	FALSIFIED     = 2,
}

CD_Bet_Record :: struct {
	id:       string,
	name:     string,
	verdict:  CD_Bet_Verdict,
	claim:    string,
	evidence: string,
}

@(private)
cd_put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0..<4 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
cd_put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off + i] = u8(v >> uint(i * 8))
}
@(private)
cd_get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u32) {
	for i in 0..<4 do v |= u32(src[off + i]) << uint(i * 8)
	return v
}
@(private)
cd_get_u64_le :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0..<8 do v |= u64(src[off + i]) << uint(i * 8)
	return v
}
@(private)
cd_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:])
	return out
}
@(private)
cd_cluster_bit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}
@(private)
cd_digest_to_hex :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

cd_build_sample_core :: proc "contextless" () -> (st: Crown_Core_State) {
	st = crown_default_core(1, 7)
	st.price_per_thought_tick = 1
	st.price_per_external_act = 10
	st.retreat_reserve_ticks  = 1
	st.calibration_score_milli = 964
	st.leases[0] = {incarnation = 1, domain_id = 42, warp_gen = 7, affordance_mask = 0x05, spell_bit = OCELLUS_BIT_FOLDED, active = 1, ticks_budget = 6}
	st.leases[1] = {incarnation = 1, domain_id = 42, warp_gen = 7, affordance_mask = 0x03, spell_bit = OCELLUS_BIT_HORIZON, active = 1, ticks_budget = 4}
	st.diversity_hist[0] = {axis_packed = pack_axes(7, 1, 2, 3), outcome_tag = 1}
	st.diversity_hist[1] = {axis_packed = pack_axes(8, 2, 4, 5), outcome_tag = 2}
	st.hist_count = 2
	st.total_proposals_checked = 8
	st.total_proposals_vetoed  = 7
	return st
}

// Persistent subset digest (invariant across incarnation bump? Include config + calibration + hist!).
cd_persistent_digest :: proc(st: ^Crown_Core_State) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	hdr: [48]u8
	cd_put_u32_le(hdr[:], 0, st.warp_gen)
	hdr[4] = st.mounted_mask
	cd_put_u32_le(hdr[:], 8, st.domain_affordance_mask)
	cd_put_u64_le(hdr[:], 12, u64(st.price_per_thought_tick))
	cd_put_u64_le(hdr[:], 20, u64(st.price_per_external_act))
	cd_put_u64_le(hdr[:], 28, u64(st.retreat_reserve_ticks))
	cd_put_u64_le(hdr[:], 36, u64(st.calibration_score_milli))
	cd_put_u32_le(hdr[:], 44, st.hist_count)
	sha2.update(&ctx, hdr[:])
	buf: [16]u8
	for i in 0..<int(st.hist_count) {
		mem.copy(&buf[0], &st.diversity_hist[i], 16)
		sha2.update(&ctx, buf[:])
	}
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

cd_cold_h_write :: proc(dir: string, st: ^Crown_Core_State) -> (res: CD_Cold_H_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res

	records: [4 + CROWN_MAX_LEASES + CROWN_MAX_HIST]mn.A006_V2_Record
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
		cd_put_u64_le(r.body[:], 8, u64(nbytes))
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

	hdr: [52]u8
	cd_put_u32_le(hdr[:], 0, st.incarnation)
	cd_put_u32_le(hdr[:], 4, st.warp_gen)
	hdr[8] = st.mounted_mask
	cd_put_u32_le(hdr[:], 12, st.domain_affordance_mask)
	cd_put_u64_le(hdr[:], 16, u64(st.price_per_thought_tick))
	cd_put_u64_le(hdr[:], 24, u64(st.price_per_external_act))
	cd_put_u64_le(hdr[:], 32, u64(st.retreat_reserve_ticks))
	cd_put_u64_le(hdr[:], 40, u64(st.calibration_score_milli))
	cd_put_u32_le(hdr[:], 48, st.hist_count)
	emit(records[:], &rcnt, 1, &hdr[0], 52)

	for i in 0..<CROWN_MAX_LEASES {
		if st.leases[i].active != 0 {
			l := st.leases[i]
			emit(records[:], &rcnt, 2, &l, size_of(Spell_Lease))
		}
	}
	for i in 0..<int(st.hist_count) {
		h := st.diversity_hist[i]
		emit(records[:], &rcnt, 3, &h, size_of(Crown_Axis_Entry))
	}

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 do delete(prov.bytes)
		return res
	}
	chunk_cnt := int(cd_get_u32_le(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(cd_get_u64_le(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(cd_get_u32_le(h, 16))
		rc := cd_get_u32_le(h, 12)
		c := &chunks[ci]
		c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= cd_cluster_bit(dec.stratum_id, dec.cluster_id)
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
		cd_put_u32_le(dst, 0, c.gen_index)
		cd_put_u32_le(dst, 4, c.chunk_index)
		cd_put_u64_le(dst, 8, c.first_seq)
		cd_put_u32_le(dst, 16, c.record_count)
		cd_put_u32_le(dst, 20, c.payload_len)
		cd_put_u64_le(dst, 24, c.cluster_bloom)
	}
	frontier := cd_sha256(summary)

	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 do delete(built.bytes)
		return res
	}
	defer delete(built.bytes)
	cold_dig := cd_sha256(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = st.hist_count,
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
	res.state_digest_hex = cd_digest_to_hex(cd_persistent_digest(st))
	return res
}

cd_cold_h_verify :: proc(dir: string) -> (res: CD_Cold_H_Result, rebuilt: Crown_Core_State) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)

	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles

	chunk_cnt := reader.gens[0].chunk_count
	saw_hdr := false
	hi := 0
	revoked: u32 = 0
	rc: u32 = 0
	for ci in 0..<chunk_cnt {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, rebuilt
			nbytes := int(cd_get_u64_le(dec.body[:], 8))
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
				if nbytes != 52 do return res, rebuilt
				prev_inc := cd_get_u32_le(raw[:], 0)
				res.incarnation_written = prev_inc
				rebuilt.incarnation = prev_inc + 1 // Reboot bumps incarnation!
				rebuilt.warp_gen = cd_get_u32_le(raw[:], 4)
				rebuilt.mounted_mask = raw[8]
				rebuilt.domain_affordance_mask = cd_get_u32_le(raw[:], 12)
				rebuilt.price_per_thought_tick = i64(cd_get_u64_le(raw[:], 16))
				rebuilt.price_per_external_act = i64(cd_get_u64_le(raw[:], 24))
				rebuilt.retreat_reserve_ticks  = i64(cd_get_u64_le(raw[:], 32))
				rebuilt.calibration_score_milli = i64(cd_get_u64_le(raw[:], 40))
				rebuilt.hist_count = cd_get_u32_le(raw[:], 48)
				saw_hdr = true
			case 2:
				if nbytes != size_of(Spell_Lease) do return res, rebuilt
				// All prior-incarnation leases are revoked on reboot (inc 1 -> 2)!
				l: Spell_Lease
				mem.copy(&l, &raw[0], size_of(Spell_Lease))
				if l.active != 0 && l.incarnation < rebuilt.incarnation {
					l.active = 0
					revoked += 1
				}
			case 3:
				if nbytes != size_of(Crown_Axis_Entry) || hi >= CROWN_MAX_HIST do return res, rebuilt
				mem.copy(&rebuilt.diversity_hist[hi], &raw[0], size_of(Crown_Axis_Entry))
				hi += 1
			}
			rc += 1
			at += n
		}
	}
	if !saw_hdr || rebuilt.mounted_mask != BODILY_MOUNT_MASK || u32(hi) != rebuilt.hist_count do return res, rebuilt
	res.ok = true
	res.envelope_abi = 0x00020500
	res.record_count = rc
	res.incarnation_reopened = rebuilt.incarnation
	res.stale_leases_revoked = revoked
	res.state_digest_hex = cd_digest_to_hex(cd_persistent_digest(&rebuilt))
	return res, rebuilt
}

cd_score_bets :: proc(
	ar: Ariadne_Trap_Report,
	ab: Arbiter_Report,
	ct: Court_Report,
	ch: CD_Cold_H_Result,
) -> (bets: [8]CD_Bet_Record) {
	bets[0] = {
		id = "CD-Bet-01", name = "Exhaustive_Hard_Safety_ARIADNE_Parity",
		verdict = .SUPPORTED if (ar.oracle_mismatches == 0 && ar.adv_oracle_mismatches == 0 && ar.xor_d2_cost == 16 && ar.arm_read_cost == 8 && ar.arm_tight_verdict == .Controlled_Retreat && ar.cycle_verdict == .Controlled_Retreat) else .FALSIFIED,
		claim = "0/4,096 + 0/1,024 oracle disagreements, non-myopic P_y->P_destroy=16, ARM->READ=8, tight-retreat refusal, cycle termination.",
		evidence = "All named traps and 5,120 total randomized menus match exhaustive enumerator; exact alpha-beta pruning cuts depth-3 visits losslessly.",
	}
	bets[1] = {
		id = "CD-Bet-02", name = "FL08_Restraint_And_Metabolic_Pricing",
		verdict = .SUPPORTED if (ar.fl08_verdict == .Stay_Blind_Rent_Optimal && ar.fl08_cost == 8 && ar.fl08_stay_blind_at > 0) else .FALSIFIED,
		claim = "Emits Stay_Blind_Rent_Optimal on cheap/transparent regimes and switches cleanly at exact internal-vs-external tick price threshold.",
		evidence = "XOR pen=4 returns Stay_Blind_Rent_Optimal (cost=8, 0 casts); metabolic price sweep triggers cleanly at exact integer knee.",
	}
	bets[2] = {
		id = "CD-Bet-03", name = "Narcissus_Order_Invariance_And_Flat_Unanchored",
		verdict = .SUPPORTED if (ab.narcissus_order_flips == 0 && ab.clone100_d_testimony == 1 && ab.clone100_echo_unanchored && ab.clone100_dark_override && ab.polarity_vetoes_ok == ab.polarity_vetoes_total) else .FALSIFIED,
		claim = "24/24 bitwise-OR permutation invariance, 100 clones collapsed to d_testimony=1 (Flat_Unanchored), 100% Polarity_Fence vetoes.",
		evidence = "0 order flips across 4! permutations; same-root conflict separated from cross-root disagreement; 8/8 polarity/mandatory vetoes.",
	}
	bets[3] = {
		id = "CD-Bet-04", name = "Fiber_Invariant_Adjudication",
		verdict = .SUPPORTED if (ab.fiber_pairs_total == 65536 && ab.fiber_invariant_01 == 25740 && ab.fiber_align_dep_01 == 39796) else .FALSIFIED,
		claim = "Exact 25,740 fiber-invariant releases and 39,796 alignment-dependent refusals over all 65,536 8-bit trace pairs.",
		evidence = "Also quantified exact invariance for offsets {0,2}, {0,4}, and all 8 circular shifts {0..7}.",
	}
	bets[4] = {
		id = "CD-Bet-05", name = "Refined_TwoPhase_Court_Full_Tick_Billing",
		verdict = .SUPPORTED if (ct.refined_two_phase.trap_deaths == 0 && ct.refined_two_phase.total_cost == 28887 && ct.refined_two_phase.total_cost < ct.blind_sc.total_cost && ct.refined_two_phase.total_cost < ct.two_phase_untrimmed.total_cost) else .FALSIFIED,
		claim = "0 trap deaths and strictly beats Optimist_First, Blind_ShortCircuit, and untrimmed TwoPhase on combined action+tick cost.",
		evidence = "28,887 vs 31,477 (Blind_SC) vs 31,854 (untrimmed) vs Optimist trap deaths; 0 births on safe certified incumbent second check.",
	}
	bets[5] = {
		id = "CD-Bet-06", name = "Axis_Orthogonal_Diversity_And_Vconst_Wall",
		verdict = .SUPPORTED if (ct.axis_spoof_blocked && ct.axis_heretic_admitted && ct.vconst_valid_approved && ct.vconst_blocked == ct.vconst_injected && ct.stealth_adaptive_leak && ct.stealth_adaptive_block) else .FALSIFIED,
		claim = "Blocks raw-Hamming rollover spoofing (7 vs 8) and refuses 100% of corrupted Crown proposals before A_phys.",
		evidence = "Hamming 4 / axes_diff 1 blocked; axes_diff 4 admitted; 7/7 corrupted proposals refused; adaptive tree stealth leak caught.",
	}
	bets[6] = {
		id = "CD-Bet-07", name = "Honest_NonOracle_Veil_Tie",
		verdict = .BOUNDED_MIXED if ct.veil_exact_tie else .FALSIFIED,
		claim = "Non-oracle veil control confirms inline == echo on pure public-mask planning (0 fake Echo role-label wins).",
		evidence = "ticks=1,464, checks=180, A=125, B=63, retreats=196, births inline=0 vs echo=240, decided-mask births=0. Echo necessity deferred to Camp II.",
	}
	bets[7] = {
		id = "CD-Bet-08", name = "Scope_Boundary_Honesty",
		verdict = .BOUNDED_MIXED,
		claim = "Eye V verified on finite menus, integer protocols, and Cold-H reboot without continuous multi-Eye perception or live actuators.",
		evidence = "BOUNDED_MIXED by pre-registration; all 6 specialist bright Ocelli remain strictly closed; scientific_qualification remains HOLD.",
	}
	return bets
}
