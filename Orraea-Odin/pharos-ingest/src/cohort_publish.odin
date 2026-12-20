package pharos_ingest

import "core:slice"
import "core:sync"
import "core:thread"
import sub "../../pharos-substrate/src"
import grp "../../pharos-graph/src"

// ── Deep Snapshot Clone for Lock-Free EBR Multi-Reader Isolation ───────────────

@(private)
clone_dyn :: proc(src: [dynamic]$T) -> [dynamic]T {
	if len(src) == 0 && cap(src) == 0 do return nil
	out := make([dynamic]T, len(src), max(len(src), 4))
	if len(src) > 0 {
		copy(out[:], src[:])
	}
	return out
}

@(private)
clone_u32_map :: proc(src: map[u32][dynamic]u32) -> map[u32][dynamic]u32 {
	out := make(map[u32][dynamic]u32, max(16, len(src)))
	for k, arr in src {
		out[k] = clone_dyn(arr)
	}
	return out
}

graph_clone :: proc(src: ^grp.Pharos_Graph) -> grp.Pharos_Graph {
	if src == nil do return grp.graph_init()

	dst := grp.Pharos_Graph{
		generation_id    = src.generation_id,
		tx_epoch         = src.tx_epoch,
		vault_epoch      = src.vault_epoch,
		bc1_commit_id    = src.bc1_commit_id,
		env_digest       = src.env_digest,
		compact_policy   = src.compact_policy,
		nodes            = clone_dyn(src.nodes),
		node_dead        = clone_dyn(src.node_dead),
		stable_to_idx    = make(map[u64]u32, max(16, len(src.stable_to_idx))),
		out_offsets      = clone_dyn(src.out_offsets),
		out_edges        = clone_dyn(src.out_edges),
		in_offsets       = clone_dyn(src.in_offsets),
		in_edge_ids      = clone_dyn(src.in_edge_ids),
		edge_sources     = clone_dyn(src.edge_sources),
		base_edge_dead   = clone_dyn(src.base_edge_dead),
		delta_out_head   = clone_dyn(src.delta_out_head),
		delta_in_head    = clone_dyn(src.delta_in_head),
		delta_edges      = clone_dyn(src.delta_edges),
		delta_edge_dead  = clone_dyn(src.delta_edge_dead),
		part_base_edges  = clone_u32_map(src.part_base_edges),
		part_delta_edges = clone_u32_map(src.part_delta_edges),
		part_nodes       = clone_u32_map(src.part_nodes),
		strings          = clone_dyn(src.strings),
		bindings         = clone_dyn(src.bindings),
		ev_links         = clone_dyn(src.ev_links),
		edge_ev_spans    = clone_dyn(src.edge_ev_spans),
		by_qual_lower    = make(map[u64]u32, max(16, len(src.by_qual_lower))),
		by_name_lower    = make(map[u64]u32, max(16, len(src.by_name_lower))),
		seed_links       = clone_dyn(src.seed_links),
		live_nodes       = src.live_nodes,
		live_edges       = src.live_edges,
		dead_base_edges  = src.dead_base_edges,
		dead_delta_edges = src.dead_delta_edges,
		compaction_count = src.compaction_count,
		narrative        = grp.Narrative_Tables{
			documents       = clone_dyn(src.narrative.documents),
			chunks          = clone_dyn(src.narrative.chunks),
			sentences       = clone_dyn(src.narrative.sentences),
			spans           = clone_dyn(src.narrative.spans),
			entities        = clone_dyn(src.narrative.entities),
			mentions        = clone_dyn(src.narrative.mentions),
			evidence        = clone_dyn(src.narrative.evidence),
			accepted_edges  = clone_dyn(src.narrative.accepted_edges),
			candidate_edges = clone_dyn(src.narrative.candidate_edges),
			adjudications   = clone_dyn(src.narrative.adjudications),
			decisions       = clone_dyn(src.narrative.decisions),
			capabilities    = clone_dyn(src.narrative.capabilities),
			identities      = clone_dyn(src.narrative.identities),
			stage_receipts  = clone_dyn(src.narrative.stage_receipts),
		},
	}
	for k, v in src.stable_to_idx do dst.stable_to_idx[k] = v
	for k, v in src.by_qual_lower do dst.by_qual_lower[k] = v
	for k, v in src.by_name_lower do dst.by_name_lower[k] = v
	return dst
}

// ── Manifest Digest & Certified Diff Feed ────────────────────────────────────

@(private)
put_u64_le :: proc(buf: ^[dynamic]u8, v: u64) {
	for s in 0 ..< 8 do append(buf, u8(v >> u32(s * 8)))
}

@(private)
put_u32_le :: proc(buf: ^[dynamic]u8, v: u32) {
	for s in 0 ..< 4 do append(buf, u8(v >> u32(s * 8)))
}

@(private)
put_bytes32 :: proc(buf: ^[dynamic]u8, v: [32]u8) {
	arr := v
	append(buf, ..arr[:])
}

@(private)
compute_cohort_manifest :: proc(
	coord: ^Ingest_Coordinator,
	ptr:   Coherent_Cohort_Pointer,
	g:     ^grp.Pharos_Graph,
) -> [32]u8 {
	buf := make([dynamic]u8, 0, 256, context.temp_allocator)
	put_u64_le(&buf, ptr.cohort_id)
	put_u64_le(&buf, ptr.source_gen)
	put_u64_le(&buf, ptr.substrate_gen)
	put_u64_le(&buf, ptr.eyes_gen)
	put_u64_le(&buf, ptr.graph_gen)
	put_u64_le(&buf, ptr.permission_epoch)
	put_u64_le(&buf, ptr.vault_epoch)
	put_bytes32(&buf, ptr.bc1_commit_id)
	put_bytes32(&buf, coord.env_digest)
	if coord.has_eyes_gen {
		put_bytes32(&buf, coord.eyes_gen.authority_digest)
		put_bytes32(&buf, coord.eyes_gen.lexicon_digest)
		put_bytes32(&buf, coord.eyes_gen.rules_digest)
		put_bytes32(&buf, coord.eyes_gen.approx_digest)
	}
	put_u32_le(&buf, g.live_nodes)
	put_u32_le(&buf, g.live_edges)
	return sub.blake3_hash(buf[:])
}

@(private)
hash_diff_edge_key :: #force_inline proc "contextless" (src_id, dst_id: u64, kind: u16, cert: grp.Edge_Certainty) -> u64 {
	h: u64 = 14695981039346656037
	mix :: #force_inline proc "contextless" (acc, v: u64) -> u64 {
		return (acc ~ v) * 1099511628211
	}
	h = mix(h, src_id)
	h = mix(h, dst_id)
	h = mix(h, u64(kind))
	h = mix(h, u64(cert))
	return h
}

compute_feed_blake3 :: proc(feed: ^Certified_Diff_Feed) -> [32]u8 {
	buf := make([dynamic]u8, 0, 64 + len(feed.entries) * 32, context.temp_allocator)
	put_u64_le(&buf, feed.from_cohort_id)
	put_u64_le(&buf, feed.to_cohort_id)
	put_u32_le(&buf, u32(len(feed.entries)))
	for e in feed.entries {
		append(&buf, u8(e.entity_kind), u8(e.op))
		put_u32_le(&buf, e.part_id)
		put_u64_le(&buf, e.stable_id)
		put_u64_le(&buf, e.aux_id)
		put_u64_le(&buf, e.acl_mask)
	}
	return sub.blake3_hash(buf[:])
}

@(private)
snapshot_graph_for_diff :: proc(
	g:      ^grp.Pharos_Graph,
	nodes:  ^map[u64]Diff_Snap_Node,
	edges:  ^map[u64]Diff_Snap_Edge,
) {
	clear(nodes)
	clear(edges)
	for nd, idx in g.nodes {
		if grp.node_is_dead(g, u32(idx)) do continue
		nodes^[nd.stable_id] = Diff_Snap_Node{
			stable_id = nd.stable_id,
			part_id   = nd.owner_part,
			acl_mask  = nd.acl_mask,
		}
	}
	// Collect live base edges
	base_n := max(0, len(g.out_offsets) - 1)
	for u in 0 ..< base_n {
		if grp.node_is_dead(g, u32(u)) do continue
		su := g.nodes[u]
		for eid in g.out_offsets[u] ..< g.out_offsets[u + 1] {
			if grp.bitset_get(g.base_edge_dead[:], eid) do continue
			ce := g.out_edges[eid]
			if grp.node_is_dead(g, ce.target) do continue
			if (ce.flags & grp.EDGE_FLAG_CANDIDATE) != 0 do continue
			dv := g.nodes[ce.target]
			ek := hash_diff_edge_key(su.stable_id, dv.stable_id, ce.kind, ce.certainty)
			edges^[ek] = Diff_Snap_Edge{
				edge_key_hash = ek,
				part_id       = ce.owner_part,
				src_id        = su.stable_id,
				dst_id        = dv.stable_id,
				acl_mask      = ce.acl_mask,
			}
		}
	}
	// Collect live delta edges
	for de, deid in g.delta_edges {
		if grp.bitset_get(g.delta_edge_dead[:], u32(deid)) do continue
		if grp.node_is_dead(g, de.src) || grp.node_is_dead(g, de.edge.target) do continue
		if (de.edge.flags & grp.EDGE_FLAG_CANDIDATE) != 0 do continue
		su := g.nodes[de.src]
		dv := g.nodes[de.edge.target]
		ek := hash_diff_edge_key(su.stable_id, dv.stable_id, de.edge.kind, de.edge.certainty)
		edges^[ek] = Diff_Snap_Edge{
			edge_key_hash = ek,
			part_id       = de.edge.owner_part,
			src_id        = su.stable_id,
			dst_id        = dv.stable_id,
			acl_mask      = de.edge.acl_mask,
		}
	}
}

@(private)
put_part_key :: proc(m: ^map[u32][dynamic]u64, pid: u32, key: u64) {
	arr, ok := &m^[pid]
	if !ok {
		m^[pid] = make([dynamic]u64, 0, 8)
		arr = &m^[pid]
	}
	append(arr, key)
}

@(private)
extract_partition_nodes_and_edges :: proc(
	coord:      ^Ingest_Coordinator,
	src:        ^grp.Pharos_Graph,
	pid:        u32,
	nodes_only: bool,
) {
	clear(&coord.proj_nodes)
	clear(&coord.proj_edges)
	clear(&coord.proj_binds)
	clear(&coord.proj_ev_pool)
	clear(&coord.proj_ev_lens)

	push_src_bind :: proc(coord: ^Ingest_Coordinator, src: ^grp.Pharos_Graph, bidx: u32) -> u32 {
		b := src.bindings[bidx]
		out_i := u32(len(coord.proj_binds))
		append(&coord.proj_binds, grp.Partition_Input_Binding{
			binding_id = b.binding_id,
			handle     = b.handle,
			chunk_id   = b.chunk_id,
			reason     = grp.get_string(src, b.reason),
			confidence = transmute(f32)b.confidence_bits,
			role       = b.role,
			flags      = b.flags,
		})
		return out_i
	}

	node_ev_spans := make([dynamic][2]int, 0, 16, context.temp_allocator)
	if pn, ok := src.part_nodes[pid]; ok {
		for idx in pn {
			if int(idx) >= len(src.nodes) || grp.node_is_dead(src, idx) do continue
			nd := src.nodes[idx]
			ev_s := len(coord.proj_ev_pool)
			if !nodes_only && nd.ev_len > 0 {
				for l in u32(0) ..< u32(nd.ev_len) {
					bi := src.ev_links[nd.ev_off + l]
					append(&coord.proj_ev_pool, push_src_bind(coord, src, bi))
				}
			}
			ev_e := len(coord.proj_ev_pool)
			append(&node_ev_spans, [2]int{ev_s, ev_e})
			clean_flags := nd.flags & ~(grp.NODE_FLAG_HAS_INSPECTOR | grp.NODE_FLAG_HAS_PROVENANCE)
			append(&coord.proj_nodes, grp.Partition_Input_Node{
				stable_id   = nd.stable_id,
				acl_mask    = nd.acl_mask,
				name        = grp.get_string(src, nd.name),
				qualified   = grp.get_string(src, nd.qualified),
				source_path = grp.get_string(src, nd.source_path),
				repo_or_ns  = grp.get_string(src, nd.repo_or_ns),
				kind        = nd.kind,
				domain      = nd.domain,
				flags       = clean_flags,
			})
		}
	}
	for sp, ni in node_ev_spans {
		if sp[1] > sp[0] {
			coord.proj_nodes[ni].ev_indices = coord.proj_ev_pool[sp[0]:sp[1]]
		}
	}
	if nodes_only do return

	edge_ev_start := len(coord.proj_ev_pool)
	emit_csr_edge :: proc(coord: ^Ingest_Coordinator, src: ^grp.Pharos_Graph, src_idx: u32, ce: grp.CSR_Edge) {
		if grp.node_is_dead(src, src_idx) || grp.node_is_dead(src, ce.target) do return
		ev_cnt := 0
		if ce.ev_off != grp.NONE_U32 {
			if (ce.flags & grp.EDGE_FLAG_MULTI_EV) == 0 {
				append(&coord.proj_ev_pool, push_src_bind(coord, src, ce.ev_off))
				ev_cnt = 1
			} else if int(ce.ev_off) < len(src.edge_ev_spans) {
				sp := src.edge_ev_spans[ce.ev_off]
				for bi in src.ev_links[sp.offset : sp.offset + sp.length] {
					append(&coord.proj_ev_pool, push_src_bind(coord, src, bi))
					ev_cnt += 1
				}
			}
		}
		append(&coord.proj_ev_lens, ev_cnt)
		append(&coord.proj_edges, grp.Partition_Input_Edge{
			src_stable_id = src.nodes[src_idx].stable_id,
			dst_stable_id = src.nodes[ce.target].stable_id,
			acl_mask      = ce.acl_mask,
			kind          = ce.kind,
			certainty     = ce.certainty,
			flags         = ce.flags & ~grp.EDGE_FLAG_MULTI_EV,
		})
	}

	if p_base, ok := src.part_base_edges[pid]; ok {
		for eid in p_base {
			if grp.bitset_get(src.base_edge_dead[:], eid) do continue
			emit_csr_edge(coord, src, src.edge_sources[eid], src.out_edges[eid])
		}
	}
	if p_delta, ok := src.part_delta_edges[pid]; ok {
		for deid in p_delta {
			if grp.bitset_get(src.delta_edge_dead[:], deid) do continue
			de := src.delta_edges[deid]
			emit_csr_edge(coord, src, de.src, de.edge)
		}
	}

	ev_cur := edge_ev_start
	for &pe, ei in coord.proj_edges {
		cnt := coord.proj_ev_lens[ei]
		if cnt > 0 {
			pe.ev_indices = coord.proj_ev_pool[ev_cur : ev_cur + cnt]
			ev_cur += cnt
		}
	}
}

@(private)
sync_partitions_into_slot :: proc(coord: ^Ingest_Coordinator, dst, src: ^grp.Pharos_Graph, pids: []u32) {
	if len(pids) > 1 {
		for pid in pids {
			extract_partition_nodes_and_edges(coord, src, pid, true)
			grp.pharos_replace_partition(dst, pid, coord.proj_nodes[:], nil, nil)
		}
	}
	for pid in pids {
		extract_partition_nodes_and_edges(coord, src, pid, false)
		grp.pharos_replace_partition(dst, pid, coord.proj_nodes[:], coord.proj_edges[:], coord.proj_binds[:])
	}
	dst.generation_id = src.generation_id
	dst.tx_epoch      = src.tx_epoch
	dst.vault_epoch   = src.vault_epoch
	dst.bc1_commit_id = src.bc1_commit_id
	dst.env_digest    = src.env_digest
}

@(private)
build_certified_diff :: proc(
	coord:           ^Ingest_Coordinator,
	from_id, to_id:  u64,
	g:               ^grp.Pharos_Graph,
	dirty_parts:     []u32 = nil,
	force_full_diff: bool = false,
) {
	clear(&coord.last_diff.entries)
	coord.last_diff.from_cohort_id = from_id
	coord.last_diff.to_cohort_id = to_id

	if coord.diff_initialized && !force_full_diff {
		clear(&coord.cur_diff_nodes)
		clear(&coord.cur_diff_edges)

		for pid in dirty_parts {
			if pn, ok := g.part_nodes[pid]; ok {
				for idx in pn {
					if int(idx) >= len(g.nodes) || grp.node_is_dead(g, idx) do continue
					nd := g.nodes[idx]
					coord.cur_diff_nodes[nd.stable_id] = Diff_Snap_Node{
						stable_id = nd.stable_id,
						part_id   = nd.owner_part,
						acl_mask  = nd.acl_mask,
					}
				}
			}
			if p_base, ok := g.part_base_edges[pid]; ok {
				for eid in p_base {
					if grp.bitset_get(g.base_edge_dead[:], eid) do continue
					ce := g.out_edges[eid]
					src_idx := g.edge_sources[eid]
					if grp.node_is_dead(g, src_idx) || grp.node_is_dead(g, ce.target) do continue
					if (ce.flags & grp.EDGE_FLAG_CANDIDATE) != 0 do continue
					su := g.nodes[src_idx]
					dv := g.nodes[ce.target]
					ek := hash_diff_edge_key(su.stable_id, dv.stable_id, ce.kind, ce.certainty)
					coord.cur_diff_edges[ek] = Diff_Snap_Edge{
						edge_key_hash = ek,
						part_id       = ce.owner_part,
						src_id        = su.stable_id,
						dst_id        = dv.stable_id,
						acl_mask      = ce.acl_mask,
					}
				}
			}
			if p_delta, ok := g.part_delta_edges[pid]; ok {
				for deid in p_delta {
					if grp.bitset_get(g.delta_edge_dead[:], deid) do continue
					de := g.delta_edges[deid]
					if grp.node_is_dead(g, de.src) || grp.node_is_dead(g, de.edge.target) do continue
					if (de.edge.flags & grp.EDGE_FLAG_CANDIDATE) != 0 do continue
					su := g.nodes[de.src]
					dv := g.nodes[de.edge.target]
					ek := hash_diff_edge_key(su.stable_id, dv.stable_id, de.edge.kind, de.edge.certainty)
					coord.cur_diff_edges[ek] = Diff_Snap_Edge{
						edge_key_hash = ek,
						part_id       = de.edge.owner_part,
						src_id        = su.stable_id,
						dst_id        = dv.stable_id,
						acl_mask      = de.edge.acl_mask,
					}
				}
			}
		}

		for pid in dirty_parts {
			if pnodes, ok := &coord.prev_part_nodes[pid]; ok {
				for sid in pnodes^ {
					if !(sid in coord.cur_diff_nodes) {
						if prev_n, pok := coord.prev_diff_nodes[sid]; pok {
							append(&coord.last_diff.entries, Certified_Diff_Entry{
								entity_kind = .Node, op = .Delete,
								part_id = prev_n.part_id, stable_id = sid, acl_mask = prev_n.acl_mask,
							})
							delete_key(&coord.prev_diff_nodes, sid)
						}
					}
				}
				clear(pnodes)
			}
			if pedges, ok := &coord.prev_part_edges[pid]; ok {
				for ek in pedges^ {
					if !(ek in coord.cur_diff_edges) {
						if prev_e, pok := coord.prev_diff_edges[ek]; pok {
							append(&coord.last_diff.entries, Certified_Diff_Entry{
								entity_kind = .Edge, op = .Delete,
								part_id = prev_e.part_id, stable_id = ek, aux_id = prev_e.dst_id, acl_mask = prev_e.acl_mask,
							})
							delete_key(&coord.prev_diff_edges, ek)
						}
					}
				}
				clear(pedges)
			}
		}

		for sid, cur_n in coord.cur_diff_nodes {
			if prev_n, ok := coord.prev_diff_nodes[sid]; !ok {
				append(&coord.last_diff.entries, Certified_Diff_Entry{
					entity_kind = .Node, op = .Insert,
					part_id = cur_n.part_id, stable_id = sid, acl_mask = cur_n.acl_mask,
				})
			} else if prev_n.acl_mask != cur_n.acl_mask || prev_n.part_id != cur_n.part_id {
				append(&coord.last_diff.entries, Certified_Diff_Entry{
					entity_kind = .Node, op = .Update,
					part_id = cur_n.part_id, stable_id = sid, acl_mask = cur_n.acl_mask,
				})
			}
			coord.prev_diff_nodes[sid] = cur_n
			put_part_key(&coord.prev_part_nodes, cur_n.part_id, sid)
		}

		for ek, cur_e in coord.cur_diff_edges {
			if prev_e, ok := coord.prev_diff_edges[ek]; !ok {
				append(&coord.last_diff.entries, Certified_Diff_Entry{
					entity_kind = .Edge, op = .Insert,
					part_id = cur_e.part_id, stable_id = ek, aux_id = cur_e.dst_id, acl_mask = cur_e.acl_mask,
				})
			} else if prev_e.acl_mask != cur_e.acl_mask || prev_e.part_id != cur_e.part_id {
				append(&coord.last_diff.entries, Certified_Diff_Entry{
					entity_kind = .Edge, op = .Update,
					part_id = cur_e.part_id, stable_id = ek, aux_id = cur_e.dst_id, acl_mask = cur_e.acl_mask,
				})
			}
			coord.prev_diff_edges[ek] = cur_e
			put_part_key(&coord.prev_part_edges, cur_e.part_id, ek)
		}

		slice.sort_by(coord.last_diff.entries[:], proc(a, b: Certified_Diff_Entry) -> bool {
			if a.entity_kind != b.entity_kind do return u8(a.entity_kind) < u8(b.entity_kind)
			if a.stable_id != b.stable_id do return a.stable_id < b.stable_id
			return u8(a.op) < u8(b.op)
		})
		coord.last_diff.feed_blake3 = compute_feed_blake3(&coord.last_diff)
		return
	}

	snapshot_graph_for_diff(g, &coord.cur_diff_nodes, &coord.cur_diff_edges)

	// Nodes: Insert / Update / Delete
	for sid, cur_n in coord.cur_diff_nodes {
		if prev_n, ok := coord.prev_diff_nodes[sid]; !ok {
			append(&coord.last_diff.entries, Certified_Diff_Entry{
				entity_kind = .Node, op = .Insert,
				part_id = cur_n.part_id, stable_id = sid, acl_mask = cur_n.acl_mask,
			})
		} else if prev_n.acl_mask != cur_n.acl_mask || prev_n.part_id != cur_n.part_id {
			append(&coord.last_diff.entries, Certified_Diff_Entry{
				entity_kind = .Node, op = .Update,
				part_id = cur_n.part_id, stable_id = sid, acl_mask = cur_n.acl_mask,
			})
		}
	}
	for sid, prev_n in coord.prev_diff_nodes {
		if !(sid in coord.cur_diff_nodes) {
			append(&coord.last_diff.entries, Certified_Diff_Entry{
				entity_kind = .Node, op = .Delete,
				part_id = prev_n.part_id, stable_id = sid, acl_mask = prev_n.acl_mask,
			})
		}
	}

	// Edges: Insert / Update / Delete
	for ek, cur_e in coord.cur_diff_edges {
		if prev_e, ok := coord.prev_diff_edges[ek]; !ok {
			append(&coord.last_diff.entries, Certified_Diff_Entry{
				entity_kind = .Edge, op = .Insert,
				part_id = cur_e.part_id, stable_id = ek, aux_id = cur_e.dst_id, acl_mask = cur_e.acl_mask,
			})
		} else if prev_e.acl_mask != cur_e.acl_mask || prev_e.part_id != cur_e.part_id {
			append(&coord.last_diff.entries, Certified_Diff_Entry{
				entity_kind = .Edge, op = .Update,
				part_id = cur_e.part_id, stable_id = ek, aux_id = cur_e.dst_id, acl_mask = cur_e.acl_mask,
			})
		}
	}
	for ek, prev_e in coord.prev_diff_edges {
		if !(ek in coord.cur_diff_edges) {
			append(&coord.last_diff.entries, Certified_Diff_Entry{
				entity_kind = .Edge, op = .Delete,
				part_id = prev_e.part_id, stable_id = ek, aux_id = prev_e.dst_id, acl_mask = prev_e.acl_mask,
			})
		}
	}

	slice.sort_by(coord.last_diff.entries[:], proc(a, b: Certified_Diff_Entry) -> bool {
		if a.entity_kind != b.entity_kind do return u8(a.entity_kind) < u8(b.entity_kind)
		if a.stable_id != b.stable_id do return a.stable_id < b.stable_id
		return u8(a.op) < u8(b.op)
	})
	coord.last_diff.feed_blake3 = compute_feed_blake3(&coord.last_diff)

	// Swap prev <- cur cleanly with zero extra allocs & rebuild partition reverse keys
	tmp_n := coord.prev_diff_nodes; coord.prev_diff_nodes = coord.cur_diff_nodes; coord.cur_diff_nodes = tmp_n
	tmp_e := coord.prev_diff_edges; coord.prev_diff_edges = coord.cur_diff_edges; coord.cur_diff_edges = tmp_e

	for _, &arr in coord.prev_part_nodes do clear(&arr)
	for _, &arr in coord.prev_part_edges do clear(&arr)
	for sid, n in coord.prev_diff_nodes do put_part_key(&coord.prev_part_nodes, n.part_id, sid)
	for ek, e in coord.prev_diff_edges do put_part_key(&coord.prev_part_edges, e.part_id, ek)
	coord.diff_initialized = true
}

// Replay Certified_Diff_Feed onto a consumer shadow state after verifying its BLAKE3 seal.
apply_certified_diff_to_shadow :: proc(
	feed:         ^Certified_Diff_Feed,
	shadow_nodes: ^map[u64]Diff_Snap_Node,
	shadow_edges: ^map[u64]Diff_Snap_Edge,
) -> bool {
	if compute_feed_blake3(feed) != feed.feed_blake3 {
		return false
	}
	for e in feed.entries {
		switch e.entity_kind {
		case .Node, .Chunk, .Symbol:
			switch e.op {
			case .Insert, .Update:
				shadow_nodes^[e.stable_id] = Diff_Snap_Node{
					stable_id = e.stable_id,
					part_id   = e.part_id,
					acl_mask  = e.acl_mask,
				}
			case .Delete:
				delete_key(shadow_nodes, e.stable_id)
			}
		case .Edge:
			switch e.op {
			case .Insert, .Update:
				shadow_edges^[e.stable_id] = Diff_Snap_Edge{
					edge_key_hash = e.stable_id,
					part_id       = e.part_id,
					dst_id        = e.aux_id,
					acl_mask      = e.acl_mask,
				}
			case .Delete:
				delete_key(shadow_edges, e.stable_id)
			}
		}
	}
	return true
}

// ── Atomic EBR Cohort Publication & Reader Access ────────────────────────────

publish_cohort_ebr :: proc(
	coord:           ^Ingest_Coordinator,
	fault:           Publication_Fault = .None,
	published_ms:    u64 = 0,
	dirty_parts:     []u32 = nil,
	force_full_sync: bool = false,
) -> Pipeline_State_Error {
	if fault == .Abort_Staging_Before_Swap {
		coord.last_stats.rolled_back = true
		return .Fault_Aborted
	}

	cand_cohort := coord.cohort_seq + 1
	cand_graph_gen := coord.graph_gen_id + 1

	staged_ptr := Coherent_Cohort_Pointer{
		cohort_id        = cand_cohort,
		source_gen       = coord.source_gen,
		substrate_gen    = coord.substrate_gen,
		eyes_gen         = coord.eyes_gen_id,
		graph_gen        = cand_graph_gen,
		permission_epoch = coord.permission_epoch,
		vault_epoch      = coord.vault_epoch,
		bc1_commit_id    = coord.bc1_commit_id,
		published_ms     = published_ms,
	}
	coord.working_graph.generation_id = cand_graph_gen
	coord.working_graph.vault_epoch = coord.vault_epoch
	coord.working_graph.bc1_commit_id = coord.bc1_commit_id
	coord.working_graph.env_digest = coord.env_digest

	expected_manifest := compute_cohort_manifest(coord, staged_ptr, &coord.working_graph)
	if fault == .Corrupt_Staged_Manifest {
		corrupted := expected_manifest
		corrupted[0] ~= 0xFF
		if corrupted != expected_manifest {
			coord.last_stats.rolled_back = true
			return .Manifest_Corrupted
		}
	}
	staged_ptr.manifest_blake3 = expected_manifest

	if coord.bedrock.commit_proc != nil {
		wire := grp.phgx_to_bytes(&coord.working_graph, expected_manifest)
		defer delete(wire)
		bres := coord.bedrock.commit_proc(coord.bedrock.user_data, &staged_ptr, wire[:])
		if !bres.ok {
			coord.last_stats.rolled_back = true
			return .Fault_Aborted
		}
		coord.vault_epoch = bres.vault_epoch
		coord.bc1_commit_id = bres.bc1_commit_id
		staged_ptr.vault_epoch = bres.vault_epoch
		staged_ptr.bc1_commit_id = bres.bc1_commit_id
		coord.working_graph.vault_epoch = bres.vault_epoch
		coord.working_graph.bc1_commit_id = bres.bc1_commit_id
		staged_ptr.manifest_blake3 = compute_cohort_manifest(coord, staged_ptr, &coord.working_graph)
	}

	cur_active := sync.atomic_load(&coord.active_ebr_slot)
	next_slot := i32(1) - cur_active

	// Wait until all EBR readers leave inactive slot before reclaiming it
	for sync.atomic_load(&coord.ebr_slots[next_slot].active_readers) > 0 {
		thread.yield()
	}

	prev_cohort := coord.ebr_slots[cur_active].meta.cohort_id
	nslot := &coord.ebr_slots[next_slot]
	can_inc_slot := !force_full_sync &&
	                nslot.synced_once &&
	                !nslot.needs_full_sync &&
	                nslot.graph.compaction_count == coord.working_graph.compaction_count &&
	                len(nslot.pending_parts) <= 128

	if can_inc_slot {
		sync_partitions_into_slot(coord, &nslot.graph, &coord.working_graph, nslot.pending_parts[:])
		nslot.needs_full_sync = false
		clear(&nslot.pending_parts)
	} else {
		new_view_graph := graph_clone(&coord.working_graph)
		grp.graph_destroy(&nslot.graph)
		nslot.graph = new_view_graph
		nslot.synced_once = true
		nslot.needs_full_sync = false
		clear(&nslot.pending_parts)
	}
	nslot.meta = staged_ptr
	nslot.retired = false

	// Atomic publication root swap!
	sync.atomic_store(&coord.active_ebr_slot, next_slot)

	coord.cohort_seq = cand_cohort
	coord.graph_gen_id = cand_graph_gen
	append(&coord.pinned_history, staged_ptr)

	build_certified_diff(coord, prev_cohort, cand_cohort, &coord.working_graph, dirty_parts, force_full_sync)

	if fault != .Crash_After_Commit_Before_Watermark {
		coord.watermark_cohort = coord.cohort_seq
	}
	return .Ok
}

// Acquire lock-free EBR cohort reader under explicit Consistency_Policy.
acquire_reader_cohort :: proc(
	coord:      ^Ingest_Coordinator,
	policy:     Consistency_Policy = .Latest_Coherent,
	pinned_id:  u64 = 0,
) -> (view: ^Reader_Cohort_View, status: Pipeline_State_Error) {
	for {
		slot := sync.atomic_load(&coord.active_ebr_slot)
		v := &coord.ebr_slots[slot]
		sync.atomic_add(&v.active_readers, 1)
		if sync.atomic_load(&coord.active_ebr_slot) == slot {
			view = v
			break
		}
		sync.atomic_sub(&v.active_readers, 1)
	}

	switch policy {
	case .Latest_Coherent, .Historical:
		return view, .Ok
	case .Strict_Current:
		expected_src := sync.atomic_load(&coord.source_gen)
		if view.meta.source_gen < expected_src {
			release_reader_cohort(view)
			return nil, .Policy_Stale_Source
		}
		return view, .Ok
	case .Pinned_Cohort:
		if view.meta.cohort_id == pinned_id {
			return view, .Ok
		}
		// Check inactive ping-pong slot if pinned matches immediate predecessor
		other_slot := i32(1) - sync.atomic_load(&coord.active_ebr_slot)
		ov := &coord.ebr_slots[other_slot]
		sync.atomic_add(&ov.active_readers, 1)
		if ov.meta.cohort_id == pinned_id && !ov.retired {
			release_reader_cohort(view)
			return ov, .Ok
		}
		sync.atomic_sub(&ov.active_readers, 1)
		release_reader_cohort(view)
		return nil, .Policy_Pinned_Unavailable
	}
	return view, .Ok
}

release_reader_cohort :: proc(view: ^Reader_Cohort_View) {
	if view == nil do return
	sync.atomic_sub(&view.active_readers, 1)
}
