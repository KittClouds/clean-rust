package yggdrasil

// GRAFT: 256 leaves with a summary for every ball. An edit touches one leaf and its 8 ancestors, which also works for
// summaries that cannot be undone, like MIN. Moving whole subtrees starts a new epoch, and handles from
// before are refused. Edits keep the epoch: a handle names a ball and always reads its current contents.

SUMMARY_LEVELS :: 8
SUMMARY_LEAVES :: 1 << SUMMARY_LEVELS

Algebra :: enum u8 { SUM, MIN, MAX, XOR, OR, AND, INTERVAL }

Summary :: struct {
	sum:              i64,
	lo, hi:           i32,
	xor, any, common: u32, // over the 32-bit patterns of the values
}

Summary_Tree :: struct {
	nodes: [2 * SUMMARY_LEAVES]Summary, // laid out as described in spectral.odin; place 0 is unused
	epoch: u64,
}

Handle :: struct {
	epoch: u64,
	node:  int,
}

@(private)
leaf_summary :: proc(v: i32) -> Summary { return {i64(v), v, v, u32(v), u32(v), u32(v)} }

@(private)
combine :: #force_inline proc(a, b: Summary) -> Summary {
	return {a.sum + b.sum, min(a.lo, b.lo), max(a.hi, b.hi), a.xor ~ b.xor, a.any | b.any, a.common & b.common}
}

@(private)
ball_node :: #force_inline proc(k: int, p: u64) -> int { return 1 << uint(k) | int(p) }

// Recomputes the balls around p at depth k - 1 and above.
@(private)
refresh_above :: proc(t: ^Summary_Tree, k: int, p: u64) {
	for d := k - 1; d >= 0; d -= 1 {
		first := ball_node(d + 1, p & low_mask(d))
		t.nodes[ball_node(d, p & low_mask(d))] = combine(t.nodes[first], t.nodes[first + 1 << uint(d)])
	}
}

summary_init :: proc(t: ^Summary_Tree, values: []i32) -> bool {
	if len(values) != SUMMARY_LEAVES { return false }
	for v, a in values { t.nodes[SUMMARY_LEAVES + a] = leaf_summary(v) }
	for k := SUMMARY_LEVELS - 1; k >= 0; k -= 1 {
		half := 1 << uint(k)
		for p in 0..<half { t.nodes[half + p] = combine(t.nodes[2 * half + p], t.nodes[3 * half + p]) }
	}
	t.epoch = 1
	return true
}

summary_edit :: proc(t: ^Summary_Tree, address: u8, v: i32) {
	t.nodes[SUMMARY_LEAVES + int(address)] = leaf_summary(v)
	refresh_above(t, SUMMARY_LEVELS, u64(address))
}

// One algebra as a pair of words; the second is used by INTERVAL alone.
summary_value :: proc(s: Summary, a: Algebra) -> (u64, u64) {
	switch a {
	case .SUM:      return u64(s.sum), 0
	case .MIN:      return u64(i64(s.lo)), 0
	case .MAX:      return u64(i64(s.hi)), 0
	case .XOR:      return u64(s.xor), 0
	case .OR:       return u64(s.any), 0
	case .AND:      return u64(s.common), 0
	case .INTERVAL: return u64(i64(s.lo)), u64(i64(s.hi))
	}
	return 0, 0
}

@(private)
is_ball :: proc(k: int, p: u64) -> bool { return k >= 0 && k <= SUMMARY_LEVELS && p & ~low_mask(k) == 0 }

summary_handle :: proc(t: ^Summary_Tree, k: int, p: u64) -> (h: Handle, ok: bool) {
	if !is_ball(k, p) { return {}, false }
	return {t.epoch, ball_node(k, p)}, true
}

op_summary :: proc(c: ^Ygg_Chain, t: ^Summary_Tree, h: Handle, a: Algebra) -> Ygg_Receipt_64 {
	if h.node < 1 || h.node >= len(t.nodes) { return refuse(c, .GRAFT) }
	if h.epoch != t.epoch { return seal(c, .GRAFT, .STALE_EPOCH_REJECTED, .UNRESOLVED, 0, h.epoch, t.epoch) }
	v, v2 := summary_value(t.nodes[h.node], a)
	return seal(c, .GRAFT, .CERTIFIED_EXACT, .CERTIFIED, v, v2, t.epoch, {probe = 1})
}

op_edit :: proc(c: ^Ygg_Chain, t: ^Summary_Tree, address: u8, v: i32) -> Ygg_Receipt_64 {
	summary_edit(t, address, v)
	return seal(c, .GRAFT, .CERTIFIED_EXACT, .CERTIFIED, u64(address), u64(i64(v)), t.epoch, {probe = SUMMARY_LEVELS + 1})
}

// Exchanges two different balls of the same depth, summaries included. A refused graft changes nothing.
// result is the new epoch, aux 1 if the two were siblings, in which case all depths are kept.
op_graft :: proc(c: ^Ygg_Chain, t: ^Summary_Tree, k: int, p, q: u64) -> Ygg_Receipt_64 {
	if !is_ball(k, p) || !is_ball(k, q) || p == q { return refuse(c, .GRAFT) }
	moved := 0
	for d in k..=SUMMARY_LEVELS {
		for rest in u64(0)..<1 << uint(d - k) {
			a, b := ball_node(d, p | rest << uint(k)), ball_node(d, q | rest << uint(k))
			t.nodes[a], t.nodes[b] = t.nodes[b], t.nodes[a]
			moved += 2
		}
	}
	refresh_above(t, k, p)
	refresh_above(t, k, q)
	t.epoch += 1
	return seal(c, .GRAFT, .CERTIFIED_EXACT, .CERTIFIED, t.epoch, 1 if are_siblings(k, p, q) else 0, t.epoch, {probe = moved + 2 * k})
}
