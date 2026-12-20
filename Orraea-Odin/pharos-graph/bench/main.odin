package main

import "core:fmt"
import "core:time"
import pg  "pharos_graph:."
import sub "../../pharos-substrate/src"

FOUNDRY_NODES :: 153_194
FOUNDRY_EDGES :: 2_619_977
FOUNDRY_PARTS :: 6_404

R05_NODES :: 5_497
R05_EDGES :: 6_855

next_u64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9e3779b97f4a7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

build_string_pool :: proc(count: int, prefix: string) -> ([]string, []u8) {
	// Pre-allocate one contiguous byte arena for 153k names/qualifieds to keep bench setup clean
	arena := make([]u8, count * 20)
	strs := make([]string, count)
	off := 0
	for i in 0 ..< count {
		s := fmt.bprintf(arena[off : off + 20], "%s_%d", prefix, i)
		strs[i] = s
		off += len(s)
	}
	return strs, arena
}

main :: proc() {
	// ── G1: Prepare exact 153,194 nodes, 2,619,977 edges, 6,404 partitions ──
	names, name_arena := build_string_pool(FOUNDRY_NODES, "sym"); defer { delete(names); delete(name_arena) }
	quals, qual_arena := build_string_pool(FOUNDRY_NODES, "crate::m::sym"); defer { delete(quals); delete(qual_arena) }

	c_binds := [4]pg.Partition_Input_Binding{
		{binding_id = 1, handle = sub.Text_Handle{rev_id = 1, start_byte = 0, end_byte = 32}, confidence = 1.0, role = .Definition},
		{binding_id = 2, handle = sub.Text_Handle{rev_id = 1, start_byte = 32, end_byte = 64}, confidence = 0.98, role = .Call_Site},
		{binding_id = 3, handle = sub.Text_Handle{rev_id = 1, start_byte = 64, end_byte = 96}, confidence = 0.95, role = .Reference},
		{binding_id = 4, handle = sub.Text_Handle{rev_id = 1, start_byte = 96, end_byte = 128}, confidence = 0.99, role = .Provenance},
	}
	ev0 := [1]u32{0}
	ev1 := [1]u32{1}

	c_nodes := make([]pg.Cold_Node_Item, FOUNDRY_NODES); defer delete(c_nodes)
	for i in 0 ..< FOUNDRY_NODES {
		pid := u32((i % FOUNDRY_PARTS) + 1)
		// Every 50th node requires ACL bit 0x2 for realistic mixed-ACL path blocking
		acl: u64 = 0x2 if (i % 50 == 17) else 0x3
		c_nodes[i] = pg.Cold_Node_Item{
			part_id = pid,
			node = pg.Partition_Input_Node{
				stable_id  = u64(i + 1),
				acl_mask   = acl,
				name       = names[i],
				qualified  = quals[i],
				kind       = u16((i % 6) + 1),
				domain     = .Code_Symbol,
				flags      = pg.NODE_FLAG_ACCEPTED,
				ev_indices = ev0[:],
			},
		}
	}

	c_edges := make([]pg.Cold_Edge_Item, FOUNDRY_EDGES); defer delete(c_edges)
	rng: u64 = 0x123456789abcdef1
	for i in 0 ..< FOUNDRY_EDGES {
		src := i % FOUNDRY_NODES
		// Local cluster + long-range call targets
		dst := (src + 1 + int(next_u64(&rng) % 64)) % FOUNDRY_NODES
		if (i & 7) == 0 {
			dst = int(next_u64(&rng) % FOUNDRY_NODES)
		}
		acl: u64 = c_nodes[src].node.acl_mask & c_nodes[dst].node.acl_mask
		c_edges[i] = pg.Cold_Edge_Item{
			part_id = c_nodes[src].part_id,
			edge = pg.Partition_Input_Edge{
				src_stable_id = u64(src + 1),
				dst_stable_id = u64(dst + 1),
				acl_mask      = acl,
				kind          = u16((i % 4) + 1),
				certainty     = .Compiler_Resolved,
				flags         = pg.EDGE_FLAG_ACCEPTED,
				ev_indices    = ev1[:],
			},
		}
	}

	t1 := time.tick_now()
	g := pg.graph_cold_build(c_nodes, c_edges, c_binds[:], 69, pg.DEFAULT_COMPACTION_POLICY)
	g1_cold_ms := time.duration_milliseconds(time.tick_since(t1))
	defer pg.graph_destroy(&g)

	// ── G2: Patch 12 file partitions (~288 nodes, ~4,900 edges) incrementally ──
	Patch_Spec :: struct {
		part_id: u32,
		nodes:   [dynamic]pg.Partition_Input_Node,
		edges:   [dynamic]pg.Partition_Input_Edge,
	}
	patches: [12]Patch_Spec
	for pi in 0 ..< 12 {
		pid := u32(pi + 10)
		patches[pi].part_id = pid
		patches[pi].nodes = make([dynamic]pg.Partition_Input_Node, 0, 32)
		patches[pi].edges = make([dynamic]pg.Partition_Input_Edge, 0, 512)
		if existing, ok := g.part_nodes[pid]; ok {
			for idx in existing {
				nd := g.nodes[idx]
				append(&patches[pi].nodes, pg.Partition_Input_Node{
					stable_id  = nd.stable_id,
					acl_mask   = nd.acl_mask,
					name       = pg.get_string(&g, nd.name),
					qualified  = pg.get_string(&g, nd.qualified),
					kind       = nd.kind,
					domain     = .Code_Symbol,
					flags      = nd.flags,
					ev_indices = ev0[:],
				})
				if int(idx) + 1 < len(g.out_offsets) {
					for eid in g.out_offsets[idx] ..< g.out_offsets[idx + 1] {
						ce := g.out_edges[eid]
						dst_nd := g.nodes[ce.target]
						append(&patches[pi].edges, pg.Partition_Input_Edge{
							src_stable_id = nd.stable_id,
							dst_stable_id = dst_nd.stable_id,
							acl_mask      = ce.acl_mask,
							kind          = ce.kind,
							certainty     = .Compiler_Resolved,
							flags         = pg.EDGE_FLAG_ACCEPTED,
							ev_indices    = ev1[:],
						})
					}
				}
			}
		}
	}
	defer {
		for &p in patches {
			delete(p.nodes)
			delete(p.edges)
		}
	}

	patch_edges_total := 0
	t2 := time.tick_now()
	for &p in patches {
		patch_edges_total += len(p.edges)
		pg.pharos_replace_partition(&g, p.part_id, p.nodes[:], p.edges[:], c_binds[:])
	}
	g2_patch_12_ms := time.duration_milliseconds(time.tick_since(t2))

	// Compact cleanly before wire serialization benchmark
	pg.pharos_compact(&g)

	// ── G3: Serialize full 153k/2.62M graph to "PHGX01" and checked warm load ──
	t3_save := time.tick_now()
	wire := pg.phgx_to_bytes(&g, {})
	g3_save_ms := time.duration_milliseconds(time.tick_since(t3_save))
	defer delete(wire)

	t3_load := time.tick_now()
	g_warm, wire_err := pg.phgx_from_bytes_checked(wire[:])
	g3_load_ms := time.duration_milliseconds(time.tick_since(t3_load))
	if wire_err != .None {
		fmt.eprintf("wire load err: %v\n", wire_err)
		return
	}
	defer pg.graph_destroy(&g_warm)

	// ── G4: 1,000 Mixed CSR++ Traversals (Warm 0-alloc Scratch) ──
	sc  := pg.traversal_scratch_init(FOUNDRY_NODES + 64, 4096); defer pg.traversal_scratch_destroy(&sc)
	res := pg.traversal_result_init(); defer pg.traversal_result_destroy(&res)
	pr  := pg.path_result_init(); defer pg.path_result_destroy(&pr)

	// Warmup
	pg.pharos_call_graph(&g_warm, &sc, &res, quals[0], .Outgoing, 3, 200, 0x1)
	pg.pharos_shortest_path(&g_warm, &sc, &pr, quals[0], quals[100], 6, 0x1)
	pg.pharos_references(&g_warm, &sc, &res, quals[10], 200, 0x1)
	pg.pharos_impact(&g_warm, &sc, &res, quals[10], 4, 200, 0x1)

	total_trav_edges: u64 = 0
	total_paths_found: u64 = 0
	t4 := time.tick_now()
	for qi in 0 ..< 250 {
		s1 := quals[(qi * 97) % FOUNDRY_NODES]
		s2 := quals[(qi * 97 + 12) % FOUNDRY_NODES]
		s3 := quals[(qi * 131 + 5) % FOUNDRY_NODES]

		pg.pharos_call_graph(&g_warm, &sc, &res, s1, .Outgoing, 3, 100, 0x1)
		total_trav_edges += u64(len(res.edges))

		pg.pharos_shortest_path(&g_warm, &sc, &pr, s1, s2, 6, 0x1)
		if pr.found do total_paths_found += 1

		pg.pharos_references(&g_warm, &sc, &res, s3, 100, 0x1)
		total_trav_edges += u64(len(res.edges))

		pg.pharos_impact(&g_warm, &sc, &res, s3, 4, 100, 0x1)
		total_trav_edges += u64(len(res.edges))
	}
	g4_1k_ms := time.duration_milliseconds(time.tick_since(t4))
	g4_us_per_q := (g4_1k_ms * 1000.0) / 1000.0

	// ── G5: R05-Scale Narrative Fixture (5,497 nodes, 6,855 edges, 15 tables + PHGX) ──
	raw_doc := "Aria checked the beacon at Harbor Gate while Mira logged sector delta reports in the northern spire archive. "
	st := sub.source_table_init(); defer sub.source_table_destroy(&st)
	rev1, d1, _ := sub.source_put_revision(&st, 1, transmute([]u8)raw_doc)

	t5 := time.tick_now()
	gn := pg.graph_init(505); defer pg.graph_destroy(&gn)
	r_names, r_arena := build_string_pool(R05_NODES, "entity"); defer { delete(r_names); delete(r_arena) }

	b_id := pg.graph_add_evidence_binding(&gn, 1, sub.Text_Handle{rev_id = rev1, start_byte = 0, end_byte = 4}, 1, "entity mention", 0.99, .Mention)
	b_slice := [1]u32{b_id}
	pg.narrative_add_document(&gn, 1, "foxglove://r05", u32(len(raw_doc)), 64, 256, 512, R05_NODES, R05_NODES, R05_EDGES, 200)
	for i in 0 ..< 64 do pg.narrative_add_chunk(&gn, pg.Chunk_Record{id = u64(i + 1), start = 0, end = u32(len(raw_doc))})
	for i in 0 ..< 256 do pg.narrative_add_sentence(&gn, pg.Sentence_Record{id = u64(i + 1), start = 0, end = 20})
	for i in 0 ..< 512 do pg.narrative_add_span(&gn, u64(i + 1), u64(i), "span", 0, 10, 0, 0, 0, 2, 1, 0)
	for i in 0 ..< R05_NODES {
		pg.narrative_add_entity(&gn, u64(i + 1), r_names[i], "Character", 2, 1, 0x1, b_slice[:])
		pg.narrative_add_mention(&gn, pg.Mention_Record{id = u64(i + 1), entity_id = u64(i + 1), evidence_id = 1, start = 0, end = 4})
	}
	pg.narrative_add_evidence(&gn, pg.Evidence_Record{id = 1, entity_id = 1, chunk_id = 1, start = 0, end = 4})
	for i in 0 ..< R05_EDGES {
		s := u64((i % R05_NODES) + 1)
		d := u64(((i * 7 + 13) % R05_NODES) + 1)
		pg.narrative_add_accepted_edge(&gn, pg.Accepted_Edge_Record{id = u64(i + 1), source_id = s, target_id = d, evidence_id = 1, relation = 1})
	}
	cand_h: [32]u8; cand_h[0] = 7
	for i in 0 ..< 200 {
		cand_h[1] = u8(i)
		pg.narrative_add_candidate_edge(&gn, pg.Candidate_Edge_Record{candidate_id = cand_h, source_id = 1, target_id = u64((i % R05_NODES) + 1), relation = 2, evidence_id = 1})
		pg.narrative_add_adjudication(&gn, pg.Adjudication_Record{candidate_id = cand_h, label = 1})
		pg.narrative_add_decision(&gn, u64(i + 1), cand_h, "pending", 1, 1)
	}
	pg.narrative_add_capability(&gn, "pharos_eyes", "a010", 1, 1)
	pg.narrative_add_identity(&gn, "pharos-graph", "odin", d1, d1)
	pg.narrative_add_stage_receipt(&gn, "r05_build", 1, 0, 100, R05_EDGES)

	pg.narrative_project_to_csr(&gn, 1, 0xFF)
	r05_wire := pg.phgx_to_bytes(&gn, d1); defer delete(r05_wire)
	gn_warm, gn_err := pg.phgx_from_bytes_checked(r05_wire[:])
	if gn_err != .None {
		fmt.eprintf("r05 wire err: %v\n", gn_err)
		return
	}
	defer pg.graph_destroy(&gn_warm)
	g5_r05_ms := time.duration_milliseconds(time.tick_since(t5))

	fmt.printf(
		"{{\"live_nodes\":%d,\"live_edges\":%d,\"g1_cold_ms\":%.3f,\"g2_patch_12_ms\":%.3f,\"patch_edges\":%d,\"g3_save_ms\":%.3f,\"g3_load_ms\":%.3f,\"g3_total_ms\":%.3f,\"phgx_bytes\":%d,\"g4_1k_ms\":%.3f,\"g4_us_per_query\":%.3f,\"total_trav_edges\":%d,\"total_paths_found\":%d,\"g5_r05_ms\":%.3f,\"r05_phgx_bytes\":%d,\"r05_nodes\":%d,\"r05_edges\":%d}}\n",
		g_warm.live_nodes,
		g_warm.live_edges,
		g1_cold_ms,
		g2_patch_12_ms,
		patch_edges_total,
		g3_save_ms,
		g3_load_ms,
		g3_save_ms + g3_load_ms,
		len(wire),
		g4_1k_ms,
		g4_us_per_q,
		total_trav_edges,
		total_paths_found,
		g5_r05_ms,
		len(r05_wire),
		gn_warm.live_nodes,
		gn_warm.live_edges,
	)
}
