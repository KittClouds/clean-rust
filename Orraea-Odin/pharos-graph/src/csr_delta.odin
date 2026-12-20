package pharos_graph

import "core:unicode"
import "core:unicode/utf8"

// ── FNV-1a-64 Lowercased Seed Hashing ────────────────────────────────────────

@(private)
hash_lower_str :: proc(s: string, buf: ^[dynamic]u8) -> (h: u64, lower_s: string) {
	clear(buf)
	for b in transmute([]u8)s {
		if b < 0x80 {
			c := b + 32 if (b >= 'A' && b <= 'Z') else b
			append(buf, c)
		} else {
			// Slow UTF-8 path only when non-ASCII encountered
			clear(buf)
			for r in s {
				lr := unicode.to_lower(r)
				if lr < 0x80 {
					append(buf, u8(lr))
				} else {
					enc, w := utf8.encode_rune(lr)
					append(buf, ..enc[:w])
				}
			}
			break
		}
	}
	hv: u64 = 14695981039346656037
	for c in buf^ {
		hv ~= u64(c)
		hv *= 1099511628211
	}
	return hv, string(buf[:])
}

// ── Bitset Helpers ───────────────────────────────────────────────────────────

@(private)
bitset_resize_zero :: proc(bits: ^[dynamic]u64, bit_count: int) {
	words := (bit_count + 63) >> 6
	old := len(bits^)
	if words > old {
		resize(bits, words)
		for i in old ..< words {
			bits^[i] = 0
		}
	}
}

@(private)
bitset_reset :: proc(bits: ^[dynamic]u64, bit_count: int) {
	words := (bit_count + 63) >> 6
	resize(bits, words)
	for i in 0 ..< words {
		bits^[i] = 0
	}
}

bitset_get :: #force_inline proc "contextless" (bits: []u64, idx: u32) -> bool {
	w := int(idx >> 6)
	if w >= len(bits) do return false
	return (bits[w] & (u64(1) << (idx & 63))) != 0
}

bitset_set :: #force_inline proc(bits: ^[dynamic]u64, idx: u32) {
	w := int(idx >> 6)
	if w >= len(bits^) {
		bitset_resize_zero(bits, int(idx) + 1)
	}
	bits^[w] |= u64(1) << (idx & 63)
}

bitset_clear :: #force_inline proc(bits: []u64, idx: u32) {
	w := int(idx >> 6)
	if w < len(bits) {
		bits[w] &= ~(u64(1) << (idx & 63))
	}
}

node_is_dead :: #force_inline proc "contextless" (g: ^Pharos_Graph, idx: u32) -> bool {
	if int(idx) >= len(g.nodes) do return true
	return bitset_get(g.node_dead[:], idx)
}

// ── String Slab & Evidence Helpers ───────────────────────────────────────────

alloc_string_ref :: proc(g: ^Pharos_Graph, s: string) -> String_Ref {
	if len(s) == 0 do return String_Ref{offset = 0, length = 0}
	off := u32(len(g.strings))
	append(&g.strings, ..transmute([]u8)s)
	return String_Ref{offset = off, length = u32(len(s))}
}

get_string :: #force_inline proc "contextless" (g: ^Pharos_Graph, ref: String_Ref) -> string {
	if ref.length == 0 do return ""
	end := u64(ref.offset) + u64(ref.length)
	if end > u64(len(g.strings)) do return ""
	return string(g.strings[ref.offset : u32(end)])
}

@(private)
append_binding_array :: proc(g: ^Pharos_Graph, new_bindings: []Partition_Input_Binding) -> u32 {
	base_idx := u32(len(g.bindings))
	for b in new_bindings {
		rref := alloc_string_ref(g, b.reason)
		append(&g.bindings, Evidence_Binding{
			binding_id      = b.binding_id,
			handle          = b.handle,
			chunk_id        = b.chunk_id,
			reason          = rref,
			confidence_bits = transmute(u32)b.confidence,
			role            = b.role,
			flags           = b.flags,
		})
	}
	return base_idx
}

@(private)
bind_node_ev :: proc(g: ^Pharos_Graph, node: ^Graph_Node, base_bidx: u32, ev_indices: []u32) {
	if len(ev_indices) == 0 {
		node.ev_off = 0
		node.ev_len = 0
		return
	}
	off := u32(len(g.ev_links))
	has_insp := false
	has_prov := false
	for li in ev_indices {
		bi := base_bidx + li
		append(&g.ev_links, bi)
		role := g.bindings[bi].role
		if role == .Inspector do has_insp = true
		if role == .Provenance do has_prov = true
	}
	node.ev_off = off
	node.ev_len = u16(len(ev_indices))
	if has_insp do node.flags |= NODE_FLAG_HAS_INSPECTOR
	if has_prov do node.flags |= NODE_FLAG_HAS_PROVENANCE
}

@(private)
bind_edge_ev :: proc(g: ^Pharos_Graph, ce: ^CSR_Edge, base_bidx: u32, ev_indices: []u32) {
	if len(ev_indices) == 0 {
		ce.ev_off = NONE_U32
		ce.flags &= ~EDGE_FLAG_MULTI_EV
		return
	}
	if len(ev_indices) == 1 {
		ce.ev_off = base_bidx + ev_indices[0]
		ce.flags &= ~EDGE_FLAG_MULTI_EV
		return
	}
	link_off := u32(len(g.ev_links))
	for li in ev_indices {
		append(&g.ev_links, base_bidx + li)
	}
	span_idx := u32(len(g.edge_ev_spans))
	append(&g.edge_ev_spans, Ev_Link_Span{offset = link_off, length = u32(len(ev_indices))})
	ce.ev_off = span_idx
	ce.flags |= EDGE_FLAG_MULTI_EV
}

edge_ev_slice_len :: #force_inline proc "contextless" (ce: CSR_Edge, spans: []Ev_Link_Span) -> u16 {
	if ce.ev_off == NONE_U32 do return 0
	if (ce.flags & EDGE_FLAG_MULTI_EV) == 0 do return 1
	if int(ce.ev_off) >= len(spans) do return 0
	return u16(spans[ce.ev_off].length)
}

edge_primary_ev_id :: #force_inline proc "contextless" (g: ^Pharos_Graph, ce: CSR_Edge) -> u64 {
	if ce.ev_off == NONE_U32 do return 0
	if (ce.flags & EDGE_FLAG_MULTI_EV) == 0 {
		if int(ce.ev_off) < len(g.bindings) {
			return g.bindings[ce.ev_off].binding_id
		}
		return 0
	}
	if int(ce.ev_off) >= len(g.edge_ev_spans) do return 0
	sp := g.edge_ev_spans[ce.ev_off]
	if sp.length == 0 || int(sp.offset) >= len(g.ev_links) do return 0
	bi := g.ev_links[sp.offset]
	if int(bi) >= len(g.bindings) do return 0
	return g.bindings[bi].binding_id
}

// ── Seed Registration ────────────────────────────────────────────────────────

@(private)
seed_register_one :: proc(m: ^map[u64]u32, links: ^[dynamic]Seed_Link, key: string, node_idx: u32, buf: ^[dynamic]u8) {
	if len(key) == 0 do return
	h, _ := hash_lower_str(key, buf)
	head, exists := m^[h]
	new_link_idx := u32(len(links^))
	append(links, Seed_Link{
		node_idx = node_idx,
		next     = head if exists else NONE_U32,
	})
	m^[h] = new_link_idx
}

register_node_seeds :: proc(g: ^Pharos_Graph, node_idx: u32, buf: ^[dynamic]u8) {
	nd := g.nodes[node_idx]
	q := get_string(g, nd.qualified)
	n := get_string(g, nd.name)
	seed_register_one(&g.by_qual_lower, &g.seed_links, q, node_idx, buf)
	seed_register_one(&g.by_name_lower, &g.seed_links, n, node_idx, buf)
}

rebuild_seed_indices :: proc(g: ^Pharos_Graph) {
	clear(&g.by_qual_lower)
	clear(&g.by_name_lower)
	clear(&g.seed_links)
	buf := make([dynamic]u8, 0, 256, context.temp_allocator)
	for i in 0 ..< len(g.nodes) {
		idx := u32(i)
		if !node_is_dead(g, idx) {
			register_node_seeds(g, idx, &buf)
		}
	}
}

// ── Lifecycle ────────────────────────────────────────────────────────────────

@(private)
clear_part_map :: proc(m: ^map[u32][dynamic]u32) {
	for _, &arr in m^ {
		delete(arr)
	}
	clear(m)
}

@(private)
destroy_part_map :: proc(m: ^map[u32][dynamic]u32) {
	for _, &arr in m^ {
		delete(arr)
	}
	delete(m^)
}

graph_init :: proc(generation_id: u64 = 1, policy: Compaction_Policy = DEFAULT_COMPACTION_POLICY) -> Pharos_Graph {
	return Pharos_Graph{
		generation_id   = generation_id,
		tx_epoch        = 1,
		compact_policy  = policy,
		nodes           = make([dynamic]Graph_Node, 0, 256),
		node_dead       = make([dynamic]u64, 0, 16),
		stable_to_idx   = make(map[u64]u32, 256),
		out_offsets     = make([dynamic]u32, 1, 257), // 0, 0
		out_edges       = make([dynamic]CSR_Edge, 0, 512),
		in_offsets      = make([dynamic]u32, 1, 257),
		in_edge_ids     = make([dynamic]u32, 0, 512),
		edge_sources    = make([dynamic]u32, 0, 512),
		base_edge_dead  = make([dynamic]u64, 0, 16),
		delta_out_head  = make([dynamic]u32, 0, 256),
		delta_in_head   = make([dynamic]u32, 0, 256),
		delta_edges     = make([dynamic]Delta_Edge, 0, 128),
		delta_edge_dead = make([dynamic]u64, 0, 8),
		part_base_edges = make(map[u32][dynamic]u32, 64),
		part_delta_edges= make(map[u32][dynamic]u32, 64),
		part_nodes      = make(map[u32][dynamic]u32, 64),
		strings         = make([dynamic]u8, 0, 4096),
		bindings        = make([dynamic]Evidence_Binding, 0, 128),
		ev_links        = make([dynamic]u32, 0, 256),
		edge_ev_spans   = make([dynamic]Ev_Link_Span, 0, 64),
		by_qual_lower   = make(map[u64]u32, 256),
		by_name_lower   = make(map[u64]u32, 256),
		seed_links      = make([dynamic]Seed_Link, 0, 512),
	}
}

narrative_destroy :: proc(n: ^Narrative_Tables) {
	delete(n.documents)
	delete(n.chunks)
	delete(n.sentences)
	delete(n.spans)
	delete(n.entities)
	delete(n.mentions)
	delete(n.evidence)
	delete(n.accepted_edges)
	delete(n.candidate_edges)
	delete(n.adjudications)
	delete(n.decisions)
	delete(n.capabilities)
	delete(n.identities)
	delete(n.stage_receipts)
	n^ = {}
}

graph_destroy :: proc(g: ^Pharos_Graph) {
	if g == nil do return
	delete(g.nodes)
	delete(g.node_dead)
	delete(g.stable_to_idx)
	delete(g.out_offsets)
	delete(g.out_edges)
	delete(g.in_offsets)
	delete(g.in_edge_ids)
	delete(g.edge_sources)
	delete(g.base_edge_dead)
	delete(g.delta_out_head)
	delete(g.delta_in_head)
	delete(g.delta_edges)
	delete(g.delta_edge_dead)
	destroy_part_map(&g.part_base_edges)
	destroy_part_map(&g.part_delta_edges)
	destroy_part_map(&g.part_nodes)
	delete(g.strings)
	delete(g.bindings)
	delete(g.ev_links)
	delete(g.edge_ev_spans)
	delete(g.by_qual_lower)
	delete(g.by_name_lower)
	delete(g.seed_links)
	narrative_destroy(&g.narrative)
	g^ = {}
}

// ── Fast Cold Build (O(N + E) Dual-Index Counting Sort) ───────────────────────

Cold_Node_Item :: struct {
	part_id: u32,
	node:    Partition_Input_Node,
}

Cold_Edge_Item :: struct {
	part_id: u32,
	edge:    Partition_Input_Edge,
}

graph_cold_build :: proc(
	nodes_in:      []Cold_Node_Item,
	edges_in:      []Cold_Edge_Item,
	bindings_in:   []Partition_Input_Binding,
	generation_id: u64 = 1,
	policy:        Compaction_Policy = DEFAULT_COMPACTION_POLICY,
) -> Pharos_Graph {
	n_cnt := len(nodes_in)
	e_cnt := len(edges_in)
	g := Pharos_Graph{
		generation_id   = generation_id,
		tx_epoch        = 1,
		compact_policy  = policy,
		nodes           = make([dynamic]Graph_Node, 0, n_cnt),
		node_dead       = make([dynamic]u64, (n_cnt + 63) >> 6),
		stable_to_idx   = make(map[u64]u32, max(64, n_cnt)),
		out_offsets     = make([dynamic]u32, n_cnt + 1),
		out_edges       = make([dynamic]CSR_Edge, e_cnt),
		in_offsets      = make([dynamic]u32, n_cnt + 1),
		in_edge_ids     = make([dynamic]u32, e_cnt),
		edge_sources    = make([dynamic]u32, e_cnt),
		base_edge_dead  = make([dynamic]u64, (e_cnt + 63) >> 6),
		delta_out_head  = make([dynamic]u32, n_cnt),
		delta_in_head   = make([dynamic]u32, n_cnt),
		delta_edges     = make([dynamic]Delta_Edge, 0, 64),
		delta_edge_dead = make([dynamic]u64, 0, 8),
		part_base_edges = make(map[u32][dynamic]u32, 64),
		part_delta_edges= make(map[u32][dynamic]u32, 64),
		part_nodes      = make(map[u32][dynamic]u32, 64),
		strings         = make([dynamic]u8, 0, max(1024, n_cnt * 32)),
		bindings        = make([dynamic]Evidence_Binding, 0, len(bindings_in)),
		ev_links        = make([dynamic]u32, 0, len(bindings_in) * 2),
		edge_ev_spans   = make([dynamic]Ev_Link_Span, 0, 64),
		by_qual_lower   = make(map[u64]u32, max(64, n_cnt)),
		by_name_lower   = make(map[u64]u32, max(64, n_cnt)),
		seed_links      = make([dynamic]Seed_Link, 0, max(128, n_cnt * 2)),
	}

	for &h in g.delta_out_head do h = NONE_U32
	for &h in g.delta_in_head do h = NONE_U32

	base_bidx := append_binding_array(&g, bindings_in)
	lbuf := make([dynamic]u8, 0, 256, context.temp_allocator)

	// 1. Insert nodes
	for item in nodes_in {
		idx := u32(len(g.nodes))
		gn := Graph_Node{
			stable_id   = item.node.stable_id,
			acl_mask    = item.node.acl_mask,
			name        = alloc_string_ref(&g, item.node.name),
			qualified   = alloc_string_ref(&g, item.node.qualified),
			source_path = alloc_string_ref(&g, item.node.source_path),
			repo_or_ns  = alloc_string_ref(&g, item.node.repo_or_ns),
			owner_part  = item.part_id,
			kind        = item.node.kind,
			domain      = item.node.domain,
			flags       = item.node.flags,
		}
		bind_node_ev(&g, &gn, base_bidx, item.node.ev_indices)
		append(&g.nodes, gn)
		g.stable_to_idx[item.node.stable_id] = idx
		register_node_seeds(&g, idx, &lbuf)

		if item.part_id in g.part_nodes {
			append(&g.part_nodes[item.part_id], idx)
		} else {
			pn := make([dynamic]u32, 0, 8)
			append(&pn, idx)
			g.part_nodes[item.part_id] = pn
		}
	}
	g.live_nodes = u32(len(g.nodes))
	if n_cnt == 0 || e_cnt == 0 {
		resize(&g.out_edges, 0)
		resize(&g.in_edge_ids, 0)
		resize(&g.edge_sources, 0)
		return g
	}

	// 2. Resolve edge endpoints & count degrees
	out_cnt := make([]u32, n_cnt, context.temp_allocator)
	in_cnt  := make([]u32, n_cnt, context.temp_allocator)
	resolved_pairs := make([][2]u32, e_cnt, context.temp_allocator)
	valid_edges := 0

	for item, ei in edges_in {
		src_idx, ok_s := g.stable_to_idx[item.edge.src_stable_id]
		dst_idx, ok_d := g.stable_to_idx[item.edge.dst_stable_id]
		if !ok_s || !ok_d {
			resolved_pairs[ei] = {NONE_U32, NONE_U32}
			continue
		}
		resolved_pairs[ei] = {src_idx, dst_idx}
		out_cnt[src_idx] += 1
		in_cnt[dst_idx] += 1
		valid_edges += 1
	}

	if valid_edges != e_cnt {
		resize(&g.out_edges, valid_edges)
		resize(&g.in_edge_ids, valid_edges)
		resize(&g.edge_sources, valid_edges)
		bitset_reset(&g.base_edge_dead, valid_edges)
	}

	// Prefix sums
	out_cur := make([]u32, n_cnt, context.temp_allocator)
	in_cur  := make([]u32, n_cnt, context.temp_allocator)
	acc_o: u32 = 0
	acc_i: u32 = 0
	for u in 0 ..< n_cnt {
		g.out_offsets[u] = acc_o
		g.in_offsets[u] = acc_i
		out_cur[u] = acc_o
		in_cur[u] = acc_i
		acc_o += out_cnt[u]
		acc_i += in_cnt[u]
	}
	g.out_offsets[n_cnt] = acc_o
	g.in_offsets[n_cnt] = acc_i

	// 3. Scatter outgoing CSR & partition ownership
	for item, ei in edges_in {
		pair := resolved_pairs[ei]
		src_idx := pair[0]
		dst_idx := pair[1]
		if src_idx == NONE_U32 do continue

		eid := out_cur[src_idx]
		out_cur[src_idx] = eid + 1

		ce := CSR_Edge{
			acl_mask   = item.edge.acl_mask,
			target     = dst_idx,
			owner_part = item.part_id,
			kind       = item.edge.kind,
			certainty  = item.edge.certainty,
			flags      = item.edge.flags,
		}
		bind_edge_ev(&g, &ce, base_bidx, item.edge.ev_indices)
		g.out_edges[eid] = ce
		g.edge_sources[eid] = src_idx

		if item.part_id in g.part_base_edges {
			append(&g.part_base_edges[item.part_id], eid)
		} else {
			pe := make([dynamic]u32, 0, 64)
			append(&pe, eid)
			g.part_base_edges[item.part_id] = pe
		}
	}

	// 4. Scatter incoming CSR referencing exact base `eid`
	for eid in 0 ..< u32(valid_edges) {
		dst_idx := g.out_edges[eid].target
		pos := in_cur[dst_idx]
		in_cur[dst_idx] = pos + 1
		g.in_edge_ids[pos] = eid
	}

	g.live_edges = u32(valid_edges)
	return g
}

// ── O(changed_edges) Partition Replacement + Auto-Compaction ─────────────────

pharos_replace_partition :: proc(
	g:            ^Pharos_Graph,
	part_id:      u32,
	new_nodes:    []Partition_Input_Node,
	new_edges:    []Partition_Input_Edge,
	new_bindings: []Partition_Input_Binding,
) {
	g.tx_epoch += 1

	// 1. Tombstone previous base & delta edges owned by `part_id`
	if p_base, ok := &g.part_base_edges[part_id]; ok {
		for eid in p_base^ {
			if !bitset_get(g.base_edge_dead[:], eid) {
				bitset_set(&g.base_edge_dead, eid)
				g.dead_base_edges += 1
				g.live_edges -= 1
			}
		}
		clear(p_base)
	}
	if p_delta, ok := &g.part_delta_edges[part_id]; ok {
		for deid in p_delta^ {
			if !bitset_get(g.delta_edge_dead[:], deid) {
				bitset_set(&g.delta_edge_dead, deid)
				g.dead_delta_edges += 1
				g.live_edges -= 1
			}
		}
		clear(p_delta)
	} else {
		g.part_delta_edges[part_id] = make([dynamic]u32, 0, max(8, len(new_edges)))
	}

	base_bidx := append_binding_array(g, new_bindings)
	lbuf := make([dynamic]u8, 0, 256, context.temp_allocator)
	new_id_set := make(map[u64]struct{}, max(8, len(new_nodes)), context.temp_allocator)

	// 2. Preserve existing node_idx for surviving stable_ids; append brand-new nodes
	new_part_nodes := make([dynamic]u32, 0, len(new_nodes))
	for in_nd in new_nodes {
		new_id_set[in_nd.stable_id] = {}
		if idx, exists := g.stable_to_idx[in_nd.stable_id]; exists {
			was_dead := bitset_get(g.node_dead[:], idx)
			if was_dead {
				bitset_clear(g.node_dead[:], idx)
				g.live_nodes += 1
			}
			nd := &g.nodes[idx]
			old_name := get_string(g, nd.name)
			old_qual := get_string(g, nd.qualified)
			name_changed := old_name != in_nd.name
			qual_changed := old_qual != in_nd.qualified

			nd.acl_mask = in_nd.acl_mask
			if name_changed do nd.name = alloc_string_ref(g, in_nd.name)
			if qual_changed do nd.qualified = alloc_string_ref(g, in_nd.qualified)
			nd.source_path = alloc_string_ref(g, in_nd.source_path)
			nd.repo_or_ns = alloc_string_ref(g, in_nd.repo_or_ns)
			nd.owner_part = part_id
			nd.kind = in_nd.kind
			nd.domain = in_nd.domain
			nd.flags = in_nd.flags
			bind_node_ev(g, nd, base_bidx, in_nd.ev_indices)

			if was_dead || name_changed {
				seed_register_one(&g.by_name_lower, &g.seed_links, in_nd.name, idx, &lbuf)
			}
			if was_dead || qual_changed {
				seed_register_one(&g.by_qual_lower, &g.seed_links, in_nd.qualified, idx, &lbuf)
			}
			append(&new_part_nodes, idx)
		} else {
			new_idx := u32(len(g.nodes))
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
			bind_node_ev(g, &gn, base_bidx, in_nd.ev_indices)
			append(&g.nodes, gn)
			bitset_resize_zero(&g.node_dead, len(g.nodes))
			append(&g.delta_out_head, NONE_U32)
			append(&g.delta_in_head, NONE_U32)
			g.stable_to_idx[in_nd.stable_id] = new_idx
			register_node_seeds(g, new_idx, &lbuf)
			g.live_nodes += 1
			append(&new_part_nodes, new_idx)
		}
	}

	// Tombstone removed nodes previously owned by `part_id`
	if old_pn, ok := &g.part_nodes[part_id]; ok {
		for old_idx in old_pn^ {
			if int(old_idx) < len(g.nodes) && g.nodes[old_idx].owner_part == part_id {
				sid := g.nodes[old_idx].stable_id
				if !(sid in new_id_set) && !bitset_get(g.node_dead[:], old_idx) {
					bitset_set(&g.node_dead, old_idx)
					g.live_nodes -= 1
					// Also account for any OTHER partitions' base/delta edges pointing into/out of dead node?
					// Kept cleanly in live/dead checks during traversal; live_edges adjusts on compaction.
				}
			}
		}
		delete(old_pn^)
	}
	g.part_nodes[part_id] = new_part_nodes

	// 3. Append live delta edges chained per src (out) and per dst (in)
	p_delta_list := &g.part_delta_edges[part_id]
	for e in new_edges {
		src_idx, ok_s := g.stable_to_idx[e.src_stable_id]
		dst_idx, ok_d := g.stable_to_idx[e.dst_stable_id]
		if !ok_s || !ok_d do continue
		if node_is_dead(g, src_idx) || node_is_dead(g, dst_idx) do continue

		deid := u32(len(g.delta_edges))
		ce := CSR_Edge{
			acl_mask   = e.acl_mask,
			target     = dst_idx,
			owner_part = part_id,
			kind       = e.kind,
			certainty  = e.certainty,
			flags      = e.flags,
		}
		bind_edge_ev(g, &ce, base_bidx, e.ev_indices)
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

	// 4. Optional auto-compaction
	if g.compact_policy.auto_compact {
		total_slots := len(g.out_edges) + len(g.delta_edges)
		if len(g.delta_edges) >= int(g.compact_policy.min_delta_to_compact) && total_slots > 0 {
			dead_total := u64(g.dead_base_edges + g.dead_delta_edges)
			if dead_total * 100 >= u64(total_slots) * u64(g.compact_policy.dead_ratio_percent) {
				pharos_compact(g)
			}
		}
	}
}

// ── Merge Base CSR + Live Deltas into Clean Compact Base CSR Generation ───────

pharos_compact :: proc(g: ^Pharos_Graph) {
	if g == nil do return

	old_n := len(g.nodes)
	new_node_idx := make([]u32, old_n, context.temp_allocator)
	live_n: u32 = 0
	for i in 0 ..< old_n {
		if node_is_dead(g, u32(i)) {
			new_node_idx[i] = NONE_U32
		} else {
			new_node_idx[i] = live_n
			live_n += 1
		}
	}

	// Compact live nodes & re-intern live strings (preserves bindings/ev_links intact or compacts cleanly)
	new_nodes := make([dynamic]Graph_Node, 0, int(live_n))
	new_strings := make([dynamic]u8, 0, max(1024, len(g.strings)))
	reintern :: proc(g: ^Pharos_Graph, ns: ^[dynamic]u8, ref: String_Ref) -> String_Ref {
		if ref.length == 0 do return String_Ref{0, 0}
		s := get_string(g, ref)
		off := u32(len(ns^))
		append(ns, ..transmute([]u8)s)
		return String_Ref{offset = off, length = u32(len(s))}
	}

	clear(&g.stable_to_idx)
	clear_part_map(&g.part_nodes)
	for i in 0 ..< old_n {
		if new_node_idx[i] == NONE_U32 do continue
		nd := g.nodes[i]
		nd.name = reintern(g, &new_strings, nd.name)
		nd.qualified = reintern(g, &new_strings, nd.qualified)
		nd.source_path = reintern(g, &new_strings, nd.source_path)
		nd.repo_or_ns = reintern(g, &new_strings, nd.repo_or_ns)
		nidx := u32(len(new_nodes))
		append(&new_nodes, nd)
		g.stable_to_idx[nd.stable_id] = nidx
		if nd.owner_part in g.part_nodes {
			append(&g.part_nodes[nd.owner_part], nidx)
		} else {
			pn := make([dynamic]u32, 0, 8)
			append(&pn, nidx)
			g.part_nodes[nd.owner_part] = pn
		}
	}

	// Reintern binding reasons & decision reasons into compact string slab
	for &b in g.bindings {
		b.reason = reintern(g, &new_strings, b.reason)
	}
	for &doc in g.narrative.documents do doc.source_id = reintern(g, &new_strings, doc.source_id)
	for &sp in g.narrative.spans do sp.label = reintern(g, &new_strings, sp.label)
	for &ent in g.narrative.entities {
		ent.label = reintern(g, &new_strings, ent.label)
		ent.custom_kind = reintern(g, &new_strings, ent.custom_kind)
	}
	for &dec in g.narrative.decisions do dec.reason = reintern(g, &new_strings, dec.reason)
	for &cap in g.narrative.capabilities {
		cap.name = reintern(g, &new_strings, cap.name)
		cap.producer = reintern(g, &new_strings, cap.producer)
	}
	for &id in g.narrative.identities {
		id.name = reintern(g, &new_strings, id.name)
		id.runtime = reintern(g, &new_strings, id.runtime)
	}
	for &sr in g.narrative.stage_receipts do sr.name = reintern(g, &new_strings, sr.name)

	// Count live base + delta edges
	out_cnt := make([]u32, int(live_n), context.temp_allocator)
	in_cnt  := make([]u32, int(live_n), context.temp_allocator)
	live_e: u32 = 0

	base_n := max(0, len(g.out_offsets) - 1)
	for u in 0 ..< base_n {
		nu := new_node_idx[u]
		if nu == NONE_U32 do continue
		for eid in g.out_offsets[u] ..< g.out_offsets[u + 1] {
			if bitset_get(g.base_edge_dead[:], eid) do continue
			ce := g.out_edges[eid]
			nv := new_node_idx[ce.target]
			if nv == NONE_U32 do continue
			out_cnt[nu] += 1
			in_cnt[nv] += 1
			live_e += 1
		}
	}
	for de, deid in g.delta_edges {
		if bitset_get(g.delta_edge_dead[:], u32(deid)) do continue
		nu := new_node_idx[de.src]
		nv := new_node_idx[de.edge.target]
		if nu == NONE_U32 || nv == NONE_U32 do continue
		out_cnt[nu] += 1
		in_cnt[nv] += 1
		live_e += 1
	}

	new_out_off := make([dynamic]u32, int(live_n) + 1)
	new_in_off  := make([dynamic]u32, int(live_n) + 1)
	out_cur := make([]u32, int(live_n), context.temp_allocator)
	in_cur  := make([]u32, int(live_n), context.temp_allocator)
	acc_o: u32 = 0
	acc_i: u32 = 0
	for u in 0 ..< int(live_n) {
		new_out_off[u] = acc_o
		new_in_off[u] = acc_i
		out_cur[u] = acc_o
		in_cur[u] = acc_i
		acc_o += out_cnt[u]
		acc_i += in_cnt[u]
	}
	new_out_off[live_n] = acc_o
	new_in_off[live_n] = acc_i

	new_out_edges := make([dynamic]CSR_Edge, int(live_e))
	new_in_ids    := make([dynamic]u32, int(live_e))
	new_sources   := make([dynamic]u32, int(live_e))
	clear_part_map(&g.part_base_edges)
	clear_part_map(&g.part_delta_edges)

	scatter_edge :: proc(
		g: ^Pharos_Graph,
		nu, nv: u32,
		ce: CSR_Edge,
		out_cur: []u32,
		new_out_edges: []CSR_Edge,
		new_sources: []u32,
	) {
		ce_new := ce
		ce_new.target = nv
		eid := out_cur[nu]
		out_cur[nu] = eid + 1
		new_out_edges[eid] = ce_new
		new_sources[eid] = nu
		if ce_new.owner_part in g.part_base_edges {
			append(&g.part_base_edges[ce_new.owner_part], eid)
		} else {
			pe := make([dynamic]u32, 0, 16)
			append(&pe, eid)
			g.part_base_edges[ce_new.owner_part] = pe
		}
	}

	for u in 0 ..< base_n {
		nu := new_node_idx[u]
		if nu == NONE_U32 do continue
		for eid in g.out_offsets[u] ..< g.out_offsets[u + 1] {
			if bitset_get(g.base_edge_dead[:], eid) do continue
			ce := g.out_edges[eid]
			nv := new_node_idx[ce.target]
			if nv == NONE_U32 do continue
			scatter_edge(g, nu, nv, ce, out_cur, new_out_edges[:], new_sources[:])
		}
	}
	for de, deid in g.delta_edges {
		if bitset_get(g.delta_edge_dead[:], u32(deid)) do continue
		nu := new_node_idx[de.src]
		nv := new_node_idx[de.edge.target]
		if nu == NONE_U32 || nv == NONE_U32 do continue
		scatter_edge(g, nu, nv, de.edge, out_cur, new_out_edges[:], new_sources[:])
	}

	for eid in 0 ..< live_e {
		nv := new_out_edges[eid].target
		pos := in_cur[nv]
		in_cur[nv] = pos + 1
		new_in_ids[pos] = eid
	}

	delete(g.nodes); g.nodes = new_nodes
	delete(g.strings); g.strings = new_strings
	delete(g.out_offsets); g.out_offsets = new_out_off
	delete(g.out_edges); g.out_edges = new_out_edges
	delete(g.in_offsets); g.in_offsets = new_in_off
	delete(g.in_edge_ids); g.in_edge_ids = new_in_ids
	delete(g.edge_sources); g.edge_sources = new_sources

	bitset_reset(&g.node_dead, int(live_n))
	bitset_reset(&g.base_edge_dead, int(live_e))
	clear(&g.delta_edges)
	bitset_reset(&g.delta_edge_dead, 0)

	resize(&g.delta_out_head, int(live_n))
	resize(&g.delta_in_head, int(live_n))
	for &h in g.delta_out_head do h = NONE_U32
	for &h in g.delta_in_head do h = NONE_U32

	g.live_nodes = live_n
	g.live_edges = live_e
	g.dead_base_edges = 0
	g.dead_delta_edges = 0
	g.compaction_count += 1
	rebuild_seed_indices(g)
}
