package kitsune_fst

import "core:slice"

Expr_Id :: distinct u32
Pred_Id :: distinct u32

EXPR_EMPTY :: Expr_Id(0)
EXPR_EPS   :: Expr_Id(1)

Expr_Kind :: enum u8 {
	Empty,
	Eps,
	Atom,
	Concat,
	Union,
	Star,
	Compose,
}

Expr_Node :: struct {
	kind:   Expr_Kind,
	pred:   Pred_Id,
	out_fn: Output_Fn,
	left:   Expr_Id,
	right:  Expr_Id,
	items:  []Expr_Id,
	hash:   u64,
}

Universe :: struct {
	preds:       [dynamic]Pred,
	pred_index:  map[u64][dynamic]Pred_Id,
	exprs:       [dynamic]Expr_Node,
	expr_index:  map[u64][dynamic]Expr_Id,
	const_bufs:  [dynamic][]rune,
}

universe_init :: proc() -> Universe {
	u: Universe
	u.preds = make([dynamic]Pred)
	u.pred_index = make(map[u64][dynamic]Pred_Id)
	u.exprs = make([dynamic]Expr_Node)
	u.expr_index = make(map[u64][dynamic]Expr_Id)
	u.const_bufs = make([dynamic][]rune)

	// Index 0 = EXPR_EMPTY, Index 1 = EXPR_EPS (pure epsilon)
	append(&u.exprs, Expr_Node{kind = .Empty, hash = 0x1111_2222_3333_4444})
	append(&u.exprs, Expr_Node{kind = .Eps, out_fn = Output_Fn{kind = .Drop}, hash = 0x5555_6666_7777_8888})
	return u
}

universe_destroy :: proc(u: ^Universe) {
	for &p in u.preds {
		pred_destroy(&p)
	}
	delete(u.preds)
	for _, &arr in u.pred_index { delete(arr) }
	delete(u.pred_index)

	for e in u.exprs {
		delete(e.items)
	}
	delete(u.exprs)
	for _, &arr in u.expr_index { delete(arr) }
	delete(u.expr_index)

	for buf in u.const_bufs {
		delete(buf)
	}
	delete(u.const_bufs)
	u^ = {}
}

intern_pred :: proc(u: ^Universe, p_owned: Pred) -> Pred_Id {
	h := pred_hash(p_owned)
	if bucket, ok := u.pred_index[h]; ok {
		for id in bucket {
			if pred_equals(u.preds[int(id)], p_owned) {
				tmp := p_owned
				pred_destroy(&tmp)
				return id
			}
		}
	}
	id := Pred_Id(len(u.preds))
	append(&u.preds, p_owned)
	arr, ok := &u.pred_index[h]
	if !ok {
		u.pred_index[h] = make([dynamic]Pred_Id, 0, 2)
		arr = &u.pred_index[h]
	}
	append(arr, id)
	return id
}

intern_const_out :: proc(u: ^Universe, rs: []rune) -> Output_Fn {
	if len(rs) == 0 {
		return Output_Fn{kind = .Drop}
	}
	buf := make([]rune, len(rs))
	copy(buf, rs)
	append(&u.const_bufs, buf)
	return Output_Fn{kind = .Constant, constant = buf}
}

expr_node_hash :: proc(n: Expr_Node) -> u64 {
	h := u64(n.kind) * 0x9e37_79b9_7f4a_7c15 + u64(0x517c_c1b7_2722_0a95)
	switch n.kind {
	case .Empty:
		return 0x1111_2222_3333_4444
	case .Eps:
		h ~= output_fn_hash(n.out_fn)
	case .Atom:
		h = (h ~ u64(n.pred)) * 0xbf58_476d_1ce4_e5b9 ~ output_fn_hash(n.out_fn)
	case .Concat, .Compose:
		h = (h ~ u64(n.left)) * 0x94d0_49bb_1331_11eb ~ u64(n.right)
	case .Star:
		h = (h ~ u64(n.left)) * 0xbf58_476d_1ce4_e5b9
	case .Union:
		for id in n.items {
			h = (h ~ u64(id)) * 0x9e37_79b9_7f4a_7c15
		}
		h ~= u64(len(n.items))
	}
	return h ~ (h >> 31)
}

expr_node_equals :: proc(a, b: Expr_Node) -> bool {
	if a.kind != b.kind || a.pred != b.pred || a.left != b.left || a.right != b.right {
		return false
	}
	if !output_fn_equals(a.out_fn, b.out_fn) {
		return false
	}
	if len(a.items) != len(b.items) {
		return false
	}
	for i in 0..<len(a.items) {
		if a.items[i] != b.items[i] { return false }
	}
	return true
}

intern_expr :: proc(u: ^Universe, n_in: Expr_Node) -> Expr_Id {
	n := n_in
	n.hash = expr_node_hash(n)
	if bucket, ok := u.expr_index[n.hash]; ok {
		for id in bucket {
			if expr_node_equals(u.exprs[int(id)], n) {
				delete(n.items)
				return id
			}
		}
	}
	id := Expr_Id(len(u.exprs))
	append(&u.exprs, n)
	arr, ok := &u.expr_index[n.hash]
	if !ok {
		u.expr_index[n.hash] = make([dynamic]Expr_Id, 0, 2)
		arr = &u.expr_index[n.hash]
	}
	append(arr, id)
	return id
}

expr_eps :: proc(u: ^Universe, out := Output_Fn{kind = .Drop}) -> Expr_Id {
	if out.kind == .Drop {
		return EXPR_EPS
	}
	return intern_expr(u, Expr_Node{kind = .Eps, out_fn = out})
}

expr_atom :: proc(u: ^Universe, p: Pred, out: Output_Fn) -> Expr_Id {
	if !pred_is_sat(p) {
		tmp := p
		pred_destroy(&tmp)
		return EXPR_EMPTY
	}
	pid := intern_pred(u, p)
	return intern_expr(u, Expr_Node{kind = .Atom, pred = pid, out_fn = out})
}

expr_concat :: proc(u: ^Universe, a, b: Expr_Id) -> Expr_Id {
	if a == EXPR_EMPTY || b == EXPR_EMPTY { return EXPR_EMPTY }
	if a == EXPR_EPS { return b }
	if b == EXPR_EPS { return a }
	na := u.exprs[int(a)]
	// Right-associate Concat so (A ; B) ; C == A ; (B ; C) guarantees finite derivative closure.
	if na.kind == .Concat {
		rhs := expr_concat(u, na.right, b)
		return intern_expr(u, Expr_Node{kind = .Concat, left = na.left, right = rhs})
	}
	return intern_expr(u, Expr_Node{kind = .Concat, left = a, right = b})
}

// ACI Canonical Union: flattens nested unions, drops Empty, sorts and deduplicates IDs.
expr_union :: proc(u: ^Universe, exprs_in: ..Expr_Id) -> Expr_Id {
	flat := make([dynamic]Expr_Id, 0, len(exprs_in) * 2)
	defer delete(flat)
	collect_union :: proc(u: ^Universe, id: Expr_Id, out: ^[dynamic]Expr_Id) {
		if id == EXPR_EMPTY { return }
		n := u.exprs[int(id)]
		if n.kind == .Union {
			for sub in n.items {
				collect_union(u, sub, out)
			}
			return
		}
		append(out, id)
	}
	for id in exprs_in {
		collect_union(u, id, &flat)
	}
	if len(flat) == 0 { return EXPR_EMPTY }
	if len(flat) == 1 { return flat[0] }
	slice.sort(flat[:])
	uniq := make([dynamic]Expr_Id, 0, len(flat))
	append(&uniq, flat[0])
	for i in 1..<len(flat) {
		if flat[i] != flat[i - 1] {
			append(&uniq, flat[i])
		}
	}
	if len(uniq) == 1 {
		res := uniq[0]
		delete(uniq)
		return res
	}
	return intern_expr(u, Expr_Node{kind = .Union, items = uniq[:]})
}

expr_star :: proc(u: ^Universe, a: Expr_Id) -> Expr_Id {
	if a == EXPR_EMPTY || a == EXPR_EPS { return EXPR_EPS }
	na := u.exprs[int(a)]
	if na.kind == .Star { return a }
	return intern_expr(u, Expr_Node{kind = .Star, left = a})
}

expr_compose :: proc(u: ^Universe, first, second: Expr_Id) -> Expr_Id {
	if first == EXPR_EMPTY || second == EXPR_EMPTY { return EXPR_EMPTY }
	return intern_expr(u, Expr_Node{kind = .Compose, left = first, right = second})
}

// Returns true iff `e` accepts the empty string (emitting optional epsilon constant output).
expr_nullable :: proc(u: ^Universe, e: Expr_Id, out: ^[dynamic]rune = nil) -> bool {
	n := u.exprs[int(e)]
	switch n.kind {
	case .Empty, .Atom:
		return false
	case .Eps:
		if out != nil { output_fn_apply(n.out_fn, 0, out) }
		return true
	case .Star:
		return true
	case .Concat:
		tmp := make([dynamic]rune)
		defer delete(tmp)
		if !expr_nullable(u, n.left, &tmp if out != nil else nil) { return false }
		if !expr_nullable(u, n.right, &tmp if out != nil else nil) { return false }
		if out != nil { append(out, ..tmp[:]) }
		return true
	case .Union:
		for sub in n.items {
			if expr_nullable(u, sub, out) { return true }
		}
		return false
	case .Compose:
		// First must accept empty -> feed empty output through second.
		mid := make([dynamic]rune)
		defer delete(mid)
		if !expr_nullable(u, n.left, &mid) { return false }
		cur := n.right
		dummy := make([dynamic]rune)
		defer delete(dummy)
		for m in mid {
			nxt, ok := deriv_step(u, cur, m, out if out != nil else &dummy)
			if !ok { return false }
			cur = nxt
		}
		return expr_nullable(u, cur, out)
	}
	return false
}

// Exact on-demand Brzozowski symbolic derivative ∂_ch(e).
// Lazily evaluates Composed pipelines without materializing product graphs.
deriv_step :: proc(u: ^Universe, e: Expr_Id, ch: rune, out: ^[dynamic]rune) -> (Expr_Id, bool) {
	if e == EXPR_EMPTY || e == EXPR_EPS {
		return EXPR_EMPTY, false
	}
	n := u.exprs[int(e)]
	switch n.kind {
	case .Empty, .Eps:
		return EXPR_EMPTY, false
	case .Atom:
		if pred_matches(u.preds[int(n.pred)], ch) {
			output_fn_apply(n.out_fn, ch, out)
			return EXPR_EPS, true
		}
		return EXPR_EMPTY, false
	case .Concat:
		l_out := make([dynamic]rune)
		defer delete(l_out)
		dl, ok_l := deriv_step(u, n.left, ch, &l_out)

		eps_l_out := make([dynamic]rune)
		defer delete(eps_l_out)
		left_null := expr_nullable(u, n.left, &eps_l_out)

		r_out := make([dynamic]rune)
		defer delete(r_out)
		dr := EXPR_EMPTY
		ok_r := false
		if left_null {
			dr, ok_r = deriv_step(u, n.right, ch, &r_out)
		}

		if ok_l && !ok_r {
			append(out, ..l_out[:])
			return expr_concat(u, dl, n.right), true
		}
		if !ok_l && ok_r {
			append(out, ..eps_l_out[:])
			append(out, ..r_out[:])
			return dr, true
		}
		if ok_l && ok_r {
			// Deterministic left-biased prioritization for transducer output, keeping union language exact
			append(out, ..l_out[:])
			lhs := expr_concat(u, dl, n.right)
			return expr_union(u, lhs, dr), true
		}
		return EXPR_EMPTY, false
	case .Union:
		live := make([dynamic]Expr_Id, 0, len(n.items))
		defer delete(live)
		first_out := make([dynamic]rune)
		defer delete(first_out)
		got_out := false
		for sub in n.items {
			sub_out := make([dynamic]rune)
			dsub, ok := deriv_step(u, sub, ch, &sub_out)
			if ok {
				if !got_out {
					append(&first_out, ..sub_out[:])
					got_out = true
				}
				append(&live, dsub)
			}
			delete(sub_out)
		}
		if len(live) == 0 {
			return EXPR_EMPTY, false
		}
		append(out, ..first_out[:])
		if len(live) == 1 { return live[0], true }
		return expr_union(u, ..live[:]), true
	case .Star:
		d_in, ok := deriv_step(u, n.left, ch, out)
		if !ok {
			return EXPR_EMPTY, false
		}
		return expr_concat(u, d_in, e), true
	case .Compose:
		mid := make([dynamic]rune)
		defer delete(mid)
		dl, ok1 := deriv_step(u, n.left, ch, &mid)
		if !ok1 {
			return EXPR_EMPTY, false
		}
		cur := n.right
		for m in mid {
			dr, ok2 := deriv_step(u, cur, m, out)
			if !ok2 {
				return EXPR_EMPTY, false
			}
			cur = dr
		}
		return expr_compose(u, dl, cur), true
	}
	return EXPR_EMPTY, false
}

// Lazy graphless transduction using on-demand Brzozowski derivatives + State-ID/Minterm Memoization.
LAZY_UNCOMPUTED :: u32(0xFFFF_FFFF)
LAZY_DEAD       :: u32(0xFFFF_FFFE)

Lazy_Trans :: struct {
	next_state:  u32,
	out_kind:    Output_Kind,
	delta:       i32,
	const_start: u32,
	const_len:   u32,
}

Lazy_sFT :: struct {
	root_expr:         Expr_Id,
	minterms:          []Minterm,
	num_minterms:      int,
	ascii_mt:          [128]u16,
	states:            [dynamic]Expr_Id,
	state_final:       [dynamic]bool,
	state_final_start: [dynamic]u32,
	state_final_len:   [dynamic]u32,
	expr_to_state:     map[Expr_Id]u32,
	delta:             [dynamic]Lazy_Trans,
	const_pool:        [dynamic]rune,
}

lazy_sft_add_state :: proc(u: ^Universe, g: ^Lazy_sFT, e: Expr_Id) -> u32 {
	if id, ok := g.expr_to_state[e]; ok {
		return id
	}
	id := u32(len(g.states))
	g.expr_to_state[e] = id
	append(&g.states, e)

	fout := make([dynamic]rune)
	defer delete(fout)
	fin := expr_nullable(u, e, &fout)
	fstart := u32(len(g.const_pool))
	if fin && len(fout) > 0 {
		append(&g.const_pool, ..fout[:])
	}
	append(&g.state_final, fin)
	append(&g.state_final_start, fstart)
	append(&g.state_final_len, u32(len(fout)) if fin else 0)

	old_n := len(g.delta)
	resize(&g.delta, old_n + g.num_minterms)
	for i in old_n..<old_n + g.num_minterms {
		g.delta[i].next_state = LAZY_UNCOMPUTED
	}
	return id
}

lazy_sft_init :: proc(u: ^Universe, root: Expr_Id) -> Lazy_sFT {
	g: Lazy_sFT
	g.root_expr = root

	preds := make([dynamic]Pred)
	defer {
		for &p in preds { pred_destroy(&p) }
		delete(preds)
	}
	collect_input_preds(u, root, &preds)
	g.minterms = pred_minterms(preds[:])
	g.num_minterms = len(g.minterms)

	for ch in 0..<128 {
		r := rune(ch)
		g.ascii_mt[ch] = 0xFFFF
		for m, mi in g.minterms {
			if pred_matches(m.pred, r) {
				g.ascii_mt[ch] = u16(mi)
				break
			}
		}
	}

	g.states = make([dynamic]Expr_Id, 0, 16)
	g.state_final = make([dynamic]bool, 0, 16)
	g.state_final_start = make([dynamic]u32, 0, 16)
	g.state_final_len = make([dynamic]u32, 0, 16)
	g.expr_to_state = make(map[Expr_Id]u32, 16)
	g.delta = make([dynamic]Lazy_Trans, 0, 16 * max(1, g.num_minterms))
	g.const_pool = make([dynamic]rune, 0, 64)

	lazy_sft_add_state(u, &g, root)
	return g
}

lazy_sft_destroy :: proc(g: ^Lazy_sFT) {
	minterms_destroy(g.minterms)
	delete(g.states)
	delete(g.state_final)
	delete(g.state_final_start)
	delete(g.state_final_len)
	delete(g.expr_to_state)
	delete(g.delta)
	delete(g.const_pool)
	g^ = {}
}

lazy_find_minterm :: #force_inline proc "contextless" (g: ^Lazy_sFT, r: rune) -> int {
	if u32(r) < 128 {
		idx := g.ascii_mt[u32(r)]
		return int(idx) if idx != 0xFFFF else -1
	}
	for m, mi in g.minterms {
		if pred_matches(m.pred, r) { return mi }
	}
	return -1
}

lazy_fill_transition :: proc(u: ^Universe, g: ^Lazy_sFT, st: u32, mt: int) -> ^Lazy_Trans {
	idx := int(st) * g.num_minterms + mt
	ce := g.states[int(st)]
	m := g.minterms[mt]
	w, ok_w := pred_witness(m.pred)
	if !ok_w {
		g.delta[idx] = Lazy_Trans{next_state = LAZY_DEAD}
		return &g.delta[idx]
	}

	ob := make([dynamic]rune)
	defer delete(ob)
	nxt, ok_d := deriv_step(u, ce, w, &ob)
	if !ok_d {
		g.delta[idx] = Lazy_Trans{next_state = LAZY_DEAD}
		return &g.delta[idx]
	}

	tid := lazy_sft_add_state(u, g, nxt)
	tr := Lazy_Trans{next_state = tid}
	if len(ob) == 0 {
		tr.out_kind = .Drop
	} else {
		// Distinguish Echo/Offset vs Constant on multi-element minterms via a second witness
		has_w2 := false
		w2: rune
		if len(m.pred.ranges) > 0 && m.pred.ranges[0].lo < m.pred.ranges[0].hi {
			w2 = rune(i32(w) + 1)
			has_w2 = true
		} else if len(m.pred.ranges) > 1 {
			w2 = m.pred.ranges[1].lo
			has_w2 = true
		}

		is_linear := false
		if len(ob) == 1 && has_w2 {
			ob2 := make([dynamic]rune)
			defer delete(ob2)
			_, ok2 := deriv_step(u, ce, w2, &ob2)
			if ok2 && len(ob2) == 1 && i32(ob2[0]) - i32(w2) == i32(ob[0]) - i32(w) {
				delta := i32(ob[0]) - i32(w)
				if delta == 0 {
					tr.out_kind = .Echo
				} else {
					tr.out_kind = .Offset
					tr.delta = delta
				}
				is_linear = true
			}
		}
		if !is_linear {
			tr.out_kind = .Constant
			tr.const_start = u32(len(g.const_pool))
			tr.const_len = u32(len(ob))
			append(&g.const_pool, ..ob[:])
		}
	}

	g.delta[idx] = tr
	return &g.delta[idx]
}

lazy_sft_transduce :: proc(u: ^Universe, g: ^Lazy_sFT, input: []rune) -> ([]rune, bool) {
	if g.num_minterms == 0 {
		if len(input) > 0 { return nil, false }
	}
	out := make([dynamic]rune, 0, len(input))
	st := u32(0)
	M := g.num_minterms
	for r in input {
		mt := lazy_find_minterm(g, r)
		if mt < 0 {
			delete(out)
			return nil, false
		}
		tr := &g.delta[int(st) * M + mt]
		if tr.next_state == LAZY_UNCOMPUTED {
			tr = lazy_fill_transition(u, g, st, mt)
		}
		if tr.next_state == LAZY_DEAD {
			delete(out)
			return nil, false
		}
		switch tr.out_kind {
		case .Drop:
		case .Echo:
			append(&out, r)
		case .Offset:
			append(&out, rune(i32(r) + tr.delta))
		case .Constant:
			cs := int(tr.const_start)
			append(&out, ..g.const_pool[cs : cs + int(tr.const_len)])
		}
		st = tr.next_state
	}
	if !g.state_final[int(st)] {
		delete(out)
		return nil, false
	}
	fl := int(g.state_final_len[int(st)])
	if fl > 0 {
		fs := int(g.state_final_start[int(st)])
		append(&out, ..g.const_pool[fs : fs + fl])
	}
	return out[:], true
}

lazy_transduce :: proc(u: ^Universe, root: Expr_Id, input: []rune) -> ([]rune, bool) {
	if len(input) >= 32 {
		g := lazy_sft_init(u, root)
		defer lazy_sft_destroy(&g)
		return lazy_sft_transduce(u, &g, input)
	}
	out := make([dynamic]rune, 0, len(input))
	cur := root
	for r in input {
		nxt, ok := deriv_step(u, cur, r, &out)
		if !ok {
			delete(out)
			return nil, false
		}
		cur = nxt
	}
	if !expr_nullable(u, cur, &out) {
		delete(out)
		return nil, false
	}
	return out[:], true
}

// Materialized s-FT Graph (for verifying lazy Compose equivalence against eager product construction).
Eager_Arc :: struct {
	pred:   Pred_Id,
	out_fn: Output_Fn,
	const_out: []rune,
	target: u32,
}

Eager_State :: struct {
	final:     bool,
	final_out: []rune,
	arcs:      [dynamic]Eager_Arc,
}

Eager_sFT :: struct {
	states: [dynamic]Eager_State,
	root:   u32,
}

eager_sft_destroy :: proc(g: ^Eager_sFT) {
	for &s in g.states {
		delete(s.final_out)
		for &a in s.arcs {
			delete(a.const_out)
		}
		delete(s.arcs)
	}
	delete(g.states)
	g^ = {}
}

// Collects input-space predicates, pulling downstream predicates backward across Compose offsets.
collect_input_preds :: proc(u: ^Universe, e: Expr_Id, out: ^[dynamic]Pred) {
	n := u.exprs[int(e)]
	switch n.kind {
	case .Empty, .Eps:
	case .Atom:
		append(out, pred_clone(u.preds[int(n.pred)]))
	case .Star:
		collect_input_preds(u, n.left, out)
	case .Concat:
		collect_input_preds(u, n.left, out)
		collect_input_preds(u, n.right, out)
	case .Union:
		for sub in n.items {
			collect_input_preds(u, sub, out)
		}
	case .Compose:
		lpreds := make([dynamic]Pred)
		rpreds := make([dynamic]Pred)
		defer {
			for &p in lpreds { pred_destroy(&p) }
			for &p in rpreds { pred_destroy(&p) }
			delete(lpreds); delete(rpreds)
		}
		collect_compose_atoms :: proc(u: ^Universe, id: Expr_Id, out: ^[dynamic]Pred_Id, outs: ^[dynamic]Output_Fn, seen: ^map[Expr_Id]bool) {
			if seen^[id] { return }
			seen^[id] = true
			nd := u.exprs[int(id)]
			switch nd.kind {
			case .Empty, .Eps:
			case .Atom:
				append(out, nd.pred)
				append(outs, nd.out_fn)
			case .Star:
				collect_compose_atoms(u, nd.left, out, outs, seen)
			case .Concat:
				collect_compose_atoms(u, nd.left, out, outs, seen)
				collect_compose_atoms(u, nd.right, out, outs, seen)
			case .Union:
				for sub in nd.items { collect_compose_atoms(u, sub, out, outs, seen) }
			case .Compose:
				collect_compose_atoms(u, nd.left, out, outs, seen)
			}
		}
		lpids := make([dynamic]Pred_Id)
		louts := make([dynamic]Output_Fn)
		seen := make(map[Expr_Id]bool)
		defer { delete(lpids); delete(louts); delete(seen) }
		collect_compose_atoms(u, n.left, &lpids, &louts, &seen)
		collect_input_preds(u, n.right, &rpreds)

		for i in 0..<len(lpids) {
			lp := u.preds[int(lpids[i])]
			append(out, pred_clone(lp))
			ofn := louts[i]
			if ofn.kind == .Echo {
				for rp in rpreds {
					append(out, pred_and(lp, rp))
				}
			} else if ofn.kind == .Offset {
				for rp in rpreds {
					shifted := make([dynamic]Char_Range, 0, len(rp.ranges))
					for rg in rp.ranges {
						nlo := i32(rg.lo) - ofn.delta
						nhi := i32(rg.hi) - ofn.delta
						if nhi >= i32(RUNE_MIN) && nlo <= i32(RUNE_MAX) {
							append(&shifted, Char_Range{
								lo = rune(max(nlo, i32(RUNE_MIN))),
								hi = rune(min(nhi, i32(RUNE_MAX))),
							})
						}
					}
					sp := Pred{ranges = shifted[:]}
					append(out, pred_and(lp, sp))
					pred_destroy(&sp)
				}
			}
		}
		// Recurse left in case left itself is nested Compose
		collect_input_preds(u, n.left, out)
	}
}

// Eager symbolic DFA/s-FT materialization over reachable minterms (used as verification oracle).
eager_compile :: proc(u: ^Universe, root: Expr_Id) -> Eager_sFT {
	g: Eager_sFT
	g.states = make([dynamic]Eager_State)
	if root == EXPR_EMPTY {
		append(&g.states, Eager_State{})
		return g
	}

	expr_to_state := make(map[Expr_Id]u32)
	defer delete(expr_to_state)
	work := make([dynamic]Expr_Id)
	defer delete(work)

	add_state :: proc(u: ^Universe, g: ^Eager_sFT, expr_to_state: ^map[Expr_Id]u32, work: ^[dynamic]Expr_Id, e: Expr_Id) -> u32 {
		if id, exists := expr_to_state^[e]; exists { return id }
		id := u32(len(g.states))
		expr_to_state^[e] = id
		fout := make([dynamic]rune)
		fin := expr_nullable(u, e, &fout)
		append(&g.states, Eager_State{final = fin, final_out = fout[:]})
		append(work, e)
		return id
	}

	g.root = add_state(u, &g, &expr_to_state, &work, root)

	preds := make([dynamic]Pred)
	defer {
		for &p in preds { pred_destroy(&p) }
		delete(preds)
	}
	collect_input_preds(u, root, &preds)
	ms := pred_minterms(preds[:])
	defer minterms_destroy(ms)

	wi := 0
	for wi < len(work) {
		ce := work[wi]
		wi += 1
		sid := expr_to_state[ce]
		for m in ms {
			w, ok_w := pred_witness(m.pred)
			if !ok_w { continue }
			ob := make([dynamic]rune)
			nxt, ok_d := deriv_step(u, ce, w, &ob)
			if !ok_d {
				delete(ob)
				continue
			}
			tid := add_state(u, &g, &expr_to_state, &work, nxt)
			pid := intern_pred(u, pred_clone(m.pred))
			// Detect whether output on this minterm depends on input offset or is fixed/echo
			// Sample witness+1 if available in same minterm to distinguish Echo/Offset from Constant!
			ofn := Output_Fn{kind = .Constant}
			cout := ob[:]
			if len(ob) == 1 && m.pred.ranges[0].lo < m.pred.ranges[0].hi {
				w2 := rune(i32(w) + 1)
				ob2 := make([dynamic]rune)
				_, _ = deriv_step(u, ce, w2, &ob2)
				if len(ob2) == 1 && i32(ob2[0]) - i32(w2) == i32(ob[0]) - i32(w) {
					delta := i32(ob[0]) - i32(w)
					delete(ob)
					cout = nil
					ofn = Output_Fn{kind = .Echo} if delta == 0 else Output_Fn{kind = .Offset, delta = delta}
				}
				delete(ob2)
			}
			append(&g.states[int(sid)].arcs, Eager_Arc{
				pred      = pid,
				out_fn    = ofn,
				const_out = cout,
				target    = tid,
			})
		}
	}
	return g
}

eager_transduce :: proc(u: ^Universe, g: ^Eager_sFT, input: []rune) -> ([]rune, bool) {
	if len(g.states) == 0 { return nil, false }
	out := make([dynamic]rune, 0, len(input))
	st := g.root
	for r in input {
		matched := false
		for arc in g.states[int(st)].arcs {
			if pred_matches(u.preds[int(arc.pred)], r) {
				if arc.out_fn.kind == .Constant {
					append(&out, ..arc.const_out)
				} else {
					output_fn_apply(arc.out_fn, r, &out)
				}
				st = arc.target
				matched = true
				break
			}
		}
		if !matched {
			delete(out)
			return nil, false
		}
	}
	s := &g.states[int(st)]
	if !s.final {
		delete(out)
		return nil, false
	}
	append(&out, ..s.final_out)
	return out[:], true
}

// Coinductive Bisimulation up-to congruence for symbolic finite automata / expressions.
expr_equiv :: proc(u: ^Universe, a, b: Expr_Id) -> bool {
	if a == b { return true }
	preds := make([dynamic]Pred)
	defer {
		for &p in preds { pred_destroy(&p) }
		delete(preds)
	}
	seen_pid := make(map[Pred_Id]bool)
	defer delete(seen_pid)
	for e in u.exprs {
		if e.kind == .Atom && !seen_pid[e.pred] {
			seen_pid[e.pred] = true
			append(&preds, pred_clone(u.preds[int(e.pred)]))
		}
	}
	ms := pred_minterms(preds[:])
	defer minterms_destroy(ms)

	// Union-Find over Expr_Id pairs encountered
	parent := make(map[Expr_Id]Expr_Id)
	defer delete(parent)
	find_rep :: proc(parent: ^map[Expr_Id]Expr_Id, x: Expr_Id) -> Expr_Id {
		cur := x
		for {
			p, ok := parent^[cur]
			if !ok || p == cur { return cur }
			cur = p
		}
	}
	union_rep :: proc(parent: ^map[Expr_Id]Expr_Id, x, y: Expr_Id) -> bool {
		rx := find_rep(parent, x)
		ry := find_rep(parent, y)
		if rx == ry { return false }
		parent^[rx] = ry
		return true
	}

	Pair :: struct { x, y: Expr_Id }
	stack := make([dynamic]Pair)
	defer delete(stack)
	append(&stack, Pair{a, b})
	dummy := make([dynamic]rune)
	defer delete(dummy)

	for len(stack) > 0 {
		pr := pop(&stack)
		if !union_rep(&parent, pr.x, pr.y) {
			continue
		}
		if expr_nullable(u, pr.x) != expr_nullable(u, pr.y) {
			return false
		}
		for m in ms {
			w, ok_w := pred_witness(m.pred)
			if !ok_w { continue }
			clear(&dummy)
			dx, _ := deriv_step(u, pr.x, w, &dummy)
			clear(&dummy)
			dy, _ := deriv_step(u, pr.y, w, &dummy)
			if find_rep(&parent, dx) != find_rep(&parent, dy) {
				append(&stack, Pair{dx, dy})
			}
		}
	}
	return true
}
