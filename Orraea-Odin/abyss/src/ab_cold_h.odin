package abyss

import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── AB-05 · Child-Process Cold-H Lightning Continuity (mnemosyne-bc01 a007 0x00020500) ──
// Persists Format_Discovery_32, Lightning_Conjecture_16, and 4-tier Conjecture_Q_32 ledger.
// Virgin child reloads 16 B Lightning_Conjecture_16 and solves unseen W5_Holdout (14x7, 9x7)!

AB5_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	corrupt_frame_rejected:    bool,
	holdout_pow2_ok:           bool,
	holdout_nonpow2_ok:        bool,
	holdout_annih_rejected:    bool,
	holdout_dist_rejected:     bool,
	holdout_false_positives:   int,
	holdout_savings_pct_x10:   int,
	digest_hex:                [64]u8,
}

@(private)
ab5_cbit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b; x = x ~ (x >> 16); return u64(1) << (x & 63)
}

ab5_capsule_digest :: proc(fd: ^Format_Discovery_32, lc: ^Lightning_Conjecture_16, qs: ^[4]Conjecture_Q_32) -> [32]u8 {
	buf: [32 + 16 + 128]u8
	f := fd^; l := lc^; q := qs^
	mem.copy(&buf[0], &f, 32)
	mem.copy(&buf[32], &l, 16)
	mem.copy(&buf[48], &q, 128)
	return ab_sha256_bytes(buf[:])
}

ab5_cold_write :: proc(dir: string, fd: ^Format_Discovery_32, lc: ^Lightning_Conjecture_16, qs: ^[4]Conjecture_Q_32) -> (res: AB5_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res
	records: [8]mn.A006_V2_Record; rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		ab_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	hdr: [16]u8
	ab_put_u32(hdr[:], 0, 1) // incarnation 1
	ab_put_u32(hdr[:], 4, AB_POLICY_ID)
	emit(records[:], &rcnt, 1, &hdr[0], 16)
	f := fd^; emit(records[:], &rcnt, 2, &f, 32)
	l := lc^; emit(records[:], &rcnt, 3, &l, 16)
	for qi in 0..<4 {
		q := qs[qi]
		emit(records[:], &rcnt, u16(4 + qi), &q, 32)
	}

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(ab_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(ab_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(ab_get_u32(h, 16)); rc := ab_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= ab5_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		ab_put_u32(dst, 0, c.gen_index); ab_put_u32(dst, 4, c.chunk_index); ab_put_u64(dst, 8, c.first_seq)
		ab_put_u32(dst, 16, c.record_count); ab_put_u32(dst, 20, c.payload_len); ab_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := ab_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := ab_sha256_bytes(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 4,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	res.ok = true; res.envelope_abi = sealed.abi_version; res.record_count = u32(rcnt)
	res.incarnation_written = 1; res.digest_hex = ab_hex32(ab5_capsule_digest(fd, lc, qs))
	return res
}

ab5_cold_verify :: proc(dir: string) -> (res: AB5_Cold_Result) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles

	fd: Format_Discovery_32
	lc: Lightning_Conjecture_16
	qs: [4]Conjecture_Q_32
	saw_h, saw_f, saw_l: bool
	saw_q := 0; rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res
			nbytes := int(ab_get_u64(dec.body[:], 8))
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
					res.incarnation_written = ab_get_u32(raw[:], 0)
					res.incarnation_reopened = res.incarnation_written + 1
					if ab_get_u32(raw[:], 4) != AB_POLICY_ID do return res
					saw_h = true
				}
			case 2: if nbytes == 32 { mem.copy(&fd, &raw[0], 32); saw_f = true }
			case 3: if nbytes == 16 { mem.copy(&lc, &raw[0], 16); saw_l = true }
			case 4..=7: if nbytes == 32 { mem.copy(&qs[dec.stratum_id - 4], &raw[0], 32); saw_q += 1 }
			}
			rc += 1; at += n
		}
	}
	if !saw_h || !saw_f || !saw_l || saw_q != 4 do return res

	// Unseen held-out W5_Holdout architecture (14x7, 9x7, annih_k=4, distract=8x8, seed 880501 from AB1-HOLDOUT-LOCK.json!)
	p2, np2, ann, dis, vp, lp := ab_run_w5_suite(&lc, 14, 9, 7, 4, 8, 880501)
	res.holdout_pow2_ok        = (p2.verdict == .Verified)
	res.holdout_nonpow2_ok     = (np2.verdict == .Verified)
	res.holdout_annih_rejected = (ann.verdict == .Degenerate_Annihilator)
	res.holdout_dist_rejected  = (dis.verdict == .Vacuous_Untouched)
	fp := 0
	if !res.holdout_annih_rejected do fp += 1
	if !res.holdout_dist_rejected  do fp += 1
	res.holdout_false_positives = fp
	res.holdout_savings_pct_x10 = ((vp - lp) * 1000) / vp
	res.digest_hex = ab_hex32(ab5_capsule_digest(&fd, &lc, &qs))
	res.envelope_abi = 0x00020500
	res.record_count = rc
	res.ok = (res.holdout_pow2_ok && res.holdout_nonpow2_ok && res.holdout_annih_rejected &&
		res.holdout_dist_rejected && fp == 0 && res.holdout_savings_pct_x10 >= 750 &&
		res.reopen_payload_bytes == 0)
	return res
}
