package dragonfly_x_a002

import "core:unicode/utf8"
import slp "kitsune_origin_slp:."

// ---- Spike 4A: Logarithmic Dynamic Bentley-Saxe Double Wing with Global Leftmost Arbitration ----

DYN_MAX_TIERS :: 10 // Tier capacities: 256, 512, 1024, ..., 131072+

Dyn_Pattern_Owned :: struct {
	bytes: []u8,
	slot:  u32, // Index into Dynamic_Dragonfly.slots
	rule:  Boundary_Rule,
}

// One inserted copy of a pattern. The automata store slot numbers, so a deleted copy stays dead
// even when its id is used again. A slot is reused only after its tier has dropped the old copy.
Dyn_Slot :: struct {
	id:    u32,
	alive: bool,
}

Dyn_Tier :: struct {
	active:   bool,
	dirty:    bool,
	pats:     [dynamic]Dyn_Pattern_Owned,
	auto:     Automaton,
}

Dynamic_Dragonfly :: struct {
	limits:   Limits,
	opts:     Build_Options,
	tiers:    [DYN_MAX_TIERS]Dyn_Tier,
	slots:    [dynamic]Dyn_Slot,
	free:     [dynamic]u32,
	live:     map[u32]u32, // id -> slot, live patterns only
	live_cnt: u32,
	word_lut: [256]u8,
	class_lut:[256]u8,
	class_id: bool,
}

dyn_init :: proc(limits: Limits = DEFAULT_LIMITS, opts: Build_Options = DEFAULT_BUILD_OPTIONS) -> Dynamic_Dragonfly {
	d := Dynamic_Dragonfly{
		limits   = limits,
		opts     = opts,
		live     = make(map[u32]u32, 256),
		word_lut = opts.custom_word_lut^ if opts.custom_word_lut != nil else default_word_lut(),
	}
	if opts.custom_class_lut != nil {
		d.class_lut = opts.custom_class_lut^
	} else if opts.ascii_case_fold {
		d.class_lut = ascii_fold_class_lut()
	} else {
		d.class_lut = identity_class_lut()
	}
	d.class_id = true
	for i in 0..<256 {
		if d.class_lut[i] != u8(i) { d.class_id = false; break }
	}
	return d
}

dyn_destroy :: proc(d: ^Dynamic_Dragonfly) {
	for ti in 0..<DYN_MAX_TIERS {
		t := &d.tiers[ti]
		if t.active { automaton_destroy(&t.auto) }
		for p in t.pats { delete(p.bytes) }
		delete(t.pats)
	}
	delete(d.slots)
	delete(d.free)
	delete(d.live)
	d^ = {}
}

@(private)
dyn_drop :: proc(d: ^Dynamic_Dragonfly, p: Dyn_Pattern_Owned) {
	append(&d.free, p.slot)
	delete(p.bytes)
}

dyn_rebuild_tier :: proc(d: ^Dynamic_Dragonfly, ti: int) -> Build_Error {
	t := &d.tiers[ti]
	// Purge tombstoned patterns before rebuilding
	w := 0
	for p in t.pats {
		if d.slots[p.slot].alive {
			t.pats[w] = p
			w += 1
		} else {
			dyn_drop(d, p)
		}
	}
	resize(&t.pats, w)

	if t.active {
		automaton_destroy(&t.auto)
		t.active = false
	}
	if len(t.pats) == 0 {
		t.dirty = false
		return {}
	}

	tmp := make([]Pattern, len(t.pats))
	defer delete(tmp)
	for p, i in t.pats {
		tmp[i] = Pattern{bytes = p.bytes, id = p.slot, rule = p.rule}
	}
	a, berr := build_automaton(tmp, d.limits, d.opts)
	if berr.status != .Ok { return berr }
	t.auto = a
	t.active = true
	t.dirty = false
	return {}
}

// Amortized O(log P) Bentley-Saxe insert with binary-carry merge compaction.
// An id can be used again after dyn_delete. Inserting an id that is still live is refused.
dyn_insert :: proc(d: ^Dynamic_Dragonfly, bytes: []u8, id: u32, rule: Boundary_Rule = .None) -> Build_Error {
	if id == NONE { return Build_Error{status = .Identifier_Reserved} }
	if len(bytes) == 0 { return Build_Error{status = .Empty_Pattern} }
	if len(bytes) > min(d.limits.max_pattern_bytes, HARD_MAX_PAT_BYTES) {
		return Build_Error{status = .Pattern_Too_Long, value = len(bytes), limit = d.limits.max_pattern_bytes}
	}
	if int(d.live_cnt) + 1 > d.limits.max_patterns {
		return Build_Error{status = .Too_Many_Patterns, value = int(d.live_cnt) + 1, limit = d.limits.max_patterns}
	}

	if id in d.live { return Build_Error{status = .Duplicate_Pattern, value = int(id)} }

	slot: u32
	if len(d.free) > 0 {
		slot = pop(&d.free)
		d.slots[slot] = Dyn_Slot{id = id, alive = true}
	} else {
		slot = u32(len(d.slots))
		append(&d.slots, Dyn_Slot{id = id, alive = true})
	}
	copied := make([]u8, len(bytes))
	copy(copied, bytes)
	append(&d.tiers[0].pats, Dyn_Pattern_Owned{bytes = copied, slot = slot, rule = rule})
	d.tiers[0].dirty = true
	d.live[id] = slot
	d.live_cnt += 1

	// Staging capacity for tier 0: 32 patterns for super-fast incremental queries before flushing into power-of-two tiers!
	// Wait: tier 0 capacity is 32, tier k capacity is (32 << k) -> keeps Teddy active on small tiers too!
	STAGE_CAP :: 32
	if len(d.tiers[0].pats) > STAGE_CAP {
		target := 1
		for target < DYN_MAX_TIERS - 1 {
			cap_t := STAGE_CAP << uint(target)
			if len(d.tiers[target].pats) < cap_t { break }
			target += 1
		}
		// Carry-merge tiers 0 .. target-1 into `target` (preserving only live patterns!)
		for src in 0..<target {
			st := &d.tiers[src]
			for p in st.pats {
				if d.slots[p.slot].alive {
					append(&d.tiers[target].pats, p)
				} else {
					dyn_drop(d, p)
				}
			}
			clear(&st.pats)
			if st.active {
				automaton_destroy(&st.auto)
				st.active = false
			}
			st.dirty = false
		}
		d.tiers[target].dirty = true
		return dyn_rebuild_tier(d, target)
	}
	return {}
}

dyn_delete :: proc(d: ^Dynamic_Dragonfly, id: u32) -> bool {
	if slot, ok := d.live[id]; ok {
		d.slots[slot].alive = false
		delete_key(&d.live, id)
		if d.live_cnt > 0 { d.live_cnt -= 1 }
		return true
	}
	return false
}

dyn_flush_dirty :: proc(d: ^Dynamic_Dragonfly) -> Build_Error {
	for ti in 0..<DYN_MAX_TIERS {
		if d.tiers[ti].dirty {
			err := dyn_rebuild_tier(d, ti)
			if err.status != .Ok { return err }
		}
	}
	return {}
}

// Single-byte lockstep step for tier `ti` tracking Compressed Tail_Record state cleanly!
Tier_Cursor :: struct {
	state:    u32,
	tail_idx: i32, // -1 when not inside a Tail_Record
	tail_off: u16,
}

// Advances tier `ti` by 1 byte, feeding any live matches into shared `ring` (respecting tombstones and global boundary rules).
dyn_step_tier_byte :: #force_inline proc(
	d:                  ^Dynamic_Dragonfly,
	a:                  ^Automaton,
	cur:                ^Tier_Cursor,
	haystack:           []u8,
	pos:                int, // Index of byte about to be consumed (end after step == pos + 1)
	fc:                 u8,
	ring:               []Ring_Entry,
	ring_mask:          u32,
	next_allowed_start: u32,
	has_pending:        ^bool,
	pending_start:      ^u32,
	max_recorded_start: ^u32,
) -> (cur_depth: u16) {
	rec_cand :: #force_inline proc(
		d:                  ^Dynamic_Dragonfly,
		a:                  ^Automaton,
		haystack:           []u8,
		ring:               []Ring_Entry,
		ring_mask:          u32,
		start:              u32,
		end:                u32,
		slot_id:            u32,
		rule:               Boundary_Rule,
		next_allowed_start: u32,
		has_pending:        ^bool,
		pending_start:      ^u32,
		max_recorded_start: ^u32,
	) {
		if start < next_allowed_start { return }
		if !d.slots[slot_id].alive { return }
		id := d.slots[slot_id].id
		if a.has_boundaries && !boundary_ok(a, haystack, start, end, rule) { return }
		slot := start & ring_mask
		cur_e := ring[slot]
		if end > cur_e.end || (end == cur_e.end && cur_e.end > 0 && id < cur_e.id) {
			ring[slot] = Ring_Entry{end = end, id = id}
			if !has_pending^ {
				has_pending^ = true
				pending_start^ = start
				max_recorded_start^ = start
			} else {
				if start < pending_start^ { pending_start^ = start }
				if start > max_recorded_start^ { max_recorded_start^ = start }
			}
		}
	}

	if cur.tail_idx >= 0 {
		tr := &a.tail_records[cur.tail_idx]
		exp := a.tail_pool[tr.pool_off + u32(cur.tail_off)]
		if fc == exp {
			cur.tail_off += 1
			if cur.tail_off == tr.tail_len {
				end := u32(pos + 1)
				rec_cand(d, a, haystack, ring, ring_mask, end - u32(tr.total_len), end, tr.term_id, tr.rule,
					next_allowed_start, has_pending, pending_start, max_recorded_start)
				oi := tr.dict_next
				for oi != NONE {
					so := &a.outputs[oi]
					st_off := end - u32(so.head_len)
					if st_off >= next_allowed_start {
						rec_cand(d, a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
							next_allowed_start, has_pending, pending_start, max_recorded_start)
					}
					oi = so.dict_next
				}
				cur.tail_idx = -1
				cur.state = tr.end_fail
				return ac_depth_of(a, cur.state)
			}
			return (tr.total_len - tr.tail_len) + cur.tail_off
		}
		// Tail mismatch at j = cur.tail_off >= 1: strict-O(N) jump to dense_root[tail[j-1]] and step fc!
		prev_b := a.tail_pool[tr.pool_off + u32(cur.tail_off - 1)]
		cur.tail_idx = -1
		cur.tail_off = 0
		cur.state = a.dense_rows[prev_b]
	}

	ns := ac_step(a, cur.state, fc)
	if ns >= a.tail_base {
		ti := ns - a.tail_base
		tr := &a.tail_records[ti]
		cur.tail_idx = i32(ti)
		cur.tail_off = 1 // Byte 0 matched on this transition!
		// tail_len is always >= 2, so never finishes on byte 0
		return (tr.total_len - tr.tail_len) + 1
	}

	cur.state = ns
	oi := ac_out_of(a, cur.state)
	if oi != NONE {
		end := u32(pos + 1)
		for oi != NONE {
			so := &a.outputs[oi]
			st_off := end - u32(so.head_len)
			if st_off >= next_allowed_start {
				rec_cand(d, a, haystack, ring, ring_mask, st_off, end, so.head_id, so.rule,
					next_allowed_start, has_pending, pending_start, max_recorded_start)
			}
			oi = so.dict_next
		}
	}
	return ac_depth_of(a, cur.state)
}

// Global Leftmost-Longest across ALL active Bentley-Saxe tiers using ONE shared Ring Buffer!
// Guarantees exact global arbitration even when "ann" is in Tier 0 and "ann smith" is in Tier 3!
dyn_scan_leftmost :: proc(
	d:        ^Dynamic_Dragonfly,
	haystack: []u8,
	sc:       ^Scratch,
	budget:   Budget,
	on_match: proc(m: Match, user: rawptr) -> Control,
	user:     rawptr = nil,
) -> (Scan_Report, Scan_Error) {
	if len(haystack) > MAX_INPUT_BYTES { return {}, .Input_Too_Large }
	if err := dyn_flush_dirty(d); err.status != .Ok { return {}, .Invalid_Automaton }
	if d.live_cnt == 0 || len(haystack) == 0 {
		return Scan_Report{matches = 0, completion = Completion{kind = .Complete}}, .None
	}

	active_autos: [DYN_MAX_TIERS]^Automaton
	cursors:      [DYN_MAX_TIERS]Tier_Cursor
	n_active := 0
	global_max_pat := 0
	for ti in 0..<DYN_MAX_TIERS {
		t := &d.tiers[ti]
		if t.active && t.auto.pattern_count > 0 {
			active_autos[n_active] = &t.auto
			cursors[n_active] = Tier_Cursor{state = t.auto.root_state, tail_idx = -1}
			if int(t.auto.max_pattern_len) > global_max_pat {
				global_max_pat = int(t.auto.max_pattern_len)
			}
			n_active += 1
		}
	}
	if n_active == 0 {
		return Scan_Report{matches = 0, completion = Completion{kind = .Complete}}, .None
	}

	stack_ring: [RING_CAP]Ring_Entry
	ring: []Ring_Entry
	if global_max_pat < RING_CAP - 2 {
		ring = stack_ring[:]
	} else {
		assert(sc != nil)
		ring = scratch_get_large_ring(sc, global_max_pat)
	}
	ring_mask := u32(len(ring) - 1)

	n := len(haystack)
	matches: u64 = 0
	has_pending := false
	pending_start: u32 = 0
	max_recorded_start: u32 = 0
	next_allowed_start: u32 = 0

	drain :: #force_inline proc(
		ring: []Ring_Entry, ring_mask: u32, cutoff: u32, force_all: bool,
		budget: Budget, matches: ^u64,
		has_pending: ^bool, pending_start, max_recorded_start, next_allowed_start: ^u32,
		on_match: proc(m: Match, user: rawptr) -> Control, user: rawptr,
	) -> (done: bool, rep: Scan_Report) {
		for has_pending^ && (force_all || cutoff > pending_start^) {
			s := pending_start^
			e := ring[s & ring_mask]
			if matches^ >= budget.max_matches {
				return true, Scan_Report{matches = matches^, completion = Completion{kind = .Incomplete, reason = .Match_Budget}}
			}
			matches^ += 1
			if on_match(Match{start = s, end = e.end, id = e.id}, user) == .Stop {
				return true, Scan_Report{matches = matches^, completion = Completion{kind = .Incomplete, reason = .Cancelled}}
			}
			clr_end := min(e.end, max_recorded_start^ + 1)
			for x := s; x < clr_end; x += 1 { ring[x & ring_mask] = {} }
			next_allowed_start^ = e.end
			cur_s := e.end
			found := false
			lim := max_recorded_start^
			for cur_s <= lim {
				if ring[cur_s & ring_mask].end != 0 {
					pending_start^ = cur_s
					found = true
					break
				}
				cur_s += 1
			}
			if !found { has_pending^ = false; break }
		}
		return false, {}
	}

	for pos in 0..<n {
		fc := haystack[pos] if d.class_id else d.class_lut[haystack[pos]]
		max_d := u16(0)
		for ai in 0..<n_active {
			dt := dyn_step_tier_byte(d, active_autos[ai], &cursors[ai], haystack, pos, fc,
				ring, ring_mask, next_allowed_start, &has_pending, &pending_start, &max_recorded_start)
			if dt > max_d { max_d = dt }
		}
		if has_pending {
			cutoff := u32(pos + 1) - u32(max_d)
			if stop, rep := drain(ring, ring_mask, cutoff, false, budget, &matches,
				&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, on_match, user); stop {
				return rep, .None
			}
		}
	}

	if has_pending {
		if stop, rep := drain(ring, ring_mask, max(u32), true, budget, &matches,
			&has_pending, &pending_start, &max_recorded_start, &next_allowed_start, on_match, user); stop {
			return rep, .None
		}
	}
	return Scan_Report{matches = matches, completion = Completion{kind = .Complete}}, .None
}

// ---- Spike 4B: #8 SLP Zero-Decompression Multi-Pattern Scanner ----

SLP_AC_Cursor :: struct {
	state:    u32,
	tail_off: u16, // 0 when in regular state (< tail_base); 1..k-1 when inside Tail_Record (`state` == tail_base + tail_idx)
}

SLP_AC_Key :: struct {
	node_id:  u32,
	state:    u32,
	tail_off: u16,
}

SLP_AC_Summary :: struct {
	end_cur:           SLP_AC_Cursor,
	expanded_bytes:    u64,
	match_count:       u64,
	has_first_match:   bool,
	first_match_start: i64, // Signed relative start within this node (can be < 0 if match began in left sibling!)
	first_match_end:   u64,
	first_match_id:    u32,
}

SLP_AC_Report :: struct {
	expanded_bytes:    u64,
	match_count:       u64,
	has_first_match:   bool,
	first_match_start: u64,
	first_match_end:   u64,
	first_match_id:    u32,
	memo_hits:         u64,
	memo_miss:         u64,
}

slp_step_byte :: #force_inline proc(
	a:           ^Automaton,
	cur:         ^SLP_AC_Cursor,
	raw_b:       u8,
	byte_pos:    u64,
	match_count: ^u64,
	has_first:   ^bool,
	first_start: ^i64,
	first_end:   ^u64,
	first_id:    ^u32,
) {
	fc := raw_b if a.class_identity else a.class_lut[raw_b]
	end := byte_pos + 1

	rec :: #force_inline proc(
		match_count: ^u64, has_first: ^bool, first_start: ^i64, first_end: ^u64, first_id: ^u32,
		start_signed: i64, end_u: u64, id: u32,
	) {
		match_count^ += 1
		if !has_first^ {
			has_first^ = true
			first_start^ = start_signed
			first_end^ = end_u
			first_id^ = id
		}
	}

	if cur.tail_off > 0 {
		tr := &a.tail_records[cur.state - a.tail_base]
		exp := a.tail_pool[tr.pool_off + u32(cur.tail_off)]
		if fc == exp {
			cur.tail_off += 1
			if cur.tail_off == tr.tail_len {
				rec(match_count, has_first, first_start, first_end, first_id,
					i64(end) - i64(tr.total_len), end, tr.term_id)
				oi := tr.dict_next
				for oi != NONE {
					so := &a.outputs[oi]
					rec(match_count, has_first, first_start, first_end, first_id,
						i64(end) - i64(so.head_len), end, so.head_id)
					oi = so.dict_next
				}
				cur.state = tr.end_fail
				cur.tail_off = 0
			}
			return
		}
		prev_b := a.tail_pool[tr.pool_off + u32(cur.tail_off - 1)]
		cur.state = a.dense_rows[prev_b]
		cur.tail_off = 0
	}

	ns := ac_step(a, cur.state, fc)
	if ns >= a.tail_base {
		cur.state = ns
		cur.tail_off = 1
		return
	}
	cur.state = ns
	oi := ac_out_of(a, ns)
	for oi != NONE {
		so := &a.outputs[oi]
		rec(match_count, has_first, first_start, first_end, first_id,
			i64(end) - i64(so.head_len), end, so.head_id)
		oi = so.dict_next
	}
}

slp_eval_leaf :: proc(a: ^Automaton, nd: ^slp.SLP_Node, start_cur: SLP_AC_Cursor) -> SLP_AC_Summary {
	cur := start_cur
	n := int(nd.leaf_len)
	if n == 0 {
		return SLP_AC_Summary{end_cur = cur}
	}

	byte_off: u64 = 0
	mc: u64 = 0
	has_f := false
	f_start: i64 = 0
	f_end: u64 = 0
	f_id: u32 = 0

	for i in 0..<n {
		r := nd.leaf_runes[i]
		if u32(r) < 0x80 {
			slp_step_byte(a, &cur, u8(r), byte_off, &mc, &has_f, &f_start, &f_end, &f_id)
			byte_off += 1
		} else {
			enc, elen := utf8.encode_rune(r)
			for bi in 0..<elen {
				slp_step_byte(a, &cur, enc[bi], byte_off, &mc, &has_f, &f_start, &f_end, &f_id)
				byte_off += 1
			}
		}
	}

	return SLP_AC_Summary{
		end_cur           = cur,
		expanded_bytes    = byte_off,
		match_count       = mc,
		has_first_match   = has_f,
		first_match_start = f_start,
		first_match_end   = f_end,
		first_match_id    = f_id,
	}
}

// Zero-decompression O(g * |Q_reached|) multi-pattern scan directly over a frozen kitsune_origin_slp DAG!
// Uses an explicit iterative work stack so degenerate deep DAGs never overflow the OS stack.
slp_scan_ac :: proc(
	a:       ^Automaton,
	in_dag:  ^slp.SLP_DAG,
	in_root: u32,
) -> (SLP_AC_Report, Scan_Error) {
	if a.dense_states == 0 { return {}, .Invalid_Automaton }
	if in_root == slp.SLP_EMPTY || int(in_root) >= len(in_dag.nodes) { return {}, .Invalid_Automaton }
	if a.pattern_count == 0 {
		return SLP_AC_Report{expanded_bytes = in_dag.nodes[in_root].expanded_len}, .None
	}

	if a.has_boundaries { return slp_scan_ac_words(a, in_dag, in_root) }

	memo := make(map[SLP_AC_Key]SLP_AC_Summary, max(64, len(in_dag.nodes) * 2))
	defer delete(memo)

	Frame :: struct {
		node_id:   u32,
		start_cur: SLP_AC_Cursor,
		stage:     u8, // 0=start, 1=wait_left, 2=wait_right
		left_sum:  SLP_AC_Summary,
	}
	stack := make([dynamic]Frame, 0, max(64, int(in_dag.nodes[in_root].depth) + 8))
	defer delete(stack)

	append(&stack, Frame{
		node_id   = in_root,
		start_cur = SLP_AC_Cursor{state = a.root_state, tail_off = 0},
	})
	has_ret := false
	ret_val: SLP_AC_Summary
	hits: u64 = 0
	miss: u64 = 0

	combine :: #force_inline proc "contextless" (L, R: SLP_AC_Summary) -> SLP_AC_Summary {
		out := SLP_AC_Summary{
			end_cur        = R.end_cur,
			expanded_bytes = L.expanded_bytes + R.expanded_bytes,
			match_count    = L.match_count + R.match_count,
		}
		if L.has_first_match {
			out.has_first_match = true
			out.first_match_start = L.first_match_start
			out.first_match_end = L.first_match_end
			out.first_match_id = L.first_match_id
		} else if R.has_first_match {
			out.has_first_match = true
			out.first_match_start = i64(L.expanded_bytes) + R.first_match_start
			out.first_match_end = L.expanded_bytes + R.first_match_end
			out.first_match_id = R.first_match_id
		}
		return out
	}

	for len(stack) > 0 {
		if has_ret {
			p := &stack[len(stack) - 1]
			if p.stage == 1 {
				p.left_sum = ret_val
				p.stage = 2
				rchild := in_dag.nodes[p.node_id].right
				rkey := SLP_AC_Key{node_id = rchild, state = ret_val.end_cur.state, tail_off = ret_val.end_cur.tail_off}
				if rval, cached := memo[rkey]; cached {
					hits += 1
					ret_val = rval
					has_ret = true
				} else {
					miss += 1
					has_ret = false
					append(&stack, Frame{node_id = rchild, start_cur = ret_val.end_cur})
				}
				continue
			} else {
				joined := combine(p.left_sum, ret_val)
				memo[SLP_AC_Key{node_id = p.node_id, state = p.start_cur.state, tail_off = p.start_cur.tail_off}] = joined
				pop(&stack)
				ret_val = joined
				continue
			}
		}

		f := &stack[len(stack) - 1]
		key := SLP_AC_Key{node_id = f.node_id, state = f.start_cur.state, tail_off = f.start_cur.tail_off}
		if cval, cached := memo[key]; cached {
			hits += 1
			pop(&stack)
			ret_val = cval
			has_ret = true
			continue
		}

		miss += 1
		nd := &in_dag.nodes[f.node_id]
		if nd.kind == .Leaf {
			ls := slp_eval_leaf(a, nd, f.start_cur)
			memo[key] = ls
			pop(&stack)
			ret_val = ls
			has_ret = true
			continue
		}

		lkey := SLP_AC_Key{node_id = nd.left, state = f.start_cur.state, tail_off = f.start_cur.tail_off}
		if lval, cached := memo[lkey]; cached {
			hits += 1
			f.left_sum = lval
			f.stage = 2
			rkey := SLP_AC_Key{node_id = nd.right, state = lval.end_cur.state, tail_off = lval.end_cur.tail_off}
			if rval, rcached := memo[rkey]; rcached {
				hits += 1
				ret_val = rval
				has_ret = true
			} else {
				miss += 1
				append(&stack, Frame{node_id = nd.right, start_cur = lval.end_cur})
			}
		} else {
			miss += 1
			f.stage = 1
			append(&stack, Frame{node_id = nd.left, start_cur = f.start_cur})
		}
	}

	return SLP_AC_Report{
		expanded_bytes    = ret_val.expanded_bytes,
		match_count       = ret_val.match_count,
		has_first_match   = ret_val.has_first_match,
		first_match_start = u64(max(i64(0), ret_val.first_match_start)),
		first_match_end   = ret_val.first_match_end,
		first_match_id    = ret_val.first_match_id,
		memo_hits         = hits,
		memo_miss         = miss,
	}, .None
}
