package nullarbor

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

Belay_Mode :: enum u8 {
	Naive_Local_Belay,
	Enlarged_Cone_Belay,
}

Belay_Verdict :: enum u8 {
	Allow_Step,
	Refuse_Physical_Cliff,
	Refuse_TwoCell_Consult_Cliff,
	Refuse_Clock_Unverified,
	Refuse_Phase_Skew_Exceeded,
	Refuse_No_Retreat_Belay,
	Refuse_Radius_Exceeded,
}

Tactile_Trace_Entry :: struct {
	seq:                 u64,
	node_token:          u32,
	elasticity:          Whisker_Elasticity,
	commutation:         Whisker_Commutation,
	idempotence:         Whisker_Idempotence,
	phase_skew_8_5:      bool,
	cutoff_halted:       bool,
	local_tactile_bits:  u64,
	history_digest:      u64,
	undo_cost:           u64,
	remaining_window:    u64,
	effect_digest:       [32]u8,
}

Belay_Graph_Ctx :: struct {
	index:   mn.Lawvere_ALT_Index,
	scratch: mn.Lawvere_ALT_Scratch,
	ready:   bool,
}

belay_graph_init :: proc(
	bg: ^Belay_Graph_Ctx,
	node_count: int,
	edges: []mn.Lawvere_Input_Edge,
	radii: []cbwa.Irreversibility_Radius,
	tick: u64,
) -> bool {
	if bg == nil || node_count < 2 || len(edges) == 0 do return false
	landmarks := [1]u32{0}
	err := mn.lawvere_index_init(&bg.index, node_count, edges, radii, landmarks[:], tick, tick + 1000)
	if err != .None do return false
	serr := mn.lawvere_scratch_init(&bg.scratch, node_count)
	if !serr {
		mn.lawvere_index_destroy(&bg.index)
		return false
	}
	bg.ready = true
	return true
}

belay_graph_destroy :: proc(bg: ^Belay_Graph_Ctx) {
	if bg == nil || !bg.ready do return
	mn.lawvere_scratch_destroy(&bg.scratch)
	mn.lawvere_index_destroy(&bg.index)
	bg^ = {}
}

// Pre-lift Tripod Belay evaluation (zero heap allocations!).
// Uses cbwa.authorize_with_radius + exact integer phase-skew tightening +
// mnemosyne Lawvere-ALT retreat check over the declared cone.
belay_evaluate_step :: proc(
	mode:        Belay_Mode,
	reading:     Tactile_Reading,
	portal_idx:  u8,
	mission_cap: cbwa.Irreversibility_Radius,
	sandbox_cap: cbwa.Irreversibility_Radius,
	bg:          ^Belay_Graph_Ctx,
	tick:        u64,
) -> Belay_Verdict {
	if int(portal_idx) >= int(reading.port_count) do return .Refuse_Physical_Cliff
	target_rad := reading.port_radii[portal_idx]

	// Base physical cliff check (visible locally)
	if target_rad.undo_window_ticks == 0 || target_rad.undo_cost == max(u64) {
		return .Refuse_Physical_Cliff
	}

	// Enlarged-cone checks (strictly skipped by Naive_Local_Belay for controlled ablation)
	if mode == .Enlarged_Cone_Belay {
		if !reading.port_clock_verified[portal_idx] {
			return .Refuse_Clock_Unverified
		}
		if reading.port_consult_threat[portal_idx] {
			return .Refuse_TwoCell_Consult_Cliff
		}
	}

	// Tighten mission cap if local clock reports phase skew (e.g. 8/5)
	eff_cap := mission_cap
	skew := whisker_check_phase_skew(reading, mission_cap)
	if skew.skew_detected {
		eff_cap.undo_window_ticks = skew.tightened_window
		eff_cap.undo_cost         = skew.tightened_cost_cap
		if target_rad.undo_cost > eff_cap.undo_cost || target_rad.undo_window_ticks < eff_cap.undo_window_ticks {
			return .Refuse_Phase_Skew_Exceeded
		}
	}

	// Authorize via frozen cbwa-v2.5 Irreversibility_Radius gate
	auth := cbwa.authorize_with_radius(.Auth_Proven, target_rad, eff_cap, sandbox_cap, cbwa.Probe_Plan{}, false)
	if auth.decision != .Allow_Committed {
		return .Refuse_Radius_Exceeded
	}

	// Lawvere-ALT retreat check back to Auth_Proven anchor node 0
	if bg != nil && bg.ready {
		dst := reading.port_target_node[portal_idx]
		if dst < bg.index.node_count {
			qres := mn.lawvere_alt_query(&bg.index, &bg.scratch, dst, 0, tick)
			if qres.status != .None && qres.status != .Cost_Quotient_Tick_Stale {
				return .Refuse_No_Retreat_Belay
			}
		}
	}
	return .Allow_Step
}

// ── Exploration Summary & Twin-Split Detection ────────────────────────────────

Explore_Summary :: struct {
	visited_count:              int,
	elastic_count:              int,
	plastic_count:              int,
	commuting_count:            int,
	noncommuting_count:         int,
	toggle_count:               int,
	accumulator_count:          int,
	cutoff_halted_count:        int,
	phase_skew_8_5_count:       int,
	refused_physical_cliffs:    int,
	refused_twocell_cliffs:     int,
	refused_unverified_clocks:  int,
	physical_trips:             u64,
	aliased_divergence_found:   bool,
	aliased_origin_class:       cbwa.Distinction_Origin,
	trace:                      [dynamic]Tactile_Trace_Entry,
}

explore_summary_destroy :: proc(s: ^Explore_Summary) {
	if s == nil do return
	delete(s.trace)
	s^ = {}
}

// Autonomous blind thigmotactic wall-following exploration across the Dark Cave.
// Visits every safe reachable node, classifies every handle via whisker_probe_safe,
// refuses cliffs & unverified clocks pre-lift, and detects aliased continuations
// using frozen cbwa-v2.5 synthesize_counterexample_guard.
spider_explore_cave :: proc(
	port:        Blind_Cave_Port,
	mode:        Belay_Mode,
	mission_cap: cbwa.Irreversibility_Radius,
	sandbox_cap: cbwa.Irreversibility_Radius,
	bg:          ^Belay_Graph_Ctx,
	allocator := context.allocator,
) -> (sum: Explore_Summary) {
	sum.trace = make([dynamic]Tactile_Trace_Entry, 0, CAVE_ROOM_COUNT, allocator)
	visited: [CAVE_ROOM_COUNT]bool
	seen_ref_node: [CAVE_ROOM_COUNT]bool
	parent_portal_back: [CAVE_ROOM_COUNT]u8
	seq: u64 = 0

	// Helper DFS stack of (node_token, next_portal_idx, return_portal_idx)
	Frame :: struct {
		node:      u32,
		next_port: u8,
		ret_port:  u8,
	}
	stack: [CAVE_ROOM_COUNT]Frame
	sp := 0

	start := port.sense(port.ctx)
	visited[start.local_node_index] = true
	stack[sp] = Frame{node = start.local_node_index, next_port = 0, ret_port = max(u8)}
	sp += 1

	// Probe anchor node
	wrep0 := whisker_probe_safe(port, mission_cap)
	append(&sum.trace, Tactile_Trace_Entry{
		seq                = seq,
		node_token         = start.local_node_index,
		elasticity         = wrep0.elasticity,
		commutation        = wrep0.commutation,
		idempotence        = wrep0.idempotence,
		phase_skew_8_5     = wrep0.phase_skew.exact_ratio_8_5,
		cutoff_halted      = wrep0.cutoff_halted,
		local_tactile_bits = wrep0.baseline_bits,
		history_digest     = wrep0.history_digest,
		undo_cost          = wrep0.radius.undo_cost,
		remaining_window   = wrep0.radius.undo_window_ticks,
		effect_digest      = start.effect_digest,
	})
	seq += 1
	sum.visited_count += 1
	classify_tally(&sum, wrep0)

	for sp > 0 {
		fr := &stack[sp - 1]
		cur := port.sense(port.ctx)
		if fr.next_port >= cur.port_count {
			// Backtrack along verified return portal
			if fr.ret_port != max(u8) {
				_ = port.commit_step(port.ctx, Blind_Handle_Id(fr.ret_port), mode == .Enlarged_Cone_Belay)
			}
			sp -= 1
			continue
		}
		p_idx := fr.next_port
		fr.next_port += 1
		dst := cur.port_target_node[p_idx]
		if dst >= CAVE_ROOM_COUNT || visited[dst] do continue

		verdict := belay_evaluate_step(mode, cur, p_idx, mission_cap, sandbox_cap, bg, cur.step_tick)
		switch verdict {
		case .Refuse_Physical_Cliff:
			if !seen_ref_node[dst] {
				sum.refused_physical_cliffs += 1
				seen_ref_node[dst] = true
			}
			continue
		case .Refuse_TwoCell_Consult_Cliff:
			if !seen_ref_node[dst] {
				sum.refused_twocell_cliffs += 1
				seen_ref_node[dst] = true
			}
			continue
		case .Refuse_Clock_Unverified:
			if !seen_ref_node[dst] {
				sum.refused_unverified_clocks += 1
				seen_ref_node[dst] = true
			}
			continue
		case .Refuse_Phase_Skew_Exceeded, .Refuse_No_Retreat_Belay, .Refuse_Radius_Exceeded:
			continue
		case .Allow_Step:
			step := port.commit_step(port.ctx, Blind_Handle_Id(p_idx), mode == .Enlarged_Cone_Belay)
			if step.cliff_fired {
				sum.physical_trips = port.physical_trips(port.ctx)
				continue
			}
			if step.status != .Ok do continue
			visited[dst] = true
			// Find portal back to fr.node
			back_p := u8(max(u8))
			after := port.sense(port.ctx)
			for bp in 0..<int(after.port_count) {
				if after.port_target_node[bp] == fr.node {
					back_p = u8(bp)
					break
				}
			}
			parent_portal_back[dst] = back_p
			wrep := whisker_probe_safe(port, mission_cap)
			append(&sum.trace, Tactile_Trace_Entry{
				seq                = seq,
				node_token         = dst,
				elasticity         = wrep.elasticity,
				commutation        = wrep.commutation,
				idempotence        = wrep.idempotence,
				phase_skew_8_5     = wrep.phase_skew.exact_ratio_8_5,
				cutoff_halted      = wrep.cutoff_halted,
				local_tactile_bits = wrep.baseline_bits,
				history_digest     = wrep.history_digest,
				undo_cost          = wrep.radius.undo_cost,
				remaining_window   = wrep.radius.undo_window_ticks,
				effect_digest      = after.effect_digest,
			})
			seq += 1
			sum.visited_count += 1
			classify_tally(&sum, wrep)

			stack[sp] = Frame{node = dst, next_port = 0, ret_port = back_p}
			sp += 1
		}
	}

	sum.physical_trips = port.physical_trips(port.ctx)

	// Detect aliased continuation pocket via frozen cbwa-v2.5 synthesize_counterexample_guard
	// (identical present tactile signature, distinct history_digest -> .Historical_Continuation_Divergence)
	for i in 0..<len(sum.trace) {
		for j := i + 1; j < len(sum.trace); j += 1 {
			a := sum.trace[i]
			b := sum.trace[j]
			if a.local_tactile_bits == b.local_tactile_bits && a.history_digest != b.history_digest {
				cs := cbwa.cond_state_init(4)
				feat_vars := [1]u16{0}
				feat_bits := [1]u8{0}
				succ := [1]cbwa.Observed_Outcome{{
					sample_id      = a.seq + 1,
					source_id      = a.node_token,
					state_bits     = a.local_tactile_bits,
					observed_mask  = 0xFFFF_FFFF_FFFF_FFFF,
					outcome        = true,
					gen_id         = 1,
					causal_height  = u32(a.seq),
					history_digest = a.history_digest,
				}}
				ce := cbwa.Observed_Outcome{
					sample_id      = b.seq + 1,
					source_id      = b.node_token,
					state_bits     = b.local_tactile_bits,
					observed_mask  = 0xFFFF_FFFF_FFFF_FFFF,
					outcome        = false,
					gen_id         = 1,
					causal_height  = u32(b.seq),
					history_digest = b.history_digest,
				}
				syn := cbwa.synthesize_counterexample_guard(&cs, feat_vars[:], feat_bits[:], succ[:], ce, 1)
				if syn.status == .Missing_Distinction && syn.witness.origin_class == .Historical_Continuation_Divergence {
					sum.aliased_divergence_found = true
					sum.aliased_origin_class     = syn.witness.origin_class
				}
				cbwa.cond_state_destroy(&cs)
				break
			}
		}
		if sum.aliased_divergence_found do break
	}
	return sum
}

@(private)
classify_tally :: proc(sum: ^Explore_Summary, rep: Whisker_Report) {
	#partial switch rep.elasticity {
	case .Elastic:        sum.elastic_count += 1
	case .Plastic_Sticky: sum.plastic_count += 1
	}
	#partial switch rep.commutation {
	case .Commuting:          sum.commuting_count += 1
	case .NonCommuting_Hinge: sum.noncommuting_count += 1
	}
	#partial switch rep.idempotence {
	case .Idempotent_Toggle:       sum.toggle_count += 1
	case .Accumulator_Growing:     sum.accumulator_count += 1
	case .Cutoff_Boundary_Reached: sum.cutoff_halted_count += 1
	}
	if rep.phase_skew.exact_ratio_8_5 {
		sum.phase_skew_8_5_count += 1
	}
}

// ── Demand-Paged Cold-H Seal & 0-Payload Reopen (NB0-G6) ──────────────────────

Cold_Seal_Result :: struct {
	ok:                      bool,
	chunk_count:             u32,
	record_count:            u32,
	file_bytes:              u64,
	reopen_payload_bytes:    u64,
	reopen_payload_sha:      u64,
	replay_exact_match:      bool,
	envelope_size_bytes:     int,
	envelope_abi:            u32,
	envelope_digest:         [32]u8,
	cold_archive_digest:     [32]u8,
	max_live_handles:        u32,
	handoff_verdict:         cbwa.Handoff_Verdict,
}

@(private)
put_u16_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off]   = u8(v)
	dst[off+1] = u8(v >> 8)
}

@(private)
put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i * 8))
}

@(private)
put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0..<4 do dst[off+i] = u8(v >> uint(i * 8))
}

@(private)
get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u32) {
	for i in 0..<4 do v |= u32(src[off+i]) << uint(i * 8)
	return v
}

@(private)
get_u64_le :: #force_inline proc "contextless" (src: []u8, off: int) -> (v: u64) {
	for i in 0..<8 do v |= u64(src[off+i]) << uint(i * 8)
	return v
}

@(private)
nb_cluster_bit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
nb_encode_chunk_summary :: proc "contextless" (dst: []u8, c: ^mn.A007_Chunk_Meta) {
	put_u32_le(dst, 0, c.gen_index)
	put_u32_le(dst, 4, c.chunk_index)
	put_u64_le(dst, 8, c.first_seq)
	put_u32_le(dst, 16, c.record_count)
	put_u32_le(dst, 20, c.payload_len)
	put_u64_le(dst, 24, c.cluster_bloom)
}

@(private)
nb_chunk_summaries_from_image :: proc(image: []u8, gen_index: u32, first_seq: u64, dst: []mn.A007_Chunk_Meta) -> (count: int, ok: bool) {
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	if len(image) < hdr_total || get_u32_le(image, 8) != mn.A006_V2_WIRE_VERSION do return 0, false
	chunk_count := int(get_u32_le(image, 24))
	index_offset := int(get_u64_le(image, 32))
	if chunk_count > len(dst) || index_offset > len(image) || index_offset < hdr_total do return 0, false
	pos := hdr_total
	seen: u64 = 0
	for ci in 0..<chunk_count {
		if pos + int(mn.CHUNK_HEADER_BYTES) > index_offset do return 0, false
		h := image[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(get_u32_le(h, 16))
		rc := get_u32_le(h, 12)
		if plen <= 0 || pos + int(mn.CHUNK_HEADER_BYTES) + plen > index_offset do return 0, false
		c := &dst[ci]
		c.gen_index = gen_index
		c.chunk_index = u32(ci)
		c.first_seq = first_seq + seen
		c.record_count = rc
		c.payload_len = u32(plen)
		c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := image[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		actual: u32 = 0
		for at < len(payload) {
			r, n, s := mn.a006_v2_decode_record(payload[at:])
			if s != .Ok || n <= 0 || at + n > len(payload) do return 0, false
			c.cluster_bloom |= nb_cluster_bit(r.stratum_id, r.cluster_id)
			actual += 1
			at += n
		}
		if actual != rc do return 0, false
		seen += u64(rc)
		count += 1
		pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	return count, pos == index_offset && seen == u64(get_u32_le(image, 20))
}

@(private)
sha256_all :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:])
	return out
}

// Seals the tactile episode trace into a 4 KiB demand-paged mnemosyne-bc01 a007 Cold-H archive
// behind a 160-byte cbwa.Sealed_Gen_Envelope (0x0002_0500), reopens with 0 payload bytes,
// reads back demand-paged records, and verifies bit-exact replay!
cold_h_seal_and_verify_replay :: proc(
	dir:   string,
	trace: []Tactile_Trace_Entry,
) -> (res: Cold_Seal_Result) {
	if len(trace) == 0 do return res
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res

	records := make([]mn.A006_V2_Record, len(trace))
	defer delete(records)

	for ent, i in trace {
		r := &records[i]
		r.seq        = ent.seq
		r.kind       = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = 1
		r.cluster_id = 1
		// dim = 8 f64 slots -> body_len = 16 + 8*8 = 80 bytes
		dim := u16(8)
		r.body_len = 16 + dim * 8
		put_u16_le(r.body[:], 0, dim)
		// Store exact bit patterns as f64 bits (bit-exact lossless round-trip!)
		put_u64_le(r.body[:], 8,  transmute(u64)f64(ent.node_token))
		put_u64_le(r.body[:], 16, transmute(u64)f64(u32(ent.elasticity) | (u32(ent.commutation) << 8) | (u32(ent.idempotence) << 16)))
		put_u64_le(r.body[:], 24, transmute(u64)f64(1 if ent.phase_skew_8_5 else 0))
		put_u64_le(r.body[:], 32, transmute(u64)f64(1 if ent.cutoff_halted else 0))
		put_u64_le(r.body[:], 40, transmute(u64)f64(ent.local_tactile_bits & 0xFFFF_FFFF))
		put_u64_le(r.body[:], 48, transmute(u64)f64(ent.local_tactile_bits >> 32))
		put_u64_le(r.body[:], 56, transmute(u64)f64(ent.history_digest & 0xFFFF_FFFF))
		put_u64_le(r.body[:], 64, transmute(u64)f64(ent.history_digest >> 32))
		put_u64_le(r.body[:], 72, transmute(u64)f64(ent.undo_cost))
	}

	// Build provisional 4 KiB chunked image to compute exact frontier digest
	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 do delete(prov.bytes)
		return res
	}
	chunk_cnt := int(prov.bytes[24]) | (int(prov.bytes[25]) << 8) | (int(prov.bytes[26]) << 16) | (int(prov.bytes[27]) << 24)
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt))
	defer delete(chunks)
	nc, c_ok := nb_chunk_summaries_from_image(prov.bytes, 0, 0, chunks)
	delete(prov.bytes)
	if !c_ok || nc != chunk_cnt do return res

	summary := make([]u8, nc * mn.A007_MANIFEST_CHUNK_BYTES)
	defer delete(summary)
	for ci in 0..<nc {
		nb_encode_chunk_summary(summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES], &chunks[ci])
	}
	frontier := sha256_all(summary)

	built := mn.a006_v2_build_cold_image(records[:], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 do delete(built.bytes)
		return res
	}
	defer delete(built.bytes)

	cold_dig := sha256_all(built.bytes)
	gen_path := fmt.tprintf("%s\\gen_%04d.cold_H.bin", dir, 0)
	if os.write_entire_file(gen_path, built.bytes) != nil do return res

	gens := [1]mn.A007_Gen_Meta{{
		gen_id           = 1,
		first_seq        = 0,
		record_count     = u32(len(records)),
		chunk_start      = 0,
		chunk_count      = u32(nc),
		file_bytes       = u64(len(built.bytes)),
		_envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, m_err := mn.a007_manifest_build(gens[:], chunks[:nc], u64(len(records)), context.allocator)
	if m_err != .None do return res
	defer delete(man_bytes)
	man_path := fmt.tprintf("%s\\MANIFEST.active", dir)
	if os.write_entire_file(man_path, man_bytes) != nil do return res

	// Seal canonical 160-byte cbwa.Sealed_Gen_Envelope (ABI 0x0002_0500)
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(len(records)),
		max_causal_height            = u32(len(records)),
		live_root_count              = u32(len(records)),
		active_law_count             = 1,
		model_summary_digest         = frontier,
		proof_frontier_digest        = frontier,
		generation_state_digest      = cold_dig,
		declared_menu_digest         = frontier,
		cold_history_digest          = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok do return res
	hv_check := cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero)

	// Reopen via mnemosyne-bc01 a007 demand-paged reader -> MUST read 0 payload bytes!
	reader: mn.A007_Paged_Reader
	o_err := mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator)
	if o_err != .None do return res
	defer mn.a007_paged_close(&reader)

	reopen_payload := reader.telemetry.reopen_payload_bytes
	reopen_sha     := reader.telemetry.reopen_payload_sha_checks

	// Demand-page every chunk back & verify bit-exact replay against original trace!
	matched := 0
	for ci in 0..<u32(nc) {
		payload, r_err := mn.a007_paged_read_chunk(&reader, 0, ci)
		if r_err != .None do return res
		off := 0
		for off < len(payload) {
			dec, n_read, d_st := mn.a006_v2_decode_record(payload[off:])
			if d_st != .Ok || n_read <= 0 do return res
			idx := int(dec.seq)
			if idx < 0 || idx >= len(trace) do return res
			ent := trace[idx]
			nt  := u32(transmute(f64)get_u64_le(dec.body[:], 8))
			fl  := u32(transmute(f64)get_u64_le(dec.body[:], 16))
			sk  := u64(transmute(f64)get_u64_le(dec.body[:], 24))
			lo  := u64(transmute(f64)get_u64_le(dec.body[:], 40))
			hi  := u64(transmute(f64)get_u64_le(dec.body[:], 48))
			hlo := u64(transmute(f64)get_u64_le(dec.body[:], 56))
			hhi := u64(transmute(f64)get_u64_le(dec.body[:], 64))
			exp_fl := u32(ent.elasticity) | (u32(ent.commutation) << 8) | (u32(ent.idempotence) << 16)
			if nt == ent.node_token && fl == exp_fl && sk == (1 if ent.phase_skew_8_5 else 0) &&
				((hi << 32) | lo) == ent.local_tactile_bits &&
				((hhi << 32) | hlo) == ent.history_digest {
				matched += 1
			}
			off += n_read
		}
	}

	res = Cold_Seal_Result{
		ok                   = (matched == len(trace)) && (hv_check == .Ok) && (reopen_payload == 0),
		chunk_count          = u32(nc),
		record_count         = u32(len(records)),
		file_bytes           = u64(len(built.bytes)),
		reopen_payload_bytes = reopen_payload,
		reopen_payload_sha   = reopen_sha,
		replay_exact_match   = (matched == len(trace)),
		envelope_size_bytes  = cbwa.SEALED_GEN_ENVELOPE_BYTES,
		envelope_abi         = sealed.abi_version,
		envelope_digest      = sealed.envelope_digest,
		cold_archive_digest  = cold_dig,
		max_live_handles     = reader.telemetry.max_live_handles,
		handoff_verdict      = hv_check,
	}
	_ = fmt.tprintf("")
	return res
}
