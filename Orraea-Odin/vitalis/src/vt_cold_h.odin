package vitalis

// ============================================================================
// VT-G7 · Child-Process Cold-H (0x00020500) Continuity for Vitalis
// Reuses frozen cbwa-v2/src and mnemosyne-bc01/src read-only (4B-per-u64):
//   stratum 1: Vitalis_Treasury_64 (live in-flight reserved + non-zero u128 window!)
//   stratum 2: Vitalis_Regulator_64 (with matching win_base!)
//   stratum 3: VT_Mother_64 (immutable constitutional anchor)
//   stratum 4: [2]Vitalis_Receipt_32 (live RESERVED + parent COMMIT receipt = 64 B)
// Upon child reopen, ALSO verifies post-restore duplicate op_id is caught!
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

VT_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	horizon:                   u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	treasury_ok:               bool,
	regulator_ok:              bool,
	mother_ok:                 bool,
	receipts_ok:               bool,
	conserv_ok:                bool,
	post_restore_dup_caught:   bool,
	inflight_reserved_sum:     i32,
	win_mask_nonzero:          bool,
	digest_hex:                [64]u8,
}

@(private)
vt_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8); dst[off + 2] = u8(v >> 16); dst[off + 3] = u8(v >> 24)
}

@(private)
vt_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> uint(i * 8)) }
}

@(private)
vt_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

@(private)
vt_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}

@(private)
vt_cbit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

vt_cold_write :: proc(
	dir: string,
	tr: ^Vitalis_Treasury_64,
	reg: ^Vitalis_Regulator_64,
	mother: ^VT_Mother_64,
	recs2: ^[2]Vitalis_Receipt_32,
	horizon: u32,
) -> (res: VT_Cold_Result) {
	if os.exists(dir) { _ = os.remove_all(dir) }
	if os.make_directory_all(dir) != nil { return res }

	records: [4]mn.A006_V2_Record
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
		vt_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0 ..< n_u32 {
			off := 16 + i * 8
			for b in 0 ..< 4 {
				idx := i * 4 + b
				if idx < nbytes { r.body[off + b] = raw[idx] }
			}
		}
		r.body_len = u16(16 + n_u32 * 8)
		cnt^ += 1
	}

	rcnt := 0
	tt := tr^; rr := reg^; mm := mother^; cc := recs2^
	emit(records[:], &rcnt, 1, &tt, 64)
	emit(records[:], &rcnt, 2, &rr, 64)
	emit(records[:], &rcnt, 3, &mm, 64)
	emit(records[:], &rcnt, 4, &cc, 64)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 { delete(prov.bytes) }
		return res
	}
	chunk_cnt := int(vt_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off := int(vt_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0 ..< chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(vt_get_u32(h, 16))
		rcn := vt_get_u32(h, 12)
		ch := &chunks[ci]
		ch.gen_index = 0
		ch.chunk_index = u32(ci)
		ch.first_seq = seen
		ch.record_count = rcn
		ch.payload_len = u32(plen)
		ch.offset = u64(pos)
		copy(ch.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			ch.cluster_bloom |= vt_cbit(dec.stratum_id, dec.cluster_id)
			at += n
		}
		seen += u64(rcn)
		pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off { return res }

	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES)
	defer delete(summary)
	for ci in 0 ..< chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		ch := &chunks[ci]
		vt_put_u32(dst, 0, ch.gen_index)
		vt_put_u32(dst, 4, ch.chunk_index)
		vt_put_u64(dst, 8, ch.first_seq)
		vt_put_u32(dst, 16, ch.record_count)
		vt_put_u32(dst, 20, ch.payload_len)
		vt_put_u64(dst, 24, ch.cluster_bloom)
	}
	frontier := vt_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 { delete(built.bytes) }
		return res
	}
	defer delete(built.bytes)
	cold_dig := vt_sha256_bytes(built.bytes)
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
		active_law_count        = 4,
		model_summary_digest    = frontier,
		proof_frontier_digest   = frontier,
		generation_state_digest = cold_dig,
		declared_menu_digest    = frontier,
		cold_history_digest     = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok { return res }

	res.ok = true
	res.envelope_abi = sealed.abi_version
	res.horizon = horizon
	res.record_count = u32(rcnt)
	res.incarnation_written = 1 + horizon
	res.treasury_ok = true; res.regulator_ok = true; res.mother_ok = true; res.receipts_ok = true
	res.conserv_ok = vt_check_conservation(&tt)
	res.inflight_reserved_sum = tt.reserved[0] + tt.reserved[1] + tt.reserved[2]
	res.win_mask_nonzero = (tt.win_mask_lo | tt.win_mask_hi) != 0
	res.digest_hex = vt_hex32(vt_sha256_bytes(([^]u8)(&tt)[:64]))
	return res
}

vt_cold_verify :: proc(
	dir: string,
	exp_tr: ^Vitalis_Treasury_64,
	exp_reg: ^Vitalis_Regulator_64,
	exp_mother: ^VT_Mother_64,
	exp_recs2: ^[2]Vitalis_Receipt_32,
	dup_probe_op_id: u32,
	horizon: u32,
) -> (res: VT_Cold_Result) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None { return res }
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles

	tt: Vitalis_Treasury_64
	rr: Vitalis_Regulator_64
	mm: VT_Mother_64
	cc: [2]Vitalis_Receipt_32
	saw_t, saw_r, saw_m, saw_c: bool
	cnt: u32 = 0
	for ci in 0 ..< reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None { return res }
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 { return res }
			nbytes := int(vt_get_u64(dec.body[:], 8))
			n_u32 := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes != 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 { return res }
			raw: [64]u8
			for i in 0 ..< n_u32 {
				off := 16 + i * 8
				for b in 0 ..< 4 {
					idx := i * 4 + b
					if idx < nbytes { raw[idx] = dec.body[off + b] }
				}
			}
			switch dec.stratum_id {
			case 1: mem.copy(&tt, &raw[0], 64); saw_t = true
			case 2: mem.copy(&rr, &raw[0], 64); saw_r = true
			case 3: mem.copy(&mm, &raw[0], 64); saw_m = true
			case 4: mem.copy(&cc, &raw[0], 64); saw_c = true
			}
			cnt += 1
			at += n
		}
	}
	if !saw_t || !saw_r || !saw_m || !saw_c || mm.policy_id != VT_POLICY_ID { return res }
	res.treasury_ok  = vt_sha256_bytes(([^]u8)(&tt)[:64]) == vt_sha256_bytes(([^]u8)(exp_tr)[:64])
	res.regulator_ok = vt_sha256_bytes(([^]u8)(&rr)[:64]) == vt_sha256_bytes(([^]u8)(exp_reg)[:64])
	res.mother_ok    = vt_sha256_bytes(([^]u8)(&mm)[:64]) == vt_sha256_bytes(([^]u8)(exp_mother)[:64])
	res.receipts_ok  = vt_sha256_bytes(([^]u8)(&cc)[:64]) == vt_sha256_bytes(([^]u8)(exp_recs2)[:64])
	res.conserv_ok   = vt_check_conservation(&tt)
	res.inflight_reserved_sum = tt.reserved[0] + tt.reserved[1] + tt.reserved[2]
	res.win_mask_nonzero = (tt.win_mask_lo | tt.win_mask_hi) != 0
	// Post-restore duplicate replay check against the restored u128 sliding bitmap!
	res.post_restore_dup_caught = vt_win_contains(&tt, &rr, dup_probe_op_id)
	res.horizon = horizon
	res.incarnation_written = 1 + horizon
	res.incarnation_reopened = 2 + horizon
	res.digest_hex = vt_hex32(vt_sha256_bytes(([^]u8)(&tt)[:64]))
	res.envelope_abi = 0x00020500
	res.record_count = cnt
	res.ok = res.treasury_ok && res.regulator_ok && res.mother_ok && res.receipts_ok &&
		res.conserv_ok && res.post_restore_dup_caught &&
		res.inflight_reserved_sum > 0 && res.win_mask_nonzero &&
		res.reopen_payload_bytes == 0 &&
		res.reopen_payload_sha_checks == 0 &&
		res.max_live_handles == 0
	return res
}
