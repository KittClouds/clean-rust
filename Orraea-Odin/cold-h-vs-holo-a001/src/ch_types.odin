package ch_vs_holo

// ============================================================================
// COLD-H vs HOLO (a001) · Apples-to-Apples Head-to-Head Suite
//
// Compares two REAL frozen bare-metal Odin memory organs side by side on
// identical 1024-bit GF(2) (key, val) pairs (256 B raw/pair):
//   - COLD-H (mnemosyne-bc01 a006/a007 + cbwa-v2 0x00020500):
//       immutable SHA-256-sealed chunked archive, 64-bit cluster Bloom index,
//       cbwa generation envelope, LRU paged disk reader.
//   - HOLO (holo/src):
//       HOLO_1D_I32 (4,096 B fixed superposed GF(2) bank),
//       HOLO_SDM16  (28,992 B fixed, 16x Hadamard-128 banks, 896b payload),
//       HOLO_HOP_EXP (256 B/pair explicit associative memory + pow2_neg_q16).
//
// Zero floats and zero `do` in this package; zero edits to any frozen tree.
// ============================================================================

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn   "../../mnemosyne-bc01/src"
import hl   "../../holo/src"

CH_MAGIC :: u32(0x4348_4831) // "CHH1"
CH_REC_RAW_BYTES :: 256      // 128 B key + 128 B val
CH_REC_DIM_U32   :: 64       // 64 * 4 B = 256 B packed in A006_V2_KIND_CURVATURE
CH_REC_WIRE_BYTES :: 548     // 20 B rec hdr + 16 B meta + 64*8 B NaN-safe slots

// 64-byte cache-line-aligned summary receipt per benchmark run.
ColdH_vs_Holo_Receipt_64 :: struct #align(64) {
	magic_ver:     u32,
	flags:         u32,
	cold_n256_ok:  u32,
	sdm_n256_ok:   u32,
	i32_n256_ok:   u32,
	hop_n256_ok:   u32,
	cold_tamper:   u32,
	holo_tamper:   u32,
	cold_bytes256: u64,
	sdm_bytes256:  u64,
	origin_root:   u64,
	reserved:      [8]u8,
}
#assert(size_of(ColdH_vs_Holo_Receipt_64) == 64 && align_of(ColdH_vs_Holo_Receipt_64) == 64)

Ch_Cold_Stats :: struct {
	ok:                   bool,
	envelope_abi:         u32,
	disk_archive_bytes:   u64,
	disk_manifest_bytes:  u64,
	total_disk_bytes:     u64,
	packed_floor_bytes:   u64, // analytical floor without f64-slot 2x expansion
	record_count:         u32,
	chunk_count:          u32,
	reopen_payload_bytes: u64,
	reopen_sha_checks:    u64,
	max_live_handles:     u32,
	write_ns:             i64,
	reopen_ns:            i64,
}

ch_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

ch_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> uint(i * 8)) }
}

ch_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

ch_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}

ch_sha256 :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return
}

ch_cbit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

ch_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

// Pack (128 B key, 128 B val) into one A006_V2_KIND_CURVATURE record (dim=64, body_len=528).
// Upper 4 bytes of every 8-byte slot remain 0x00000000, satisfying mnemosyne's IEEE NaN guard.
ch_pack_pair_record :: proc "contextless" (dst: ^mn.A006_V2_Record, seq: u64, cluster: u16, key, val: hl.Holo_Vec) {
	dst^ = {}
	dst.seq = seq
	dst.kind = mn.A006_V2_KIND_CURVATURE
	dst.stratum_id = 1
	dst.cluster_id = cluster
	ch_put_u32(dst.body[:], 0, u32(CH_REC_DIM_U32))
	ch_put_u64(dst.body[:], 8, u64(CH_REC_RAW_BYTES))
	raw: [CH_REC_RAW_BYTES]u8
	k := key; v := val
	mem.copy(&raw[0], &k[0], 128)
	mem.copy(&raw[128], &v[0], 128)
	for i in 0 ..< CH_REC_DIM_U32 {
		off := 16 + i * 8
		r_off := i * 4
		dst.body[off]     = raw[r_off]
		dst.body[off + 1] = raw[r_off + 1]
		dst.body[off + 2] = raw[r_off + 2]
		dst.body[off + 3] = raw[r_off + 3]
	}
	dst.body_len = u16(16 + CH_REC_DIM_U32 * 8)
}

ch_unpack_pair_record :: proc "contextless" (rec: ^mn.A006_V2_Record) -> (key: hl.Holo_Vec, val: hl.Holo_Vec, ok: bool) {
	dim := int(rec.body[0]) | (int(rec.body[1]) << 8)
	nbytes := ch_get_u64(rec.body[:], 8)
	if dim != CH_REC_DIM_U32 || nbytes != CH_REC_RAW_BYTES || rec.body_len != u16(16 + CH_REC_DIM_U32 * 8) {
		return {}, {}, false
	}
	raw: [CH_REC_RAW_BYTES]u8
	for i in 0 ..< CH_REC_DIM_U32 {
		off := 16 + i * 8
		r_off := i * 4
		raw[r_off]     = rec.body[off]
		raw[r_off + 1] = rec.body[off + 1]
		raw[r_off + 2] = rec.body[off + 2]
		raw[r_off + 3] = rec.body[off + 3]
	}
	mem.copy(&key[0], &raw[0], 128)
	mem.copy(&val[0], &raw[128], 128)
	return key, val, true
}

ch_corrupt_vec :: proc "contextless" (v: hl.Holo_Vec, pct: int, rng: ^hl.Holo_Rng) -> hl.Holo_Vec {
	if pct <= 0 { return v }
	out := v
	n_flips := (hl.HOLO_DIM * pct) / 100
	used: [hl.HOLO_DIM]bool
	for _ in 0 ..< n_flips {
		p := int(hl.holo_rng_u64(rng) & 1023)
		for used[p] { p = (p + 1) & 1023 }
		used[p] = true
		out[p >> 6] ~= u64(1) << uint(p & 63)
	}
	return out
}

// Analytical packed Cold-H wire floor (if mnemosyne carried a raw binary record kind without f64 NaN guard).
ch_packed_floor_bytes :: proc "contextless" (n_recs, chunk_count: u64) -> u64 {
	// 144 B file hdr + 160 B envelope + chunk*(64 hdr + 32 idx digest) + 64 idx hdr + n*(20 rec hdr + 256 raw)
	// + 96 B manifest hdr + 72 B gen meta + chunk*32 B manifest chunk meta + 32 B manifest digest
	return 144 + 160 + 64 + 96 + 72 + 32 + chunk_count * (64 + 32 + 32) + n_recs * (20 + 256)
}

ch_cold_write_records :: proc(dir: string, records: []mn.A006_V2_Record) -> (st: Ch_Cold_Stats) {
	if os.exists(dir) { _ = os.remove_all(dir) }
	if os.make_directory_all(dir) != nil { return st }
	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records, 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 { delete(prov.bytes) }
		return st
	}
	chunk_cnt := int(ch_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off := int(ch_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total
	seen: u64 = 0
	for ci in 0 ..< chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(ch_get_u32(h, 16))
		rcn := ch_get_u32(h, 12)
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
			ch.cluster_bloom |= ch_cbit(dec.stratum_id, dec.cluster_id)
			at += n
		}
		seen += u64(rcn)
		pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off { return st }

	summary := make([]u8, max(1, chunk_cnt) * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0 ..< chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		ch := &chunks[ci]
		ch_put_u32(dst, 0, ch.gen_index)
		ch_put_u32(dst, 4, ch.chunk_index)
		ch_put_u64(dst, 8, ch.first_seq)
		ch_put_u32(dst, 16, ch.record_count)
		ch_put_u32(dst, 20, ch.payload_len)
		ch_put_u64(dst, 24, ch.cluster_bloom)
	}
	frontier := ch_sha256(summary[:chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES])
	built := mn.a006_v2_build_cold_image(records, 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 { delete(built.bytes) }
		return st
	}
	defer delete(built.bytes)
	cold_dig := ch_sha256(built.bytes)
	bin_path := fmt.tprintf("%s\\gen_0000.cold_H.bin", dir)
	if os.write_entire_file(bin_path, built.bytes) != nil { return st }

	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = u32(len(records)),
		chunk_start = 0, chunk_count = u32(chunk_cnt),
		file_bytes = u64(len(built.bytes)),
		_envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(len(records)), context.allocator)
	if merr != .None { return st }
	defer delete(man_bytes)
	man_path := fmt.tprintf("%s\\MANIFEST.active", dir)
	if os.write_entire_file(man_path, man_bytes) != nil { return st }

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal,
		event_count = u64(len(records)), max_causal_height = u32(len(records)),
		live_root_count = u32(len(records)), active_law_count = 4,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier,
		cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok { return st }

	st.ok = true
	st.envelope_abi = sealed.abi_version
	st.disk_archive_bytes = u64(len(built.bytes))
	st.disk_manifest_bytes = u64(len(man_bytes))
	st.total_disk_bytes = st.disk_archive_bytes + st.disk_manifest_bytes
	st.packed_floor_bytes = ch_packed_floor_bytes(u64(len(records)), u64(chunk_cnt))
	st.record_count = u32(len(records))
	st.chunk_count = u32(chunk_cnt)
	return st
}

// Query Cold-H for `qkey` inside cluster `bank` (using Bloom-filtered a007_paged_collect_cluster).
// When `exact_mode == true`, requires bitwise equality (latest seq wins).
// When `exact_mode == false`, selects highest XNOR dot >= `admit_dot_thr` (latest seq wins ties).
ch_cold_query :: proc(
	reader: ^mn.A007_Paged_Reader,
	bank: u16,
	qkey: hl.Holo_Vec,
	exact_mode: bool,
	admit_dot_thr: i32,
	scratch_recs: []mn.A006_V2_Record,
) -> (found: bool, val: hl.Holo_Vec, best_seq: u64, chunks_read: u32, chunks_skipped: u32, err: mn.A007_Paged_Error) {
	cnt, cr, cs, st := mn.a007_paged_collect_cluster(reader, 1, bank, max(u64), scratch_recs)
	chunks_read = cr
	chunks_skipped = cs
	err = st
	if st != .None { return }
	best_dot := admit_dot_thr - 1
	for i in 0 ..< cnt {
		k, v, ok := ch_unpack_pair_record(&scratch_recs[i])
		if !ok { continue }
		if exact_mode {
			if hl.holo_vec_eq(qkey, k) {
				if !found || scratch_recs[i].seq >= best_seq {
					found = true; val = v; best_seq = scratch_recs[i].seq; best_dot = hl.HOLO_DIM
				}
			}
		} else {
			d := hl.holo_xnor_dot_16(qkey, k)
			if d >= admit_dot_thr && (!found || d > best_dot || (d == best_dot && scratch_recs[i].seq >= best_seq)) {
				found = true; val = v; best_seq = scratch_recs[i].seq; best_dot = d
			}
		}
	}
	return
}

// Build records sorted by Hadamard-128 bank (for fair Cold-H Bloom pruning!).
ch_build_bucketed_records :: proc(keys: []hl.Holo_Vec, vals: []hl.Holo_Vec, banks: []int, out: []mn.A006_V2_Record) {
	pos := 0
	for b in 0 ..< hl.HOLO_BANKS {
		for i in 0 ..< len(keys) {
			if banks[i] == b {
				ch_pack_pair_record(&out[pos], u64(pos), u16(b), keys[i], vals[i])
				pos += 1
			}
		}
	}
}
