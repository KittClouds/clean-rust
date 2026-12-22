package bionic_chronos_ocellus

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import cbwa "../../wave2_bedrock/cbwa-v2/src"
import mnemo "../../wave2_bedrock/mnemosyne-bc01/src"

// ============================================================================
// Selective Cold-H (0x00020500) Retina Calibration Recall
// Persists Chronos-Retina calibration parameters among 600 distractors, recalls
// strictly 1 matching chunk (reopen_payload_bytes == 0), refuses lossy handoff,
// and refuses tampered Cold-H bytes!
// ============================================================================

Cold_Calib_Receipt :: struct {
	opened:               bool,
	reopen_payload_bytes: u64,
	chunks_total:         u32,
	chunks_read:          u32,
	chunks_skipped:       u32,
	recalled_contrast_q8: u16,
	recalled_stride_cfg:  u16,
	recalled_saccade:     u16,
	exact_match:          bool,
	lossy_refused:        bool,
	envelope_ok:          bool,
	tamper_refused:       bool,
}

@(private)
cc_put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0 ..< 4 { dst[off + i] = u8(v >> uint(i * 8)) }
}

@(private)
cc_put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> uint(i * 8)) }
}

@(private)
cc_get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	v: u32 = 0
	for i in 0 ..< 4 { v |= u32(src[off + i]) << uint(i * 8) }
	return v
}

@(private)
cc_cluster_bit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
cc_encode_summary :: proc "contextless" (dst: []u8, c: ^mnemo.A007_Chunk_Meta) {
	cc_put_u32_le(dst, 0, c.gen_index)
	cc_put_u32_le(dst, 4, c.chunk_index)
	cc_put_u64_le(dst, 8, c.first_seq)
	cc_put_u32_le(dst, 16, c.record_count)
	cc_put_u32_le(dst, 20, c.payload_len)
	cc_put_u64_le(dst, 24, c.cluster_bloom)
}

@(private)
cc_sha256 :: proc(bytes: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 { sha2.update(&ctx, bytes) }
	sha2.final(&ctx, d[:])
	return
}

@(private)
pack_calib_rec :: proc "contextless" (seq: u64, stratum, cluster: u16, contrast_q8, stride_cfg, saccade: u16) -> mnemo.A006_V2_Record {
	r := mnemo.A006_V2_Record{
		seq        = seq,
		kind       = mnemo.A006_V2_KIND_HMM,
		stratum_id = stratum,
		cluster_id = cluster,
		body_len   = u16(8 + 3 * 8),
	}
	r.body[0] = 3
	cc_put_u64_le(r.body[:], 8,  u64(contrast_q8) + 0x10000)
	cc_put_u64_le(r.body[:], 16, u64(stride_cfg)  + 0x20000)
	cc_put_u64_le(r.body[:], 24, u64(saccade)     + 0x30000)
	return r
}

run_cold_h_calibration :: proc(
	cold_dir:    string,
	contrast_q8: u16 = 48,
	stride_cfg:  u16 = 3, // bit0=stride1, bit1=stride2
	saccade:     u16 = 1,
	allocator := context.allocator,
) -> Cold_Calib_Receipt {
	rcpt: Cold_Calib_Receipt
	defer free_all(context.temp_allocator)

	zero_d: [32]u8
	nz_d: [32]u8
	nz_d[0] = 0x77
	lc := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Read_Only_Summary,
		capability_loss_mask = cbwa.CAP_LOSS_ALL, model_summary_digest = nz_d,
	}
	le, l_ok := cbwa.seal_generation_envelope(lc, 0, zero_d)
	rcpt.lossy_refused = (l_ok == .Ok) && (cbwa.verify_gen_chain_handoff(&le, .Revision_Capable_Crystal, 0, zero_d) == .Capability_Insufficient)

	if os.exists(cold_dir) { _ = os.remove_all(cold_dir) }
	if os.make_directory_all(cold_dir) != nil { return rcpt }

	CAL_STRATUM  :: u16(7)
	CAL_CLUSTER  :: u16(19)
	DIST_STRATUM :: u16(13)
	tbit := cc_cluster_bit(CAL_STRATUM, CAL_CLUSTER)
	dist_ids: [32]u16
	dc := 0
	for cid in u16(1) ..< 500 {
		if (cc_cluster_bit(DIST_STRATUM, cid) & tbit) == 0 {
			dist_ids[dc] = cid
			dc += 1
			if dc >= 32 { break }
		}
	}

	recs := make([]mnemo.A006_V2_Record, 601, allocator)
	defer delete(recs, allocator)
	for i in 0 ..< 600 {
		recs[i] = pack_calib_rec(u64(i), DIST_STRATUM, dist_ids[(i / 25) % dc], 16, 1, 0)
	}
	recs[600] = pack_calib_rec(600, CAL_STRATUM, CAL_CLUSTER, contrast_q8, stride_cfg, saccade)

	prov := mnemo.a006_v2_build_cold_image(recs, 1, 0, zero_d, zero_d, 1024, allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 { delete(prov.bytes, allocator) }
		return rcpt
	}
	cc := int(cc_get_u32_le(prov.bytes, 24))
	chunks := make([]mnemo.A007_Chunk_Meta, cc, allocator)
	defer delete(chunks, allocator)
	pos := mnemo.FILE_HEADER_BYTES + mnemo.ENVELOPE_BYTES
	seen: u32 = 0
	for ci in 0 ..< cc {
		h := prov.bytes[pos : pos + mnemo.CHUNK_HEADER_BYTES]
		plen := cc_get_u32_le(h, 16)
		rc := cc_get_u32_le(h, 12)
		c := &chunks[ci]
		c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = u64(seen)
		c.record_count = rc; c.payload_len = plen; c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + mnemo.CHUNK_HEADER_BYTES : pos + mnemo.CHUNK_HEADER_BYTES + int(plen)]
		at := 0
		for at < len(payload) {
			rr, n, s := mnemo.a006_v2_decode_record(payload[at:])
			if s != .Ok || n <= 0 {
				delete(prov.bytes, allocator)
				return rcpt
			}
			c.cluster_bloom |= cc_cluster_bit(rr.stratum_id, rr.cluster_id)
			at += n
		}
		seen += rc
		pos += mnemo.CHUNK_HEADER_BYTES + int(plen)
	}
	delete(prov.bytes, allocator)

	summary := make([]u8, cc * mnemo.A007_MANIFEST_CHUNK_BYTES, allocator)
	defer delete(summary, allocator)
	for ci in 0 ..< cc {
		cc_encode_summary(summary[ci * mnemo.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mnemo.A007_MANIFEST_CHUNK_BYTES], &chunks[ci])
	}
	frontier := cc_sha256(summary)
	built := mnemo.a006_v2_build_cold_image(recs, 1, 0, zero_d, frontier, 1024, allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 { delete(built.bytes, allocator) }
		return rcpt
	}
	defer delete(built.bytes, allocator)
	rcpt.envelope_ok = (cbwa.verify_gen_chain_handoff(&built.envelope, .Revision_Capable_Crystal, 0, zero_d) == .Ok)

	bin_path := fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir)
	man_path := fmt.tprintf("%s\\MANIFEST.active", cold_dir)
	if os.write_entire_file(bin_path, built.bytes) != nil { return rcpt }
	gm := [1]mnemo.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = 601, chunk_count = u32(cc),
		file_bytes = u64(len(built.bytes)), chunk_start = 0, _envelope_digest = built.envelope.envelope_digest,
	}}
	man, ms := mnemo.a007_manifest_build(gm[:], chunks, 601, allocator)
	if ms != .None { return rcpt }
	defer delete(man, allocator)
	if os.write_entire_file(man_path, man) != nil { return rcpt }

	reader: mnemo.A007_Paged_Reader
	if mnemo.a007_paged_open(&reader, cold_dir, 4, .Buffered_OS_Cached, allocator) != .None { return rcpt }
	rcpt.opened = true
	rcpt.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	rcpt.chunks_total = u32(cc)
	scratch: [8]mnemo.A006_V2_Record
	gn, cr, cs, st := mnemo.a007_paged_collect_cluster(&reader, CAL_STRATUM, CAL_CLUSTER, 601, scratch[:])
	mnemo.a007_paged_close(&reader)
	if st != .None || gn != 1 { return rcpt }
	rcpt.chunks_read = cr
	rcpt.chunks_skipped = cs
	val := u64(0)
	for i in 0 ..< 8 { val |= u64(scratch[0].body[8 + i]) << uint(i * 8) }
	rcpt.recalled_contrast_q8 = u16(val - 0x10000)
	val = 0
	for i in 0 ..< 8 { val |= u64(scratch[0].body[16 + i]) << uint(i * 8) }
	rcpt.recalled_stride_cfg = u16(val - 0x20000)
	val = 0
	for i in 0 ..< 8 { val |= u64(scratch[0].body[24 + i]) << uint(i * 8) }
	rcpt.recalled_saccade = u16(val - 0x30000)
	rcpt.exact_match = (rcpt.recalled_contrast_q8 == contrast_q8 && rcpt.recalled_stride_cfg == stride_cfg && rcpt.recalled_saccade == saccade)

	// Tamper refusal check on a corrupt copy inside <cold_dir>_bad!
	bad_dir := fmt.tprintf("%s_bad", cold_dir)
	if os.exists(bad_dir) { _ = os.remove_all(bad_dir) }
	if os.make_directory_all(bad_dir) == nil {
		cor := make([]u8, len(built.bytes), allocator)
		defer delete(cor, allocator)
		copy(cor, built.bytes)
		cor[len(cor) - 64] ~= 0x5A // Flip payload byte in last chunk holding calibration record
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", bad_dir), cor)
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", bad_dir), man)
		b_rd: mnemo.A007_Paged_Reader
		if mnemo.a007_paged_open(&b_rd, bad_dir, 4, .Buffered_OS_Cached, allocator) != .None {
			rcpt.tamper_refused = true
		} else {
			_, _, _, bst := mnemo.a007_paged_collect_cluster(&b_rd, CAL_STRATUM, CAL_CLUSTER, 601, scratch[:])
			mnemo.a007_paged_close(&b_rd)
			rcpt.tamper_refused = (bst != .None)
		}
	}
	return rcpt
}
