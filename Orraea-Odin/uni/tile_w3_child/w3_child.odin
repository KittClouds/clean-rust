package uni_w3_child

// Tile Omega-3 · Childhood & Cold-H Vault (ZERO sibling tile imports!)
// Imports ONLY uni_bus + read-only cbwa-v2/src & mnemosyne-bc01/src for ABI 0x00020500 Cold-H!

import "core:fmt"
import "core:mem"
import "core:os"
import bus "../uni_bus"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

W3_Child_State :: struct #align(64) {
	capsule: bus.Childhood_Capsule_64,
}
#assert(size_of(W3_Child_State) == 64 && align_of(W3_Child_State) == 64)

w3_init :: proc "contextless" (cap: bus.Childhood_Capsule_64) -> W3_Child_State {
	return W3_Child_State{capsule = cap}
}

w3_push_skill :: proc "contextless" (cap: ^bus.Childhood_Capsule_64, s: bus.Uni_Skill_Id) {
	if (cap.faculty_flags & 1) == 0 { return }
	lim := int(cap.skill_cap)
	if lim <= 0 { return }
	if lim > 4 { lim = 4 }
	n := int(cap.skill_cnt)
	if n > lim { n = lim }
	pos := -1
	for i in 0 ..< n {
		if cap.skill_slots[i] == u8(s) { pos = i; break }
	}
	if pos >= 0 {
		for i := pos; i + 1 < n; i += 1 { cap.skill_slots[i] = cap.skill_slots[i + 1] }
		cap.skill_slots[n - 1] = u8(s)
		return
	}
	if n < lim {
		cap.skill_slots[n] = u8(s)
		cap.skill_cnt = u8(n + 1)
	} else {
		for i := 0; i + 1 < lim; i += 1 { cap.skill_slots[i] = cap.skill_slots[i + 1] }
		cap.skill_slots[lim - 1] = u8(s)
		cap.skill_cnt = u8(lim)
	}
}

w3_propose :: proc "contextless" (st: ^W3_Child_State, frame: ^bus.Omega_Seam_Frame_64) -> (prop: bus.Omega_Tile_Proposal_64) {
	prop.src_tile_id = u8(bus.Uni_Tile_Id.W3_Child)
	prop.warp_gen = frame.warp_gen
	prop.bias_packed = st.capsule.bias_packed
	prop.faculty_flags = st.capsule.faculty_flags
	prop.skill_slots = st.capsule.skill_slots
	prop.skill_cnt = st.capsule.skill_cnt
	prop.flags = bus.UNI_PROP_HAS_CAPS
	prop.cost_billed = 0
	return prop
}

w3_commit_feedback :: proc "contextless" (st: ^W3_Child_State, skill_push: u8, inc_molt: bool) {
	if skill_push != 0 { w3_push_skill(&st.capsule, bus.Uni_Skill_Id(skill_push)) }
	if inc_molt { st.capsule.molts += 1 }
	st.capsule.etho_events += 1
	st.capsule.ticks_trained += 1
}

W3_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	horizon:                   u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	mother_ok:                 bool,
	capsule_ok:                bool,
	digest_hex:                [64]u8,
}

@(private)
w3_cbit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

w3_cold_write :: proc(dir: string, mother: ^bus.Mother_Constitutional_State, cap: ^bus.Childhood_Capsule_64, horizon: u32) -> (res: W3_Cold_Result) {
	if os.exists(dir) { _ = os.remove_all(dir) }
	if os.make_directory_all(dir) != nil { return res }
	records: [2]mn.A006_V2_Record
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		bus.uni_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0 ..< n_u32 {
			off := 16 + i * 8
			for b in 0 ..< 4 { idx := i * 4 + b; if idx < nbytes { r.body[off + b] = raw[idx] } }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	rcnt := 0
	cc := cap^; emit(records[:], &rcnt, 1, &cc, 64)
	mm := mother^; emit(records[:], &rcnt, 2, &mm, 64)
	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 { delete(prov.bytes) }; return res }
	chunk_cnt := int(bus.uni_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(bus.uni_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0 ..< chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(bus.uni_get_u32(h, 16)); rc := bus.uni_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) { dec, n, _ := mn.a006_v2_decode_record(payload[at:]); c.cluster_bloom |= w3_cbit(dec.stratum_id, dec.cluster_id); at += n }
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off { return res }
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0 ..< chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		bus.uni_put_u32(dst, 0, c.gen_index); bus.uni_put_u32(dst, 4, c.chunk_index); bus.uni_put_u64(dst, 8, c.first_seq)
		bus.uni_put_u32(dst, 16, c.record_count); bus.uni_put_u32(dst, 20, c.payload_len); bus.uni_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := bus.uni_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 { delete(built.bytes) }; return res }
	defer delete(built.bytes)
	cold_dig := bus.uni_sha256_bytes(built.bytes)
	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir), built.bytes) != nil { return res }
	gens := [1]mn.A007_Gen_Meta{{gen_id = 1, first_seq = 0, record_count = u32(rcnt), chunk_start = 0, chunk_count = u32(chunk_cnt), file_bytes = u64(len(built.bytes)), _envelope_digest = built.envelope.envelope_digest}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(rcnt), context.allocator)
	if merr != .None { return res }
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil { return res }
	contract := cbwa.Continuation_Contract{gen_id = 1, contract_tier = .Revision_Capable_Crystal, event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 2, model_summary_digest = frontier, proof_frontier_digest = frontier, generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok { return res }
	res.ok = true; res.envelope_abi = sealed.abi_version; res.horizon = horizon; res.record_count = u32(rcnt)
	res.incarnation_written = 1 + horizon; res.mother_ok = true; res.capsule_ok = true
	res.digest_hex = bus.uni_hex32(bus.uni_sha256_bytes(([^]u8)(&cc)[:64]))
	return res
}

w3_cold_verify :: proc(dir: string, exp_mother: ^bus.Mother_Constitutional_State, exp_cap: ^bus.Childhood_Capsule_64, horizon: u32) -> (res: W3_Cold_Result) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None { return res }
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles
	cc: bus.Childhood_Capsule_64
	mm: bus.Mother_Constitutional_State
	saw_c, saw_m: bool; rc: u32 = 0
	for ci in 0 ..< reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None { return res }
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 { return res }
			nbytes := int(bus.uni_get_u64(dec.body[:], 8)); n_u32 := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes != 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 { return res }
			raw: [64]u8
			for i in 0 ..< n_u32 { off := 16 + i * 8; for b in 0 ..< 4 { idx := i * 4 + b; if idx < nbytes { raw[idx] = dec.body[off + b] } } }
			if dec.stratum_id == 1 { mem.copy(&cc, &raw[0], 64); saw_c = true }
			else if dec.stratum_id == 2 { mem.copy(&mm, &raw[0], 64); saw_m = true }
			rc += 1; at += n
		}
	}
	if !saw_c || !saw_m || cc.policy_id != bus.UNI_POLICY_ID { return res }
	res.mother_ok  = bus.uni_mother_sha256(&mm) == bus.uni_mother_sha256(exp_mother)
	res.capsule_ok = bus.uni_sha256_bytes(([^]u8)(&cc)[:64]) == bus.uni_sha256_bytes(([^]u8)(exp_cap)[:64])
	res.horizon = horizon; res.incarnation_written = 1 + horizon; res.incarnation_reopened = 2 + horizon
	res.digest_hex = bus.uni_hex32(bus.uni_sha256_bytes(([^]u8)(&cc)[:64]))
	res.envelope_abi = 0x0002_0500; res.record_count = rc
	res.ok = res.mother_ok && res.capsule_ok && res.reopen_payload_bytes == 0 && res.reopen_payload_sha_checks == 0 && res.max_live_handles == 0
	return res
}
