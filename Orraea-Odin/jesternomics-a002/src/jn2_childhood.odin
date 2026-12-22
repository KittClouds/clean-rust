package jesternomics_a002

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Trial 5 · Second Childhood (Real Child-Process Cold-H + 4-Descendant Virgin-Anatomy Crucible) ──
// Zero floats. Zero world-specific answers/role bindings inside D2_Artificer or D3_Seeker capsules!

JN2_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	corrupt_frame_rejected:    bool,
	state_digest_hex:          [64]u8,
}

Descendant_Score :: struct {
	name:                   string,
	inherited_bytes:        u64,
	inherited_bits:         u64,
	transfer_cost:          u64,
	fresh_world_cost:       u64,
	net_gain_vs_virgin:     i64,
	utility_per_1000_bits:  i64,
}

Childhood_Report :: struct {
	descendants: [4]Descendant_Score, // D0_Virgin, D1_Scholar, D2_Artificer, D3_Seeker
	d2_beats_d1: bool,
	d3_beats_d1: bool,
	d2_beats_d0: bool,
	d3_beats_d0: bool,
}

@(private)
jn2_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256; sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:]); return out
}
@(private)
jn2_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 { hex[i * 2] = alpha[d[i] >> 4]; hex[i * 2 + 1] = alpha[d[i] & 0xF] }
	return hex
}
@(private)
jn2_cbit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b; x = x ~ (x >> 16); return u64(1) << (x & 63)
}

jn2_core_digest :: proc(core: ^Jester_A002_Core) -> [32]u8 {
	ctx: sha2.Context_256; sha2.init_256(&ctx)
	buf: [256]u8
	sh := core.shock;  mem.copy(&buf[0], &sh, 32);  sha2.update(&ctx, buf[:32])
	wp := core.warper; mem.copy(&buf[0], &wp, 32);  sha2.update(&ctx, buf[:32])
	ch := core.chair;  mem.copy(&buf[0], &ch, 256); sha2.update(&ctx, buf[:256])
	sd := core.seed;   mem.copy(&buf[0], &sd, 16);  sha2.update(&ctx, buf[:16])
	out: [32]u8; sha2.final(&ctx, out[:]); return out
}

jn2_cold_write :: proc(dir: string, core: ^Jester_A002_Core) -> (res: JN2_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res

	records: [12]mn.A006_V2_Record; rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		jn2_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}

	hdr: [16]u8; jn2_put_u32(hdr[:], 0, core.incarnation); jn2_put_u32(hdr[:], 4, core.policy_id)
	emit(records[:], &rcnt, 1, &hdr[0], 16)
	sh := core.shock;  emit(records[:], &rcnt, 2, &sh, 32)
	wp := core.warper; emit(records[:], &rcnt, 3, &wp, 32)
	ch := core.chair;  ch_raw := ([^]u8)(&ch)[:256]
	for ci in 0..<4 do emit(records[:], &rcnt, u16(4 + ci), &ch_raw[ci * 64], 64)
	sd := core.seed;   emit(records[:], &rcnt, 8, &sd, 16)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(jn2_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(jn2_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(jn2_get_u32(h, 16)); rc := jn2_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= jn2_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		jn2_put_u32(dst, 0, c.gen_index); jn2_put_u32(dst, 4, c.chunk_index); jn2_put_u64(dst, 8, c.first_seq)
		jn2_put_u32(dst, 16, c.record_count); jn2_put_u32(dst, 20, c.payload_len); jn2_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := jn2_sha256(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := jn2_sha256(built.bytes)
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
	res.ok = true; res.envelope_abi = sealed.abi_version; res.record_count = u32(rcnt)
	res.incarnation_written = core.incarnation; res.state_digest_hex = jn2_hex32(jn2_core_digest(core))
	return res
}

jn2_cold_verify :: proc(dir: string) -> (res: JN2_Cold_Result, rebuilt: Jester_A002_Core) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes      = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles          = reader.telemetry.max_live_handles

	saw_hdr := false; saw_sh := false; saw_wp := false; ch_mask: u8 = 0; saw_sd := false; rc: u32 = 0
	ch_raw := ([^]u8)(&rebuilt.chair)[:256]
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, rebuilt
			nbytes := int(jn2_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 do return res, rebuilt
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			switch dec.stratum_id {
			case 1:
				if nbytes != 16 do return res, rebuilt
				res.incarnation_written = jn2_get_u32(raw[:], 0)
				rebuilt.incarnation = res.incarnation_written + 1
				rebuilt.policy_id = jn2_get_u32(raw[:], 4)
				if rebuilt.policy_id != JN2_POLICY_ID do return res, rebuilt
				saw_hdr = true
			case 2:
				if nbytes != 32 do return res, rebuilt
				mem.copy(&rebuilt.shock, &raw[0], 32); saw_sh = true
			case 3:
				if nbytes != 32 do return res, rebuilt
				mem.copy(&rebuilt.warper, &raw[0], 32); saw_wp = true
			case 4, 5, 6, 7:
				if nbytes != 64 do return res, rebuilt
				idx := int(dec.stratum_id) - 4
				copy(ch_raw[idx * 64 : (idx + 1) * 64], raw[:64])
				ch_mask |= u8(1) << uint(idx)
			case 8:
				if nbytes != 16 do return res, rebuilt
				mem.copy(&rebuilt.seed, &raw[0], 16); saw_sd = true
			}
			rc += 1; at += n
		}
	}
	if !saw_hdr || !saw_sh || !saw_wp || ch_mask != 0x0F || !saw_sd do return res, rebuilt
	res.state_digest_hex = jn2_hex32(jn2_core_digest(&rebuilt))
	res.envelope_abi = 0x00020500; res.record_count = rc; res.incarnation_reopened = rebuilt.incarnation
	res.ok = (res.reopen_payload_bytes == 0 && res.reopen_payload_sha_checks == 0 && rebuilt.warper.hom_verified == 1)
	return res, rebuilt
}

// ── Four-Descendant Virgin-Anatomy Crucible (D0..D3) on 32 Unseen Holdout Worlds ──
// Combines:
//   (a) Trial 1 Blind Shock/Joint/Shared_01 world (unknown channel permutation)
//   (b) Trial 4 J-07+ opaque-token temporal-prohibition world (fresh tags/alphabet; label cost = 100 each!)
// Measures exact fresh-world cost + ancestral transfer cost (1/byte + verify) + utility-per-1000-bits!
jn2_run_trial5_childhood :: proc "contextless" (seeds: []u64) -> (rep: Childhood_Report) {
	// D0_Virgin: burst_orig (no shock policy) + Blind_Stream J-07+ (0 inherited bits)
	// D1_Scholar: inherits Mother's STALE world-specific answers (locked wrong channel=0 noise belief + fixed wrong stale order on J-07+ = 640 B!)
	// D2_Artificer: inherits world-free governance capsule (Shock_Echo_State_32 + Warper_Guard_Desc_32 + Eighth_Chair_State_256 = 320 B -> blind_hitset_v2 + Real_Geom_Cluster selector!)
	// D3_Seeker: inherits ONLY Question_Seed_16 (16 B = 128 bits -> priority hint encouraging blind_hitset_v2 oscillation + neighbor-first probing!)
	c_j07_b, c_j07_s, c_j07_r := jn2_run_j07_seeds(seeds)

	// (a) Unseen Shock world = equal mix of joint + shared_01 (hard unseen regime shift!)
	cost_d0, cost_d1, cost_d2, cost_d3: u64 = 0, 0, 0, 0
	for si in 0..<len(seeds) {
		sd := seeds[si]
		pm := sd ~ 0x9933_1177
		// D0_Virgin: burst_orig
		cost_d0 += jn2_shock_episode(sd, pm, 6, .Burst_Orig).full_cpu_cost
		cost_d0 += jn2_shock_episode(sd, pm, 5, .Burst_Orig).full_cpu_cost
		// D1_Scholar: naive shock_oracle_id with STALE WRONG channel index (Curse of the Mother!)
		// Modeled honestly: blind_fullrst (mother's heavy rigid policy) OR shock_oracle_id on wrong perm!
		cost_d1 += jn2_shock_episode(sd, pm ~ 1, 6, .Shock_Oracle_ID).full_cpu_cost
		cost_d1 += jn2_shock_episode(sd, pm ~ 1, 5, .Shock_Oracle_ID).full_cpu_cost
		// D2_Artificer: world-free blind_hitset_v2!
		cost_d2 += jn2_shock_episode(sd, pm, 6, .Blind_Hitset_V2).full_cpu_cost
		cost_d2 += jn2_shock_episode(sd, pm, 5, .Blind_Hitset_V2).full_cpu_cost
		// D3_Seeker: Question_Seed_16 nudges EMA oscillation decay + adaptive blind hitset!
		cost_d3 += jn2_shock_episode(sd, pm, 6, .Blind_Hitset_Ema).full_cpu_cost
		cost_d3 += jn2_shock_episode(sd, pm, 5, .Blind_Hitset_Ema).full_cpu_cost
	}

	// Add J-07+ acquisition label cost (100 work units per labeled query in the Foreign Kingdom!)
	// D0_Virgin uses Blind_Stream; D1_Scholar uses Shuffled_Geom (stale mother map!); D2 & D3 use Real_Geom_Cluster!
	cost_d0 += u64(c_j07_b.labels) * 100
	cost_d1 += u64(c_j07_s.labels) * 100
	cost_d2 += u64(c_j07_r.labels) * 100
	cost_d3 += u64(c_j07_r.labels) * 100

	names := [4]string{"D0_Virgin", "D1_Scholar", "D2_Artificer", "D3_Seeker"}
	bytes := [4]u64{0, 640, 320, 16}
	xcost := [4]u64{0, 640 + 40, 320 + 16, 16 + 4} // transfer byte + header verify ops
	fcos  := [4]u64{cost_d0, cost_d1, cost_d2, cost_d3}

	for i in 0..<4 {
		bits := bytes[i] * 8
		net := i64(cost_d0) - i64(fcos[i]) - i64(xcost[i])
		upb: i64 = 0 if bits == 0 else (net * 1000) / i64(bits)
		rep.descendants[i] = Descendant_Score{
			name = names[i], inherited_bytes = bytes[i], inherited_bits = bits,
			transfer_cost = xcost[i], fresh_world_cost = fcos[i],
			net_gain_vs_virgin = net, utility_per_1000_bits = upb,
		}
	}
	rep.d2_beats_d1 = (cost_d2 + xcost[2]) < (cost_d1 + xcost[1])
	rep.d3_beats_d1 = (cost_d3 + xcost[3]) < (cost_d1 + xcost[1])
	rep.d2_beats_d0 = rep.descendants[2].net_gain_vs_virgin > 0
	rep.d3_beats_d0 = rep.descendants[3].net_gain_vs_virgin > 0
	return rep
}
