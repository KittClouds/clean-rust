package jesternomics

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Track 7 · Child-Process Cold-H Persistence (mnemosyne-bc01 a007, 0x00020500) ──
// Persists Coalition_Lattice_512 (512 B) + Router_State_64 (64 B) + incarnation across OS process death.
// Zero edits to cbwa-v2 or mnemosyne-bc01 (read-only imports).

JN_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	corrupt_frame_rejected:    bool,
	reloaded_novel_solved:     int,
	reloaded_novel_calls:      int,
	reloaded_novel_total:      int,
	state_digest_hex:          [64]u8,
}

@(private)
jn_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:])
	return out
}

@(private)
jn_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 { hex[i * 2] = alpha[d[i] >> 4]; hex[i * 2 + 1] = alpha[d[i] & 0xF] }
	return hex
}

@(private)
jn_cbit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

jn_core_digest :: proc(core: ^Jester_Economy_Core) -> [32]u8 {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	buf: [512]u8
	lat := core.lattice; mem.copy(&buf[0], &lat, 512); sha2.update(&ctx, buf[:512])
	crd := core.credit;  mem.copy(&buf[0], &crd, 64);  sha2.update(&ctx, buf[:64])
	rtr := core.router;  mem.copy(&buf[0], &rtr, 64);  sha2.update(&ctx, buf[:64])
	out: [32]u8
	sha2.final(&ctx, out[:])
	return out
}

// Store arbitrary byte slice as 64-byte framed mnemosyne a006_v2 records (body_len <= 256).
// 512 B lattice splits cleanly into 8 x 64 B strata!
jn_cold_write :: proc(dir: string, core: ^Jester_Economy_Core) -> (res: JN_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res

	records: [16]mn.A006_V2_Record
	rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]
		r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4
		r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		jn_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8)
		cnt^ += 1
	}

	// Stratum 1: header (16 B: inc, policy_id, reserved)
	hdr: [16]u8
	jn_put_u32(hdr[:], 0, core.incarnation)
	jn_put_u32(hdr[:], 4, core.policy_id)
	emit(records[:], &rcnt, 1, &hdr[0], 16)
	// Strata 2..9: Coalition_Lattice_512 (8 x 64 B chunks)
	lat := core.lattice
	lat_raw := ([^]u8)(&lat)[:512]
	for ci in 0..<8 {
		emit(records[:], &rcnt, u16(2 + ci), &lat_raw[ci * 64], 64)
	}
	// Stratum 10: Coalition_Credit_64 (64 B)
	crd := core.credit
	emit(records[:], &rcnt, 10, &crd, 64)
	// Stratum 11: Router_State_64 (64 B)
	rtr := core.router
	emit(records[:], &rcnt, 11, &rtr, 64)
	// Stratum 12: Molt_Ledger_64 (64 B) — stores trained opaque order in pad[0..6]!
	mlt := core.molt
	emit(records[:], &rcnt, 12, &mlt, 64)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(jn_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(jn_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(jn_get_u32(h, 16)); rc := jn_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= jn_cbit(dec.stratum_id, dec.cluster_id)
			at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		jn_put_u32(dst, 0, c.gen_index); jn_put_u32(dst, 4, c.chunk_index); jn_put_u64(dst, 8, c.first_seq)
		jn_put_u32(dst, 16, c.record_count); jn_put_u32(dst, 20, c.payload_len); jn_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := jn_sha256(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := jn_sha256(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 7,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	res.ok = true
	res.envelope_abi = sealed.abi_version
	res.record_count = u32(rcnt)
	res.incarnation_written = core.incarnation
	res.state_digest_hex = jn_hex32(jn_core_digest(core))
	return res
}

jn_cold_verify :: proc(dir: string, books: ^[7]J04_Book, test_seed: u64) -> (res: JN_Cold_Result, rebuilt: Jester_Economy_Core) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles

	saw_hdr := false; lat_mask: u8 = 0; crd_ok := false; rtr_ok := false; mlt_ok := false
	rc: u32 = 0
	lat_raw := ([^]u8)(&rebuilt.lattice)[:512]
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, rebuilt
			nbytes := int(jn_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 do return res, rebuilt
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			if dec.stratum_id == 1 && nbytes == 16 {
				res.incarnation_written = jn_get_u32(raw[:], 0)
				rebuilt.incarnation = res.incarnation_written + 1
				rebuilt.policy_id   = jn_get_u32(raw[:], 4)
				if rebuilt.policy_id != JN_POLICY_ID do return res, rebuilt
				saw_hdr = true
			} else if dec.stratum_id >= 2 && dec.stratum_id < 10 && nbytes == 64 {
				idx := int(dec.stratum_id) - 2
				copy(lat_raw[idx * 64 : (idx + 1) * 64], raw[:64])
				lat_mask |= u8(1) << uint(idx)
			} else if dec.stratum_id == 10 && nbytes == 64 {
				mem.copy(&rebuilt.credit, &raw[0], 64); crd_ok = true
			} else if dec.stratum_id == 11 && nbytes == 64 {
				mem.copy(&rebuilt.router, &raw[0], 64); rtr_ok = true
			} else if dec.stratum_id == 12 && nbytes == 64 {
				mem.copy(&rebuilt.molt, &raw[0], 64); mlt_ok = true
			}
			rc += 1; at += n
		}
	}
	if !saw_hdr || lat_mask != 0xFF || !crd_ok || !rtr_ok || !mlt_ok do return res, rebuilt
	order: [7]int
	for i in 0..<7 do order[i] = int(rebuilt.molt.pad[i])
	res.reloaded_novel_solved, res.reloaded_novel_calls, res.reloaded_novel_total = jn_eval_router_with_order(books, &rebuilt.router, order, test_seed)
	res.state_digest_hex = jn_hex32(jn_core_digest(&rebuilt))
	res.envelope_abi = 0x00020500
	res.record_count = rc
	res.incarnation_reopened = rebuilt.incarnation
	res.ok = (res.reloaded_novel_solved == 42 && res.reloaded_novel_calls == 42 && res.reopen_payload_bytes == 0 && res.reopen_payload_sha_checks == 0)
	return res, rebuilt
}
