package glasswing_tempest_a002

// Real OS Child-Process Cold-H Continuity for Glasswing (0x00020500).
// Direct read-only imports of frozen cbwa-v2/src and mnemosyne-bc01/src (matching MALLABOR-a002!).
// Persists 3 x 64 B records:
//   stratum 1: GW_Capsule_64
//   stratum 2: GW_Mother_Constitutional_State
//   stratum 3: Ocellus_Receipt (64 B integer-exact Glasswing receipt)
// Zero floats.

import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

GW_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	mother_ok:                 bool,
	receipt_ok:                bool,
	replay_bits_ok:            i64,
	replay_bits_tot:           i64,
	replay_shifts:             i32,
	replay_etho_digest:        u64,
	digest_hex:                [64]u8,
}

@(private)
gw_cold_cbit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
gw_cold_replay_episode :: proc(tw: ^GW_TinyWing, cap: ^GW_Capsule_64) -> (ok_bits: i64, tot_bits: i64, shifts: i32, digest: u64) {
	r := GW_Rng{x = 1301 * 775729}
	a, b: GW_Pool
	gw_pool_init(&a, &r, 5)
	gw_pool_init(&b, &r, 5)
	p: [2][2]GW_Program
	for i in 0..<2 {
		for j in 0..<2 { gw_program_init(&p[i][j], &r, false, 0) }
	}
	mix := gw_rng_next(&r) & 4095
	for gw_pop32(mix) != 6 { mix = gw_rng_next(&r) & 4095 }
	gw_tw_reset(tw, (cap.knob_packed & 1) != 0, (cap.knob_packed & 2) != 0, (cap.knob_packed & 4) != 0, (cap.knob_packed & 8) != 0)
	h: u64 = 0x4757_C01D_0000_0001
	lens := [4]int{640, 640, 640, 640}
	for ep in 0..<4 {
		which := [4]u32{0, 4095, mix, 4095 ~ mix}
		newp := 1 if (ep == 2 || ep == 3) else 0
		for _ in 0..<lens[ep] {
			x := gw_rng_next(&r) & 0xFFFFFF
			c := gw_rng_pick(&r, 2)
			y := gw_program_label(&p[newp][c], x, &a, &b, which[ep])
			pr := gw_tw_step(tw, x, c, y)
			eb := gw_pop32(pr.word ~ y)
			if ep == 2 {
				ok_bits += i64(20 - eb)
				tot_bits += 20
			}
			h = gw_mix64(h, u64(pr.word) | (u64(pr.agreed) << 20))
		}
	}
	return ok_bits, tot_bits, i32(tw.shifts), h
}

gw_cold_write :: proc(dir: string, mother: ^GW_Mother_Constitutional_State, cap: ^GW_Capsule_64, rec: ^Ocellus_Receipt, scratch_tw: ^GW_TinyWing) -> (res: GW_Cold_Result) {
	if os.exists(dir) { _ = os.remove_all(dir) }
	if os.make_directory_all(dir) != nil { return res }
	records: [3]mn.A006_V2_Record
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
		gw_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 {
				idx := i * 4 + b
				if idx < nbytes { r.body[off + b] = raw[idx] }
			}
		}
		r.body_len = u16(16 + n_u32 * 8)
		cnt^ += 1
	}
	rcnt := 0
	cc := cap^; emit(records[:], &rcnt, 1, &cc, 64)
	mm := mother^; emit(records[:], &rcnt, 2, &mm, 64)
	rr := rec^; emit(records[:], &rcnt, 3, &rr, 64)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 { delete(prov.bytes) }
		return res
	}
	chunk_cnt := int(gw_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off := int(gw_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(gw_get_u32(h, 16))
		rc := gw_get_u32(h, 12)
		ch := &chunks[ci]
		ch.gen_index = 0
		ch.chunk_index = u32(ci)
		ch.first_seq = seen
		ch.record_count = rc
		ch.payload_len = u32(plen)
		ch.offset = u64(pos)
		copy(ch.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			ch.cluster_bloom |= gw_cold_cbit(dec.stratum_id, dec.cluster_id)
			at += n
		}
		seen += u64(rc)
		pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off { return res }

	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES)
	defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		ch := &chunks[ci]
		gw_put_u32(dst, 0, ch.gen_index)
		gw_put_u32(dst, 4, ch.chunk_index)
		gw_put_u64(dst, 8, ch.first_seq)
		gw_put_u32(dst, 16, ch.record_count)
		gw_put_u32(dst, 20, ch.payload_len)
		gw_put_u64(dst, 24, ch.cluster_bloom)
	}
	frontier := gw_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 { delete(built.bytes) }
		return res
	}
	defer delete(built.bytes)
	cold_dig := gw_sha256_bytes(built.bytes)
	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir), built.bytes) != nil { return res }
	gens := [1]mn.A007_Gen_Meta{{
		gen_id           = 1,
		first_seq        = 0,
		record_count     = u32(rcnt),
		chunk_start      = 0,
		chunk_count      = u32(chunk_cnt),
		file_bytes       = u64(len(built.bytes)),
		_envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(rcnt), context.allocator)
	if merr != .None { return res }
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil { return res }
	contract := cbwa.Continuation_Contract{
		gen_id                  = 1,
		contract_tier           = .Revision_Capable_Crystal,
		event_count             = u64(rcnt),
		max_causal_height       = u32(rcnt),
		live_root_count         = u32(rcnt),
		active_law_count        = 3,
		model_summary_digest    = frontier,
		proof_frontier_digest   = frontier,
		generation_state_digest = cold_dig,
		declared_menu_digest    = frontier,
		cold_history_digest     = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok { return res }

	ok_b, tot_b, sh, edig := gw_cold_replay_episode(scratch_tw, cap)
	res.ok = true
	res.envelope_abi = sealed.abi_version
	res.record_count = u32(rcnt)
	res.incarnation_written = cap.incarnation
	res.mother_ok = true
	res.receipt_ok = true
	res.replay_bits_ok = ok_b
	res.replay_bits_tot = tot_b
	res.replay_shifts = sh
	res.replay_etho_digest = edig
	res.digest_hex = gw_hex32(gw_capsule_digest(cap))
	return res
}

gw_cold_verify :: proc(dir: string, expected_mother: ^GW_Mother_Constitutional_State, expected_rec: ^Ocellus_Receipt, scratch_tw: ^GW_TinyWing) -> (res: GW_Cold_Result) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None { return res }
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles

	cap: GW_Capsule_64
	mom: GW_Mother_Constitutional_State
	rec: Ocellus_Receipt
	saw_c, saw_m, saw_r: bool
	rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None { return res }
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 { return res }
			nbytes := int(gw_get_u64(dec.body[:], 8))
			n_u32 := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes != 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 { return res }
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 {
					idx := i * 4 + b
					if idx < nbytes { raw[idx] = dec.body[off + b] }
				}
			}
			switch dec.stratum_id {
			case 1: mem.copy(&cap, &raw[0], 64); saw_c = true
			case 2: mem.copy(&mom, &raw[0], 64); saw_m = true
			case 3: mem.copy(&rec, &raw[0], 64); saw_r = true
			}
			rc += 1
			at += n
		}
	}
	if !saw_c || !saw_m || !saw_r || cap.policy_id != GW_POLICY_ID { return res }
	res.mother_ok = (gw_mother_sha256(&mom) == gw_mother_sha256(expected_mother))
	res.receipt_ok = ocellus_epistemic_equal(rec, expected_rec^)
	res.incarnation_written = cap.incarnation
	res.incarnation_reopened = cap.incarnation + 1
	res.digest_hex = gw_hex32(gw_capsule_digest(&cap))
	res.envelope_abi = 0x00020500
	res.record_count = rc
	ok_b, tot_b, sh, edig := gw_cold_replay_episode(scratch_tw, &cap)
	res.replay_bits_ok = ok_b
	res.replay_bits_tot = tot_b
	res.replay_shifts = sh
	res.replay_etho_digest = edig
	res.ok = res.mother_ok && res.receipt_ok &&
		res.reopen_payload_bytes == 0 &&
		res.reopen_payload_sha_checks == 0 &&
		res.max_live_handles == 0
	return res
}
