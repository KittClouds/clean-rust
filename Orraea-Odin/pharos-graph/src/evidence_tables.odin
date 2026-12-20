package pharos_graph

import sub "../../pharos-substrate/src"

// ── Evidence Binding & Narrative 15-Table Population Helpers ─────────────────

graph_add_evidence_binding :: proc(
	g:          ^Pharos_Graph,
	binding_id: u64,
	handle:     sub.Text_Handle,
	chunk_id:   u64,
	reason:     string,
	confidence: f32,
	role:       Evidence_Role,
	flags:      u8 = 0,
) -> u32 {
	idx := u32(len(g.bindings))
	append(&g.bindings, Evidence_Binding{
		binding_id      = binding_id,
		handle          = handle,
		chunk_id        = chunk_id,
		reason          = alloc_string_ref(g, reason),
		confidence_bits = transmute(u32)confidence,
		role            = role,
		flags           = flags,
	})
	return idx
}

narrative_add_document :: proc(
	g:                    ^Pharos_Graph,
	id:                   u64,
	source_id:            string,
	source_len:           u32,
	chunk_count:          u32,
	sentence_count:       u32,
	span_count:           u32,
	entity_count:         u32,
	mention_count:        u32,
	accepted_edge_count:  u32,
	candidate_edge_count: u32,
) {
	append(&g.narrative.documents, Document_Record{
		id                   = id,
		source_id            = alloc_string_ref(g, source_id),
		source_len           = source_len,
		chunk_count          = chunk_count,
		sentence_count       = sentence_count,
		span_count           = span_count,
		entity_count         = entity_count,
		mention_count        = mention_count,
		accepted_edge_count  = accepted_edge_count,
		candidate_edge_count = candidate_edge_count,
	})
}

narrative_add_chunk :: proc(g: ^Pharos_Graph, rec: Chunk_Record) {
	append(&g.narrative.chunks, rec)
}

narrative_add_sentence :: proc(g: ^Pharos_Graph, rec: Sentence_Record) {
	append(&g.narrative.sentences, rec)
}

narrative_add_span :: proc(
	g:             ^Pharos_Graph,
	id:            u64,
	content_hash:  u64,
	label:         string,
	start, end:    u32,
	parent_index:  u32,
	child_start:   u32,
	child_end:     u32,
	token_count:   u32,
	kind:          u16,
	dialogue_hint: u16,
) {
	append(&g.narrative.spans, Span_Record{
		id            = id,
		content_hash  = content_hash,
		label         = alloc_string_ref(g, label),
		start         = start,
		end           = end,
		parent_index  = parent_index,
		child_start   = child_start,
		child_end     = child_end,
		token_count   = token_count,
		kind          = kind,
		dialogue_hint = dialogue_hint,
	})
}

narrative_add_entity :: proc(
	g:               ^Pharos_Graph,
	id:              u64,
	label:           string,
	custom_kind:     string,
	mention_count:   u32,
	kind:            u16,
	source_mask:     u16,
	binding_indices: []u32,
) {
	ev_off: u32 = 0
	ev_len: u16 = 0
	if len(binding_indices) > 0 {
		ev_off = u32(len(g.ev_links))
		ev_len = u16(len(binding_indices))
		append(&g.ev_links, ..binding_indices)
	}
	append(&g.narrative.entities, Entity_Record{
		id            = id,
		label         = alloc_string_ref(g, label),
		custom_kind   = alloc_string_ref(g, custom_kind),
		mention_count = mention_count,
		kind          = kind,
		source_mask   = source_mask,
		ev_off        = ev_off,
		ev_len        = ev_len,
	})
}

narrative_add_mention :: proc(g: ^Pharos_Graph, rec: Mention_Record) {
	append(&g.narrative.mentions, rec)
}

narrative_add_evidence :: proc(g: ^Pharos_Graph, rec: Evidence_Record) {
	append(&g.narrative.evidence, rec)
}

narrative_add_accepted_edge :: proc(g: ^Pharos_Graph, rec: Accepted_Edge_Record) {
	append(&g.narrative.accepted_edges, rec)
}

narrative_add_candidate_edge :: proc(g: ^Pharos_Graph, rec: Candidate_Edge_Record) {
	append(&g.narrative.candidate_edges, rec)
}

narrative_add_adjudication :: proc(g: ^Pharos_Graph, rec: Adjudication_Record) {
	append(&g.narrative.adjudications, rec)
}

narrative_add_decision :: proc(
	g:                   ^Pharos_Graph,
	id:                  u64,
	candidate_id:        [32]u8,
	reason:              string,
	decided_at_revision: u64,
	status:              u16,
	flags:               u16 = 0,
) {
	append(&g.narrative.decisions, Decision_Record{
		id                  = id,
		candidate_id        = candidate_id,
		reason              = alloc_string_ref(g, reason),
		decided_at_revision = decided_at_revision,
		status              = status,
		flags               = flags,
	})
}

narrative_add_capability :: proc(g: ^Pharos_Graph, name, producer: string, supported, emitted: u16, flags: u32 = 0) {
	append(&g.narrative.capabilities, Capability_Record{
		name      = alloc_string_ref(g, name),
		producer  = alloc_string_ref(g, producer),
		supported = supported,
		emitted   = emitted,
		flags     = flags,
	})
}

narrative_add_identity :: proc(g: ^Pharos_Graph, name, runtime: string, artifact_hash, config_hash: [32]u8) {
	append(&g.narrative.identities, Identity_Record{
		name          = alloc_string_ref(g, name),
		runtime       = alloc_string_ref(g, runtime),
		artifact_hash = artifact_hash,
		config_hash   = config_hash,
	})
}

narrative_add_stage_receipt :: proc(
	g:              ^Pharos_Graph,
	name:           string,
	span_id:        u64,
	parent_span_id: u64,
	elapsed_micros: u64,
	output_count:   u64,
	flags:          u32 = 0,
) {
	append(&g.narrative.stage_receipts, Stage_Receipt_Record{
		name           = alloc_string_ref(g, name),
		span_id        = span_id,
		parent_span_id = parent_span_id,
		elapsed_micros = elapsed_micros,
		output_count   = output_count,
		flags          = flags,
	})
}

// Verify that every narrative entity and candidate/accepted edge carries non-zero provenance/evidence.
narrative_audit_no_zero_refs :: proc(g: ^Pharos_Graph) -> (entities_missing_ev, cands_missing_ev, accepted_missing_ev: u32) {
	for ent in g.narrative.entities {
		if ent.ev_len == 0 do entities_missing_ev += 1
	}
	for ce in g.narrative.candidate_edges {
		if ce.evidence_id == 0 do cands_missing_ev += 1
	}
	for ae in g.narrative.accepted_edges {
		if ae.evidence_id == 0 do accepted_missing_ev += 1
	}
	return
}

// Project populated narrative entities + accepted edges + candidate edges directly into the
// live CSR++ index while keeping Candidate edges strictly marked `EDGE_FLAG_CANDIDATE` and
// `Edge_Certainty.Candidate` so default traversal exposes Accepted edges only unless requested.
narrative_project_to_csr :: proc(
	g:             ^Pharos_Graph,
	part_id:       u32 = 1,
	acl_mask:      u64 = max(u64),
	source_path:   string = "",
	repo_or_ns:    string = "foxglove",
) {
	// Map binding_id -> index in g.bindings
	bid_map := make(map[u64]u32, max(16, len(g.bindings)), context.temp_allocator)
	for b, bi in g.bindings {
		bid_map[b.binding_id] = u32(bi)
	}

	nodes_in := make([dynamic]Partition_Input_Node, 0, len(g.narrative.entities), context.temp_allocator)
	ev_tmp   := make([dynamic]u32, 0, 16, context.temp_allocator)
	//Note: partition_input borrows ev_indices slices; track offsets cleanly inside one flat slice!
	node_ev_flat := make([dynamic]u32, 0, len(g.narrative.entities) * 2, context.temp_allocator)
	node_ev_lens := make([dynamic]int, 0, len(g.narrative.entities), context.temp_allocator)

	for ent in g.narrative.entities {
		start_i := len(node_ev_flat)
		if ent.ev_len > 0 {
			end_e := int(ent.ev_off) + int(ent.ev_len)
			if end_e <= len(g.ev_links) {
				append(&node_ev_flat, ..g.ev_links[ent.ev_off : end_e])
			}
		}
		append(&node_ev_lens, len(node_ev_flat) - start_i)
		lbl := get_string(g, ent.label)
		append(&nodes_in, Partition_Input_Node{
			stable_id   = ent.id,
			acl_mask    = acl_mask,
			name        = lbl,
			qualified   = lbl,
			source_path = source_path,
			repo_or_ns  = repo_or_ns,
			kind        = ent.kind,
			domain      = .Narrative,
			flags       = NODE_FLAG_ACCEPTED,
		})
	}
	cur_off := 0
	for i in 0 ..< len(nodes_in) {
		cnt := node_ev_lens[i]
		if cnt > 0 do nodes_in[i].ev_indices = node_ev_flat[cur_off : cur_off + cnt]
		cur_off += cnt
	}

	total_e := len(g.narrative.accepted_edges) + len(g.narrative.candidate_edges)
	edges_in := make([dynamic]Partition_Input_Edge, 0, total_e, context.temp_allocator)
	edge_ev_flat := make([dynamic]u32, 0, total_e, context.temp_allocator)
	edge_ev_lens := make([dynamic]int, 0, total_e, context.temp_allocator)

	for ae in g.narrative.accepted_edges {
		s_e := len(edge_ev_flat)
		if bi, ok := bid_map[ae.evidence_id]; ok {
			append(&edge_ev_flat, bi)
		}
		append(&edge_ev_lens, len(edge_ev_flat) - s_e)
		append(&edges_in, Partition_Input_Edge{
			src_stable_id = ae.source_id,
			dst_stable_id = ae.target_id,
			acl_mask      = acl_mask,
			kind          = ae.relation,
			certainty     = .Compiler_Resolved,
			flags         = EDGE_FLAG_ACCEPTED,
		})
	}
	for ce in g.narrative.candidate_edges {
		s_e := len(edge_ev_flat)
		if bi, ok := bid_map[ce.evidence_id]; ok {
			append(&edge_ev_flat, bi)
		}
		append(&edge_ev_lens, len(edge_ev_flat) - s_e)
		append(&edges_in, Partition_Input_Edge{
			src_stable_id = ce.source_id,
			dst_stable_id = ce.target_id,
			acl_mask      = acl_mask,
			kind          = ce.relation,
			certainty     = .Candidate,
			flags         = EDGE_FLAG_CANDIDATE,
		})
	}
	ecur := 0
	for i in 0 ..< len(edges_in) {
		cnt := edge_ev_lens[i]
		if cnt > 0 do edges_in[i].ev_indices = edge_ev_flat[ecur : ecur + cnt]
		ecur += cnt
	}

	// Note: new_bindings passed to replace_partition is empty because bindings already live in g.bindings!
	// Wait: replace_partition adds base_bidx = len(g.bindings) to ev_indices!
	// Better: project directly via compacted CSR OR only offset when non-empty!
	// Since bindings are already in g.bindings, passing base_bidx offset directly works cleanly when we
	// insert via a dedicated CSR attach or temporarily let base_bidx == 0 by constructing cleanly:
	// Wait: in csr_delta, `base_bidx = len(g.bindings)`! If we pass a cold/empty copy or move existing bindings,
	// let's make sure node/edge ev_indices aren't shifted by len(g.bindings)!
	_ = ev_tmp
	save_bindings := g.bindings
	g.bindings = make([dynamic]Evidence_Binding, 0, len(save_bindings))
	// Re-map using `base_bidx == 0` on existing `save_bindings` passed as Partition_Input_Binding?
	// Even cleaner: restore save_bindings AFTER adding! Wait: `bind_node_ev` reads `g.bindings[bi].role`!
	// Simply call internal direct projection using existing `g.bindings` indices!
	delete(g.bindings)
	g.bindings = save_bindings
	project_existing_bindings_to_partition(g, part_id, nodes_in[:], edges_in[:])
}

@(private)
project_existing_bindings_to_partition :: proc(
	g:         ^Pharos_Graph,
	part_id:   u32,
	new_nodes: []Partition_Input_Node,
	new_edges: []Partition_Input_Edge,
) {
	lbuf := make([dynamic]u8, 0, 256, context.temp_allocator)
	for in_nd in new_nodes {
		if idx, exists := g.stable_to_idx[in_nd.stable_id]; exists {
			nd := &g.nodes[idx]
			bind_node_ev(g, nd, 0, in_nd.ev_indices)
			continue
		}
		idx := u32(len(g.nodes))
		gn := Graph_Node{
			stable_id   = in_nd.stable_id,
			acl_mask    = in_nd.acl_mask,
			name        = alloc_string_ref(g, in_nd.name),
			qualified   = alloc_string_ref(g, in_nd.qualified),
			source_path = alloc_string_ref(g, in_nd.source_path),
			repo_or_ns  = alloc_string_ref(g, in_nd.repo_or_ns),
			owner_part  = part_id,
			kind        = in_nd.kind,
			domain      = in_nd.domain,
			flags       = in_nd.flags,
		}
		bind_node_ev(g, &gn, 0, in_nd.ev_indices)
		append(&g.nodes, gn)
		bitset_resize_zero(&g.node_dead, len(g.nodes))
		append(&g.delta_out_head, NONE_U32)
		append(&g.delta_in_head, NONE_U32)
		g.stable_to_idx[in_nd.stable_id] = idx
		register_node_seeds(g, idx, &lbuf)
		g.live_nodes += 1
		if part_id in g.part_nodes {
			append(&g.part_nodes[part_id], idx)
		} else {
			pn := make([dynamic]u32, 0, 8)
			append(&pn, idx)
			g.part_nodes[part_id] = pn
		}
	}

	if !(part_id in g.part_delta_edges) {
		g.part_delta_edges[part_id] = make([dynamic]u32, 0, max(8, len(new_edges)))
	}
	p_delta_list := &g.part_delta_edges[part_id]
	for e in new_edges {
		src_idx, ok_s := g.stable_to_idx[e.src_stable_id]
		dst_idx, ok_d := g.stable_to_idx[e.dst_stable_id]
		if !ok_s || !ok_d do continue
		deid := u32(len(g.delta_edges))
		ce := CSR_Edge{
			acl_mask   = e.acl_mask,
			target     = dst_idx,
			owner_part = part_id,
			kind       = e.kind,
			certainty  = e.certainty,
			flags      = e.flags,
		}
		bind_edge_ev(g, &ce, 0, e.ev_indices)
		append(&g.delta_edges, Delta_Edge{
			src      = src_idx,
			edge     = ce,
			next_out = g.delta_out_head[src_idx],
			next_in  = g.delta_in_head[dst_idx],
			tx_epoch = g.tx_epoch,
		})
		g.delta_out_head[src_idx] = deid
		g.delta_in_head[dst_idx] = deid
		bitset_resize_zero(&g.delta_edge_dead, len(g.delta_edges))
		append(p_delta_list, deid)
		g.live_edges += 1
	}
}
