package fiber_ocellus

// ============================================================================
// Blades 3 & 5 · [Chrono-Splicer & Chrono-Winding]
// 4-Field Associative Product Monoid:
//   1. Exact i64 Tropical (min, +) 4x4 Lawvere Matrix (w >= 0, TROP_INF = 1<<60)
//   2. Noncommutative Irreversible Hazard Monoid (M, H)
//   3. Upstream write_mask: u64 (W1 | W2) for Lens_Fence guard checks
//   4. Downstream consult_or: u64 (C1 | C2) for O(log N) causal-splice descent
// Plus:
//   - Iterative 256-tick segment tree (zero heap alloc)
//   - Hillclimb Rung H4: Persistent CoW Chrono-Rope Snapshots (9 nodes/splice!)
//   - Birth-pinned zero-rot Proof_Frontier with Two-Sided Lens_Fence
// ============================================================================

chrono_identity :: proc "contextless" () -> Chrono_Node {
	n := Chrono_Node{
		min_slack = max(i64),
		trans_map = {0, 1, 2, 3},
		flags     = NODE_FLAG_VALID,
	}
	for i := 0; i < ROPE_STATES; i += 1 {
		for j := 0; j < ROPE_STATES; j += 1 {
			n.trop[i][j] = 0 if i == j else TROP_INF
		}
	}
	return n
}

// Enforce Lawvere nonnegativity (w >= 0) and valid trans_map state indices.
chrono_validate_leaf :: proc "contextless" (leaf: Chrono_Node) -> Splice_Status {
	for i := 0; i < ROPE_STATES; i += 1 {
		if leaf.trans_map[i] >= ROPE_STATES {
			return .Refused_Fence_Or_Bounds
		}
		for j := 0; j < ROPE_STATES; j += 1 {
			w := leaf.trop[i][j]
			if w < 0 {
				return .Err_Negative_Lawvere_Toll
			}
			if w > TROP_INF {
				return .Refused_Fence_Or_Bounds
			}
		}
	}
	return .Exact_Splice_Verified
}

// Associative 4-Field Product Monoid multiply (a followed chronologically by b).
// Unrolled 4x4 tropical (min, +) with saturating addition (zero i64 wraparound).
chrono_mul :: proc "contextless" (a, b: Chrono_Node) -> Chrono_Node {
	out: Chrono_Node
	for i := 0; i < ROPE_STATES; i += 1 {
		row: [ROPE_STATES]i64 = {TROP_INF, TROP_INF, TROP_INF, TROP_INF}
		for k := 0; k < ROPE_STATES; k += 1 {
			aik := a.trop[i][k]
			if aik >= TROP_INF {
				continue
			}
			// Fully unrolled inner j=0..3 for branch-lean tropical composition.
			bk0 := b.trop[k][0]
			if bk0 < TROP_INF {
				s := aik + bk0
				if s > TROP_INF { s = TROP_INF }
				if s < row[0] { row[0] = s }
			}
			bk1 := b.trop[k][1]
			if bk1 < TROP_INF {
				s := aik + bk1
				if s > TROP_INF { s = TROP_INF }
				if s < row[1] { row[1] = s }
			}
			bk2 := b.trop[k][2]
			if bk2 < TROP_INF {
				s := aik + bk2
				if s > TROP_INF { s = TROP_INF }
				if s < row[2] { row[2] = s }
			}
			bk3 := b.trop[k][3]
			if bk3 < TROP_INF {
				s := aik + bk3
				if s > TROP_INF { s = TROP_INF }
				if s < row[3] { row[3] = s }
			}
		}
		out.trop[i] = row
	}
	for s := 0; s < ROPE_STATES; s += 1 {
		mid := a.trans_map[s]
		out.trans_map[s] = b.trans_map[mid]
		out.hazard_map[s] = a.hazard_map[s] | b.hazard_map[mid]
	}
	out.write_mask = a.write_mask | b.write_mask
	out.consult_or = a.consult_or | b.consult_or
	out.min_slack = min(a.min_slack, b.min_slack)
	out.tick_count = a.tick_count + b.tick_count
	out.flags = a.flags | b.flags
	return out
}

chrono_trop_equal :: proc "contextless" (a, b: Chrono_Node) -> bool {
	for i := 0; i < ROPE_STATES; i += 1 {
		for j := 0; j < ROPE_STATES; j += 1 {
			if a.trop[i][j] != b.trop[i][j] {
				return false
			}
		}
	}
	return true
}

chrono_node_equal :: proc "contextless" (a, b: Chrono_Node) -> bool {
	if !chrono_trop_equal(a, b) {
		return false
	}
	return a.write_mask == b.write_mask &&
		a.consult_or == b.consult_or &&
		a.min_slack == b.min_slack &&
		a.trans_map == b.trans_map &&
		a.hazard_map == b.hazard_map &&
		a.tick_count == b.tick_count &&
		a.flags == b.flags
}

// ============================================================================
// Mutable Iterative Segment-Tree Rope (2 * ROPE_TICKS nodes, zero heap)
// ============================================================================

Chrono_Rope :: struct #align(64) {
	seg: [2 * ROPE_TICKS]Chrono_Node,
}

rope_build :: proc "contextless" (rope: ^Chrono_Rope, leaves: []Chrono_Node) -> Splice_Status {
	if len(leaves) != ROPE_TICKS {
		return .Refused_Fence_Or_Bounds
	}
	for i := 0; i < ROPE_TICKS; i += 1 {
		st := chrono_validate_leaf(leaves[i])
		if st != .Exact_Splice_Verified {
			return st
		}
		rope.seg[ROPE_TICKS + i] = leaves[i]
	}
	for i := ROPE_TICKS - 1; i >= 1; i -= 1 {
		rope.seg[i] = chrono_mul(rope.seg[2 * i], rope.seg[2 * i + 1])
	}
	return .Exact_Splice_Verified
}

rope_query :: proc "contextless" (rope: ^Chrono_Rope, l_in, r_in: int) -> (Chrono_Node, bool) {
	if l_in < 0 || r_in > ROPE_TICKS || l_in >= r_in {
		return {}, false
	}
	res_l := chrono_identity()
	res_r := chrono_identity()
	l := l_in + ROPE_TICKS
	r := r_in + ROPE_TICKS
	for l < r {
		if (l & 1) != 0 {
			res_l = chrono_mul(res_l, rope.seg[l])
			l += 1
		}
		if (r & 1) != 0 {
			r -= 1
			res_r = chrono_mul(rope.seg[r], res_r)
		}
		l >>= 1
		r >>= 1
	}
	return chrono_mul(res_l, res_r), true
}

rope_splice :: proc "contextless" (rope: ^Chrono_Rope, idx: int, leaf: Chrono_Node) -> Splice_Status {
	if idx < 0 || idx >= ROPE_TICKS {
		return .Refused_Fence_Or_Bounds
	}
	st := chrono_validate_leaf(leaf)
	if st != .Exact_Splice_Verified {
		return st
	}
	p := idx + ROPE_TICKS
	rope.seg[p] = leaf
	p >>= 1
	for p >= 1 {
		rope.seg[p] = chrono_mul(rope.seg[2 * p], rope.seg[2 * p + 1])
		p >>= 1
	}
	return .Exact_Splice_Verified
}

rope_find_first_divergence_rec :: proc "contextless" (
	rope:       ^Chrono_Rope,
	node:       int,
	nl, nr:     int,
	t_start:    int,
	delta_mask: u64,
) -> int {
	if nr <= t_start || (rope.seg[node].consult_or & delta_mask) == 0 {
		return -1
	}
	if nl + 1 == nr {
		return nl
	}
	mid := (nl + nr) >> 1
	left := rope_find_first_divergence_rec(rope, 2 * node, nl, mid, t_start, delta_mask)
	if left != -1 {
		return left
	}
	return rope_find_first_divergence_rec(rope, 2 * node + 1, mid, nr, t_start, delta_mask)
}

// Exact O(log N) causal-splice first-divergence descent over consult_or.
rope_find_first_divergence :: proc "contextless" (rope: ^Chrono_Rope, t_start: int, delta_mask: u64) -> int {
	if delta_mask == 0 || t_start >= ROPE_TICKS {
		return -1
	}
	s := max(0, t_start)
	return rope_find_first_divergence_rec(rope, 1, 0, ROPE_TICKS, s, delta_mask)
}

// ============================================================================
// Hillclimb Rung H4 · Persistent Copy-on-Write Chrono-Rope Arena
// Path-copying splice creates ONLY log2(256)+1 = 9 nodes; historical root_old
// remains 100% immutable for bitemporal As_Of(event_t, knowledge_old) queries!
// ============================================================================

cow_alloc :: proc "contextless" (arena: ^Cow_Chrono_Rope, node: Chrono_Node, left, right: i32) -> (i32, bool) {
	if arena.used >= COW_ARENA_CAP {
		return -1, false
	}
	id := arena.used
	arena.used += 1
	arena.nodes[id] = node
	arena.children[id] = Cow_Children{left = left, right = right}
	return id, true
}

cow_build_rec :: proc "contextless" (arena: ^Cow_Chrono_Rope, leaves: []Chrono_Node, nl, nr: int) -> (i32, bool) {
	if nl + 1 == nr {
		return cow_alloc(arena, leaves[nl], -1, -1)
	}
	mid := (nl + nr) >> 1
	l_id, ok_l := cow_build_rec(arena, leaves, nl, mid)
	if !ok_l {
		return -1, false
	}
	r_id, ok_r := cow_build_rec(arena, leaves, mid, nr)
	if !ok_r {
		return -1, false
	}
	return cow_alloc(arena, chrono_mul(arena.nodes[l_id], arena.nodes[r_id]), l_id, r_id)
}

cow_build :: proc "contextless" (arena: ^Cow_Chrono_Rope, leaves: []Chrono_Node) -> (i32, Splice_Status) {
	if len(leaves) != ROPE_TICKS {
		return -1, .Refused_Fence_Or_Bounds
	}
	for i := 0; i < ROPE_TICKS; i += 1 {
		st := chrono_validate_leaf(leaves[i])
		if st != .Exact_Splice_Verified {
			return -1, st
		}
	}
	arena.used = 0
	root, ok := cow_build_rec(arena, leaves, 0, ROPE_TICKS)
	if !ok {
		return -1, .Refused_Fence_Or_Bounds
	}
	return root, .Exact_Splice_Verified
}

cow_splice_rec :: proc "contextless" (
	arena:    ^Cow_Chrono_Rope,
	cur:      i32,
	nl, nr:   int,
	idx:      int,
	new_leaf: Chrono_Node,
) -> (i32, bool) {
	if nl + 1 == nr {
		return cow_alloc(arena, new_leaf, -1, -1)
	}
	ch := arena.children[cur]
	mid := (nl + nr) >> 1
	new_l := ch.left
	new_r := ch.right
	ok := false
	if idx < mid {
		new_l, ok = cow_splice_rec(arena, ch.left, nl, mid, idx, new_leaf)
	} else {
		new_r, ok = cow_splice_rec(arena, ch.right, mid, nr, idx, new_leaf)
	}
	if !ok {
		return -1, false
	}
	return cow_alloc(arena, chrono_mul(arena.nodes[new_l], arena.nodes[new_r]), new_l, new_r)
}

cow_query_rec :: proc "contextless" (
	arena:  ^Cow_Chrono_Rope,
	cur:    i32,
	nl, nr: int,
	ql, qr: int,
) -> Chrono_Node {
	if ql <= nl && nr <= qr {
		return arena.nodes[cur]
	}
	ch := arena.children[cur]
	mid := (nl + nr) >> 1
	if qr <= mid {
		return cow_query_rec(arena, ch.left, nl, mid, ql, qr)
	}
	if ql >= mid {
		return cow_query_rec(arena, ch.right, mid, nr, ql, qr)
	}
	left := cow_query_rec(arena, ch.left, nl, mid, ql, qr)
	right := cow_query_rec(arena, ch.right, mid, nr, ql, qr)
	return chrono_mul(left, right)
}

cow_query :: proc "contextless" (arena: ^Cow_Chrono_Rope, root: i32, l, r: int) -> (Chrono_Node, bool) {
	if root < 0 || root >= arena.used || l < 0 || r > ROPE_TICKS || l >= r {
		return {}, false
	}
	return cow_query_rec(arena, root, 0, ROPE_TICKS, l, r), true
}

cow_find_first_div_rec :: proc "contextless" (
	arena:      ^Cow_Chrono_Rope,
	cur:        i32,
	nl, nr:     int,
	t_start:    int,
	delta_mask: u64,
) -> int {
	if cur < 0 || nr <= t_start || (arena.nodes[cur].consult_or & delta_mask) == 0 {
		return -1
	}
	if nl + 1 == nr {
		return nl
	}
	ch := arena.children[cur]
	mid := (nl + nr) >> 1
	left := cow_find_first_div_rec(arena, ch.left, nl, mid, t_start, delta_mask)
	if left != -1 {
		return left
	}
	return cow_find_first_div_rec(arena, ch.right, mid, nr, t_start, delta_mask)
}

cow_find_first_divergence :: proc "contextless" (arena: ^Cow_Chrono_Rope, root: i32, t_start: int, delta_mask: u64) -> int {
	if root < 0 || root >= arena.used || delta_mask == 0 || t_start >= ROPE_TICKS {
		return -1
	}
	return cow_find_first_div_rec(arena, root, 0, ROPE_TICKS, max(0, t_start), delta_mask)
}

// Bitemporal retroactive splice preserving old_root immutably via CoW!
cow_retro_splice :: proc "contextless" (
	arena:            ^Cow_Chrono_Rope,
	root_old:         i32,
	t_edit:           int,
	new_leaf:         Chrono_Node,
	delta_write_mask: u64,
) -> Retro_Splice_Result {
	if root_old < 0 || root_old >= arena.used || t_edit < 0 || t_edit >= ROPE_TICKS {
		return Retro_Splice_Result{status = .Refused_Fence_Or_Bounds, first_divergent_tick = -1, old_root = root_old, new_root = root_old}
	}
	st := chrono_validate_leaf(new_leaf)
	if st != .Exact_Splice_Verified {
		return Retro_Splice_Result{status = st, first_divergent_tick = -1, old_root = root_old, new_root = root_old}
	}
	// Exact O(log N) causal-splice first-divergence descent.
	t_div := cow_find_first_divergence(arena, root_old, t_edit + 1, delta_write_mask)
	if t_div >= 0 {
		// Refuse silent replay past adaptive choice; leave root_old immutable!
		return Retro_Splice_Result{
			status               = .Butterfly_Causal_Refork,
			first_divergent_tick = i32(t_div),
			old_root             = root_old,
			new_root             = root_old,
		}
	}
	root_new, ok := cow_splice_rec(arena, root_old, 0, ROPE_TICKS, t_edit, new_leaf)
	if !ok {
		return Retro_Splice_Result{status = .Refused_Fence_Or_Bounds, first_divergent_tick = -1, old_root = root_old, new_root = root_old}
	}
	old_agg := arena.nodes[root_old]
	new_agg := arena.nodes[root_new]
	return Retro_Splice_Result{
		status               = .Exact_Splice_Verified,
		first_divergent_tick = -1,
		toll_changed         = !chrono_trop_equal(old_agg, new_agg),
		hazard_changed       = (old_agg.hazard_map != new_agg.hazard_map) || (old_agg.trans_map != new_agg.trans_map),
		old_root             = root_old,
		new_root             = root_new,
	}
}

// ============================================================================
// Birth-Pinned Zero-Rot Proof Frontier & Two-Sided Lens_Fence Check
// ============================================================================

frontier_check_edit :: proc "contextless" (f: ^Proof_Frontier, edit_write_mask, edit_hub_mask: u64) -> bool {
	if !f.valid || f.fence.authority_mark == 0 {
		return false
	}
	// Tree-Tube / hub isolation: unrelated edits never decay birth-pinned radius!
	if (edit_write_mask & f.fence.guard_mask) != 0 {
		return false
	}
	if (edit_write_mask & f.fence.collapsed_mask) != 0 {
		return false
	}
	if (edit_hub_mask & f.hub_mask) != 0 {
		return false
	}
	return true
}

cow_check_fence :: proc "contextless" (arena: ^Cow_Chrono_Rope, root: i32, l, r: int, fence: Lens_Fence) -> bool {
	if fence.authority_mark == 0 {
		return false
	}
	slice, ok := cow_query(arena, root, l, r)
	if !ok {
		return false
	}
	return (fence.guard_mask & slice.write_mask) == 0 && (fence.collapsed_mask & slice.write_mask) == 0
}
