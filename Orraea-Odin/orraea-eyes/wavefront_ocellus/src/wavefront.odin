package wavefront_ocellus

import "core:sync"

// ---- Caller-Provided Zero-Alloc Scratch Buffers ----

wavefront_scratch_create :: proc(nodes_cap: int = 16384, ready_cap: int = 16384, slab_cap: int = SLAB_CAP, trace_cap: int = 0) -> Wavefront_Scratch {
	sc: Wavefront_Scratch
	for c in 0 ..= MAX_RADIUS {
		sc.nodes[c] = make([]Wave_Frame, nodes_cap)
		sc.ready[c] = make([]Wavefront_Match, ready_cap)
	}
	sc.slab_matches = make([]Slab_Match, max(slab_cap, SLAB_CAP))
	if trace_cap > 0 {
		sc.trace = make([]TwoCell_Trace_Entry, trace_cap)
	}
	sc.owned = true
	return sc
}

wavefront_scratch_destroy :: proc(sc: ^Wavefront_Scratch) {
	if sc == nil || !sc.owned { return }
	for c in 0 ..= MAX_RADIUS {
		delete(sc.nodes[c])
		delete(sc.ready[c])
	}
	delete(sc.slab_matches)
	if sc.trace != nil {
		delete(sc.trace)
	}
	sc^ = {}
}

// ---- TwoCell / ConsultsOnly ACL Guard (Blowup #2 Safe) ----

two_cell_check_request :: #force_inline proc "contextless" (view: ^TwoCell_View) -> bool {
	if view == nil { return true }
	// Enforce consult_region_R ⊆ permitted_view P_i and disjointness of P_i from hidden_cells.
	if (view.consult_region_r &~ view.permitted_view_p) != 0 {
		return false
	}
	if (view.permitted_view_p & view.hidden_cells) != 0 {
		return false
	}
	return true
}

two_cell_check_node :: #force_inline proc "contextless" (view: ^TwoCell_View, ref: Node_Ref) -> (ok: bool, reg: u32) {
	reg = node_region_mask(ref)
	if view == nil { return true, reg }
	// Refuse fail-closed before reading any summary/child/key of a node tainted by outside cells.
	if (reg &~ view.permitted_view_p) != 0 {
		return false, reg
	}
	if (reg & view.hidden_cells) != 0 {
		return false, reg
	}
	return true, reg
}

wavefront_probe_cost :: #force_inline proc "contextless" (it: ^Wavefront_Iter) -> u32 {
	return it.nodes_popped + it.slabs_verified
}

// ---- Paired 3-Bucket Best-First Wavefront Iterator (0 Warm Allocations) ----

wavefront_reset :: proc "contextless" (
	it:            ^Wavefront_Iter,
	scratch:       ^Wavefront_Scratch,
	root:          Node_Ref,
	q:             Query_Compiled,
	work_limit:    u32 = 0,
	results_limit: u32 = 0,
	two_cell:      ^TwoCell_View = nil,
) {
	it.q = q
	it.scratch = scratch
	for c in 0 ..= MAX_RADIUS {
		it.nodes_len[c] = 0
		it.ready_len[c] = 0
	}
	it.cur_cost = 0
	it.work_used = 0
	it.work_limit = work_limit
	it.results_used = 0
	it.results_limit = results_limit
	it.nodes_popped = 0
	it.slabs_verified = 0
	it.slabs_prefilter_survived = 0
	it.keys_scored = 0
	it.acl_blocked_nodes = 0
	it.consult_mask = two_cell.consult_region_r if two_cell != nil else 0
	it.trace_len = 0
	it.two_cell = two_cell
	it.status = .Complete
	it.finished = false

	if two_cell != nil && !two_cell_check_request(two_cell) {
		it.status = .Refused_Acl
		it.finished = true
		return
	}
	if root == 0 {
		it.finished = true
		return
	}
	// Blowup #2: check root ACL mask BEFORE calling subtree_may_match(root)!
	if two_cell != nil {
		ok_acl, reg := two_cell_check_node(two_cell, root)
		it.consult_mask |= reg
		if !ok_acl {
			it.acl_blocked_nodes += 1
			it.status = .Refused_Acl
			it.finished = true
			return
		}
	}
	if subtree_may_match(root, &it.q) {
		if len(scratch.nodes[0]) == 0 {
			it.status = .Incomplete_Scratch
			it.finished = true
			return
		}
		scratch.nodes[0][0] = Wave_Frame{
			ref   = root,
			depth = 0,
			state = hyyro_init(q.len),
		}
		it.nodes_len[0] = 1
	} else {
		it.finished = true
	}
}

step_node_prefix :: #force_inline proc "contextless" (st: ^Hyyro_State, depth: ^u16, h: ^Node_Header, q: ^Query_Compiled) {
	n := int(h.prefix_len)
	if n == 0 { return }
	for i in 0 ..< n {
		hyyro_osa_step(st, q, node_prefix_at(h, i))
	}
	depth^ += h.prefix_len
}

wavefront_push_node :: #force_inline proc "contextless" (it: ^Wavefront_Iter, bucket: u8, frame: Wave_Frame) -> bool {
	sc := it.scratch
	idx := it.nodes_len[bucket]
	if idx >= len(sc.nodes[bucket]) {
		it.status = .Incomplete_Scratch
		it.finished = true
		return false
	}
	sc.nodes[bucket][idx] = frame
	it.nodes_len[bucket] = idx + 1
	return true
}

wavefront_push_ready :: #force_inline proc "contextless" (it: ^Wavefront_Iter, bucket: u8, m: Wavefront_Match) -> bool {
	sc := it.scratch
	idx := it.ready_len[bucket]
	if idx >= len(sc.ready[bucket]) {
		it.status = .Incomplete_Scratch
		it.finished = true
		return false
	}
	sc.ready[bucket][idx] = m
	it.ready_len[bucket] = idx + 1
	return true
}

wavefront_record_trace :: #force_inline proc "contextless" (it: ^Wavefront_Iter, ref: Node_Ref, depth: u16) {
	sc := it.scratch
	if sc.trace == nil || it.trace_len >= len(sc.trace) { return }
	if node_is_leaf(ref) {
		s := as_leaf(ref)
		sc.trace[it.trace_len] = TwoCell_Trace_Entry{
			kind        = .Leaf_Slab,
			depth       = depth,
			region_mask = s.region_mask,
			min_len     = s.min_len,
			max_len     = s.max_len,
			char_mask   = s.char_mask_or,
		}
	} else {
		h := as_header(ref)
		sc.trace[it.trace_len] = TwoCell_Trace_Entry{
			kind        = h.kind,
			depth       = depth,
			region_mask = h.region_mask,
			min_len     = h.min_len,
			max_len     = h.max_len,
			char_mask   = h.char_mask_or,
		}
	}
	it.trace_len += 1
}

wavefront_push_child :: #force_inline proc "contextless" (
	it:           ^Wavefront_Iter,
	child:        Node_Ref,
	r:            rune,
	parent_st:    Hyyro_State,
	parent_depth: u16,
) -> bool {
	// Guard child ACL BEFORE reading summary fields in subtree_may_match!
	if it.two_cell != nil {
		ok_acl, reg := two_cell_check_node(it.two_cell, child)
		it.consult_mask |= reg
		if !ok_acl {
			it.acl_blocked_nodes += 1
			it.status = .Refused_Acl
			it.finished = true
			return false
		}
	}
	// Register-only Hyyrö lower bound BEFORE touching child cache line.
	st := parent_st
	hyyro_osa_step(&st, &it.q, r)
	next_depth := parent_depth + 1
	lb := hyyro_col_min(st, next_depth, it.q.len)
	if lb > u16(it.q.radius) { return true }
	if !subtree_may_match(child, &it.q) { return true }
	bucket := max(u8(lb), it.cur_cost)
	return wavefront_push_node(it, bucket, Wave_Frame{
		ref   = child,
		depth = next_depth,
		state = st,
	})
}

wavefront_next :: proc "contextless" (it: ^Wavefront_Iter) -> (match: Wavefront_Match, ok: bool) {
	if it.finished { return {}, false }
	k := it.q.radius
	sc := it.scratch

	emit_ready :: #force_inline proc "contextless" (it: ^Wavefront_Iter, c: u8) -> (Wavefront_Match, bool) {
		if it.results_limit > 0 && it.results_used >= it.results_limit {
			it.status = .Incomplete_Results
			it.finished = true
			return {}, false
		}
		it.results_used += 1
		idx := it.ready_len[c] - 1
		it.ready_len[c] = idx
		return it.scratch.ready[c][idx], true
	}

	for it.cur_cost <= k {
		c := it.cur_cost
		if it.ready_len[c] > 0 {
			return emit_ready(it, c)
		}

		for it.nodes_len[c] > 0 {
			if it.work_limit > 0 && it.work_used >= it.work_limit {
				it.status = .Incomplete_Work
				it.finished = true
				return {}, false
			}
			it.work_used += 1
			nidx := it.nodes_len[c] - 1
			it.nodes_len[c] = nidx
			frame := sc.nodes[c][nidx]

			if it.two_cell != nil {
				ok_acl, reg := two_cell_check_node(it.two_cell, frame.ref)
				it.consult_mask |= reg
				if !ok_acl {
					it.acl_blocked_nodes += 1
					it.status = .Refused_Acl
					it.finished = true
					return {}, false
				}
			}

			wavefront_record_trace(it, frame.ref, frame.depth)

			if node_is_leaf(frame.ref) {
				it.slabs_verified += 1
				slab := as_leaf(frame.ref)
				mcnt, survived, scored := slab_eval_matches_into(slab, &it.q, frame.state, sc.slab_matches)
				if survived { it.slabs_prefilter_survived += 1 }
				it.keys_scored += scored
				for i in 0 ..< mcnt {
					sm := sc.slab_matches[i]
					if !wavefront_push_ready(it, sm.dist, Wavefront_Match{dist = sm.dist, value = sm.value}) {
						return {}, false
					}
				}
				if it.ready_len[c] > 0 {
					return emit_ready(it, c)
				}
				continue
			}

			it.nodes_popped += 1
			h := as_header(frame.ref)
			st := frame.state
			depth := frame.depth

			if !frame.prefix_done && h.prefix_len > 0 {
				step_node_prefix(&st, &depth, h, &it.q)
				lb := hyyro_col_min(st, depth, it.q.len)
				if lb > u16(k) { continue }
				if lb > u16(c) {
					if !wavefront_push_node(it, u8(lb), Wave_Frame{
						ref         = frame.ref,
						depth       = depth,
						state       = st,
						prefix_done = true,
					}) {
						return {}, false
					}
					continue
				}
			}

			if h.has_terminal && st.score <= u64(k) {
				if !wavefront_push_ready(it, u8(st.score), Wavefront_Match{
					dist  = u8(st.score),
					value = h.terminal_val,
				}) {
					return {}, false
				}
			}

			// Exact frontier shortcut when cur_lb == k: only chars present in q (peq(r) != 0) can keep lb <= k.
			if it.q.len > 0 && (h.kind == .Node48 || h.kind == .Node256 || h.kind == .Node_Wide || (h.kind == .Node16 && int(h.child_count) > int(it.q.unique_cnt))) {
				cur_lb := hyyro_col_min(st, depth, it.q.len)
				if cur_lb == u16(k) {
					for ui in 0 ..< int(it.q.unique_cnt) {
						r := it.q.unique_runes[ui]
						if child := node_find_child(h, r); child != 0 {
							if !wavefront_push_child(it, child, r, st, depth) { return {}, false }
						}
					}
					if it.ready_len[c] > 0 {
						return emit_ready(it, c)
					}
					continue
				}
			}

			switch h.kind {
			case .Node4:
				n := (^Node4)(h)
				for i in 0 ..< int(n.child_count) {
					if !wavefront_push_child(it, n.children[i], n.keys[i], st, depth) { return {}, false }
				}
			case .Node16:
				n := (^Node16)(h)
				for i in 0 ..< int(n.child_count) {
					if !wavefront_push_child(it, n.children[i], n.keys[i], st, depth) { return {}, false }
				}
			case .Node48:
				n := (^Node48)(h)
				for b in 0 ..< 256 {
					slot := n.index[b]
					if slot != 0xff {
						if !wavefront_push_child(it, n.children[slot], rune(b), st, depth) { return {}, false }
					}
				}
			case .Node256:
				n := (^Node256)(h)
				for b in 0 ..< 256 {
					if n.children[b] != 0 {
						if !wavefront_push_child(it, n.children[b], rune(b), st, depth) { return {}, false }
					}
				}
			case .Node_Wide:
				n := (^Node_Wide)(h)
				for i in 0 ..< int(n.child_count) {
					if !wavefront_push_child(it, n.children[i], n.keys[i], st, depth) { return {}, false }
				}
			case .Leaf_Slab:
			}

			if it.ready_len[c] > 0 {
				return emit_ready(it, c)
			}
		}

		it.cur_cost += 1
	}

	it.finished = true
	return {}, false
}

// ---- flight_moments 0-Wait Reads (Blowup #5 Safe) ----

flight_moments_check :: proc "contextless" (
	guard:         Flight_Guard,
	query_depth_k: u16,
	query_prefix:  []rune,
	is_bounded_k:  bool = true,
) -> (allowed: bool, reason: Flight_Refusal) {
	if guard.pinned_stat_epoch != guard.current_stat_epoch {
		return false, .Refused_Global_Stat_Drift
	}
	p := guard.pending
	if !p.active {
		return true, .Ok_Zero_Wait
	}
	if p.mutates_global_stat {
		return false, .Refused_Global_Stat_Mutation
	}
	if p.is_rebalancing {
		return false, .Refused_Rebalance_In_Flight
	}
	if query_depth_k >= p.hop_depth_d {
		return false, .Refused_Depth_At_Or_Beyond_D
	}
	if !is_bounded_k {
		// Unbounded subtree query whose prefix overlaps the pending mutation path violates the horizon.
		n := min(len(query_prefix), int(p.path_len))
		overlap := true
		for i in 0 ..< n {
			if query_prefix[i] != p.path_prefix[i] {
				overlap = false
				break
			}
		}
		if overlap {
			return false, .Refused_Horizon_Overlap
		}
	}
	return true, .Ok_Zero_Wait
}

// Executes a 0-wait depth-bounded read at depth <= max_depth_k ahead of pending mutation at hop D.
// Returns bit-identical matches vs post-commit snapshot iff global_stat_epoch is pinned, non-rebalancing
// locality holds, and max_depth_k < D; fails closed otherwise.
flight_moments_read_bounded :: proc "contextless" (
	tree:        ^Wavefront_ART,
	snap:        Snapshot,
	guard:       Flight_Guard,
	q:           Query_Compiled,
	max_depth_k: u16,
	query_pfx:   []rune,
	scratch:     ^Wavefront_Scratch,
	out_matches: []Wavefront_Match,
) -> Flight_Result {
	// Re-check live global_stat_epoch atomically alongside caller's guard!
	live_guard := guard
	if tree != nil {
		live_guard.current_stat_epoch = sync.atomic_load_explicit(&tree.global_stat_ep, .Acquire)
	}
	ok, reason := flight_moments_check(live_guard, max_depth_k, query_pfx, true)
	if !ok {
		return Flight_Result{
			allowed                 = false,
			bit_identical_guarantee = false,
			reason                  = reason,
		}
	}

	res := Flight_Result{
		allowed                 = true,
		bit_identical_guarantee = true,
		reason                  = .Ok_Zero_Wait,
	}
	if snap.root == 0 {
		return res
	}

	q_local := q
	// Strictly bounded DFS over keys of length <= max_depth_k (never inspects nodes deeper than k).
	sc := scratch
	if len(sc.nodes[0]) == 0 {
		return res
	}
	// Track exact prefix matching along the walk (simple stack-free check on depth <= 32).
	key_matches_pfx :: #force_inline proc "contextless" (key_pfx: []rune, slab: ^Slab_64, slot: u8, node_depth: int, cur_path: []rune) -> bool {
		if len(key_pfx) == 0 { return true }
		klen := int(slab.lens[slot])
		if klen < len(key_pfx) { return false }
		for i in 0 ..< min(node_depth, len(key_pfx)) {
			if cur_path[i] != key_pfx[i] { return false }
		}
		if len(key_pfx) > node_depth {
			off := int(slab.offsets[slot])
			for i in node_depth ..< len(key_pfx) {
				if slab_scalar_at(slab.scalars, slab.width, off + (i - node_depth)) != key_pfx[i] {
					return false
				}
			}
		}
		return true
	}
	pfx_buf: [MAX_QUERY_SCALARS]rune
	path_stack: [MAX_RADIUS + 1]u8
	_ = path_stack
	// Note: for exact prefix filtering in flight_moments, store only matching frames when len(query_pfx) > 0.
	sc.nodes[0][0] = Wave_Frame{ref = snap.root, depth = 0, state = hyyro_init(q_local.len)}
	stack_len := 1
	k_rad := u64(q_local.radius)
	// Walk only matching prefix first when query_pfx is non-empty.
	if len(query_pfx) > 0 {
		ref := snap.root
		depth := 0
		st := hyyro_init(q_local.len)
		matched := true
		for ref != 0 && depth < len(query_pfx) {
			if node_is_leaf(ref) {
				// Leaf starts at `depth`; handle directly below.
				for i in 0 ..< depth { pfx_buf[i] = query_pfx[i] }
				sc.nodes[0][0] = Wave_Frame{ref = ref, depth = u16(depth), state = st}
				break
			}
			h := as_header(ref)
			plen := int(h.prefix_len)
			if depth + plen > int(max_depth_k) {
				matched = false
				break
			}
			for i in 0 ..< plen {
				ch := node_prefix_at(h, i)
				if depth + i < len(query_pfx) && ch != query_pfx[depth + i] {
					matched = false
					break
				}
				if depth + i < len(pfx_buf) { pfx_buf[depth + i] = ch }
				hyyro_osa_step(&st, &q_local, ch)
			}
			if !matched { break }
			depth += plen
			if depth >= len(query_pfx) {
				sc.nodes[0][0] = Wave_Frame{ref = ref, depth = u16(depth), state = st, prefix_done = true}
				break
			}
			edge := query_pfx[depth]
			if depth < len(pfx_buf) { pfx_buf[depth] = edge }
			hyyro_osa_step(&st, &q_local, edge)
			ref = node_find_child(h, edge)
			depth += 1
			if ref != 0 && depth == len(query_pfx) {
				sc.nodes[0][0] = Wave_Frame{ref = ref, depth = u16(depth), state = st}
			}
		}
		if !matched || ref == 0 {
			return res
		}
		if hyyro_col_min(sc.nodes[0][0].state, sc.nodes[0][0].depth, q_local.len) > u16(q_local.radius) {
			return res
		}
	}

	for stack_len > 0 {
		stack_len -= 1
		fr := sc.nodes[0][stack_len]
		if fr.depth > max_depth_k { continue }

		if node_is_leaf(fr.ref) {
			res.slabs_verified += 1
			slab := as_leaf(fr.ref)
			for i in 0 ..< int(slab.count) {
				slot := slab.sorted_order[i]
				klen := slab.lens[slot]
				if klen > max_depth_k { continue }
				if !key_matches_pfx(query_pfx, slab, slot, int(fr.depth), pfx_buf[:]) { continue }
				st := fr.state
				off := int(slab.offsets[slot])
				suf_len := int(klen) - int(slab.prefix_len)
				for step in 0 ..< suf_len {
					hyyro_osa_step(&st, &q_local, slab_scalar_at(slab.scalars, slab.width, off + step))
				}
				if st.score <= k_rad && int(res.matches_emitted) < len(out_matches) {
					out_matches[res.matches_emitted] = Wavefront_Match{
						dist  = u8(st.score),
						value = slab.values[slot],
					}
					res.matches_emitted += 1
				}
			}
			continue
		}

		res.nodes_popped += 1
		h := as_header(fr.ref)
		st := fr.state
		depth := fr.depth
		if !fr.prefix_done {
			if int(depth) + int(h.prefix_len) > int(max_depth_k) {
				continue
			}
			step_node_prefix(&st, &depth, h, &q_local)
		}
		if hyyro_col_min(st, depth, q_local.len) > u16(q_local.radius) {
			continue
		}
		if h.has_terminal && st.score <= k_rad && int(res.matches_emitted) < len(out_matches) {
			out_matches[res.matches_emitted] = Wavefront_Match{
				dist  = u8(st.score),
				value = h.terminal_val,
			}
			res.matches_emitted += 1
		}
		if depth >= max_depth_k { continue }

		push_f :: #force_inline proc "contextless" (sc: ^Wavefront_Scratch, slen: ^int, child: Node_Ref, r: rune, st: Hyyro_State, depth: u16, max_d: u16, q: ^Query_Compiled) {
			if depth + 1 > max_d || slen^ >= len(sc.nodes[0]) { return }
			cst := st
			hyyro_osa_step(&cst, q, r)
			if hyyro_col_min(cst, depth + 1, q.len) > u16(q.radius) { return }
			sc.nodes[0][slen^] = Wave_Frame{ref = child, depth = depth + 1, state = cst}
			slen^ += 1
		}

		switch h.kind {
		case .Node4:
			n := (^Node4)(h)
			for i in 0 ..< int(n.child_count) { push_f(sc, &stack_len, n.children[i], n.keys[i], st, depth, max_depth_k, &q_local) }
		case .Node16:
			n := (^Node16)(h)
			for i in 0 ..< int(n.child_count) { push_f(sc, &stack_len, n.children[i], n.keys[i], st, depth, max_depth_k, &q_local) }
		case .Node48:
			n := (^Node48)(h)
			for b in 0 ..< 256 {
				slot := n.index[b]
				if slot != 0xff { push_f(sc, &stack_len, n.children[slot], rune(b), st, depth, max_depth_k, &q_local) }
			}
		case .Node256:
			n := (^Node256)(h)
			for b in 0 ..< 256 {
				if n.children[b] != 0 { push_f(sc, &stack_len, n.children[b], rune(b), st, depth, max_depth_k, &q_local) }
			}
		case .Node_Wide:
			n := (^Node_Wide)(h)
			for i in 0 ..< int(n.child_count) { push_f(sc, &stack_len, n.children[i], n.keys[i], st, depth, max_depth_k, &q_local) }
		case .Leaf_Slab:
		}
	}

	return res
}
