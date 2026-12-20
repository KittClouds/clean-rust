package pharos_graph

import "core:slice"
import "core:unicode"
import "core:unicode/utf8"
import sub "../../pharos-substrate/src"

// ── Lifecycle (Zero Steady-State Allocations) ──────────────────────────────

traversal_scratch_init :: proc(node_cap: int = 1024, seen_cap: int = 2048) -> Traversal_Scratch {
	sc_cap := 1024
	for sc_cap < seen_cap {
		sc_cap *= 2
	}
	return Traversal_Scratch{
		visited_stamp = make([dynamic]u32, node_cap),
		target_stamp  = make([dynamic]u32, node_cap),
		parent_node   = make([dynamic]u32, node_cap),
		parent_edge   = make([dynamic]Edge_Ref, node_cap),
		parent_view   = make([dynamic]Traversal_Edge_View, node_cap),
		bfs_queue     = make([dynamic]BFS_Entry, 0, 512),
		starts_buf    = make([dynamic]u32, 0, 32),
		targets_buf   = make([dynamic]u32, 0, 32),
		adj_buf       = make([dynamic]Adj_Sort_Entry, 0, 256),
		seen_table    = make([dynamic]Seen_Edge_Slot, sc_cap),
		lower_buf     = make([dynamic]u8, 0, 256),
		inspect_buf   = make([dynamic]sub.Resolve_Status, 0, 16),
	}
}

traversal_scratch_destroy :: proc(sc: ^Traversal_Scratch) {
	if sc == nil do return
	delete(sc.visited_stamp)
	delete(sc.target_stamp)
	delete(sc.parent_node)
	delete(sc.parent_edge)
	delete(sc.parent_view)
	delete(sc.bfs_queue)
	delete(sc.starts_buf)
	delete(sc.targets_buf)
	delete(sc.adj_buf)
	delete(sc.seen_table)
	delete(sc.lower_buf)
	delete(sc.inspect_buf)
	sc^ = {}
}

@(private)
ensure_scratch_nodes :: proc(sc: ^Traversal_Scratch, n: int) {
	if n > len(sc.visited_stamp) {
		old := len(sc.visited_stamp)
		resize(&sc.visited_stamp, n)
		resize(&sc.target_stamp, n)
		resize(&sc.parent_node, n)
		resize(&sc.parent_edge, n)
		resize(&sc.parent_view, n)
		for i in old ..< n {
			sc.visited_stamp[i] = 0
			sc.target_stamp[i] = 0
			sc.parent_node[i] = NONE_U32
		}
	}
}

@(private)
next_visited_stamp :: proc(sc: ^Traversal_Scratch) -> u32 {
	sc.cur_stamp += 1
	if sc.cur_stamp == 0 {
		for &v in sc.visited_stamp do v = 0
		for &s in sc.seen_table do s.stamp = 0
		sc.cur_stamp = 1
	}
	sc.seen_count = 0
	return sc.cur_stamp
}

@(private)
next_target_stamp :: proc(sc: ^Traversal_Scratch) -> u32 {
	sc.cur_t_stamp += 1
	if sc.cur_t_stamp == 0 {
		for &v in sc.target_stamp do v = 0
		sc.cur_t_stamp = 1
	}
	return sc.cur_t_stamp
}

traversal_result_init :: proc() -> Traversal_Result {
	return Traversal_Result{
		seeds = make([dynamic]u32, 0, 32),
		edges = make([dynamic]Traversal_Edge_View, 0, 128),
	}
}

traversal_result_clear :: proc(r: ^Traversal_Result) {
	if r == nil do return
	clear(&r.seeds)
	clear(&r.edges)
	r.edges_visited = 0
	r.nodes_visited = 0
	r.truncated = false
}

traversal_result_destroy :: proc(r: ^Traversal_Result) {
	if r == nil do return
	delete(r.seeds)
	delete(r.edges)
	r^ = {}
}

path_result_init :: proc() -> Path_Result {
	return Path_Result{
		hops = make([dynamic]Traversal_Edge_View, 0, 16),
	}
}

path_result_clear :: proc(r: ^Path_Result) {
	if r == nil do return
	r.found = false
	clear(&r.hops)
	r.edges_visited = 0
	r.nodes_visited = 0
	r.blocked_intermediate_count = 0
}

path_result_destroy :: proc(r: ^Path_Result) {
	if r == nil do return
	delete(r.hops)
	r^ = {}
}

// ── Open-Addressed Zero-Alloc Edge Dedup Table ───────────────────────────────

@(private)
hash_seen_key :: #force_inline proc "contextless" (k: Seen_Edge_Key) -> u64 {
	h: u64 = 14695981039346656037
	h = (h ~ u64(k.src)) * 1099511628211
	h = (h ~ u64(k.dst)) * 1099511628211
	h = (h ~ u64(k.kind)) * 1099511628211
	h = (h ~ k.primary_ev_id) * 1099511628211
	return h
}

@(private)
grow_seen_table :: proc(sc: ^Traversal_Scratch, stamp: u32) {
	old_len := len(sc.seen_table)
	new_len := max(2048, old_len * 2)
	new_tbl := make([dynamic]Seen_Edge_Slot, new_len)
	mask := u32(new_len - 1)
	for slot in sc.seen_table {
		if slot.stamp == stamp {
			idx := u32(hash_seen_key(slot.key)) & mask
			for new_tbl[idx].stamp == stamp {
				idx = (idx + 1) & mask
			}
			new_tbl[idx] = slot
		}
	}
	delete(sc.seen_table)
	sc.seen_table = new_tbl
}

@(private)
seen_edge_insert :: proc(sc: ^Traversal_Scratch, k: Seen_Edge_Key, stamp: u32) -> bool {
	if int(sc.seen_count) * 2 >= len(sc.seen_table) {
		grow_seen_table(sc, stamp)
	}
	mask := u32(len(sc.seen_table) - 1)
	idx := u32(hash_seen_key(k)) & mask
	for {
		slot := &sc.seen_table[idx]
		if slot.stamp != stamp {
			slot.key = k
			slot.stamp = stamp
			sc.seen_count += 1
			return true
		}
		if slot.key == k {
			return false
		}
		idx = (idx + 1) & mask
	}
}

// ── Case-Insensitive Exact Comparison & Pre-Traversal Seed Resolution ────────

@(private)
str_lower_eq :: proc(a, b: string) -> bool {
	if len(a) == len(b) {
		// Fast ASCII check
		all_ascii := true
		for i in 0 ..< len(a) {
			ba := a[i]; bb := b[i]
			if ba >= 0x80 || bb >= 0x80 {
				all_ascii = false
				break
			}
			la := ba + 32 if (ba >= 'A' && ba <= 'Z') else ba
			lb := bb + 32 if (bb >= 'A' && bb <= 'Z') else bb
			if la != lb do return false
		}
		if all_ascii do return true
	}
	// General UTF-8 scalar check
	ia := 0
	ib := 0
	for ia < len(a) && ib < len(b) {
		ra, wa := utf8.decode_rune_in_string(a[ia:])
		rb, wb := utf8.decode_rune_in_string(b[ib:])
		if wa <= 0 { ra = 0xFFFD; wa = 1 }
		if wb <= 0 { rb = 0xFFFD; wb = 1 }
		if unicode.to_lower(ra) != unicode.to_lower(rb) do return false
		ia += wa
		ib += wb
	}
	return ia == len(a) && ib == len(b)
}

resolve_seeds_authorized :: proc(
	g:             ^Pharos_Graph,
	sc:            ^Traversal_Scratch,
	symbol:        string,
	principal_acl: u64,
	out_seeds:     ^[dynamic]u32,
) {
	clear(out_seeds)
	if len(symbol) == 0 || len(g.nodes) == 0 do return
	ensure_scratch_nodes(sc, len(g.nodes))
	stamp := next_visited_stamp(sc)

	h, _ := hash_lower_str(symbol, &sc.lower_buf)

	if head, ok := g.by_qual_lower[h]; ok {
		cur := head
		for cur != NONE_U32 {
			lnk := g.seed_links[cur]
			idx := lnk.node_idx
			if !node_is_dead(g, idx) {
				nd := g.nodes[idx]
				if (nd.acl_mask & principal_acl) != 0 && str_lower_eq(get_string(g, nd.qualified), symbol) {
					if sc.visited_stamp[idx] != stamp {
						sc.visited_stamp[idx] = stamp
						append(out_seeds, idx)
					}
				}
			}
			cur = lnk.next
		}
	}

	if head, ok := g.by_name_lower[h]; ok {
		cur := head
		for cur != NONE_U32 {
			lnk := g.seed_links[cur]
			idx := lnk.node_idx
			if !node_is_dead(g, idx) {
				nd := g.nodes[idx]
				if (nd.acl_mask & principal_acl) != 0 && str_lower_eq(get_string(g, nd.name), symbol) {
					if sc.visited_stamp[idx] != stamp {
						sc.visited_stamp[idx] = stamp
						append(out_seeds, idx)
					}
				}
			}
			cur = lnk.next
		}
	}

	if len(out_seeds^) > 1 {
		slice.sort_by(out_seeds^[:], proc(a, b: u32) -> bool {
			return a < b
		})
	}
}

// ── Edge Filtering, Collecting & Canonical Ordering ──────────────────────────

@(private)
edge_visible :: #force_inline proc "contextless" (
	ce:                 CSR_Edge,
	principal_acl:      u64,
	include_candidates: bool,
	certainty_mask:     u8,
) -> bool {
	if (ce.acl_mask & principal_acl) == 0 do return false
	if !include_candidates && ((ce.flags & EDGE_FLAG_CANDIDATE) != 0 || ce.certainty == .Candidate) {
		return false
	}
	if certainty_mask != 0xFF && (certainty_mask & (u8(1) << u8(ce.certainty))) == 0 {
		return false
	}
	return true
}

@(private)
sort_adj_buf :: proc(buf: []Adj_Sort_Entry) {
	n := len(buf)
	if n <= 1 do return
	if n <= 32 {
		for i in 1 ..< n {
			key := buf[i]
			j := i - 1
			for j >= 0 {
				a := buf[j]
				less := false
				if key.nbr_stable_id != a.nbr_stable_id {
					less = key.nbr_stable_id < a.nbr_stable_id
				} else if key.kind != a.kind {
					less = key.kind < a.kind
				} else if key.certainty != a.certainty {
					less = u8(key.certainty) < u8(a.certainty)
				} else {
					less = key.primary_ev_id < a.primary_ev_id
				}
				if !less do break
				buf[j + 1] = a
				j -= 1
			}
			buf[j + 1] = key
		}
		return
	}
	slice.sort_by(buf, proc(a, b: Adj_Sort_Entry) -> bool {
		if a.nbr_stable_id != b.nbr_stable_id do return a.nbr_stable_id < b.nbr_stable_id
		if a.kind != b.kind do return a.kind < b.kind
		if a.certainty != b.certainty do return u8(a.certainty) < u8(b.certainty)
		return a.primary_ev_id < b.primary_ev_id
	})
}

@(private)
collect_out_neighbors_authorized :: proc(
	g:                  ^Pharos_Graph,
	u:                  u32,
	principal_acl:      u64,
	include_candidates: bool,
	certainty_mask:     u8,
	sc:                 ^Traversal_Scratch,
	edges_visited:      ^u64,
	blocked_cnt:        ^u64 = nil,
) {
	clear(&sc.adj_buf)

	// Base CSR outgoing
	if int(u) + 1 < len(g.out_offsets) {
		for eid in g.out_offsets[u] ..< g.out_offsets[u + 1] {
			if bitset_get(g.base_edge_dead[:], eid) do continue
			ce := g.out_edges[eid]
			if node_is_dead(g, ce.target) do continue
			if !include_candidates && ((ce.flags & EDGE_FLAG_CANDIDATE) != 0 || ce.certainty == .Candidate) do continue
			if certainty_mask != 0xFF && (certainty_mask & (u8(1) << u8(ce.certainty))) == 0 do continue

			edges_visited^ += 1
			dst := g.nodes[ce.target]
			if (ce.acl_mask & principal_acl) == 0 || (dst.acl_mask & principal_acl) == 0 {
				if blocked_cnt != nil do blocked_cnt^ += 1
				continue
			}

			append(&sc.adj_buf, Adj_Sort_Entry{
				nbr_stable_id = dst.stable_id,
				primary_ev_id = edge_primary_ev_id(g, ce),
				nbr_idx       = ce.target,
				edge_ref      = Edge_Ref{is_delta = false, id = eid},
				kind          = ce.kind,
				certainty     = ce.certainty,
				flags         = ce.flags,
				ev_count      = edge_ev_slice_len(ce, g.edge_ev_spans[:]),
			})
		}
	}

	// Delta chain outgoing
	deid := g.delta_out_head[u]
	for deid != NONE_U32 {
		de := g.delta_edges[deid]
		nxt := de.next_out
		if !bitset_get(g.delta_edge_dead[:], deid) {
			ce := de.edge
			if !node_is_dead(g, ce.target) {
				cand_ok := include_candidates || ((ce.flags & EDGE_FLAG_CANDIDATE) == 0 && ce.certainty != .Candidate)
				cert_ok := certainty_mask == 0xFF || (certainty_mask & (u8(1) << u8(ce.certainty))) != 0
				if cand_ok && cert_ok {
					edges_visited^ += 1
					dst := g.nodes[ce.target]
					if (ce.acl_mask & principal_acl) == 0 || (dst.acl_mask & principal_acl) == 0 {
						if blocked_cnt != nil do blocked_cnt^ += 1
					} else {
						append(&sc.adj_buf, Adj_Sort_Entry{
							nbr_stable_id = dst.stable_id,
							primary_ev_id = edge_primary_ev_id(g, ce),
							nbr_idx       = ce.target,
							edge_ref      = Edge_Ref{is_delta = true, id = deid},
							kind          = ce.kind,
							certainty     = ce.certainty,
							flags         = ce.flags,
							ev_count      = edge_ev_slice_len(ce, g.edge_ev_spans[:]),
						})
					}
				}
			}
		}
		deid = nxt
	}

	sort_adj_buf(sc.adj_buf[:])
}

@(private)
collect_in_neighbors_authorized :: proc(
	g:                  ^Pharos_Graph,
	u:                  u32,
	principal_acl:      u64,
	include_candidates: bool,
	certainty_mask:     u8,
	sc:                 ^Traversal_Scratch,
	edges_visited:      ^u64,
) {
	clear(&sc.adj_buf)

	// Base CSR incoming
	if int(u) + 1 < len(g.in_offsets) {
		for pos in g.in_offsets[u] ..< g.in_offsets[u + 1] {
			eid := g.in_edge_ids[pos]
			if bitset_get(g.base_edge_dead[:], eid) do continue
			src_idx := g.edge_sources[eid]
			if node_is_dead(g, src_idx) do continue
			ce := g.out_edges[eid]
			if !include_candidates && ((ce.flags & EDGE_FLAG_CANDIDATE) != 0 || ce.certainty == .Candidate) do continue
			if certainty_mask != 0xFF && (certainty_mask & (u8(1) << u8(ce.certainty))) == 0 do continue

			edges_visited^ += 1
			src := g.nodes[src_idx]
			if (ce.acl_mask & principal_acl) == 0 || (src.acl_mask & principal_acl) == 0 {
				continue
			}

			append(&sc.adj_buf, Adj_Sort_Entry{
				nbr_stable_id = src.stable_id,
				primary_ev_id = edge_primary_ev_id(g, ce),
				nbr_idx       = src_idx,
				edge_ref      = Edge_Ref{is_delta = false, id = eid},
				kind          = ce.kind,
				certainty     = ce.certainty,
				flags         = ce.flags,
				ev_count      = edge_ev_slice_len(ce, g.edge_ev_spans[:]),
			})
		}
	}

	// Delta chain incoming
	deid := g.delta_in_head[u]
	for deid != NONE_U32 {
		de := g.delta_edges[deid]
		nxt := de.next_in
		if !bitset_get(g.delta_edge_dead[:], deid) {
			src_idx := de.src
			if !node_is_dead(g, src_idx) {
				ce := de.edge
				cand_ok := include_candidates || ((ce.flags & EDGE_FLAG_CANDIDATE) == 0 && ce.certainty != .Candidate)
				cert_ok := certainty_mask == 0xFF || (certainty_mask & (u8(1) << u8(ce.certainty))) != 0
				if cand_ok && cert_ok {
					edges_visited^ += 1
					src := g.nodes[src_idx]
					if (ce.acl_mask & principal_acl) != 0 && (src.acl_mask & principal_acl) != 0 {
						append(&sc.adj_buf, Adj_Sort_Entry{
							nbr_stable_id = src.stable_id,
							primary_ev_id = edge_primary_ev_id(g, ce),
							nbr_idx       = src_idx,
							edge_ref      = Edge_Ref{is_delta = true, id = deid},
							kind          = ce.kind,
							certainty     = ce.certainty,
							flags         = ce.flags,
							ev_count      = edge_ev_slice_len(ce, g.edge_ev_spans[:]),
						})
					}
				}
			}
		}
		deid = nxt
	}

	sort_adj_buf(sc.adj_buf[:])
}

// ── Public PharosV11 Traversal API ───────────────────────────────────────────

pharos_call_graph :: proc(
	g:                  ^Pharos_Graph,
	sc:                 ^Traversal_Scratch,
	out:                ^Traversal_Result,
	symbol:             string,
	dir:                Traversal_Direction = .Outgoing,
	max_depth:          u32 = 2,
	limit:              u32 = 500,
	principal_acl:      u64 = max(u64),
	include_candidates: bool = false,
	certainty_mask:     u8 = 0xFF,
) {
	traversal_result_clear(out)
	if g == nil || len(g.nodes) == 0 do return

	resolve_seeds_authorized(g, sc, symbol, principal_acl, &out.seeds)
	if len(out.seeds) == 0 do return

	// Sort seeds by stable_id for edit-invariant deterministic BFS ordering
	if len(out.seeds) > 1 {
		// Sort by stable_id cleanly without capturing
		n_s := len(out.seeds)
		for i in 1 ..< n_s {
			k_idx := out.seeds[i]
			k_sid := g.nodes[k_idx].stable_id
			j := i - 1
			for j >= 0 && g.nodes[out.seeds[j]].stable_id > k_sid {
				out.seeds[j + 1] = out.seeds[j]
				j -= 1
			}
			out.seeds[j + 1] = k_idx
		}
	}

	clamped_depth := max(u32(1), min(u32(6), max_depth))
	clamped_limit := int(max(u32(1), min(u32(500), limit)))
	do_out := dir == .Outgoing || dir == .Both
	do_in  := dir == .Incoming || dir == .Both

	ensure_scratch_nodes(sc, len(g.nodes))
	stamp := next_visited_stamp(sc)
	clear(&sc.bfs_queue)
	for s in out.seeds {
		if sc.visited_stamp[s] != stamp {
			sc.visited_stamp[s] = stamp
			append(&sc.bfs_queue, BFS_Entry{node_idx = s, depth = 0})
		}
	}

	q_head := 0
	for q_head < len(sc.bfs_queue) {
		item := sc.bfs_queue[q_head]
		q_head += 1
		u := item.node_idx
		depth := item.depth
		out.nodes_visited += 1
		if depth >= clamped_depth do continue

		if do_out {
			collect_out_neighbors_authorized(g, u, principal_acl, include_candidates, certainty_mask, sc, &out.edges_visited, nil)
			su := g.nodes[u]
			for adj in sc.adj_buf {
				skey := Seen_Edge_Key{src = u, dst = adj.nbr_idx, kind = adj.kind, primary_ev_id = adj.primary_ev_id}
				if seen_edge_insert(sc, skey, stamp) {
					if len(out.edges) >= clamped_limit {
						out.truncated = true
						break
					}
					dv := g.nodes[adj.nbr_idx]
					append(&out.edges, Traversal_Edge_View{
						src_idx       = u,
						dst_idx       = adj.nbr_idx,
						src_stable_id = su.stable_id,
						dst_stable_id = dv.stable_id,
						src_name      = get_string(g, su.name),
						dst_name      = get_string(g, dv.name),
						kind          = adj.kind,
						certainty     = adj.certainty,
						flags         = adj.flags,
						depth         = depth + 1,
						primary_ev_id = adj.primary_ev_id,
						ev_count      = adj.ev_count,
						edge_ref      = adj.edge_ref,
					})
				}
				if sc.visited_stamp[adj.nbr_idx] != stamp {
					sc.visited_stamp[adj.nbr_idx] = stamp
					append(&sc.bfs_queue, BFS_Entry{node_idx = adj.nbr_idx, depth = depth + 1})
				}
			}
			if out.truncated do break
		}

		if do_in {
			collect_in_neighbors_authorized(g, u, principal_acl, include_candidates, certainty_mask, sc, &out.edges_visited)
			du := g.nodes[u]
			for adj in sc.adj_buf {
				skey := Seen_Edge_Key{src = adj.nbr_idx, dst = u, kind = adj.kind, primary_ev_id = adj.primary_ev_id}
				if seen_edge_insert(sc, skey, stamp) {
					if len(out.edges) >= clamped_limit {
						out.truncated = true
						break
					}
					sv := g.nodes[adj.nbr_idx]
					append(&out.edges, Traversal_Edge_View{
						src_idx       = adj.nbr_idx,
						dst_idx       = u,
						src_stable_id = sv.stable_id,
						dst_stable_id = du.stable_id,
						src_name      = get_string(g, sv.name),
						dst_name      = get_string(g, du.name),
						kind          = adj.kind,
						certainty     = adj.certainty,
						flags         = adj.flags,
						depth         = depth + 1,
						primary_ev_id = adj.primary_ev_id,
						ev_count      = adj.ev_count,
						edge_ref      = adj.edge_ref,
					})
				}
				if sc.visited_stamp[adj.nbr_idx] != stamp {
					sc.visited_stamp[adj.nbr_idx] = stamp
					append(&sc.bfs_queue, BFS_Entry{node_idx = adj.nbr_idx, depth = depth + 1})
				}
			}
			if out.truncated do break
		}
	}
}

pharos_shortest_path :: proc(
	g:                  ^Pharos_Graph,
	sc:                 ^Traversal_Scratch,
	out:                ^Path_Result,
	from_symbol:        string,
	to_symbol:          string,
	max_depth:          u32 = 6,
	principal_acl:      u64 = max(u64),
	include_candidates: bool = false,
	certainty_mask:     u8 = 0xFF,
) {
	path_result_clear(out)
	if g == nil || len(g.nodes) == 0 do return

	resolve_seeds_authorized(g, sc, from_symbol, principal_acl, &sc.starts_buf)
	resolve_seeds_authorized(g, sc, to_symbol, principal_acl, &sc.targets_buf)
	starts  := sc.starts_buf[:]
	targets := sc.targets_buf[:]
	if len(starts) == 0 || len(targets) == 0 do return

	if len(starts) > 1 {
		for i in 1 ..< len(starts) {
			k := starts[i]; ks := g.nodes[k].stable_id; j := i - 1
			for j >= 0 && g.nodes[starts[j]].stable_id > ks {
				starts[j + 1] = starts[j]; j -= 1
			}
			starts[j + 1] = k
		}
	}

	ensure_scratch_nodes(sc, len(g.nodes))
	t_stamp := next_target_stamp(sc)
	for t_idx in targets {
		sc.target_stamp[t_idx] = t_stamp
	}

	stamp := next_visited_stamp(sc)
	clear(&sc.bfs_queue)
	for s in starts {
		if sc.visited_stamp[s] != stamp {
			sc.visited_stamp[s] = stamp
			sc.parent_node[s] = NONE_U32
			append(&sc.bfs_queue, BFS_Entry{node_idx = s, depth = 0})
		}
	}

	clamped_depth := max(u32(1), min(u32(8), max_depth))
	found_target := NONE_U32
	q_head := 0

	bfs_loop: for q_head < len(sc.bfs_queue) {
		item := sc.bfs_queue[q_head]
		q_head += 1
		u := item.node_idx
		depth := item.depth
		out.nodes_visited += 1
		if depth >= clamped_depth do continue

		collect_out_neighbors_authorized(g, u, principal_acl, include_candidates, certainty_mask, sc, &out.edges_visited, &out.blocked_intermediate_count)
		su := g.nodes[u]
		for adj in sc.adj_buf {
			if sc.visited_stamp[adj.nbr_idx] != stamp {
				sc.visited_stamp[adj.nbr_idx] = stamp
				sc.parent_node[adj.nbr_idx] = u
				sc.parent_edge[adj.nbr_idx] = adj.edge_ref
				dv := g.nodes[adj.nbr_idx]
				sc.parent_view[adj.nbr_idx] = Traversal_Edge_View{
					src_idx       = u,
					dst_idx       = adj.nbr_idx,
					src_stable_id = su.stable_id,
					dst_stable_id = dv.stable_id,
					src_name      = get_string(g, su.name),
					dst_name      = get_string(g, dv.name),
					kind          = adj.kind,
					certainty     = adj.certainty,
					flags         = adj.flags,
					depth         = 0,
					primary_ev_id = adj.primary_ev_id,
					ev_count      = adj.ev_count,
					edge_ref      = adj.edge_ref,
				}
				if sc.target_stamp[adj.nbr_idx] == t_stamp {
					found_target = adj.nbr_idx
					break bfs_loop
				}
				append(&sc.bfs_queue, BFS_Entry{node_idx = adj.nbr_idx, depth = depth + 1})
			}
		}
	}

	if found_target == NONE_U32 do return
	out.found = true
	cur := found_target
	for sc.parent_node[cur] != NONE_U32 {
		append(&out.hops, sc.parent_view[cur])
		cur = sc.parent_node[cur]
	}
	slice.reverse(out.hops[:])
	for &h, i in out.hops {
		h.depth = u32(i + 1)
	}
}

pharos_references :: proc(
	g:                  ^Pharos_Graph,
	sc:                 ^Traversal_Scratch,
	out:                ^Traversal_Result,
	symbol:             string,
	limit:              u32 = 500,
	principal_acl:      u64 = max(u64),
	include_candidates: bool = false,
) {
	pharos_call_graph(g, sc, out, symbol, .Incoming, 1, limit, principal_acl, include_candidates, 0xFF)
}

pharos_impact :: proc(
	g:                  ^Pharos_Graph,
	sc:                 ^Traversal_Scratch,
	out:                ^Traversal_Result,
	symbol:             string,
	max_depth:          u32 = 4,
	limit:              u32 = 500,
	principal_acl:      u64 = max(u64),
	include_candidates: bool = false,
) {
	d := max(u32(1), min(u32(5), max_depth))
	pharos_call_graph(g, sc, out, symbol, .Incoming, d, limit, principal_acl, include_candidates, 0xFF)
}

// ── Zero-Copy Lazy Evidence Inspection via pharos-substrate ──────────────────

pharos_inspect_node_evidence :: proc(
	g:             ^Pharos_Graph,
	st:            ^sub.Source_Table,
	node_idx:      u32,
	out:           ^[dynamic]Inspected_Span,
	read_policy:   sub.Read_Policy = .Require_Current,
	verify_digest: bool = false,
) {
	clear(out)
	if g == nil || st == nil || int(node_idx) >= len(g.nodes) do return
	nd := g.nodes[node_idx]
	if nd.ev_len == 0 do return
	end := int(nd.ev_off) + int(nd.ev_len)
	if end > len(g.ev_links) do return
	for bi in g.ev_links[nd.ev_off : end] {
		if int(bi) >= len(g.bindings) do continue
		b := g.bindings[bi]
		bytes, rstat := sub.resolve_excerpt(st, b.handle, read_policy, verify_digest)
		append(out, Inspected_Span{
			binding_id = b.binding_id,
			role       = b.role,
			status     = rstat,
			text       = bytes,
		})
	}
}

pharos_inspect_edge_evidence :: proc(
	g:             ^Pharos_Graph,
	st:            ^sub.Source_Table,
	eref:          Edge_Ref,
	out:           ^[dynamic]Inspected_Span,
	read_policy:   sub.Read_Policy = .Require_Current,
	verify_digest: bool = false,
) {
	clear(out)
	if g == nil || st == nil do return
	ce: CSR_Edge
	if eref.is_delta {
		if int(eref.id) >= len(g.delta_edges) do return
		ce = g.delta_edges[eref.id].edge
	} else {
		if int(eref.id) >= len(g.out_edges) do return
		ce = g.out_edges[eref.id]
	}
	if ce.ev_off == NONE_U32 do return
	if (ce.flags & EDGE_FLAG_MULTI_EV) == 0 {
		if int(ce.ev_off) >= len(g.bindings) do return
		b := g.bindings[ce.ev_off]
		bytes, rstat := sub.resolve_excerpt(st, b.handle, read_policy, verify_digest)
		append(out, Inspected_Span{
			binding_id = b.binding_id,
			role       = b.role,
			status     = rstat,
			text       = bytes,
		})
		return
	}
	if int(ce.ev_off) >= len(g.edge_ev_spans) do return
	sp := g.edge_ev_spans[ce.ev_off]
	end := int(sp.offset) + int(sp.length)
	if end > len(g.ev_links) do return
	for bi in g.ev_links[sp.offset : end] {
		if int(bi) >= len(g.bindings) do continue
		b := g.bindings[bi]
		bytes, rstat := sub.resolve_excerpt(st, b.handle, read_policy, verify_digest)
		append(out, Inspected_Span{
			binding_id = b.binding_id,
			role       = b.role,
			status     = rstat,
			text       = bytes,
		})
	}
}
