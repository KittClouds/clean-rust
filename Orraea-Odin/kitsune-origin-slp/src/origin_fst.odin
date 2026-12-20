package kitsune_origin_slp

import "core:slice"
import kitsune "kitsune:."

ORIGIN_EOF       :: max(u32)
ORIGIN_NO_EOF_OP :: max(u32)

// Canonical symbolic output action emitted on a single real-time step.
// Keeps symbolic transforms (e.g., Echo, Lower, Shift, Literal) decidable on shared minterms.
Out_Op_Kind :: enum u8 {
	Empty       = 0,
	Literal     = 1, // Fixed rune slice (interned into `lit_pool`)
	Echo_Input  = 2, // Emit consumed input rune unchanged
	Ascii_Lower = 3, // Lowercase ASCII rune
	Shift_Const = 4, // Emit rune(u32(r) + delta)
	Seq_Pair    = 5, // Small composite: literal prefix + rune(i32(r) + delta) (Echo_Input when delta == 0)
}

Out_Op :: struct {
	kind:    Out_Op_Kind,
	lit_off: u32,
	lit_len: u16,
	delta:   i32,
	rule_id: u16, // Provenance tag: which rewrite rule fired
}

Origin_Edge :: struct {
	from_state: u32,
	to_state:   u32,
	pred:       kitsune.Pred, // EBA predicate over input rune
	out_op_id:  u32,          // Index into Origin_NFT.out_ops
}

Origin_NFT :: struct {
	num_states:   u32,
	start_states: []u32,  // Multiple start states allowed (true NFT)
	accept_mask:  []bool,
	eof_out_op:   []u32,  // Optional per-state EOF output op index (ORIGIN_NO_EOF_OP or empty slice if none)
	edges:        []Origin_Edge,
	out_ops:      []Out_Op,
	lit_pool:     []rune,
}

// Emitted witness-grounded output unit (native ORRÆNIX witness shape).
Origin_Atom :: struct {
	ch:         rune,
	origin_pos: u32, // Exact 0-based input scalar index (or ORIGIN_EOF)
	rule_id:    u16,
}

Origin_Equiv_Status :: enum u8 {
	Equivalent,
	Not_Equivalent,
	Budget_Exceeded,
}

Origin_Func_Status :: enum u8 {
	Functional,
	Non_Functional,
	Budget_Exceeded,
}

Origin_Counterexample :: struct {
	input_witness: []rune,        // Concrete input separating T1 and T2 (or two paths of T)
	t1_atoms:      []Origin_Atom, // Origin-tagged output from T1 / path 1
	t2_atoms:      []Origin_Atom, // Origin-tagged output from T2 / path 2
	diverge_pos:   u32,           // First input index where origin outputs diverge (or ORIGIN_EOF)
}

origin_nft_destroy :: proc(t: ^Origin_NFT) {
	delete(t.start_states)
	delete(t.accept_mask)
	delete(t.eof_out_op)
	for &e in t.edges {
		kitsune.pred_destroy(&e.pred)
	}
	delete(t.edges)
	delete(t.out_ops)
	delete(t.lit_pool)
	t^ = {}
}

origin_counterexample_destroy :: proc(cx: ^Origin_Counterexample) {
	delete(cx.input_witness)
	delete(cx.t1_atoms)
	delete(cx.t2_atoms)
	cx^ = {}
}

ascii_lower_rune :: #force_inline proc "contextless" (r: rune) -> rune {
	if r >= 'A' && r <= 'Z' {
		return rune(i32(r) + 32)
	}
	return r
}

apply_out_op :: proc(op: Out_Op, lit_pool: []rune, r: rune, pos: u32, out: ^[dynamic]Origin_Atom) {
	switch op.kind {
	case .Empty:
	case .Literal:
		if op.lit_len > 0 {
			s := int(op.lit_off)
			e := s + int(op.lit_len)
			for ch in lit_pool[s:e] {
				append(out, Origin_Atom{ch = ch, origin_pos = pos, rule_id = op.rule_id})
			}
		}
	case .Echo_Input:
		append(out, Origin_Atom{ch = r, origin_pos = pos, rule_id = op.rule_id})
	case .Ascii_Lower:
		append(out, Origin_Atom{ch = ascii_lower_rune(r), origin_pos = pos, rule_id = op.rule_id})
	case .Shift_Const:
		append(out, Origin_Atom{ch = rune(i32(r) + op.delta), origin_pos = pos, rule_id = op.rule_id})
	case .Seq_Pair:
		if op.lit_len > 0 {
			s := int(op.lit_off)
			e := s + int(op.lit_len)
			for ch in lit_pool[s:e] {
				append(out, Origin_Atom{ch = ch, origin_pos = pos, rule_id = op.rule_id})
			}
		}
		append(out, Origin_Atom{ch = rune(i32(r) + op.delta), origin_pos = pos, rule_id = op.rule_id})
	}
}

apply_eof_op :: proc(op: Out_Op, lit_pool: []rune, out: ^[dynamic]Origin_Atom) {
	if op.kind == .Literal && op.lit_len > 0 {
		s := int(op.lit_off)
		e := s + int(op.lit_len)
		for ch in lit_pool[s:e] {
			append(out, Origin_Atom{ch = ch, origin_pos = ORIGIN_EOF, rule_id = op.rule_id})
		}
	}
}

// Execute nondeterministic provenance-tagged transduction, returning all distinct accepting origin traces.
origin_transduce_all :: proc(t: ^Origin_NFT, input: []rune) -> [][]Origin_Atom {
	if t.num_states == 0 { return nil }

	Path :: struct {
		state: u32,
		atoms: [dynamic]Origin_Atom,
	}

	cur := make([dynamic]Path, 0, len(t.start_states))
	for s in t.start_states {
		append(&cur, Path{state = s, atoms = make([dynamic]Origin_Atom, 0, len(input))})
	}

	for r, idx in input {
		pos := u32(idx)
		nxt := make([dynamic]Path, 0, len(cur) * 2)
		for &p in cur {
			for &e in t.edges {
				if e.from_state != p.state { continue }
				if !kitsune.pred_matches(e.pred, r) { continue }
				na := make([dynamic]Origin_Atom, len(p.atoms), len(p.atoms) + 2)
				copy(na[:], p.atoms[:])
				op := t.out_ops[int(e.out_op_id)]
				apply_out_op(op, t.lit_pool, r, pos, &na)
				append(&nxt, Path{state = e.to_state, atoms = na})
			}
			delete(p.atoms)
		}
		delete(cur)
		cur = nxt
		if len(cur) == 0 {
			delete(cur)
			return nil
		}
	}

	res := make([dynamic][]Origin_Atom, 0, len(cur))
	// Deduplicate identical origin traces (by ch + origin_pos) across nondeterministic paths yielding same trace
	atoms_trace_eq :: proc(a, b: []Origin_Atom) -> bool {
		if len(a) != len(b) { return false }
		for i in 0..<len(a) {
			if a[i].ch != b[i].ch || a[i].origin_pos != b[i].origin_pos { return false }
		}
		return true
	}

	for &p in cur {
		if int(p.state) < len(t.accept_mask) && t.accept_mask[p.state] {
			if int(p.state) < len(t.eof_out_op) && t.eof_out_op[p.state] != ORIGIN_NO_EOF_OP {
				op := t.out_ops[int(t.eof_out_op[p.state])]
				apply_eof_op(op, t.lit_pool, &p.atoms)
			}
			dup := false
			for prev in res {
				if atoms_trace_eq(prev, p.atoms[:]) { dup = true; break }
			}
			if !dup {
				append(&res, p.atoms[:])
			} else {
				delete(p.atoms)
			}
		} else {
			delete(p.atoms)
		}
	}
	delete(cur)
	return res[:]
}

origin_transduce_all_destroy :: proc(traces: [][]Origin_Atom) {
	for tr in traces { delete(tr) }
	delete(traces)
}

origin_transduce_functional :: proc(t: ^Origin_NFT, input: []rune) -> (atoms: []Origin_Atom, ok: bool, ambiguous: bool) {
	all := origin_transduce_all(t, input)
	if len(all) == 0 {
		delete(all)
		return nil, false, false
	}
	if len(all) > 1 {
		origin_transduce_all_destroy(all)
		return nil, false, true
	}
	first := all[0]
	delete(all)
	return first, true, false
}

// ---- Modulo-Minterm Output Action Canonicalizer ----

Canon_Out_Action :: struct {
	is_const: bool,
	delta:    i32,
	runes:    []rune, // Owned by Canon_Table
	hash:     u64,
}

Canon_Table :: struct {
	entries: [dynamic]Canon_Out_Action,
	buckets: map[u64][dynamic]u32,
}

canon_table_init :: proc() -> Canon_Table {
	ct: Canon_Table
	ct.entries = make([dynamic]Canon_Out_Action, 0, 16)
	ct.buckets = make(map[u64][dynamic]u32, 16)
	// ID 0 is always empty output
	canon_intern_raw(&ct, true, 0, nil)
	return ct
}

canon_table_destroy :: proc(ct: ^Canon_Table) {
	for e in ct.entries { delete(e.runes) }
	delete(ct.entries)
	for _, &arr in ct.buckets { delete(arr) }
	delete(ct.buckets)
	ct^ = {}
}

canon_intern_raw :: proc(ct: ^Canon_Table, is_const: bool, delta: i32, rs: []rune) -> u32 {
	ic := is_const
	dl := delta
	if len(rs) == 0 && ic {
		dl = 0
	}
	h := u64(0x9e37_79b9_7f4a_7c15) if ic else u64(0xbf58_476d_1ce4_e5b9)
	h ~= u64(u32(dl)) * u64(0x94d0_49bb_1331_11eb)
	for r in rs {
		h = (h ~ u64(u32(r))) * u64(0x9e37_79b9_7f4a_7c15)
	}
	h ~= h >> 31

	if arr, ok := ct.buckets[h]; ok {
		for id in arr {
			e := &ct.entries[id]
			if e.is_const == ic && e.delta == dl && len(e.runes) == len(rs) {
				same := true
				for i in 0..<len(rs) {
					if e.runes[i] != rs[i] { same = false; break }
				}
				if same { return id }
			}
		}
	}

	id := u32(len(ct.entries))
	owned: []rune = nil
	if len(rs) > 0 {
		owned = make([]rune, len(rs))
		copy(owned, rs)
	}
	append(&ct.entries, Canon_Out_Action{is_const = ic, delta = dl, runes = owned, hash = h})
	arr, ok := &ct.buckets[h]
	if !ok {
		ct.buckets[h] = make([dynamic]u32, 0, 2)
		arr = &ct.buckets[h]
	}
	append(arr, id)
	return id
}

// Normalizes `op` modulo minterm `mt_pred`!
// Requires `['A'..'Z']` to have been included in minterm splitting whenever any Ascii_Lower exists,
// so any non-singleton minterm is either wholly inside ['A'..'Z'] or disjoint from ['A'..'Z'].
canonicalize_op_on_minterm :: proc(ct: ^Canon_Table, op: Out_Op, lit_pool: []rune, mt_pred: kitsune.Pred) -> u32 {
	if op.kind == .Empty { return 0 }

	is_singleton := len(mt_pred.ranges) == 1 && mt_pred.ranges[0].lo == mt_pred.ranges[0].hi
	if is_singleton {
		w := mt_pred.ranges[0].lo
		tmp := make([dynamic]rune, 0, 8)
		defer delete(tmp)
		switch op.kind {
		case .Empty:
		case .Literal:
			if op.lit_len > 0 {
				s := int(op.lit_off)
				append(&tmp, ..lit_pool[s : s + int(op.lit_len)])
			}
		case .Echo_Input:
			append(&tmp, w)
		case .Ascii_Lower:
			append(&tmp, ascii_lower_rune(w))
		case .Shift_Const:
			append(&tmp, rune(i32(w) + op.delta))
		case .Seq_Pair:
			if op.lit_len > 0 {
				s := int(op.lit_off)
				append(&tmp, ..lit_pool[s : s + int(op.lit_len)])
			}
			append(&tmp, rune(i32(w) + op.delta))
		}
		if len(tmp) == 0 { return 0 }
		return canon_intern_raw(ct, true, 0, tmp[:])
	}

	// Multi-element minterm: Literal is constant; input-dependent transforms are affine (prefix, delta)!
	switch op.kind {
	case .Empty:
		return 0
	case .Literal:
		if op.lit_len == 0 { return 0 }
		s := int(op.lit_off)
		return canon_intern_raw(ct, true, 0, lit_pool[s : s + int(op.lit_len)])
	case .Echo_Input:
		return canon_intern_raw(ct, false, 0, nil)
	case .Ascii_Lower:
		w, _ := kitsune.pred_witness(mt_pred)
		delta := i32(32) if (w >= 'A' && w <= 'Z') else i32(0)
		return canon_intern_raw(ct, false, delta, nil)
	case .Shift_Const:
		return canon_intern_raw(ct, false, op.delta, nil)
	case .Seq_Pair:
		s := int(op.lit_off)
		pfx := lit_pool[s : s + int(op.lit_len)] if op.lit_len > 0 else nil
		return canon_intern_raw(ct, false, op.delta, pfx)
	}
	return 0
}

canonicalize_eof_op :: proc(ct: ^Canon_Table, t: ^Origin_NFT, state: u32) -> u32 {
	if int(state) >= len(t.eof_out_op) { return 0 }
	op_id := t.eof_out_op[state]
	if op_id == ORIGIN_NO_EOF_OP || int(op_id) >= len(t.out_ops) { return 0 }
	op := t.out_ops[op_id]
	if op.kind == .Literal && op.lit_len > 0 {
		s := int(op.lit_off)
		return canon_intern_raw(ct, true, 0, t.lit_pool[s : s + int(op.lit_len)])
	}
	return 0
}

compute_co_accessible :: proc(t: ^Origin_NFT) -> []bool {
	n := int(t.num_states)
	co := make([]bool, n)
	if n == 0 { return co }

	rev := make([dynamic][dynamic]u32, n)
	defer {
		for &r in rev { delete(r) }
		delete(rev)
	}
	for &e in t.edges {
		if !kitsune.pred_is_sat(e.pred) { continue }
		if int(e.from_state) < n && int(e.to_state) < n {
			append(&rev[e.to_state], e.from_state)
		}
	}

	q := make([dynamic]u32, 0, n)
	defer delete(q)
	for i in 0..<n {
		if i < len(t.accept_mask) && t.accept_mask[i] {
			co[i] = true
			append(&q, u32(i))
		}
	}
	head := 0
	for head < len(q) {
		cur := q[head]
		head += 1
		for prev in rev[cur] {
			if !co[prev] {
				co[prev] = true
				append(&q, prev)
			}
		}
	}
	return co
}

collect_joint_minterms :: proc(ts: []^Origin_NFT) -> []kitsune.Minterm {
	preds := make([dynamic]kitsune.Pred, 0, 32)
	defer {
		for &p in preds { kitsune.pred_destroy(&p) }
		delete(preds)
	}
	need_upper_split := false
	for t in ts {
		for op in t.out_ops {
			if op.kind == .Ascii_Lower { need_upper_split = true; break }
		}
		for &e in t.edges {
			if kitsune.pred_is_sat(e.pred) {
				append(&preds, kitsune.pred_clone(e.pred))
			}
		}
	}
	if need_upper_split {
		append(&preds, kitsune.pred_range('A', 'Z'))
	}

	// Deduplicate clones and respect pred_minterms' <=64 limit cleanly
	uniq := make([dynamic]kitsune.Pred, 0, len(preds))
	defer {
		for &p in uniq { kitsune.pred_destroy(&p) }
		delete(uniq)
	}
	for &p in preds {
		seen := false
		for &u in uniq {
			if kitsune.pred_equals(u, p) { seen = true; break }
		}
		if !seen {
			append(&uniq, kitsune.pred_clone(p))
		}
	}

	if len(uniq) <= 64 {
		return kitsune.pred_minterms(uniq[:])
	}
	// If >64 unique predicates, partition incrementally via sequential refinement
	cur := kitsune.pred_minterms(uniq[:64])
	for off := 64; off < len(uniq); off += 32 {
		end := min(off + 32, len(uniq))
		sub := kitsune.pred_minterms(uniq[off:end])
		refined := make([dynamic]kitsune.Minterm, 0, len(cur) * 2)
		for &a in cur {
			for &b in sub {
				inter := kitsune.pred_and(a.pred, b.pred)
				if kitsune.pred_is_sat(inter) {
					append(&refined, kitsune.Minterm{pred = inter})
				}
			}
		}
		kitsune.minterms_destroy(cur)
		kitsune.minterms_destroy(sub)
		cur = refined[:]
	}
	return cur
}

Norm_Edge :: struct {
	from_state: u32,
	to_state:   u32,
	sym_out:    u32,
}

build_per_mt_edges :: proc(
	t:      ^Origin_NFT,
	co_acc: []bool,
	ms:     []kitsune.Minterm,
	ct:     ^Canon_Table,
) -> [][]Norm_Edge {
	out := make([][]Norm_Edge, len(ms))
	tmp := make([dynamic][dynamic]Norm_Edge, len(ms))
	defer delete(tmp)
	for &e in t.edges {
		if int(e.from_state) >= len(co_acc) || int(e.to_state) >= len(co_acc) { continue }
		if !co_acc[e.from_state] || !co_acc[e.to_state] { continue }
		if !kitsune.pred_is_sat(e.pred) { continue }
		op := t.out_ops[int(e.out_op_id)]
		for m, mi in ms {
			w, _ := kitsune.pred_witness(m.pred)
			if !kitsune.pred_matches(e.pred, w) { continue }
			sid := canonicalize_op_on_minterm(ct, op, t.lit_pool, m.pred)
			append(&tmp[mi], Norm_Edge{from_state = e.from_state, to_state = e.to_state, sym_out = sid})
		}
	}
	for mi in 0..<len(ms) {
		out[mi] = tmp[mi][:]
	}
	return out
}

compute_diverge_pos :: proc(input_len: int, a1, a2: []Origin_Atom) -> u32 {
	for pos in 0..<input_len {
		p := u32(pos)
		i1, j1 := 0, 0
		for i1 < len(a1) && a1[i1].origin_pos < p { i1 += 1 }
		for j1 < len(a2) && a2[j1].origin_pos < p { j1 += 1 }
		i2 := i1
		j2 := j1
		for i2 < len(a1) && a1[i2].origin_pos == p { i2 += 1 }
		for j2 < len(a2) && a2[j2].origin_pos == p { j2 += 1 }
		if i2 - i1 != j2 - j1 { return p }
		for k in 0..<(i2 - i1) {
			if a1[i1 + k].ch != a2[j1 + k].ch { return p }
		}
	}
	return ORIGIN_EOF
}

// Finds an accepting origin trace on `input` (matching `req_out_trace` if non-empty, else first accepting path).
find_accepting_trace :: proc(
	t:          ^Origin_NFT,
	input:      []rune,
	ct:         ^Canon_Table,
	ms:         []kitsune.Minterm,
	mt_seq:     []u32,
	match_outs: []u32 = nil,
	req_eof:    u32 = max(u32),
) -> ([]Origin_Atom, bool) {
	all := origin_transduce_all(t, input)
	if len(all) == 0 {
		delete(all)
		return nil, false
	}
	if match_outs == nil {
		first := all[0]
		for i in 1..<len(all) { delete(all[i]) }
		delete(all)
		return first, true
	}

	// Score exact match against requested sym_out per step if available
	best_idx := 0
	// Pick first trace (if multiple, match position lengths/eof)
	for ti in 0..<len(all) {
		tr := all[ti]
		matches := true
		pos_start := 0
		for step in 0..<len(mt_seq) {
			expected := &ct.entries[match_outs[step]]
			r := input[step]
			p := u32(step)
			pos_end := pos_start
			for pos_end < len(tr) && tr[pos_end].origin_pos == p { pos_end += 1 }
			n_emit := pos_end - pos_start
			if expected.is_const {
				if n_emit != len(expected.runes) { matches = false; break }
				for k in 0..<n_emit {
					if tr[pos_start + k].ch != expected.runes[k] { matches = false; break }
				}
			} else {
				if n_emit != len(expected.runes) + 1 { matches = false; break }
				for k in 0..<len(expected.runes) {
					if tr[pos_start + k].ch != expected.runes[k] { matches = false; break }
				}
				if matches && tr[pos_start + len(expected.runes)].ch != rune(i32(r) + expected.delta) {
					matches = false
				}
			}
			if !matches { break }
			pos_start = pos_end
		}
		if matches && req_eof != max(u32) {
			eof_exp := &ct.entries[req_eof]
			n_eof := len(tr) - pos_start
			if n_eof != len(eof_exp.runes) {
				matches = false
			} else {
				for k in 0..<n_eof {
					if tr[pos_start + k].ch != eof_exp.runes[k] { matches = false; break }
				}
			}
		}
		if matches {
			best_idx = ti
			break
		}
	}

	chosen := all[best_idx]
	for ti in 0..<len(all) {
		if ti != best_idx { delete(all[ti]) }
	}
	delete(all)
	return chosen, true
}

// Full Nondeterministic Origin Equivalence via On-the-Fly Subset Bisimulation over (minterm, canon_out).
origin_nft_equiv :: proc(
	t1:        ^Origin_NFT,
	t2:        ^Origin_NFT,
	max_pairs: int = 100_000,
) -> (Origin_Equiv_Status, Origin_Counterexample) {
	co1 := compute_co_accessible(t1)
	defer delete(co1)
	co2 := compute_co_accessible(t2)
	defer delete(co2)

	ts := [2]^Origin_NFT{t1, t2}
	ms := collect_joint_minterms(ts[:])
	defer kitsune.minterms_destroy(ms)

	ct := canon_table_init()
	defer canon_table_destroy(&ct)

	edges1 := build_per_mt_edges(t1, co1, ms, &ct)
	edges2 := build_per_mt_edges(t2, co2, ms, &ct)
	defer {
		for s in edges1 { delete(s) }
		delete(edges1)
		for s in edges2 { delete(s) }
		delete(edges2)
	}

	// Precompute normalized EOF out id per accepting state
	eof1 := make([]u32, int(t1.num_states))
	defer delete(eof1)
	for q in 0..<int(t1.num_states) {
		if q < len(t1.accept_mask) && t1.accept_mask[q] {
			eof1[q] = canonicalize_eof_op(&ct, t1, u32(q))
		}
	}
	eof2 := make([]u32, int(t2.num_states))
	defer delete(eof2)
	for q in 0..<int(t2.num_states) {
		if q < len(t2.accept_mask) && t2.accept_mask[q] {
			eof2[q] = canonicalize_eof_op(&ct, t2, u32(q))
		}
	}

	Subset_Node :: struct {
		s1:         []u32,
		s2:         []u32,
		parent_idx: int,
		via_mt:     u32,
		via_out:    u32,
	}

	sort_uniq_u32 :: proc(arr: ^[dynamic]u32) {
		if len(arr^) <= 1 { return }
		slice.sort(arr^[:])
		w := 1
		for i in 1..<len(arr^) {
			if arr^[i] != arr^[w - 1] {
				arr^[w] = arr^[i]
				w += 1
			}
		}
		resize(arr, w)
	}

	subset_pair_hash :: proc(s1, s2: []u32) -> u64 {
		h := u64(0x517c_c1b7_2722_0a95) ~ u64(len(s1)) * 0x9e37_79b9_7f4a_7c15
		for x in s1 { h = (h ~ u64(x)) * 0x94d0_49bb_1331_11eb }
		h ~= u64(len(s2)) * 0xbf58_476d_1ce4_e5b9
		for x in s2 { h = (h ~ u64(x)) * 0x9e37_79b9_7f4a_7c15 }
		return h ~ (h >> 31)
	}

	u32_slice_eq :: proc(a, b: []u32) -> bool {
		if len(a) != len(b) { return false }
		for i in 0..<len(a) { if a[i] != b[i] { return false } }
		return true
	}

	bfs := make([dynamic]Subset_Node, 0, 128)
	visited := make(map[u64][dynamic]int, 128)
	defer {
		for &b in bfs { delete(b.s1); delete(b.s2) }
		delete(bfs)
		for _, &arr in visited { delete(arr) }
		delete(visited)
	}

	// Build initial subset pair
	st1 := make([dynamic]u32, 0, len(t1.start_states))
	for s in t1.start_states {
		if int(s) < len(co1) && co1[s] { append(&st1, s) }
	}
	sort_uniq_u32(&st1)

	st2 := make([dynamic]u32, 0, len(t2.start_states))
	for s in t2.start_states {
		if int(s) < len(co2) && co2[s] { append(&st2, s) }
	}
	sort_uniq_u32(&st2)

	append(&bfs, Subset_Node{s1 = st1[:], s2 = st2[:], parent_idx = -1})
	h0 := subset_pair_hash(st1[:], st2[:])
	visited[h0] = make([dynamic]int, 0, 2)
	append(&visited[h0], 0)

	f1_set := make([dynamic]u32, 0, 8)
	f2_set := make([dynamic]u32, 0, 8)
	defer { delete(f1_set); delete(f2_set) }

	active_outs := make([dynamic]u32, 0, 16)
	next1 := make([dynamic]u32, 0, 16)
	next2 := make([dynamic]u32, 0, 16)
	in_s1 := make([dynamic]bool, max(1, int(t1.num_states)))
	in_s2 := make([dynamic]bool, max(1, int(t2.num_states)))
	defer {
		delete(active_outs); delete(next1); delete(next2)
		delete(in_s1); delete(in_s2)
	}

	reconstruct_cx :: proc(
		t1, t2: ^Origin_NFT,
		bfs:    []Subset_Node,
		node_i: int,
		req1:   bool,
		req_eof: u32,
		ms:     []kitsune.Minterm,
		ct:     ^Canon_Table,
	) -> Origin_Counterexample {
		mt_rev := make([dynamic]u32)
		out_rev := make([dynamic]u32)
		defer { delete(mt_rev); delete(out_rev) }
		cur := node_i
		for bfs[cur].parent_idx >= 0 {
			append(&mt_rev, bfs[cur].via_mt)
			append(&out_rev, bfs[cur].via_out)
			cur = bfs[cur].parent_idx
		}
		n := len(mt_rev)
		inp := make([]rune, n)
		mts := make([]u32, n)
		outs := make([]u32, n)
		defer { delete(mts); delete(outs) }
		for i in 0..<n {
			ri := n - 1 - i
			mt_idx := mt_rev[ri]
			mts[i] = mt_idx
			outs[i] = out_rev[ri]
			w, _ := kitsune.pred_witness(ms[mt_idx].pred)
			inp[i] = w
		}

		a1, _ := find_accepting_trace(t1, inp, ct, ms, mts, outs if req1 else nil, req_eof if req1 else max(u32))
		a2, _ := find_accepting_trace(t2, inp, ct, ms, mts, outs if !req1 else nil, req_eof if !req1 else max(u32))
		div := compute_diverge_pos(n, a1, a2)
		return Origin_Counterexample{
			input_witness = inp,
			t1_atoms      = a1,
			t2_atoms      = a2,
			diverge_pos   = div,
		}
	}

	head := 0
	for head < len(bfs) {
		if len(bfs) > max_pairs {
			return .Budget_Exceeded, {}
		}

		node := &bfs[head]
		// Check EOF acceptance sets F1(S1) vs F2(S2)
		clear(&f1_set)
		for q in node.s1 {
			if int(q) < len(t1.accept_mask) && t1.accept_mask[q] { append(&f1_set, eof1[q]) }
		}
		sort_uniq_u32(&f1_set)

		clear(&f2_set)
		for q in node.s2 {
			if int(q) < len(t2.accept_mask) && t2.accept_mask[q] { append(&f2_set, eof2[q]) }
		}
		sort_uniq_u32(&f2_set)

		if !u32_slice_eq(f1_set[:], f2_set[:]) {
			// Find witness EOF output in symmetric difference
			req1 := true
			req_eof := u32(0)
			found_diff := false
			for x in f1_set {
				if !slice.contains(f2_set[:], x) {
					req1 = true; req_eof = x; found_diff = true; break
				}
			}
			if !found_diff {
				for x in f2_set {
					if !slice.contains(f1_set[:], x) {
						req1 = false; req_eof = x; break
					}
				}
			}
			return .Not_Equivalent, reconstruct_cx(t1, t2, bfs[:], head, req1, req_eof, ms, &ct)
		}

		slice.zero(in_s1[:])
		for q in node.s1 { in_s1[q] = true }
		slice.zero(in_s2[:])
		for q in node.s2 { in_s2[q] = true }

		for mi in 0..<len(ms) {
			clear(&active_outs)
			for e in edges1[mi] {
				if in_s1[e.from_state] { append(&active_outs, e.sym_out) }
			}
			for e in edges2[mi] {
				if in_s2[e.from_state] { append(&active_outs, e.sym_out) }
			}
			if len(active_outs) == 0 { continue }
			sort_uniq_u32(&active_outs)

			for oid in active_outs {
				clear(&next1)
				for e in edges1[mi] {
					if in_s1[e.from_state] && e.sym_out == oid { append(&next1, e.to_state) }
				}
				sort_uniq_u32(&next1)

				clear(&next2)
				for e in edges2[mi] {
					if in_s2[e.from_state] && e.sym_out == oid { append(&next2, e.to_state) }
				}
				sort_uniq_u32(&next2)

				hh := subset_pair_hash(next1[:], next2[:])
				already := false
				if buck, ok := visited[hh]; ok {
					for bi in buck {
						bn := &bfs[bi]
						if u32_slice_eq(bn.s1, next1[:]) && u32_slice_eq(bn.s2, next2[:]) {
							already = true
							break
						}
					}
				}
				if !already {
					ns1 := make([]u32, len(next1))
					copy(ns1, next1[:])
					ns2 := make([]u32, len(next2))
					copy(ns2, next2[:])
					nid := len(bfs)
					append(&bfs, Subset_Node{
						s1 = ns1, s2 = ns2, parent_idx = head, via_mt = u32(mi), via_out = oid,
					})
					buck, has_b := &visited[hh]
					if !has_b {
						visited[hh] = make([dynamic]int, 0, 2)
						buck = &visited[hh]
					}
					append(buck, nid)
				}
			}
		}

		head += 1
	}

	return .Equivalent, {}
}

// Polynomial-Time Origin-Functionality Prover via Exact Self-Product (Q x Q) Over Common Minterms.
verify_origin_functional :: proc(
	t:         ^Origin_NFT,
	max_pairs: int = 250_000,
) -> (Origin_Func_Status, Origin_Counterexample) {
	n := int(t.num_states)
	if n == 0 { return .Functional, {} }

	co := compute_co_accessible(t)
	defer delete(co)

	ts := [1]^Origin_NFT{t}
	ms := collect_joint_minterms(ts[:])
	defer kitsune.minterms_destroy(ms)

	ct := canon_table_init()
	defer canon_table_destroy(&ct)

	edges_mt := build_per_mt_edges(t, co, ms, &ct)
	defer {
		for s in edges_mt { delete(s) }
		delete(edges_mt)
	}

	eof_sym := make([]u32, n)
	defer delete(eof_sym)
	for q in 0..<n {
		if q < len(t.accept_mask) && t.accept_mask[q] {
			eof_sym[q] = canonicalize_eof_op(&ct, t, u32(q))
		}
	}

	// Map (state, mt) -> slice of edges
	// Flatten as adj[mt * n + q] for fast self-product transitions
	adj := make([dynamic][dynamic]Norm_Edge, len(ms) * n)
	rev_adj := make([dynamic][dynamic]Norm_Edge, len(ms) * n)
	defer {
		for &a in adj { delete(a) }
		delete(adj)
		for &r in rev_adj { delete(r) }
		delete(rev_adj)
	}
	for mi in 0..<len(ms) {
		for e in edges_mt[mi] {
			append(&adj[mi * n + int(e.from_state)], e)
			append(&rev_adj[mi * n + int(e.to_state)], Norm_Edge{
				from_state = e.to_state, to_state = e.from_state, sym_out = e.sym_out,
			})
		}
	}

	Pair_Key :: struct { q1, q2: u32 }
	pair_hash :: #force_inline proc "contextless" (q1, q2: u32) -> u64 {
		return (u64(q1) << 32) | u64(q2)
	}

	// Step 1: Backward BFS on Q x Q from F x F to compute exact L(q1) ∩ L(q2) != ∅ (handles overlapping lookahead!)
	Suffix_Step :: struct {
		next_pair: u64,
		via_mt:    u32,
	}
	coacc_pair := make(map[u64]Suffix_Step, n * 4)
	defer delete(coacc_pair)
	co_q := make([dynamic]Pair_Key, 0, n * 2)
	defer delete(co_q)

	acc_list := make([dynamic]u32, 0, n)
	defer delete(acc_list)
	for q in 0..<n {
		if co[q] && q < len(t.accept_mask) && t.accept_mask[q] {
			append(&acc_list, u32(q))
		}
	}
	for a1 in acc_list {
		for a2 in acc_list {
			pk := pair_hash(a1, a2)
			if !(pk in coacc_pair) {
				coacc_pair[pk] = Suffix_Step{next_pair = max(u64), via_mt = max(u32)}
				append(&co_q, Pair_Key{a1, a2})
				if len(co_q) > max_pairs { return .Budget_Exceeded, {} }
			}
		}
	}
	ch := 0
	for ch < len(co_q) {
		pr := co_q[ch]
		ch += 1
		cur_pk := pair_hash(pr.q1, pr.q2)
		for mi in 0..<len(ms) {
			r1s := rev_adj[mi * n + int(pr.q1)]
			r2s := rev_adj[mi * n + int(pr.q2)]
			if len(r1s) == 0 || len(r2s) == 0 { continue }
			for e1 in r1s {
				for e2 in r2s {
					prev_pk := pair_hash(e1.to_state, e2.to_state)
					if !(prev_pk in coacc_pair) {
						coacc_pair[prev_pk] = Suffix_Step{next_pair = cur_pk, via_mt = u32(mi)}
						append(&co_q, Pair_Key{e1.to_state, e2.to_state})
						if len(co_q) > max_pairs { return .Budget_Exceeded, {} }
					}
				}
			}
		}
	}

	// Step 2: Forward BFS on Q x Q from (start x start) over coacc_pair nodes
	Fwd_Node :: struct {
		q1, q2:     u32,
		parent_idx: int,
		via_mt:     u32,
		out1, out2: u32,
	}
	fwd := make([dynamic]Fwd_Node, 0, n * 4)
	fwd_seen := make(map[u64]bool, n * 4)
	defer { delete(fwd); delete(fwd_seen) }

	for s1 in t.start_states {
		if !co[s1] { continue }
		for s2 in t.start_states {
			if !co[s2] { continue }
			pk := pair_hash(s1, s2)
			if !(pk in coacc_pair) || (pk in fwd_seen) { continue }
			fwd_seen[pk] = true
			append(&fwd, Fwd_Node{q1 = s1, q2 = s2, parent_idx = -1})
		}
	}

	build_func_witness :: proc(
		t:           ^Origin_NFT,
		fwd:         []Fwd_Node,
		node_i:      int,
		div_mt:      i32,
		div_out1:    u32,
		div_out2:    u32,
		suffix_pk:   u64,
		coacc_pair:  ^map[u64]Suffix_Step,
		ms:          []kitsune.Minterm,
		ct:          ^Canon_Table,
	) -> Origin_Counterexample {
		pfx_mts := make([dynamic]u32)
		pfx_o1  := make([dynamic]u32)
		pfx_o2  := make([dynamic]u32)
		defer { delete(pfx_mts); delete(pfx_o1); delete(pfx_o2) }
		cur := node_i
		for fwd[cur].parent_idx >= 0 {
			append(&pfx_mts, fwd[cur].via_mt)
			append(&pfx_o1, fwd[cur].out1)
			append(&pfx_o2, fwd[cur].out2)
			cur = fwd[cur].parent_idx
		}

		sfx_mts := make([dynamic]u32)
		defer delete(sfx_mts)
		sp := suffix_pk
		for sp != max(u64) {
			st, ok := coacc_pair^[sp]
			if !ok || st.via_mt == max(u32) { break }
			append(&sfx_mts, st.via_mt)
			sp = st.next_pair
		}

		extra := 1 if div_mt >= 0 else 0
		total := len(pfx_mts) + extra + len(sfx_mts)
		inp := make([]rune, total)
		w := 0
		for i := len(pfx_mts) - 1; i >= 0; i -= 1 {
			r, _ := kitsune.pred_witness(ms[pfx_mts[i]].pred)
			inp[w] = r; w += 1
		}
		div_pos := u32(w) if div_mt >= 0 else ORIGIN_EOF
		if div_mt >= 0 {
			r, _ := kitsune.pred_witness(ms[div_mt].pred)
			inp[w] = r; w += 1
		}
		for smt in sfx_mts {
			r, _ := kitsune.pred_witness(ms[smt].pred)
			inp[w] = r; w += 1
		}

		all := origin_transduce_all(t, inp)
		a1: []Origin_Atom = nil
		a2: []Origin_Atom = nil
		if len(all) >= 2 {
			a1 = all[0]
			a2 = all[1]
			for k in 2..<len(all) { delete(all[k]) }
		} else if len(all) == 1 {
			a1 = all[0]
		}
		delete(all)
		_ = div_out1; _ = div_out2; _ = ct
		return Origin_Counterexample{
			input_witness = inp,
			t1_atoms      = a1,
			t2_atoms      = a2,
			diverge_pos   = compute_diverge_pos(len(inp), a1, a2) if len(a1) > 0 && len(a2) > 0 else div_pos,
		}
	}

	fh := 0
	for fh < len(fwd) {
		if len(fwd) > max_pairs { return .Budget_Exceeded, {} }
		fn := fwd[fh]
		// Check EOF divergence at accepting pair (fn.q1, fn.q2)
		if int(fn.q1) < len(t.accept_mask) && int(fn.q2) < len(t.accept_mask) {
			if t.accept_mask[fn.q1] && t.accept_mask[fn.q2] && eof_sym[fn.q1] != eof_sym[fn.q2] {
				return .Non_Functional, build_func_witness(t, fwd[:], fh, -1, eof_sym[fn.q1], eof_sym[fn.q2], max(u64), &coacc_pair, ms, &ct)
			}
		}

		for mi in 0..<len(ms) {
			a1s := adj[mi * n + int(fn.q1)]
			a2s := adj[mi * n + int(fn.q2)]
			if len(a1s) == 0 || len(a2s) == 0 { continue }
			for e1 in a1s {
				for e2 in a2s {
					npk := pair_hash(e1.to_state, e2.to_state)
					if !(npk in coacc_pair) { continue }
					if e1.sym_out != e2.sym_out {
						return .Non_Functional, build_func_witness(t, fwd[:], fh, i32(mi), e1.sym_out, e2.sym_out, npk, &coacc_pair, ms, &ct)
					}
					if !(npk in fwd_seen) {
						fwd_seen[npk] = true
						append(&fwd, Fwd_Node{
							q1 = e1.to_state, q2 = e2.to_state, parent_idx = fh,
							via_mt = u32(mi), out1 = e1.sym_out, out2 = e2.sym_out,
						})
					}
				}
			}
		}
		fh += 1
	}

	return .Functional, {}
}
