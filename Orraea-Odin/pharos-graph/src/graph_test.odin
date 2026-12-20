package pharos_graph

import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"
import sub "../../pharos-substrate/src"

@(private)
traversal_checksum :: proc(r: ^Traversal_Result) -> u64 {
	mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
		return (h ~ v) * 1099511628211
	}
	h: u64 = 14695981039346656037
	h = mix(h, u64(len(r.seeds)))
	h = mix(h, u64(len(r.edges)))
	h = mix(h, u64(1 if r.truncated else 0))
	for e in r.edges {
		h = mix(h, e.src_stable_id)
		h = mix(h, e.dst_stable_id)
		h = mix(h, u64(e.kind))
		h = mix(h, u64(e.certainty))
		h = mix(h, e.primary_ev_id)
		h = mix(h, u64(e.depth))
	}
	return h
}

@(private)
path_checksum :: proc(p: ^Path_Result) -> u64 {
	mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
		return (h ~ v) * 1099511628211
	}
	h: u64 = 14695981039346656037
	h = mix(h, u64(1 if p.found else 0))
	h = mix(h, p.blocked_intermediate_count)
	h = mix(h, u64(len(p.hops)))
	for e in p.hops {
		h = mix(h, e.src_stable_id)
		h = mix(h, e.dst_stable_id)
		h = mix(h, u64(e.kind))
		h = mix(h, e.primary_ev_id)
		h = mix(h, u64(e.depth))
	}
	return h
}

// ── Gate P1: 1,000 Random Partition Edits vs Cold Rebuild (Bit-Exact Parity) ─

@(test)
test_gate_p1_incremental_csr_1000_edits_vs_cold_rebuild :: proc(t: ^testing.T) {
	NUM_PARTS :: 16
	SLOTS_PER_PART :: 12

	Part_State :: struct {
		active:   [SLOTS_PER_PART]bool,
		sid:      [SLOTS_PER_PART]u64,
		acl:      [SLOTS_PER_PART]u64,
		dst_slot: [SLOTS_PER_PART][2]u32, // global slot (0..TOTAL_SLOTS-1)
		dst_sid:  [SLOTS_PER_PART][2]u64, // exact target stable_id emitted when edge created
		edge_ok:  [SLOTS_PER_PART][2]bool,
		ev_id:    [SLOTS_PER_PART][2]u64,
	}

	states := make([]Part_State, NUM_PARTS)
	defer delete(states)

	rng: u64 = 0x517cc1b727220a95
	next_rand :: proc(s: ^u64) -> u64 {
		s^ += 0x9e3779b97f4a7c15
		z := s^
		z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
		z = (z ~ (z >> 27)) * 0x94d049bb133111eb
		return z ~ (z >> 31)
	}

	// Persistent name strings for deterministic symbol generation
	TOTAL_SLOTS :: NUM_PARTS * SLOTS_PER_PART
	names := make([]string, TOTAL_SLOTS)
	quals := make([]string, TOTAL_SLOTS)
	for g_id in 0 ..< TOTAL_SLOTS {
		names[g_id] = fmt.aprintf("sym_%d", g_id)
		quals[g_id] = fmt.aprintf("mod_%d::sym_%d", g_id / SLOTS_PER_PART, g_id)
	}
	defer {
		for n in names do delete(n)
		for q in quals do delete(q)
		delete(names)
		delete(quals)
	}

	// Build initial state across all 16 partitions
	next_sid: u64 = 1
	for p in 0 ..< NUM_PARTS {
		for k in 0 ..< SLOTS_PER_PART {
			states[p].active[k] = true
			states[p].sid[k] = next_sid
			next_sid += 1
			states[p].acl[k] = 0x1
		}
	}
	for p in 0 ..< NUM_PARTS {
		for k in 0 ..< SLOTS_PER_PART {
			d0 := (p * SLOTS_PER_PART + k + 1) % TOTAL_SLOTS
			d1 := (p * SLOTS_PER_PART + k + 17) % TOTAL_SLOTS
			states[p].dst_slot[k][0] = u32(d0)
			states[p].dst_slot[k][1] = u32(d1)
			states[p].dst_sid[k][0] = states[d0 / SLOTS_PER_PART].sid[d0 % SLOTS_PER_PART]
			states[p].dst_sid[k][1] = states[d1 / SLOTS_PER_PART].sid[d1 % SLOTS_PER_PART]
			states[p].edge_ok[k][0] = true
			states[p].edge_ok[k][1] = true
			states[p].ev_id[k][0] = u64(1000 + p * 100 + k * 2)
			states[p].ev_id[k][1] = u64(1001 + p * 100 + k * 2)
		}
	}

	build_cold_from_states :: proc(states: []Part_State, names, quals: []string) -> Pharos_Graph {
		c_nodes := make([dynamic]Cold_Node_Item, 0, TOTAL_SLOTS, context.temp_allocator)
		c_edges := make([dynamic]Cold_Edge_Item, 0, TOTAL_SLOTS * 2, context.temp_allocator)
		c_binds := make([dynamic]Partition_Input_Binding, 0, TOTAL_SLOTS * 2, context.temp_allocator)
		ev_buf  := make([dynamic]u32, 0, TOTAL_SLOTS * 2, context.temp_allocator)

		live_sids := make(map[u64]struct{}, TOTAL_SLOTS, context.temp_allocator)
		for p in 0 ..< NUM_PARTS {
			for k in 0 ..< SLOTS_PER_PART {
				if states[p].active[k] {
					gid := p * SLOTS_PER_PART + k
					live_sids[states[p].sid[k]] = {}
					append(&c_nodes, Cold_Node_Item{
						part_id = u32(p + 1),
						node    = Partition_Input_Node{
							stable_id = states[p].sid[k],
							acl_mask  = states[p].acl[k],
							name      = names[gid],
							qualified = quals[gid],
							kind      = 1,
							domain    = .Code_Symbol,
						},
					})
				}
			}
		}

		for p in 0 ..< NUM_PARTS {
			for k in 0 ..< SLOTS_PER_PART {
				if !states[p].active[k] do continue
				for j in 0 ..< 2 {
					if !states[p].edge_ok[k][j] do continue
					target_sid := states[p].dst_sid[k][j]
					if !(target_sid in live_sids) do continue
					bidx := u32(len(c_binds))
					append(&c_binds, Partition_Input_Binding{
						binding_id = states[p].ev_id[k][j],
						handle     = sub.Text_Handle{rev_id = 1, start_byte = 0, end_byte = 1},
						role       = .Call_Site,
					})
					e_pos := len(ev_buf)
					append(&ev_buf, bidx)
					append(&c_edges, Cold_Edge_Item{
						part_id = u32(p + 1),
						edge    = Partition_Input_Edge{
							src_stable_id = states[p].sid[k],
							dst_stable_id = target_sid,
							acl_mask      = states[p].acl[k],
							kind          = u16(j + 1),
							certainty     = .Compiler_Resolved,
							flags         = EDGE_FLAG_ACCEPTED,
							ev_indices    = ev_buf[e_pos : e_pos + 1],
						},
					})
				}
			}
		}
		return graph_cold_build(c_nodes[:], c_edges[:], c_binds[:], 1, DEFAULT_COMPACTION_POLICY)
	}

	g_inc := build_cold_from_states(states, names, quals)
	defer graph_destroy(&g_inc)

	sc1 := traversal_scratch_init(256, 2048); defer traversal_scratch_destroy(&sc1)
	sc2 := traversal_scratch_init(256, 2048); defer traversal_scratch_destroy(&sc2)
	r1  := traversal_result_init(); defer traversal_result_destroy(&r1)
	r2  := traversal_result_init(); defer traversal_result_destroy(&r2)
	p1  := path_result_init(); defer path_result_destroy(&p1)
	p2  := path_result_init(); defer path_result_destroy(&p2)

	verify_parity :: proc(
		t: ^testing.T,
		g_inc: ^Pharos_Graph,
		states: []Part_State,
		names, quals: []string,
		sc1, sc2: ^Traversal_Scratch,
		r1, r2: ^Traversal_Result,
		p1, p2: ^Path_Result,
		step: int,
	) {
		g_cold := build_cold_from_states(states, names, quals)
		defer graph_destroy(&g_cold)

		// Compare traversals across several active symbols & ACL masks
		for probe in 0 ..< 6 {
			gid := (step * 7 + probe * 31) % TOTAL_SLOTS
			dst_gid := (gid + 53) % TOTAL_SLOTS
			sym := quals[gid]
			to_sym := quals[dst_gid]
			acl := u64(0x1) if (probe % 2 == 0) else u64(0x3)

			for dir in ([3]Traversal_Direction{.Outgoing, .Incoming, .Both}) {
				pharos_call_graph(g_inc, sc1, r1, sym, dir, 3, 25, acl)
				pharos_call_graph(&g_cold, sc2, r2, sym, dir, 3, 25, acl)
				testing.expect_value(t, traversal_checksum(r1), traversal_checksum(r2))
			}

			pharos_references(g_inc, sc1, r1, sym, 50, acl)
			pharos_references(&g_cold, sc2, r2, sym, 50, acl)
			testing.expect_value(t, traversal_checksum(r1), traversal_checksum(r2))

			pharos_impact(g_inc, sc1, r1, sym, 4, 100, acl)
			pharos_impact(&g_cold, sc2, r2, sym, 4, 100, acl)
			testing.expect_value(t, traversal_checksum(r1), traversal_checksum(r2))

			pharos_shortest_path(g_inc, sc1, p1, sym, to_sym, 6, acl)
			pharos_shortest_path(&g_cold, sc2, p2, sym, to_sym, 6, acl)
			testing.expect_value(t, path_checksum(p1), path_checksum(p2))
		}
	}

	// Build temporary active map for updating outgoing edges cleanly when another part deletes/adds nodes
	in_nodes := make([dynamic]Partition_Input_Node, 0, SLOTS_PER_PART)
	in_edges := make([dynamic]Partition_Input_Edge, 0, SLOTS_PER_PART * 2)
	in_binds := make([dynamic]Partition_Input_Binding, 0, SLOTS_PER_PART * 2)
	ev_pool  := make([dynamic]u32, 0, SLOTS_PER_PART * 2)
	defer {
		delete(in_nodes); delete(in_edges); delete(in_binds); delete(ev_pool)
	}

	for step in 1 ..= 1000 {
		pid := int(next_rand(&rng) % NUM_PARTS)
		for k in 0 ..< SLOTS_PER_PART {
			if (next_rand(&rng) % 25) == 0 {
				if states[pid].active[k] {
					states[pid].active[k] = false
				} else {
					states[pid].active[k] = true
					states[pid].sid[k] = next_sid
					next_sid += 1
				}
			}
			states[pid].acl[k] = 0x1 if (next_rand(&rng) % 4) != 0 else 0x2
			d0 := int(next_rand(&rng) % TOTAL_SLOTS)
			d1 := int(next_rand(&rng) % TOTAL_SLOTS)
			states[pid].dst_slot[k][0] = u32(d0)
			states[pid].dst_slot[k][1] = u32(d1)
			states[pid].dst_sid[k][0] = states[d0 / SLOTS_PER_PART].sid[d0 % SLOTS_PER_PART]
			states[pid].dst_sid[k][1] = states[d1 / SLOTS_PER_PART].sid[d1 % SLOTS_PER_PART]
			states[pid].edge_ok[k][0] = (next_rand(&rng) % 5) != 0
			states[pid].edge_ok[k][1] = (next_rand(&rng) % 5) != 0
			states[pid].ev_id[k][0] = u64(step * 1000 + k * 2)
			states[pid].ev_id[k][1] = u64(step * 1000 + k * 2 + 1)
		}

		clear(&in_nodes); clear(&in_edges); clear(&in_binds); clear(&ev_pool)
		for k in 0 ..< SLOTS_PER_PART {
			if !states[pid].active[k] do continue
			gid := pid * SLOTS_PER_PART + k
			append(&in_nodes, Partition_Input_Node{
				stable_id = states[pid].sid[k],
				acl_mask  = states[pid].acl[k],
				name      = names[gid],
				qualified = quals[gid],
				kind      = 1,
				domain    = .Code_Symbol,
			})
		}
		for k in 0 ..< SLOTS_PER_PART {
			if !states[pid].active[k] do continue
			for j in 0 ..< 2 {
				if !states[pid].edge_ok[k][j] do continue
				dst := int(states[pid].dst_slot[k][j])
				if !states[dst / SLOTS_PER_PART].active[dst % SLOTS_PER_PART] do continue
				bidx := u32(len(in_binds))
				append(&in_binds, Partition_Input_Binding{
					binding_id = states[pid].ev_id[k][j],
					handle     = sub.Text_Handle{rev_id = 1, start_byte = 0, end_byte = 1},
					role       = .Call_Site,
				})
				epos := len(ev_pool)
				append(&ev_pool, bidx)
				append(&in_edges, Partition_Input_Edge{
					src_stable_id = states[pid].sid[k],
					dst_stable_id = states[pid].dst_sid[k][j],
					acl_mask      = states[pid].acl[k],
					kind          = u16(j + 1),
					certainty     = .Compiler_Resolved,
					flags         = EDGE_FLAG_ACCEPTED,
					ev_indices    = ev_pool[epos : epos + 1],
				})
			}
		}

		pharos_replace_partition(&g_inc, u32(pid + 1), in_nodes[:], in_edges[:], in_binds[:])
		if step % 200 == 0 {
			verify_parity(t, &g_inc, states, names, quals, &sc1, &sc2, &r1, &r2, &p1, &p2, step)
		}
	}

	pharos_compact(&g_inc)
	testing.expect(t, g_inc.compaction_count >= 1, "compacted during 1000 edits")
	verify_parity(t, &g_inc, states, names, quals, &sc1, &sc2, &r1, &r2, &p1, &p2, 1001)
}

// ── Gate P2: Pre-Traversal ACL, blocked_intermediate_count & 2000-Mask Fuzz ──

@(test)
test_gate_p2_pre_traversal_acl_and_fuzz_2000 :: proc(t: ^testing.T) {
	// Exact Foundry restricted-intermediate fixture:
	//   GatewayRouter::handle -> RestrictedSecretGate::verify_token -> PharosEngine::query (ACL 0x2)
	//   GatewayRouter::handle -> PolicyFilter::allow -> PharosEngine::query               (ACL 0x1)
	//   RestrictedOnlyStart   -> RestrictedSecretGate::verify_token -> RestrictedOnlyEnd  (no alt path)
	binds := [1]Partition_Input_Binding{{
		binding_id = 9001,
		handle     = sub.Text_Handle{rev_id = 1, start_byte = 0, end_byte = 10},
		role       = .Call_Site,
	}}
	ev0 := [1]u32{0}

	nodes := [6]Cold_Node_Item{
		{part_id = 1, node = Partition_Input_Node{stable_id = 1, acl_mask = 0x3, name = "handle", qualified = "GatewayRouter::handle", domain = .Code_Symbol}},
		{part_id = 2, node = Partition_Input_Node{stable_id = 2, acl_mask = 0x2, name = "verify_token", qualified = "RestrictedSecretGate::verify_token", domain = .Code_Symbol}},
		{part_id = 3, node = Partition_Input_Node{stable_id = 3, acl_mask = 0x3, name = "allow", qualified = "PolicyFilter::allow", domain = .Code_Symbol}},
		{part_id = 4, node = Partition_Input_Node{stable_id = 4, acl_mask = 0x3, name = "query", qualified = "PharosEngine::query", domain = .Code_Symbol}},
		{part_id = 5, node = Partition_Input_Node{stable_id = 5, acl_mask = 0x3, name = "r_start", qualified = "RestrictedOnlyStart::run", domain = .Code_Symbol}},
		{part_id = 6, node = Partition_Input_Node{stable_id = 6, acl_mask = 0x3, name = "r_end", qualified = "RestrictedOnlyEnd::fin", domain = .Code_Symbol}},
	}
	edges := [6]Cold_Edge_Item{
		{part_id = 1, edge = Partition_Input_Edge{src_stable_id = 1, dst_stable_id = 2, acl_mask = 0x3, kind = 1, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:]}},
		{part_id = 2, edge = Partition_Input_Edge{src_stable_id = 2, dst_stable_id = 4, acl_mask = 0x2, kind = 1, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:]}},
		{part_id = 1, edge = Partition_Input_Edge{src_stable_id = 1, dst_stable_id = 3, acl_mask = 0x3, kind = 1, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:]}},
		{part_id = 3, edge = Partition_Input_Edge{src_stable_id = 3, dst_stable_id = 4, acl_mask = 0x3, kind = 1, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:]}},
		{part_id = 5, edge = Partition_Input_Edge{src_stable_id = 5, dst_stable_id = 2, acl_mask = 0x3, kind = 1, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:]}},
		{part_id = 2, edge = Partition_Input_Edge{src_stable_id = 2, dst_stable_id = 6, acl_mask = 0x2, kind = 1, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:]}},
	}

	g := graph_cold_build(nodes[:], edges[:], binds[:], 1)
	defer graph_destroy(&g)

	sc := traversal_scratch_init(64, 512); defer traversal_scratch_destroy(&sc)
	res := traversal_result_init(); defer traversal_result_destroy(&res)
	pr  := path_result_init(); defer path_result_destroy(&pr)

	acl_restricted: u64 = 0x1

	// Restricted seed invisible
	seeds := make([dynamic]u32, 0, 8); defer delete(seeds)
	resolve_seeds_authorized(&g, &sc, "RestrictedSecretGate::verify_token", acl_restricted, &seeds)
	testing.expect_value(t, len(seeds), 0)

	// Alternate authorized path succeeds; restricted intermediate counted cleanly & skipped
	pharos_shortest_path(&g, &sc, &pr, "GatewayRouter::handle", "PharosEngine::query", 6, acl_restricted)
	testing.expect(t, pr.found, "authorized alt path succeeds")
	testing.expect_value(t, len(pr.hops), 2)
	testing.expect_value(t, pr.hops[0].dst_name, "allow")
	testing.expect_value(t, pr.hops[1].dst_name, "query")
	testing.expect_value(t, pr.blocked_intermediate_count, u64(1))

	// When only restricted path exists, found == false and blocked_intermediate_count >= 1
	pharos_shortest_path(&g, &sc, &pr, "RestrictedOnlyStart::run", "RestrictedOnlyEnd::fin", 6, acl_restricted)
	testing.expect(t, !pr.found, "only restricted path blocked")
	testing.expect(t, pr.blocked_intermediate_count >= 1, "blocked count recorded")

	// call_graph, references, impact never expose restricted node (stable_id == 2)
	pharos_call_graph(&g, &sc, &res, "GatewayRouter::handle", .Outgoing, 3, 50, acl_restricted)
	for e in res.edges {
		testing.expect(t, e.dst_stable_id != 2 && e.src_stable_id != 2, "0 restricted nodes in call_graph")
	}
	pharos_references(&g, &sc, &res, "PharosEngine::query", 50, acl_restricted)
	testing.expect_value(t, len(res.edges), 1)
	testing.expect_value(t, res.edges[0].src_name, "allow")
	pharos_impact(&g, &sc, &res, "PharosEngine::query", 4, 50, acl_restricted)
	for e in res.edges {
		testing.expect(t, e.src_stable_id != 2 && e.dst_stable_id != 2, "0 restricted nodes in impact")
	}

	// 2,000 random 64-bit principal_acl fuzz masks vs independent linear edge-scan oracle
	rng: u64 = 0xfeedfacecafebeef
	next64 :: proc(s: ^u64) -> u64 {
		s^ ~= s^ << 13
		s^ ~= s^ >> 7
		s^ ~= s^ << 17
		return s^
	}

	F_N :: 24
	f_nodes := make([]Cold_Node_Item, F_N); defer delete(f_nodes)
	f_names := make([]string, F_N); defer { for s in f_names do delete(s); delete(f_names) }
	for i in 0 ..< F_N {
		f_names[i] = fmt.aprintf("fuzz_n_%d", i)
		f_nodes[i] = Cold_Node_Item{
			part_id = u32(i + 1),
			node = Partition_Input_Node{
				stable_id = u64(100 + i),
				acl_mask  = next64(&rng) | 0x1,
				name      = f_names[i],
				qualified = f_names[i],
				domain    = .Code_Symbol,
			},
		}
	}
	F_E :: 64
	f_edges := make([]Cold_Edge_Item, F_E); defer delete(f_edges)
	for i in 0 ..< F_E {
		s := i % F_N
		d := int(next64(&rng) % F_N)
		f_edges[i] = Cold_Edge_Item{
			part_id = u32(s + 1),
			edge = Partition_Input_Edge{
				src_stable_id = u64(100 + s),
				dst_stable_id = u64(100 + d),
				acl_mask      = f_nodes[s].node.acl_mask & f_nodes[d].node.acl_mask,
				kind          = 1,
				certainty     = .Compiler_Resolved,
				flags         = EDGE_FLAG_ACCEPTED,
				ev_indices    = ev0[:],
			},
		}
	}
	gf := graph_cold_build(f_nodes, f_edges, binds[:], 2)
	defer graph_destroy(&gf)

	for iter in 0 ..< 2000 {
		mask := next64(&rng)
		seed_i := iter % F_N
		seed_sym := f_names[seed_i]
		pharos_call_graph(&gf, &sc, &res, seed_sym, .Outgoing, 1, 500, mask)

		// Independent linear oracle for depth-1 authorized distinct dst edges from seed_i
		seed_auth := (gf.nodes[seed_i].acl_mask & mask) != 0
		oracle_cnt := 0
		if seed_auth {
			seen_dst := make(map[u32]struct{}, 16, context.temp_allocator)
			for ce, eid in gf.out_edges {
				if gf.edge_sources[eid] == u32(seed_i) {
					if (ce.acl_mask & mask) != 0 && (gf.nodes[ce.target].acl_mask & mask) != 0 {
						if !(ce.target in seen_dst) {
							seen_dst[ce.target] = {}
							oracle_cnt += 1
						}
					}
				}
			}
		}
		testing.expect_value(t, len(res.edges), oracle_cnt)
		for e in res.edges {
			testing.expect(t, (gf.nodes[e.src_idx].acl_mask & mask) != 0 && (gf.nodes[e.dst_idx].acl_mask & mask) != 0, "no ACL leak")
		}
		free_all(context.temp_allocator)
	}
}

// ── Gate P3: 15 Narrative Tables, Multi-Span Evidence & Lazy Excerpts ────────

@(test)
test_gate_p3_15_narrative_tables_and_lazy_excerpts :: proc(t: ^testing.T) {
	raw_v1 := "UNIQUE_RAW_SNIPPET_MARKER: Captain Aria inspected the northern spire. Later, Mira joined Aria inside the archive."
	raw_v2 := "Captain Aria inspected the eastern spire instead."

	st := sub.source_table_init(); defer sub.source_table_destroy(&st)
	rev1, d1, _ := sub.source_put_revision(&st, 1, transmute([]u8)raw_v1)

	g := graph_init(42); defer graph_destroy(&g)
	g.vault_epoch = 7
	g.bc1_commit_id = d1

	// Create multi-span non-contiguous bindings (3 bindings on Entity Aria, 1 on Mira, 1 on Candidate)
	s_aria1 := u32(strings.index(raw_v1, "Captain Aria"))
	s_aria2 := u32(strings.index(raw_v1, "northern spire"))
	s_aria3 := u32(strings.index(raw_v1, "Aria inside"))
	s_mira  := u32(strings.index(raw_v1, "Mira joined"))

	b0 := graph_add_evidence_binding(&g, 501, sub.Text_Handle{rev_id = rev1, start_byte = s_aria1, end_byte = s_aria1 + 12}, 10, "primary mention", 0.99, .Mention)
	b1 := graph_add_evidence_binding(&g, 502, sub.Text_Handle{rev_id = rev1, start_byte = s_aria2, end_byte = s_aria2 + 14}, 11, "inspector witness", 0.95, .Inspector)
	b2 := graph_add_evidence_binding(&g, 503, sub.Text_Handle{rev_id = rev1, start_byte = s_aria3, end_byte = s_aria3 + 4}, 12, "provenance confirmation", 0.98, .Provenance)
	b3 := graph_add_evidence_binding(&g, 504, sub.Text_Handle{rev_id = rev1, start_byte = s_mira, end_byte = s_mira + 11}, 13, "mira cue", 0.92, .Cue_Span)
	b4 := graph_add_evidence_binding(&g, 505, sub.Text_Handle{rev_id = rev1, start_byte = s_mira, end_byte = s_mira + 4}, 14, "candidate hypothesis", 0.61, .Premise)

	// Populate all 15 PHXGG sections
	narrative_add_document(&g, 1, "foxglove://doc/aria", u32(len(raw_v1)), 1, 2, 1, 2, 2, 1, 1)
	narrative_add_chunk(&g, Chunk_Record{id = 10, content_hash = 0xAA, start = 0, end = u32(len(raw_v1)), sentence_end = 2, token_count = 16})
	narrative_add_sentence(&g, Sentence_Record{id = 100, content_hash = 0xBB, start = 0, end = 69, token_count = 10, quality = 100})
	narrative_add_span(&g, 200, 0xCC, "clause_1", 27, 69, 0, 0, 1, 8, 1, 0)

	aria_binds := [3]u32{b0, b1, b2}
	mira_binds := [1]u32{b3}
	narrative_add_entity(&g, 1001, "Aria", "Character", 2, 1, 0x1, aria_binds[:])
	narrative_add_entity(&g, 1002, "Mira", "Character", 1, 1, 0x1, mira_binds[:])

	narrative_add_mention(&g, Mention_Record{id = 1, entity_id = 1001, evidence_id = 501, chunk_id = 10, start = s_aria1, end = s_aria1 + 12, confidence_bits = transmute(u32)f32(0.99)})
	narrative_add_evidence(&g, Evidence_Record{id = 501, entity_id = 1001, chunk_id = 10, start = s_aria1, end = s_aria1 + 12})
	narrative_add_accepted_edge(&g, Accepted_Edge_Record{id = 700, source_id = 1002, target_id = 1001, evidence_id = 504, weight_bits = transmute(u32)f32(0.92), relation = 11})

	cand_hash: [32]u8
	cand_hash[0] = 0x42
	narrative_add_candidate_edge(&g, Candidate_Edge_Record{candidate_id = cand_hash, source_id = 1001, target_id = 1002, premise_start = s_mira, premise_end = s_mira + 4, relation = 12, evidence_id = 505})
	narrative_add_adjudication(&g, Adjudication_Record{candidate_id = cand_hash, entailment_bits = transmute(u32)f32(0.61), label = 1})
	narrative_add_decision(&g, 801, cand_hash, "awaiting second witness", 1, 1)
	narrative_add_capability(&g, "pharos_eyes", "pharos-eyes-a010", 1, 1)
	narrative_add_identity(&g, "pharos-graph", "odin-dev-2026-12", d1, d1)
	narrative_add_stage_receipt(&g, "ingest_narrative", 1, 0, 420, 2)

	// No zero provenance/evidence gaps!
	m_ent, m_cand, m_acc := narrative_audit_no_zero_refs(&g)
	testing.expect_value(t, m_ent, u32(0))
	testing.expect_value(t, m_cand, u32(0))
	testing.expect_value(t, m_acc, u32(0))

	narrative_project_to_csr(&g, 1, 0xFF)
	_ = b4

	// Candidate edges segregated unless include_candidates = true
	sc := traversal_scratch_init(64, 512); defer traversal_scratch_destroy(&sc)
	res := traversal_result_init(); defer traversal_result_destroy(&res)

	pharos_call_graph(&g, &sc, &res, "Aria", .Outgoing, 1, 50, 0xFF, false)
	testing.expect_value(t, len(res.edges), 0) // Candidate edge Aria->Mira excluded!

	pharos_call_graph(&g, &sc, &res, "Aria", .Outgoing, 1, 50, 0xFF, true)
	testing.expect_value(t, len(res.edges), 1) // Candidate edge included when requested!

	pharos_call_graph(&g, &sc, &res, "Aria", .Outgoing, 2, 50, 0xFF, true)
	testing.expect_value(t, len(res.edges), 2) // Depth-2 cycle Aria->Mira->Aria!

	// Lazy multi-span inspection on Aria node (3 bindings!)
	aria_idx := g.stable_to_idx[1001]
	insp := make([dynamic]Inspected_Span, 0, 8); defer delete(insp)
	pharos_inspect_node_evidence(&g, &st, aria_idx, &insp, .Require_Current, true)
	testing.expect_value(t, len(insp), 3)
	testing.expect_value(t, string(insp[0].text), "Captain Aria")
	testing.expect_value(t, string(insp[1].text), "northern spire")
	testing.expect_value(t, string(insp[2].text), "Aria")

	// Snippet-free check inside PHGX01 binary wire
	wire := phgx_to_bytes(&g, d1)
	defer delete(wire)
	testing.expect(t, !strings.contains(string(wire[:]), "UNIQUE_RAW_SNIPPET_MARKER"), "wire file 100% snippet-free")

	// Superseding rev1 -> Stale under Require_Current, Ok under Allow_Historical; Withdrawal -> Withdrawn
	rev2, _, _ := sub.source_put_revision(&st, 1, transmute([]u8)raw_v2)
	_ = rev2
	pharos_inspect_node_evidence(&g, &st, aria_idx, &insp, .Require_Current, false)
	testing.expect_value(t, insp[0].status, sub.Resolve_Status.Stale)
	pharos_inspect_node_evidence(&g, &st, aria_idx, &insp, .Allow_Historical, false)
	testing.expect_value(t, insp[0].status, sub.Resolve_Status.Ok)

	sub.source_withdraw_revision(&st, rev1)
	pharos_inspect_node_evidence(&g, &st, aria_idx, &insp, .Allow_Historical, false)
	testing.expect_value(t, insp[0].status, sub.Resolve_Status.Withdrawn)
}

// ── Gate P4: "PHGX01" Corruption Matrix & Zero-Alloc Traversal ───────────────

Counting_Alloc_State :: struct {
	backing:  mem.Allocator,
	allocs:   u64,
	reallocs: u64,
	bytes:    u64,
}

p4_counting_proc :: proc(
	allocator_data: rawptr,
	mode:           mem.Allocator_Mode,
	size:           int,
	alignment:      int,
	old_memory:     rawptr,
	old_size:       int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	st := (^Counting_Alloc_State)(allocator_data)
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		st.allocs += 1
		st.bytes += u64(size)
	case .Resize, .Resize_Non_Zeroed:
		st.reallocs += 1
		st.bytes += u64(size)
	case .Free, .Free_All, .Query_Features, .Query_Info:
	}
	return st.backing.procedure(st.backing.data, mode, size, alignment, old_memory, old_size, location)
}

@(test)
test_gate_p4_phgx_wire_corruption_and_zero_alloc_traversal :: proc(t: ^testing.T) {
	binds := [1]Partition_Input_Binding{{
		binding_id = 777,
		handle     = sub.Text_Handle{rev_id = 1, start_byte = 0, end_byte = 5},
		reason     = "call site",
		confidence = 1.0,
		role       = .Call_Site,
	}}
	ev0 := [1]u32{0}

	N :: 32
	nodes := make([]Cold_Node_Item, N); defer delete(nodes)
	n_strs := make([]string, N); defer { for s in n_strs do delete(s); delete(n_strs) }
	for i in 0 ..< N {
		n_strs[i] = fmt.aprintf("fn_%d", i)
		nodes[i] = Cold_Node_Item{
			part_id = u32((i / 4) + 1),
			node = Partition_Input_Node{
				stable_id = u64(i + 1),
				acl_mask  = 0xFF,
				name      = n_strs[i],
				qualified = n_strs[i],
				kind      = 1,
				domain    = .Code_Symbol,
				ev_indices = ev0[:],
			},
		}
	}
	edges := make([]Cold_Edge_Item, N * 2); defer delete(edges)
	for i in 0 ..< N {
		edges[i*2] = Cold_Edge_Item{
			part_id = u32((i / 4) + 1),
			edge = Partition_Input_Edge{
				src_stable_id = u64(i + 1),
				dst_stable_id = u64(((i + 1) % N) + 1),
				acl_mask      = 0xFF, kind = 1, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:],
			},
		}
		edges[i*2 + 1] = Cold_Edge_Item{
			part_id = u32((i / 4) + 1),
			edge = Partition_Input_Edge{
				src_stable_id = u64(i + 1),
				dst_stable_id = u64(((i + 5) % N) + 1),
				acl_mask      = 0xFF, kind = 2, certainty = .Compiler_Resolved, flags = EDGE_FLAG_ACCEPTED, ev_indices = ev0[:],
			},
		}
	}

	g := graph_cold_build(nodes, edges, binds[:], 99)
	defer graph_destroy(&g)
	g.vault_epoch = 12345
	g.bc1_commit_id[0] = 0xAB
	g.env_digest[0] = 0xCD

	wire := phgx_to_bytes(&g, {})
	defer delete(wire)

	g_loaded, err := phgx_from_bytes_checked(wire[:])
	testing.expect_value(t, err, PHGX_Error.None)
	defer graph_destroy(&g_loaded)
	testing.expect_value(t, g_loaded.generation_id, u64(99))
	testing.expect_value(t, g_loaded.vault_epoch, u64(12345))
	testing.expect_value(t, g_loaded.live_nodes, u32(N))
	testing.expect_value(t, g_loaded.live_edges, u32(N * 2))

	sc := traversal_scratch_init(64, 2048); defer traversal_scratch_destroy(&sc)
	r1 := traversal_result_init(); defer traversal_result_destroy(&r1)
	r2 := traversal_result_init(); defer traversal_result_destroy(&r2)
	pharos_call_graph(&g, &sc, &r1, "fn_0", .Both, 4, 200, 0xFF)
	pharos_call_graph(&g_loaded, &sc, &r2, "fn_0", .Both, 4, 200, 0xFF)
	testing.expect_value(t, traversal_checksum(&r1), traversal_checksum(&r2))

	// 10 distinct corruption rejections
	// 1. Truncated
	_, e1 := phgx_from_bytes_checked(wire[:16])
	testing.expect_value(t, e1, PHGX_Error.Truncated)

	// Make mutable scratch wire copy helper
	bad := make([]u8, len(wire)); defer delete(bad)

	// 2. Bad magic
	copy(bad, wire[:]); bad[0] = 'X'
	_, e2 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e2, PHGX_Error.Bad_Magic)

	// 3. Bad version
	copy(bad, wire[:]); bad[8] = 99
	_, e3 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e3, PHGX_Error.Bad_Version)

	// 4. Bad total length
	copy(bad, wire[:]); bad[24] ~= 1
	_, e4 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e4, PHGX_Error.Bad_Total_Length)

	// 5. Flipped bit in header -> Bad_Generation_Hash
	copy(bad, wire[:]); bad[32] ~= 0x01 // generation_id bit
	_, e5 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e5, PHGX_Error.Bad_Generation_Hash)

	// 6. Flipped bit inside last section payload -> Bad_Section_Hash
	copy(bad, wire[:]); bad[len(bad) - 10] ~= 0x80
	_, e6 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e6, PHGX_Error.Bad_Section_Hash)

	// Helper to re-seal generation_hash & verify structural checks AFTER hashes pass!
	hdr_size := size_of(PHGX_Header)
	tbl_len := int(wire[16]) * size_of(PHGX_Section_Desc) // section_count <= 255
	reseal_meta :: proc(buf: []u8, hdr_sz, tbl_sz: int) {
		meta := make([]u8, hdr_sz + tbl_sz, context.temp_allocator)
		copy(meta, buf[:hdr_sz + tbl_sz])
		for z in hdr_sz - 32 ..< hdr_sz do meta[z] = 0
		gh := sub.blake3_hash(meta)
		copy(buf[hdr_sz - 32 : hdr_sz], gh[:])
	}

	// 7. Unaligned section offset (reseal header so alignment error triggers directly!)
	copy(bad, wire[:])
	bad[hdr_size + 8] |= 1 // offset lsb = 1 -> unaligned
	reseal_meta(bad, hdr_size, tbl_len)
	_, e7 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e7, PHGX_Error.Bad_Section_Alignment)

	// 8. Mismatched count * record_size (record_size or count tweaked)
	copy(bad, wire[:])
	bad[hdr_size + 24] ~= 1 // count lsb toggled
	reseal_meta(bad, hdr_size, tbl_len)
	_, e8 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e8, PHGX_Error.Bad_Section_Record_Size)

	// 9. Corrupt OutOffsets monotonicity directly with re-sealed hashes
	out_off_desc_idx := -1
	for i in 0 ..< int(wire[16]) {
		k := (^PHGX_Section_Desc)(&wire[hdr_size + i * size_of(PHGX_Section_Desc)])
		if k.kind == u16(PHGX_Section_Kind.OutOffsets) {
			out_off_desc_idx = i
			break
		}
	}
	testing.expect(t, out_off_desc_idx >= 0, "found OutOffsets section")
	copy(bad, wire[:])
	desc_ptr := (^PHGX_Section_Desc)(&bad[hdr_size + out_off_desc_idx * size_of(PHGX_Section_Desc)])
	(^u32)(&bad[desc_ptr.offset + 4])^ = 999_999 // non-monotonic!
	sh := sub.blake3_hash(bad[desc_ptr.offset : desc_ptr.offset + desc_ptr.length])
	copy(desc_ptr.hash[:], sh[:])
	reseal_meta(bad, hdr_size, tbl_len)
	_, e9 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e9, PHGX_Error.Bad_CSR_Offsets)

	// 10. Out-of-range edge.target directly with re-sealed hashes
	out_edges_desc_idx := -1
	for i in 0 ..< int(wire[16]) {
		k := (^PHGX_Section_Desc)(&wire[hdr_size + i * size_of(PHGX_Section_Desc)])
		if k.kind == u16(PHGX_Section_Kind.OutEdges) {
			out_edges_desc_idx = i
			break
		}
	}
	testing.expect(t, out_edges_desc_idx >= 0, "found OutEdges section")
	copy(bad, wire[:])
	ed_ptr := (^PHGX_Section_Desc)(&bad[hdr_size + out_edges_desc_idx * size_of(PHGX_Section_Desc)])
	(^CSR_Edge)(&bad[ed_ptr.offset]).target = 999999
	sh2 := sub.blake3_hash(bad[ed_ptr.offset : ed_ptr.offset + ed_ptr.length])
	copy(ed_ptr.hash[:], sh2[:])
	reseal_meta(bad, hdr_size, tbl_len)
	_, e10 := phgx_from_bytes_checked(bad)
	testing.expect_value(t, e10, PHGX_Error.Bad_Edge_Target)

	// Zero steady-state allocations over 100 unseen traversal queries!
	pr := path_result_init(); defer path_result_destroy(&pr)
	pharos_call_graph(&g_loaded, &sc, &r1, "fn_0", .Both, 4, 200, 0xFF)
	pharos_shortest_path(&g_loaded, &sc, &pr, "fn_0", "fn_16", 6, 0xFF)
	pharos_impact(&g_loaded, &sc, &r1, "fn_5", 4, 200, 0xFF)

	cstate := Counting_Alloc_State{backing = context.allocator}
	old_alloc := context.allocator
	context.allocator = mem.Allocator{procedure = p4_counting_proc, data = &cstate}
	for iter in 0 ..< 100 {
		s1 := n_strs[iter % N]
		s2 := n_strs[(iter + 13) % N]
		pharos_call_graph(&g_loaded, &sc, &r1, s1, .Outgoing, 3, 200, 0xFF)
		pharos_shortest_path(&g_loaded, &sc, &pr, s1, s2, 6, 0xFF)
		pharos_impact(&g_loaded, &sc, &r1, s2, 4, 200, 0xFF)
	}
	context.allocator = old_alloc
	testing.expect_value(t, cstate.allocs, u64(0))
	testing.expect_value(t, cstate.reallocs, u64(0))
	testing.expect_value(t, cstate.bytes, u64(0))
}
