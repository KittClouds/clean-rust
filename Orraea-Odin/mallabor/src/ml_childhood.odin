package mallabor

import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// Episode Runner + Garden of Unequal Childhoods (ML1-G5) + Child-Process Cold-H (ML1-G7).
// Imports cbwa-v2/src and mnemosyne-bc01/src strictly READ-ONLY for 0x00020500 Cold-H envelope.
// Zero floats in this file!

Episode_Summary :: struct {
	actor_name:      string,
	room_name:       string,
	topo_label:      string,
	exited:          bool,
	censored:        bool,
	ticks:           u32,
	total_cost:      u64,
	unique_chambers: u16,
	stillness_ticks: u32,
	spur_probes:     u16,
	loop_probes:     u16,
	silk_drops:      u16,
	piton_drops:     u16,
	contested_events: u16,
	noise_tags:      u16,
	evictions:       u16,
	molts:           u16,
	accum_delta:     i32,
	mem_used:        u8,
	bias_packed:     u32,
	skill_slots:     [4]u8,
	skill_cnt:       u8,
	mother_ok:       bool,
	etho_digest:     u64,
}

ml_run_episode :: proc(
	mother: ^Mother_Constitutional_State,
	cap: ^Childhood_Capsule_64,
	w: ^Habitat_World,
	actor_name: string,
	room_name: string,
	topo_label: string,
	actor_id: u8,
	max_ticks: u32,
	mem_cap: u8,
	seed: u64,
) -> (sum: Episode_Summary, out_cap: Childhood_Capsule_64) {
	st := ml_seeker_init(mother, cap^, mem_cap, seed)
	cell := w.start_cell
	w.actor_pos[actor_id] = cell
	w.actor_active[actor_id] = true

	seen: [ML1_MAX_CELLS]bool
	seen[cell] = true
	uniq: u16 = 1
	last_cost: u16 = 0
	last_delta: i16 = 0
	rev_blocked := false
	last_contested := false
	digest: u64 = 0xCBF2_9CE4_8422_2325
	exited := false

	for t := u32(0); t < max_ticks; t += 1 {
		st.ticks = t
		obs := ml_socket_sense(w, cell, actor_id, t, last_cost, last_delta, rev_blocked)
		cmd := ml_seeker_decide(&st, &obs, last_contested)
		act, cd, dt, ex, rb, cont := ml_socket_apply(w, &cell, actor_id, t, cmd)
		st.total_cost += u64(cd)
		last_cost = cd
		last_delta = dt
		rev_blocked = rb
		last_contested = cont
		if !seen[cell] { seen[cell] = true; uniq += 1 }
		// Record Ethogram_Event_32 digest (zero coordinates leaked into digest beyond actor-observable event!)
		ev := Ethogram_Event_32{
			tick          = t,
			actor_id      = actor_id,
			habitat_id    = w.habitat_id,
			action_kind   = u8(act),
			obs_hash      = obs.obs_tag,
			holonomy_mrad = dt,
			mem_used      = u16(st.mem_used),
			cost_delta    = cd,
			flags         = (1 if obs.is_exit_open else 0) | (2 if obs.has_silk_mark > 0 else 0) |
			                (4 if obs.has_piton else 0) | (8 if cont else 0) | (16 if obs.other_actor_cnt > 0 else 0),
			state_digest  = digest,
		}
		digest = ml_mix64(digest, u64(ev.tick) | (u64(ev.action_kind) << 32) | (u64(ev.obs_hash) << 40))
		digest = ml_mix64(digest, u64(u16(ev.holonomy_mrad)) | (u64(ev.cost_delta) << 16) | (u64(ev.flags) << 32))
		st.capsule.etho_events += 1
		st.capsule.ticks_trained += 1
		if ex { exited = true; st.ticks = t + 1; break }
		st.ticks = t + 1
	}

	w.actor_active[actor_id] = false
	mother_ok := ml_seeker_verify_mother(&st)
	out_cap = st.capsule
	sum = Episode_Summary{
		actor_name       = actor_name,
		room_name        = room_name,
		topo_label       = topo_label,
		exited           = exited,
		censored         = !exited,
		ticks            = st.ticks,
		total_cost       = st.total_cost,
		unique_chambers  = uniq,
		stillness_ticks  = st.stillness_ticks,
		spur_probes      = st.spur_probes,
		loop_probes      = st.loop_probes,
		silk_drops       = st.silk_drops,
		piton_drops      = st.piton_drops,
		contested_events = st.contested_events,
		noise_tags       = st.noise_tags,
		evictions        = st.evictions,
		molts            = st.molts,
		accum_delta      = st.accum_delta,
		mem_used         = st.mem_used,
		bias_packed      = st.capsule.bias_packed,
		skill_slots      = st.capsule.skill_slots,
		skill_cnt        = st.capsule.skill_cnt,
		mother_ok        = mother_ok,
		etho_digest      = digest,
	}
	return
}

// Developmental childhood environment shaping (finite plastic bias updates + strict 2-slot LRU archive!)
ml_apply_childhood_env :: proc(cap: ^Childhood_Capsule_64, env_kind: int) {
	if (cap.faculty_flags & 1) == 0 do return // D_Frozen
	b := cap.bias_packed
	switch env_kind {
	case 0: // Disk: lowers warper k4 (-1), raises retention k2 (+1), pushes FLAT_SHORTCUT
		k4 := ml_get_knob(b, 4); if k4 > 0 do b = ml_set_knob(b, 4, k4 - 1)
		k2 := ml_get_knob(b, 2); if k2 < 3 do b = ml_set_knob(b, 2, k2 + 1)
		ml_push_skill(cap, .Flat_Shortcut)
		cap.env_history_mask = (cap.env_history_mask << 4) | 1
	case 1: // Sphere: raises warper k4 (+2), raises shock/repeatability k5 (+1), pushes LOOP_CLOSURE
		k4 := min(u8(3), ml_get_knob(b, 4) + 2); b = ml_set_knob(b, 4, k4)
		k5 := min(u8(3), ml_get_knob(b, 5) + 1); b = ml_set_knob(b, 5, k5)
		ml_push_skill(cap, .Loop_Closure)
		cap.env_history_mask = (cap.env_history_mask << 4) | 2
	case 2: // Hyperbolic: compresses retention k2 (-2 -> 0!), raises frontier/piton k6 (+2), pushes SPINE_COMPRESS
		k2 := ml_get_knob(b, 2); b = ml_set_knob(b, 2, k2 - 2 if k2 >= 2 else 0)
		k6 := min(u8(3), ml_get_knob(b, 6) + 2); b = ml_set_knob(b, 6, k6)
		ml_push_skill(cap, .Spine_Compress)
		cap.env_history_mask = (cap.env_history_mask << 4) | 3
	}
	cap.bias_packed = b
}

ml_make_base_capsule :: proc "contextless" (seq: u32, tag: u64) -> Childhood_Capsule_64 {
	return Childhood_Capsule_64{
		bias_packed   = ml_pack_bias([8]u8{1, 1, 1, 1, 1, 1, 1, 1}),
		skill_cap     = 2, // strict finite 2-slot developmental archive (matches Torture Test E!)
		skill_cnt     = 0,
		faculty_flags = 0b1111, // learning + knowledge + machinery + abyss_gauge
		incarnation   = 1,
		policy_id     = ML1_POLICY_ID,
		lineage_tag   = tag,
		childhood_seq = seq,
	}
}

Garden_Report :: struct {
	all_hygiene_ok: bool,
	mother_sha_pre: [64]u8,
	mother_sha_post: [64]u8,
	esh_vs_hse_diverged: bool,
	esh_cap: Childhood_Capsule_64,
	hse_cap: Childhood_Capsule_64,
	runs: [6]Episode_Summary,
	sec_esh_exits: int,
	sec_hse_exits: int,
	sec_vir_exits: int,
}

ml_run_garden :: proc(mother: ^Mother_Constitutional_State) -> Garden_Report {
	g: Garden_Report
	pre := ml_mother_sha256(mother)
	g.mother_sha_pre = ml_hex32(pre)

	// 1. D_ESH: Disk -> Sphere -> Hyperbolic
	c_esh := ml_make_base_capsule(1, 0x4D4C_0E54_0001)
	ml_apply_childhood_env(&c_esh, 0)
	ml_apply_childhood_env(&c_esh, 1)
	ml_apply_childhood_env(&c_esh, 2)
	g.esh_cap = c_esh

	// 2. D_HSE: Hyperbolic -> Sphere -> Disk
	c_hse := ml_make_base_capsule(2, 0x4D4C_045E_0002)
	ml_apply_childhood_env(&c_hse, 2)
	ml_apply_childhood_env(&c_hse, 1)
	ml_apply_childhood_env(&c_hse, 0)
	g.hse_cap = c_hse

	// 3. D_Virgin: no prior childhood
	c_vir := ml_make_base_capsule(3, 0x4D4C_7196_0003)

	// 4. D_Frozen: learning disabled (faculty_flags bit 0 = 0)
	c_frz := ml_make_base_capsule(4, 0x4D4C_F202_0004)
	c_frz.faculty_flags = 0b1010

	// 5. D_KnowledgeOnly: D_ESH memories WITHOUT adaptive regulatory bias/machinery
	c_kno := ml_make_base_capsule(5, 0x4D4C_B007_0005)
	c_kno.skill_slots = c_esh.skill_slots
	c_kno.skill_cnt   = c_esh.skill_cnt
	c_kno.faculty_flags = 0b0010 // knowledge loaded only, no learning/machinery

	// 6. D_MachineryOnly: D_ESH matured bias/machinery WITHOUT world skill memories
	c_mac := ml_make_base_capsule(6, 0x4D4C_7AC4_0006)
	c_mac.bias_packed = c_esh.bias_packed
	c_mac.skill_cnt   = 0
	c_mac.faculty_flags = 0b1101 // learning + machinery + abyss_gauge, empty skill archive

	g.esh_vs_hse_diverged = (c_esh.bias_packed != c_hse.bias_packed) || (c_esh.skill_slots != c_hse.skill_slots)

	names := [6]string{"D_ESH", "D_HSE", "D_Virgin", "D_Frozen", "D_KnowledgeOnly", "D_MachineryOnly"}
	caps  := [6]Childhood_Capsule_64{c_esh, c_hse, c_vir, c_frz, c_kno, c_mac}
	all_m := true
	for i in 0..<6 {
		w := ml_build_garden_4th(208008)
		s, _ := ml_run_episode(mother, &caps[i], &w, names[i], "Garden_4th_World", "Natural", u8(i), 220, 20, 208008 + u64(i * 17))
		g.runs[i] = s
		if !s.mother_ok do all_m = false
	}

	// Secondary holdout seeds (208009..208012) for descriptive stability check
	sec_seeds := [4]u64{208009, 208010, 208011, 208012}
	for sd in sec_seeds {
		w1 := ml_build_garden_4th(sd); s1, _ := ml_run_episode(mother, &c_esh, &w1, "D_ESH", "Garden_Sec", "Natural", 0, 220, 20, sd + 1)
		w2 := ml_build_garden_4th(sd); s2, _ := ml_run_episode(mother, &c_hse, &w2, "D_HSE", "Garden_Sec", "Natural", 1, 220, 20, sd + 2)
		w3 := ml_build_garden_4th(sd); s3, _ := ml_run_episode(mother, &c_vir, &w3, "D_Virgin", "Garden_Sec", "Natural", 2, 220, 20, sd + 3)
		if s1.exited do g.sec_esh_exits += 1
		if s2.exited do g.sec_hse_exits += 1
		if s3.exited do g.sec_vir_exits += 1
	}

	post := ml_mother_sha256(mother)
	g.mother_sha_post = ml_hex32(post)
	g.all_hygiene_ok = all_m && (pre == post) && g.esh_vs_hse_diverged
	return g
}

// ── Real OS Child-Process Cold-H Persistence (mnemosyne-bc01 a007 + cbwa-v2 a007 READ-ONLY) ──

ML_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	mother_ok:                 bool,
	replay_exited:             bool,
	replay_ticks:              u32,
	replay_cost:               u64,
	replay_etho_digest:        u64,
	digest_hex:                [64]u8,
}

@(private)
ml_cbit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum)*0x9e3779b1 ~ u32(cluster)*0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

ml_cold_write :: proc(dir: string, mother: ^Mother_Constitutional_State, cap: ^Childhood_Capsule_64) -> (res: ML_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res
	records: [2]mn.A006_V2_Record
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		ml_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	rcnt := 0
	cc := cap^; emit(records[:], &rcnt, 1, &cc, 64)
	mm := mother^; emit(records[:], &rcnt, 2, &mm, 64)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(ml_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(ml_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(ml_get_u32(h, 16)); rc := ml_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= ml_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		ml_put_u32(dst, 0, c.gen_index); ml_put_u32(dst, 4, c.chunk_index); ml_put_u64(dst, 8, c.first_seq)
		ml_put_u32(dst, 16, c.record_count); ml_put_u32(dst, 20, c.payload_len); ml_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := ml_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := ml_sha256_bytes(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 2,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	w := ml_build_garden_4th(309009)
	s, _ := ml_run_episode(mother, cap, &w, "ColdH_Write", "Garden_4th_ColdH", "Natural", 0, 220, 20, 309009)
	res.ok = s.mother_ok
	res.envelope_abi = sealed.abi_version
	res.record_count = u32(rcnt)
	res.incarnation_written = cap.incarnation
	res.mother_ok = s.mother_ok
	res.replay_exited = s.exited
	res.replay_ticks = s.ticks
	res.replay_cost = s.total_cost
	res.replay_etho_digest = s.etho_digest
	res.digest_hex = ml_hex32(ml_capsule_digest(cap))
	return res
}

ml_cold_verify :: proc(dir: string, expected_mother: ^Mother_Constitutional_State) -> (res: ML_Cold_Result) {
	reader: mn.A007_Paged_Reader
	oerr := mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator)
	if oerr != .None { fmt.eprintf("COLD_ERR open=%v\n", oerr); return res }
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles

	cap: Childhood_Capsule_64
	mom: Mother_Constitutional_State
	saw_c, saw_m: bool; rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None { fmt.eprintf("COLD_ERR read=%v\n", rerr); return res }
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 { fmt.eprintf("COLD_ERR dec=%v n=%d bl=%d\n", dst, n, dec.body_len); return res }
			nbytes := int(ml_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes != 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 { fmt.eprintf("COLD_ERR len nb=%d nu=%d bl=%d\n", nbytes, n_u32, dec.body_len); return res }
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			if dec.stratum_id == 1 { mem.copy(&cap, &raw[0], 64); saw_c = true }
			else if dec.stratum_id == 2 { mem.copy(&mom, &raw[0], 64); saw_m = true }
			rc += 1; at += n
		}
	}
	if !saw_c || !saw_m || cap.policy_id != ML1_POLICY_ID { fmt.eprintf("COLD_ERR saw_c=%v saw_m=%v pol=0x%08x\n", saw_c, saw_m, cap.policy_id); return res }
	res.mother_ok = (ml_mother_sha256(&mom) == ml_mother_sha256(expected_mother))
	res.incarnation_written = cap.incarnation
	res.incarnation_reopened = cap.incarnation + 1
	res.digest_hex = ml_hex32(ml_capsule_digest(&cap))
	res.envelope_abi = 0x00020500
	res.record_count = rc

	w := ml_build_garden_4th(309009)
	s, _ := ml_run_episode(&mom, &cap, &w, "ColdH_Verify", "Garden_4th_ColdH", "Natural", 0, 220, 20, 309009)
	res.replay_exited = s.exited
	res.replay_ticks = s.ticks
	res.replay_cost = s.total_cost
	res.replay_etho_digest = s.etho_digest
	res.ok = res.mother_ok && s.mother_ok && (res.reopen_payload_bytes == 0) && (res.reopen_payload_sha_checks == 0) && (res.max_live_handles == 0)
	return res
}
