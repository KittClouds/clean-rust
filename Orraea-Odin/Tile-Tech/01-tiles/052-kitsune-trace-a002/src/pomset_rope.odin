package kitsune_trace_a002

import "core:math/bits"

Pomset_Kind :: enum u8 {
	Leaf = 0,
	Seq  = 1,
	Par  = 2,
}

Pomset_Error :: enum u8 {
	None             = 0,
	Causal_Conflict  = 1,
	Invalid_Index    = 2,
	Invalid_Branch   = 3,
}

Coord_Summary :: struct {
	coord:    u8,
	next_st:  [ASYNC_MAX_STATES]u8, // 0xFF = invalid transition from state s
	emit_cnt: [ASYNC_MAX_STATES]u32,
	out_hash: [ASYNC_MAX_STATES]u64,
}

Pomset_Summary :: struct {
	active_mask: u64,
	coords:      [dynamic]Coord_Summary,
}

Pomset_Node :: struct {
	kind:        Pomset_Kind,
	height:      u8,
	event_count: u32,
	branch_tag:  u16, // Diagnostic tag to prove 0 sibling recomputations
	footprint:   Footprint,
	summary:     Pomset_Summary,
	left:        ^Pomset_Node,
	right:       ^Pomset_Node,
	leaf_event:  Trace_Event,
}

Pomset_Rope :: struct {
	machine:            ^Async_Trace_sFT,
	root:               ^Pomset_Node,
	recomputed_nodes:   u64,
	sibling_recomputed: u64,
	active_edit_branch: u16,
}

event_hash64 :: #force_inline proc "contextless" (op: u16, payload: u64, writes: u64) -> u64 {
	h := u64(op) * 0x9E37_79B9_7F4A_7C15 ~ payload * 0xBF58_476D_1CE4_E5B9 ~ writes * 0x94D0_49BB_1331_11EB
	h ~= h >> 31
	return h
}

summary_destroy :: proc(s: ^Pomset_Summary) {
	delete(s.coords)
	s^ = {}
}

summary_clone :: proc(s: ^Pomset_Summary) -> Pomset_Summary {
	out := Pomset_Summary{active_mask = s.active_mask}
	if len(s.coords) > 0 {
		out.coords = make([dynamic]Coord_Summary, len(s.coords))
		copy(out.coords[:], s.coords[:])
	}
	return out
}

compute_leaf_summary :: proc(m: ^Async_Trace_sFT, ev: Trace_Event) -> Pomset_Summary {
	s: Pomset_Summary
	touched := ev.footprint.writes | ev.footprint.reads
	s.active_mask = touched
	if touched == 0 || bits.count_ones(touched) != 1 {
		return s
	}
	ch := u8(bits.trailing_zeros(touched))
	opc := int(ev.op) % int(max(m.num_ops, 1))
	cs := Coord_Summary{coord = ch}
	ns := int(m.num_states)
	for st in 0..<ASYNC_MAX_STATES {
		if st >= ns {
			cs.next_st[st] = 0xFF
			continue
		}
		nxt := m.local_next[ch][st][opc]
		cs.next_st[st] = nxt
		if nxt != 0xFF && m.local_emit[ch][st][opc] {
			cs.emit_cnt[st] = 1
			out_op := m.local_out_op[ch][st][opc]
			cs.out_hash[st] = event_hash64(out_op, ev.payload, u64(1) << ch)
		}
	}
	s.coords = make([dynamic]Coord_Summary, 1)
	s.coords[0] = cs
	return s
}

compose_seq_summary_into :: proc(out, a, b: ^Pomset_Summary) {
	out.active_mask = a.active_mask | b.active_mask
	// Ultra-fast zero-alloc path for single-coordinate branches (the 99% AVL branch case!)
	if len(a.coords) == 1 && len(b.coords) == 1 && a.coords[0].coord == b.coords[0].coord {
		resize(&out.coords, 1)
		ca := &a.coords[0]
		cb := &b.coords[0]
		merged := &out.coords[0]
		merged.coord = ca.coord
		for st in 0..<ASYNC_MAX_STATES {
			mid := ca.next_st[st]
			if mid == 0xFF {
				merged.next_st[st] = 0xFF
				continue
			}
			fin := cb.next_st[mid]
			merged.next_st[st] = fin
			if fin != 0xFF {
				merged.emit_cnt[st] = ca.emit_cnt[st] + cb.emit_cnt[mid]
				merged.out_hash[st] = ca.out_hash[st] + cb.out_hash[mid]
			}
		}
		return
	}

	clear(&out.coords)
	ia, ib := 0, 0
	for ia < len(a.coords) || ib < len(b.coords) {
		take_a := ib >= len(b.coords) || (ia < len(a.coords) && a.coords[ia].coord < b.coords[ib].coord)
		take_b := ia >= len(a.coords) || (ib < len(b.coords) && b.coords[ib].coord < a.coords[ia].coord)
		if take_a {
			append(&out.coords, a.coords[ia])
			ia += 1
		} else if take_b {
			append(&out.coords, b.coords[ib])
			ib += 1
		} else {
			ca := &a.coords[ia]
			cb := &b.coords[ib]
			merged := Coord_Summary{coord = ca.coord}
			for st in 0..<ASYNC_MAX_STATES {
				mid := ca.next_st[st]
				if mid == 0xFF {
					merged.next_st[st] = 0xFF
					continue
				}
				fin := cb.next_st[mid]
				merged.next_st[st] = fin
				if fin != 0xFF {
					merged.emit_cnt[st] = ca.emit_cnt[st] + cb.emit_cnt[mid]
					merged.out_hash[st] = ca.out_hash[st] + cb.out_hash[mid]
				}
			}
			append(&out.coords, merged)
			ia += 1
			ib += 1
		}
	}
}

// Parallel merge in-place: disjoint footprints guarantee disjoint active coordinates.
merge_par_summary_into :: proc(out, a, b: ^Pomset_Summary) {
	out.active_mask = a.active_mask | b.active_mask
	clear(&out.coords)
	ia, ib := 0, 0
	for ia < len(a.coords) || ib < len(b.coords) {
		if ib >= len(b.coords) || (ia < len(a.coords) && a.coords[ia].coord < b.coords[ib].coord) {
			append(&out.coords, a.coords[ia])
			ia += 1
		} else if ia >= len(a.coords) || b.coords[ib].coord < a.coords[ia].coord {
			append(&out.coords, b.coords[ib])
			ib += 1
		} else {
			ca := &a.coords[ia]
			cb := &b.coords[ib]
			merged := Coord_Summary{coord = ca.coord}
			for st in 0..<ASYNC_MAX_STATES {
				mid := ca.next_st[st]
				if mid == 0xFF || cb.next_st[mid] == 0xFF {
					merged.next_st[st] = 0xFF
				} else {
					merged.next_st[st] = cb.next_st[mid]
					merged.emit_cnt[st] = ca.emit_cnt[st] + cb.emit_cnt[mid]
					merged.out_hash[st] = ca.out_hash[st] + cb.out_hash[mid]
				}
			}
			append(&out.coords, merged)
			ia += 1
			ib += 1
		}
	}
}

summary_copy_into :: proc(dst, src: ^Pomset_Summary) {
	dst.active_mask = src.active_mask
	resize(&dst.coords, len(src.coords))
	if len(src.coords) > 0 {
		copy(dst.coords[:], src.coords[:])
	}
}

pomset_node_height :: #force_inline proc "contextless" (n: ^Pomset_Node) -> int {
	return int(n.height) if n != nil else 0
}

pomset_node_count :: #force_inline proc "contextless" (n: ^Pomset_Node) -> u32 {
	return n.event_count if n != nil else 0
}

pomset_node_recompute :: proc(rope: ^Pomset_Rope, n: ^Pomset_Node) {
	if n == nil { return }
	if rope.active_edit_branch != 0 && n.kind != .Par && n.branch_tag != 0 && n.branch_tag != rope.active_edit_branch {
		rope.sibling_recomputed += 1
	}
	rope.recomputed_nodes += 1
	if n.kind == .Leaf {
		n.height = 1
		n.event_count = 1
		return
	}
	hl := pomset_node_height(n.left)
	hr := pomset_node_height(n.right)
	n.height = u8(max(hl, hr) + 1)
	n.event_count = pomset_node_count(n.left) + pomset_node_count(n.right)

	if n.left != nil && n.right != nil {
		if len(n.footprint.ext_reads) == 0 && len(n.footprint.ext_writes) == 0 &&
		   len(n.left.footprint.ext_reads) == 0 && len(n.left.footprint.ext_writes) == 0 &&
		   len(n.right.footprint.ext_reads) == 0 && len(n.right.footprint.ext_writes) == 0 {
			n.footprint.reads = n.left.footprint.reads | n.right.footprint.reads
			n.footprint.writes = n.left.footprint.writes | n.right.footprint.writes
		} else {
			footprint_destroy(&n.footprint)
			n.footprint = footprint_union(n.left.footprint, n.right.footprint)
		}
	} else {
		footprint_destroy(&n.footprint)
		if n.left != nil {
			n.footprint = footprint_clone(n.left.footprint)
		} else if n.right != nil {
			n.footprint = footprint_clone(n.right.footprint)
		}
	}

	if n.left != nil && n.right != nil {
		if n.kind == .Seq {
			compose_seq_summary_into(&n.summary, &n.left.summary, &n.right.summary)
		} else {
			merge_par_summary_into(&n.summary, &n.left.summary, &n.right.summary)
		}
	} else if n.left != nil {
		summary_copy_into(&n.summary, &n.left.summary)
	} else if n.right != nil {
		summary_copy_into(&n.summary, &n.right.summary)
	} else {
		clear(&n.summary.coords)
		n.summary.active_mask = 0
	}
}

pomset_new_leaf :: proc(rope: ^Pomset_Rope, ev: Trace_Event, branch_tag: u16 = 0) -> ^Pomset_Node {
	n := new(Pomset_Node)
	n.kind = .Leaf
	n.height = 1
	n.event_count = 1
	n.branch_tag = branch_tag
	n.leaf_event = trace_event_clone(ev)
	n.footprint = footprint_clone(ev.footprint)
	n.summary = compute_leaf_summary(rope.machine, ev)
	rope.recomputed_nodes += 1
	return n
}

pomset_new_internal :: proc(rope: ^Pomset_Rope, kind: Pomset_Kind, l, r: ^Pomset_Node, branch_tag: u16 = 0) -> ^Pomset_Node {
	n := new(Pomset_Node)
	n.kind = kind
	n.branch_tag = branch_tag
	n.left = l
	n.right = r
	pomset_node_recompute(rope, n)
	return n
}

pomset_free_tree :: proc(n: ^Pomset_Node) {
	if n == nil { return }
	pomset_free_tree(n.left)
	pomset_free_tree(n.right)
	footprint_destroy(&n.footprint)
	summary_destroy(&n.summary)
	trace_event_destroy(&n.leaf_event)
	free(n)
}

pomset_init :: proc(m: ^Async_Trace_sFT) -> Pomset_Rope {
	return Pomset_Rope{machine = m}
}

pomset_destroy :: proc(rope: ^Pomset_Rope) {
	pomset_free_tree(rope.root)
	rope^ = {}
}

// AVL balancing strictly inside Seq trees (Par trees maintain structural branch hierarchy)
seq_rotate_right :: proc(rope: ^Pomset_Rope, y: ^Pomset_Node) -> ^Pomset_Node {
	x := y.left
	t2 := x.right
	y.left = t2
	x.right = y
	pomset_node_recompute(rope, y)
	pomset_node_recompute(rope, x)
	return x
}

seq_rotate_left :: proc(rope: ^Pomset_Rope, x: ^Pomset_Node) -> ^Pomset_Node {
	y := x.right
	t2 := y.left
	x.right = t2
	y.left = x
	pomset_node_recompute(rope, x)
	pomset_node_recompute(rope, y)
	return y
}

seq_balance :: proc(rope: ^Pomset_Rope, n: ^Pomset_Node) -> ^Pomset_Node {
	if n == nil || n.kind != .Seq { return n }
	pomset_node_recompute(rope, n)
	bf := pomset_node_height(n.left) - pomset_node_height(n.right)
	if bf > 1 {
		if pomset_node_height(n.left.left) < pomset_node_height(n.left.right) {
			n.left = seq_rotate_left(rope, n.left)
		}
		return seq_rotate_right(rope, n)
	}
	if bf < -1 {
		if pomset_node_height(n.right.right) < pomset_node_height(n.right.left) {
			n.right = seq_rotate_right(rope, n.right)
		}
		return seq_rotate_left(rope, n)
	}
	return n
}

pomset_build_seq :: proc(rope: ^Pomset_Rope, events: []Trace_Event, branch_tag: u16 = 0) -> ^Pomset_Node {
	if len(events) == 0 { return nil }
	if len(events) == 1 { return pomset_new_leaf(rope, events[0], branch_tag) }
	mid := len(events) / 2
	l := pomset_build_seq(rope, events[:mid], branch_tag)
	r := pomset_build_seq(rope, events[mid:], branch_tag)
	return pomset_new_internal(rope, .Seq, l, r, branch_tag)
}

pomset_build_par_branches :: proc(rope: ^Pomset_Rope, branches: []^Pomset_Node) -> (^Pomset_Node, Pomset_Error) {
	if len(branches) == 0 { return nil, .None }
	if len(branches) == 1 { return branches[0], .None }
	mid := len(branches) / 2
	l, err_l := pomset_build_par_branches(rope, branches[:mid])
	if err_l != .None { return nil, err_l }
	r, err_r := pomset_build_par_branches(rope, branches[mid:])
	if err_r != .None { return nil, err_r }
	if l != nil && r != nil && footprints_conflict(l.footprint, r.footprint) {
		return nil, .Causal_Conflict
	}
	return pomset_new_internal(rope, .Par, l, r, 0), .None
}

// ---- Branch-Addressed Mutations with Hard Par Conflict Guard ----

seq_insert_at :: proc(rope: ^Pomset_Rope, n: ^Pomset_Node, pos: u32, ev: Trace_Event, btag: u16) -> ^Pomset_Node {
	if n == nil {
		return pomset_new_leaf(rope, ev, btag)
	}
	if n.kind == .Leaf {
		leaf := pomset_new_leaf(rope, ev, btag)
		if pos == 0 {
			return pomset_new_internal(rope, .Seq, leaf, n, btag)
		}
		return pomset_new_internal(rope, .Seq, n, leaf, btag)
	}
	lc := pomset_node_count(n.left)
	if pos <= lc {
		n.left = seq_insert_at(rope, n.left, pos, ev, btag)
	} else {
		n.right = seq_insert_at(rope, n.right, pos - lc, ev, btag)
	}
	return seq_balance(rope, n)
}

seq_replace_at :: proc(rope: ^Pomset_Rope, n: ^Pomset_Node, pos: u32, ev: Trace_Event, btag: u16) -> ^Pomset_Node {
	if n.kind == .Leaf {
		trace_event_destroy(&n.leaf_event)
		footprint_destroy(&n.footprint)
		summary_destroy(&n.summary)
		n.leaf_event = trace_event_clone(ev)
		n.footprint = footprint_clone(ev.footprint)
		n.summary = compute_leaf_summary(rope.machine, ev)
		pomset_node_recompute(rope, n)
		return n
	}
	lc := pomset_node_count(n.left)
	if pos < lc {
		n.left = seq_replace_at(rope, n.left, pos, ev, btag)
	} else {
		n.right = seq_replace_at(rope, n.right, pos - lc, ev, btag)
	}
	pomset_node_recompute(rope, n)
	return n
}

seq_delete_at :: proc(rope: ^Pomset_Rope, n: ^Pomset_Node, pos: u32) -> ^Pomset_Node {
	if n == nil { return nil }
	if n.kind == .Leaf {
		pomset_free_tree(n)
		return nil
	}
	lc := pomset_node_count(n.left)
	if pos < lc {
		n.left = seq_delete_at(rope, n.left, pos)
		if n.left == nil {
			rem := n.right
			n.right = nil
			pomset_free_tree(n)
			return rem
		}
	} else {
		n.right = seq_delete_at(rope, n.right, pos - lc)
		if n.right == nil {
			rem := n.left
			n.left = nil
			pomset_free_tree(n)
			return rem
		}
	}
	return seq_balance(rope, n)
}

// Check if `branch_idx` inside a balanced Par tree `[0..<total_branches]` conflicts with `ev.footprint` at ANY Par ancestor.
par_check_conflict :: proc(n: ^Pomset_Node, branch_idx, total_branches: int, new_fp: Footprint) -> bool {
	if n == nil || n.kind != .Par { return false }
	mid := total_branches / 2
	if branch_idx < mid {
		if n.right != nil && footprints_conflict(new_fp, n.right.footprint) { return true }
		return par_check_conflict(n.left, branch_idx, mid, new_fp)
	}
	if n.left != nil && footprints_conflict(new_fp, n.left.footprint) { return true }
	return par_check_conflict(n.right, branch_idx - mid, total_branches - mid, new_fp)
}

par_descend_edit :: proc(
	rope:           ^Pomset_Rope,
	n:              ^Pomset_Node,
	branch_idx:     int,
	total_branches: int,
	op_kind:        int, // 0 = insert, 1 = replace, 2 = delete
	local_pos:      u32,
	ev:             Trace_Event,
	promote_on_par: bool,
) -> (^Pomset_Node, Pomset_Error) {
	if n == nil { return nil, .Invalid_Branch }
	if n.kind != .Par {
		if total_branches != 1 || branch_idx != 0 { return n, .Invalid_Branch }
		btag := u16(rope.active_edit_branch)
		switch op_kind {
		case 0:
			if local_pos > n.event_count { return n, .Invalid_Index }
			return seq_insert_at(rope, n, local_pos, ev, btag), .None
		case 1:
			if local_pos >= n.event_count { return n, .Invalid_Index }
			return seq_replace_at(rope, n, local_pos, ev, btag), .None
		case 2:
			if n.event_count <= 1 || local_pos >= n.event_count { return n, .Invalid_Index }
			return seq_delete_at(rope, n, local_pos), .None
		}
		return n, .Invalid_Index
	}

	mid := total_branches / 2
	if branch_idx < mid {
		upd, err := par_descend_edit(rope, n.left, branch_idx, mid, op_kind, local_pos, ev, promote_on_par)
		if err != .None { return n, err }
		n.left = upd
		if n.right != nil && footprints_conflict(n.left.footprint, n.right.footprint) {
			if promote_on_par { n.kind = .Seq }
		}
		pomset_node_recompute(rope, n)
		return n, .None
	}
	upd, err := par_descend_edit(rope, n.right, branch_idx - mid, total_branches - mid, op_kind, local_pos, ev, promote_on_par)
	if err != .None { return n, err }
	n.right = upd
	if n.left != nil && footprints_conflict(n.left.footprint, n.right.footprint) {
		if promote_on_par { n.kind = .Seq }
	}
	pomset_node_recompute(rope, n)
	return n, .None
}

pomset_branch_insert :: proc(rope: ^Pomset_Rope, branch_idx, total_branches: int, local_pos: u32, ev: Trace_Event) -> Pomset_Error {
	if branch_idx < 0 || branch_idx >= total_branches { return .Invalid_Branch }
	if par_check_conflict(rope.root, branch_idx, total_branches, ev.footprint) {
		return .Causal_Conflict
	}
	rope.active_edit_branch = u16(branch_idx + 1)
	defer rope.active_edit_branch = 0
	new_root, err := par_descend_edit(rope, rope.root, branch_idx, total_branches, 0, local_pos, ev, false)
	rope.root = new_root
	return err
}

pomset_branch_replace :: proc(rope: ^Pomset_Rope, branch_idx, total_branches: int, local_pos: u32, ev: Trace_Event) -> Pomset_Error {
	if branch_idx < 0 || branch_idx >= total_branches { return .Invalid_Branch }
	if par_check_conflict(rope.root, branch_idx, total_branches, ev.footprint) {
		return .Causal_Conflict
	}
	rope.active_edit_branch = u16(branch_idx + 1)
	defer rope.active_edit_branch = 0
	new_root, err := par_descend_edit(rope, rope.root, branch_idx, total_branches, 1, local_pos, ev, false)
	rope.root = new_root
	return err
}

pomset_branch_delete :: proc(rope: ^Pomset_Rope, branch_idx, total_branches: int, local_pos: u32) -> Pomset_Error {
	if branch_idx < 0 || branch_idx >= total_branches { return .Invalid_Branch }
	rope.active_edit_branch = u16(branch_idx + 1)
	defer rope.active_edit_branch = 0
	new_root, err := par_descend_edit(rope, rope.root, branch_idx, total_branches, 2, local_pos, {}, false)
	rope.root = new_root
	return err
}

pomset_edit_promote :: proc(rope: ^Pomset_Rope, branch_idx, total_branches: int, local_pos: u32, ev: Trace_Event) -> Pomset_Error {
	if branch_idx < 0 || branch_idx >= total_branches { return .Invalid_Branch }
	rope.active_edit_branch = u16(branch_idx + 1)
	defer rope.active_edit_branch = 0
	new_root, err := par_descend_edit(rope, rope.root, branch_idx, total_branches, 0, local_pos, ev, true)
	rope.root = new_root
	return err
}

// Query final machine states, emitted count, accepting status, and additive output hash in O(num_channels)!
pomset_eval_summary :: proc(rope: ^Pomset_Rope) -> (end_states: [MAX_FAST_RESOURCES]u8, total_emits: u32, out_hash: u64, ok: bool) {
	m := rope.machine
	end_states = m.init_state
	if rope.root == nil {
		for c in 0..<int(m.num_channels) {
			if (m.accept_mask[c] & (u16(1) << uint(end_states[c]))) == 0 { return {}, 0, 0, false }
		}
		return end_states, 0, 0, true
	}

	sum := &rope.root.summary
	for cs in sum.coords {
		init_st := m.init_state[cs.coord]
		nxt := cs.next_st[init_st]
		if nxt == 0xFF { return {}, 0, 0, false }
		end_states[cs.coord] = nxt
		total_emits += cs.emit_cnt[init_st]
		out_hash += cs.out_hash[init_st]
	}
	for c in 0..<int(m.num_channels) {
		if (m.accept_mask[c] & (u16(1) << uint(end_states[c]))) == 0 {
			return {}, 0, 0, false
		}
	}
	return end_states, total_emits, out_hash, true
}

pomset_collect_events :: proc(n: ^Pomset_Node, out: ^[dynamic]Trace_Event) {
	if n == nil { return }
	if n.kind == .Leaf {
		append(out, trace_event_clone(n.leaf_event))
		return
	}
	pomset_collect_events(n.left, out)
	pomset_collect_events(n.right, out)
}
