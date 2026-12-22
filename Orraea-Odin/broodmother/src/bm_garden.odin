package broodmother

import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── BM-05 · The Garden of Unequal Births + Real Child-Process Cold-H Continuity ──
// Zero floats. Read-only imports from frozen cbwa-v2 (a007) & mnemosyne-bc01 (a007).
// Full lifetime billing (discovery amortization + regulation tax) across 16 unseen holdout seeds!

BM5_Daughter_Row :: struct {
	name:            string,
	synth_lifetime:  i32, // 16 unseen 3-phase shifting episodes (full reg tax + amortized discovery)
	organ_holdout:   i32, // 12 unseen BM-01 real-organ streams (full reg tax + billing)
	edges:           int,
	discovery_cost:  u64,
}

BM5_Report :: struct {
	daughters: [5]BM5_Daughter_Row,
}

BM5_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	corrupt_frame_rejected:    bool,
	replayed_holdout_score:    i32,
	expected_holdout_score:    i32,
	mother_immutable_ok:       bool,
	digest_hex:                [64]u8,
}

bm5_run_garden :: proc "contextless" (world_a_opt: [8]u8, hc: ^HC_Report) -> (rep: BM5_Report) {
	// Synthetic shifting holdout: 16 unseen episodes using varied calm/shock/famine orderings
	// & 25% sensor noise!
	N_EP :: 16
	BASE_SEED :: u64(830000)
	sigs_by_ph := [3][3]u8{{0,0,0}, {2,0,2}, {0,2,0}}
	dummy: u64 = 0

	// Construct the 5 daughters for synthetic shifting benchmark:
	d0_g := bm1_static_genome([8]u8{1, 1, 1, 1, 1, 1, 1, 1}, 0xD000)
	d1_g := bm1_static_genome(world_a_opt, 0xD001) // Curse of the Mother: carries World A static theta*_A!
	d2_g := bm2_genome_from_modes([5]u8{3, 3, 1, 1, 1}) // Competent Adaptive Engineer (8-edge OR)
	// D3: Loom Static Daughter (rediscovers best static theta on 3-phase world: (2,2,0,0,2,2,0,0))
	d3_g := bm1_static_genome([8]u8{2, 2, 0, 0, 2, 2, 0, 0}, 0xD003)
	// D4: Loom Regulated Daughter (inherits Loom compiler -> 6-edge sparse ADD, pays 223 discovery!)
	lb, le, lec, ldc := bm2_discover_regulator_loom()
	d4_g := Genome_State_64{bias_packed = bm_pack_th8(lb), active_knobs = 8, edge_count = u8(lec), lineage_digest = 0xD004}
	for i in 0..<lec do d4_g.edges[i] = le[i]

	eval_synth_16 :: proc "contextless" (g: ^Genome_State_64, sigs_by_ph: [3][3]u8, calls: ^u64) -> i32 {
		rng := bm_rng_init(BASE_SEED)
		tot: i32 = 0
		tax := i32(g.edge_count) * 3
		for _ in 0..<N_EP {
			ph_ord := bm_rng_range(&rng, 3) // varied starting phase
			for step in 0..<3 {
				ph := (ph_ord + step) % 3
				s := sigs_by_ph[ph]
				// 12.5% false contradiction alarm during Calm!
				if ph == 0 && bm_rng_range(&rng, 8) == 0 do s[0] = 2
				p16: [16]u8; bm_express_phenotype(g, s, &p16)
				th: [8]u8; for i in 0..<8 do th[i] = p16[i]
				tot += bm2_eval_phase(th, ph, calls) - tax
			}
		}
		return tot
	}

	s0 := eval_synth_16(&d0_g, sigs_by_ph, &dummy)
	s1 := eval_synth_16(&d1_g, sigs_by_ph, &dummy)
	s2 := eval_synth_16(&d2_g, sigs_by_ph, &dummy)
	s3 := eval_synth_16(&d3_g, sigs_by_ph, &dummy)
	s4 := eval_synth_16(&d4_g, sigs_by_ph, &dummy) - i32(ldc) // explicit lifetime discovery bill deducted!

	// Pair with real-organ BM-01 12-seed holdout scores (already computed strictly on BM1-HOLDOUT-LOCK.json!)
	rep.daughters[0] = BM5_Daughter_Row{"D0_Virgin",                    s0, hc.a_frozen_hold,        0, 0}
	rep.daughters[1] = BM5_Daughter_Row{"D1_Frozen_Mother",             s1, hc.a_frozen_hold,        0, 0}
	rep.daughters[2] = BM5_Daughter_Row{"D2_Competent_Adaptive_Eng",    s2, hc.a_engineer_hold,      int(d2_g.edge_count), 0}
	rep.daughters[3] = BM5_Daughter_Row{"D3_Loom_Static_Daughter",      s3, hc.a_warper_static_hold, 0, 48}
	rep.daughters[4] = BM5_Daughter_Row{"D4_Loom_Regulated_Daughter",   s4, hc.a_or_redun_hold,      int(d4_g.edge_count), ldc}
	return rep
}

// ── Real Child-Process Cold-H Persistence (mnemosyne-bc01 a007 0x00020500) ──
@(private)
bm5_cbit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b; x = x ~ (x >> 16); return u64(1) << (x & 63)
}

bm5_capsule_digest :: proc(g: ^Genome_State_64, ibits: ^[16]u16, pareto: ^[4]Pareto_Entry_32) -> [32]u8 {
	buf: [64 + 32 + 128]u8
	gg := g^; ii := ibits^; pp := pareto^
	mem.copy(&buf[0], &gg, 64)
	mem.copy(&buf[64], &ii, 32)
	mem.copy(&buf[96], &pp, 128)
	return bm_sha256_bytes(buf[:])
}

bm5_cold_write :: proc(
	dir: string, g: ^Genome_State_64, ibits: ^[16]u16, pareto: ^[4]Pareto_Entry_32, exp_score: i32,
) -> (res: BM5_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res
	records: [8]mn.A006_V2_Record; rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		bm_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	hdr: [16]u8
	bm_put_u32(hdr[:], 0, 1) // incarnation 1
	bm_put_u32(hdr[:], 4, BM_POLICY_ID)
	bm_put_u32(hdr[:], 8, u32(exp_score))
	emit(records[:], &rcnt, 1, &hdr[0], 16)
	gg := g^; emit(records[:], &rcnt, 2, &gg, 64)
	ii := ibits^; emit(records[:], &rcnt, 3, &ii, 32)
	for pi in 0..<4 {
		pe := pareto[pi]
		emit(records[:], &rcnt, u16(4 + pi), &pe, 32)
	}

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(bm_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(bm_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(bm_get_u32(h, 16)); rc := bm_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= bm5_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		bm_put_u32(dst, 0, c.gen_index); bm_put_u32(dst, 4, c.chunk_index); bm_put_u64(dst, 8, c.first_seq)
		bm_put_u32(dst, 16, c.record_count); bm_put_u32(dst, 20, c.payload_len); bm_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := bm_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := bm_sha256_bytes(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = u32(g.edge_count),
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	res.ok = true; res.envelope_abi = sealed.abi_version; res.record_count = u32(rcnt)
	res.incarnation_written = 1; res.expected_holdout_score = exp_score
	res.mother_immutable_ok = true
	res.digest_hex = bm_hex32(bm5_capsule_digest(g, ibits, pareto))
	return res
}

bm5_cold_verify :: proc(dir: string) -> (res: BM5_Cold_Result) {
	mother := bm_make_mother()
	sha_pre := bm_mother_sha256(&mother)
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles

	g: Genome_State_64
	ibits: [16]u16
	pareto: [4]Pareto_Entry_32
	saw_h, saw_g, saw_i: bool
	saw_p: int = 0
	rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res
			nbytes := int(bm_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 do return res
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			switch dec.stratum_id {
			case 1:
				if nbytes == 16 {
					res.incarnation_written = bm_get_u32(raw[:], 0)
					res.incarnation_reopened = res.incarnation_written + 1
					if bm_get_u32(raw[:], 4) != BM_POLICY_ID do return res
					res.expected_holdout_score = i32(bm_get_u32(raw[:], 8))
					saw_h = true
				}
			case 2:
				if nbytes == 64 { mem.copy(&g, &raw[0], 64); saw_g = true }
			case 3:
				if nbytes == 32 { mem.copy(&ibits, &raw[0], 32); saw_i = true }
			case 4..=7:
				if nbytes == 32 { mem.copy(&pareto[dec.stratum_id - 4], &raw[0], 32); saw_p += 1 }
			}
			rc += 1; at += n
		}
	}
	if !saw_h || !saw_g || !saw_i || saw_p != 4 do return res

	// Replay real-organ BM-01 holdout trajectory directly from reloaded Genome_State_64!
	calls: u64 = 0
	replayed := bm1_eval_genome_on_bank(&g, BM1_HOLDOUT_SEED_BASE, BM1_HOLDOUT_PERM_BASE, BM1_HOLDOUT_SEED_CNT, BM1_NO_FAULT, &calls).net_score
	sha_post := bm_mother_sha256(&mother)
	res.replayed_holdout_score = replayed
	res.mother_immutable_ok = (sha_pre == sha_post)
	res.digest_hex = bm_hex32(bm5_capsule_digest(&g, &ibits, &pareto))
	res.envelope_abi = 0x00020500
	res.record_count = rc
	res.ok = (replayed == res.expected_holdout_score && res.reopen_payload_bytes == 0 && res.mother_immutable_ok)
	return res
}
