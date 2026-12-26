package kitsune_fst_a002

import "core:bytes"

// ---- Regular Bidirectional Lenses (GetPut / PutGet law-abiding) ----

Lens_Kind :: enum u8 {
	Copy,         // Copies substring matching byte predicate identically
	Del,          // Drops source metadata matching predicate (uses default on fresh Put)
	Ins,          // Inserts constant view string (consumes it on Put)
	Map_Byte,     // Invertible single-byte transform
	Concat,       // Sequential composition of two lenses
	Compose,      // Vertical composition of two lenses
}

Byte_Class :: bit_set[u8(0)..=u8(255); [4]u64]

Lens :: struct {
	kind:        Lens_Kind,
	cls:         Byte_Class,
	default_raw: []u8,
	const_view:  []u8,
	fwd:         proc(b: u8) -> u8,
	bwd:         proc(b: u8) -> u8,
	left:        ^Lens,
	right:       ^Lens,
}

lens_destroy :: proc(l: ^Lens) {
	if l == nil { return }
	delete(l.default_raw)
	delete(l.const_view)
	lens_destroy(l.left)
	lens_destroy(l.right)
	free(l)
}

lens_copy :: proc(cls: Byte_Class) -> ^Lens {
	l := new(Lens)
	l.kind = .Copy
	l.cls = cls
	return l
}

lens_del :: proc(cls: Byte_Class, default_raw: []u8) -> ^Lens {
	l := new(Lens)
	l.kind = .Del
	l.cls = cls
	l.default_raw = make([]u8, len(default_raw))
	copy(l.default_raw, default_raw)
	return l
}

lens_ins :: proc(const_view: []u8) -> ^Lens {
	l := new(Lens)
	l.kind = .Ins
	l.const_view = make([]u8, len(const_view))
	copy(l.const_view, const_view)
	return l
}

lens_map_byte :: proc(cls: Byte_Class, fwd, bwd: proc(u8) -> u8) -> ^Lens {
	l := new(Lens)
	l.kind = .Map_Byte
	l.cls = cls
	l.fwd = fwd
	l.bwd = bwd
	return l
}

lens_concat :: proc(left, right: ^Lens) -> ^Lens {
	l := new(Lens)
	l.kind = .Concat
	l.left = left
	l.right = right
	return l
}

lens_compose :: proc(first, second: ^Lens) -> ^Lens {
	l := new(Lens)
	l.kind = .Compose
	l.left = first
	l.right = second
	return l
}

// Greedy unambiguous matching helper for regular lens source/view lengths.
lens_match_source_len :: proc(l: ^Lens, s: []u8) -> (int, bool) {
	switch l.kind {
	case .Copy, .Del, .Map_Byte:
		i := 0
		for i < len(s) && (s[i] in l.cls) {
			i += 1
		}
		if i == 0 && l.kind == .Copy {
			return 0, true
		}
		return i, true
	case .Ins:
		return 0, true
	case .Concat:
		n1, ok1 := lens_match_source_len(l.left, s)
		if !ok1 { return 0, false }
		n2, ok2 := lens_match_source_len(l.right, s[n1:])
		if !ok2 { return 0, false }
		return n1 + n2, true
	case .Compose:
		return lens_match_source_len(l.left, s)
	}
	return 0, false
}

lens_match_view_len :: proc(l: ^Lens, v: []u8) -> (int, bool) {
	switch l.kind {
	case .Copy:
		i := 0
		for i < len(v) && (v[i] in l.cls) { i += 1 }
		return i, true
	case .Map_Byte:
		i := 0
		for i < len(v) && (l.bwd(v[i]) in l.cls) { i += 1 }
		return i, true
	case .Del:
		return 0, true
	case .Ins:
		if len(v) < len(l.const_view) || !bytes.equal(v[:len(l.const_view)], l.const_view) {
			return 0, false
		}
		return len(l.const_view), true
	case .Concat:
		n1, ok1 := lens_match_view_len(l.left, v)
		if !ok1 { return 0, false }
		n2, ok2 := lens_match_view_len(l.right, v[n1:])
		if !ok2 { return 0, false }
		return n1 + n2, true
	case .Compose:
		return lens_match_view_len(l.right, v)
	}
	return 0, false
}

lens_get :: proc(l: ^Lens, source: []u8) -> ([]u8, bool) {
	out := make([dynamic]u8, 0, len(source))
	if !lens_get_into(l, source, &out) {
		delete(out)
		return nil, false
	}
	return out[:], true
}

lens_get_into :: proc(l: ^Lens, source: []u8, out: ^[dynamic]u8) -> bool {
	switch l.kind {
	case .Copy:
		for b in source {
			if !(b in l.cls) { return false }
		}
		append(out, ..source)
		return true
	case .Del:
		for b in source {
			if !(b in l.cls) { return false }
		}
		return true
	case .Ins:
		if len(source) != 0 { return false }
		append(out, ..l.const_view)
		return true
	case .Map_Byte:
		for b in source {
			if !(b in l.cls) { return false }
			append(out, l.fwd(b))
		}
		return true
	case .Concat:
		n1, ok1 := lens_match_source_len(l.left, source)
		if !ok1 { return false }
		if !lens_get_into(l.left, source[:n1], out) { return false }
		return lens_get_into(l.right, source[n1:], out)
	case .Compose:
		mid, ok := lens_get(l.left, source)
		if !ok { return false }
		defer delete(mid)
		return lens_get_into(l.right, mid, out)
	}
	return false
}

lens_put :: proc(l: ^Lens, source: []u8, view: []u8) -> ([]u8, bool) {
	out := make([dynamic]u8, 0, max(len(source), len(view)))
	if !lens_put_into(l, source, view, &out) {
		delete(out)
		return nil, false
	}
	return out[:], true
}

lens_put_into :: proc(l: ^Lens, source: []u8, view: []u8, out: ^[dynamic]u8) -> bool {
	switch l.kind {
	case .Copy:
		for b in view {
			if !(b in l.cls) { return false }
		}
		append(out, ..view)
		return true
	case .Del:
		if len(view) != 0 { return false }
		// Preserve existing source metadata (including empty slice) when valid (GetPut);
		// use default_raw when no prior source exists (`nil`, Create/PutGet).
		if raw_data(source) != nil {
			valid_src := true
			for b in source {
				if !(b in l.cls) {
					valid_src = false
					break
				}
			}
			if valid_src {
				append(out, ..source)
				return true
			}
		}
		append(out, ..l.default_raw)
		return true
	case .Ins:
		if len(view) != len(l.const_view) || !bytes.equal(view, l.const_view) {
			return false
		}
		return true
	case .Map_Byte:
		for b in view {
			orig := l.bwd(b)
			if !(orig in l.cls) { return false }
			append(out, orig)
		}
		return true
	case .Concat:
		sn1, ok_s := lens_match_source_len(l.left, source)
		if !ok_s { sn1 = len(source) }
		vn1, ok_v := lens_match_view_len(l.left, view)
		if !ok_v { return false }
		if !lens_put_into(l.left, source[:sn1], view[:vn1], out) { return false }
		return lens_put_into(l.right, source[sn1:], view[vn1:], out)
	case .Compose:
		mid_s, ok_ms := lens_get(l.left, source)
		if !ok_ms {
			mid_s = nil
		}
		defer delete(mid_s)
		mid_next, ok_p2 := lens_put(l.right, mid_s, view)
		if !ok_p2 { return false }
		defer delete(mid_next)
		return lens_put_into(l.left, source, mid_next, out)
	}
	return false
}

// ---- O(log N) Transition-Monoid Rope ----

MONOID_MAX_STATES :: 32
ROPE_LEAF_MAX     :: 64
ROPE_LEAF_SPLIT   :: 32

DFA_Transducer :: struct {
	num_states: u8, // 1..=32
	init_state: u8,
	next_state: [MONOID_MAX_STATES][256]u8,
	out_byte:   [MONOID_MAX_STATES][256]u8,
	emits:      [MONOID_MAX_STATES][256]u8, // 0 or 1 byte emitted per step
}

Monoid_Summary :: struct {
	end_state: [MONOID_MAX_STATES]u8,
	out_len:   [MONOID_MAX_STATES]u32,
}

Rope_Node :: struct {
	height:     i8,
	is_leaf:    bool,
	byte_len:   u32,
	summary:    Monoid_Summary,
	// Leaf payload:
	data:       [ROPE_LEAF_MAX]u8,
	leaf_len:   u8,
	// Internal payload:
	left:       ^Rope_Node,
	right:      ^Rope_Node,
}

Monoid_Rope :: struct {
	dfa:               ^DFA_Transducer,
	root:              ^Rope_Node,
	recomputed_nodes:  u64, // Verifiable O(log N) counter across edits
}

monoid_compose :: #force_inline proc "contextless" (a, b: Monoid_Summary, q_cnt: int) -> Monoid_Summary {
	res: Monoid_Summary
	for q in 0..<q_cnt {
		mid := int(a.end_state[q])
		res.end_state[q] = b.end_state[mid]
		res.out_len[q] = a.out_len[q] + b.out_len[mid]
	}
	return res
}

monoid_eval_leaf :: proc "contextless" (dfa: ^DFA_Transducer, slice_data: []u8) -> Monoid_Summary {
	q_cnt := int(dfa.num_states)
	res: Monoid_Summary
	for q in 0..<q_cnt {
		st := u8(q)
		olen := u32(0)
		for b in slice_data {
			olen += u32(dfa.emits[st][b])
			st = dfa.next_state[st][b]
		}
		res.end_state[q] = st
		res.out_len[q] = olen
	}
	return res
}

rope_node_height :: #force_inline proc "contextless" (n: ^Rope_Node) -> i8 {
	return n.height if n != nil else 0
}

rope_node_bytes :: #force_inline proc "contextless" (n: ^Rope_Node) -> u32 {
	return n.byte_len if n != nil else 0
}

rope_node_update :: proc(r: ^Monoid_Rope, n: ^Rope_Node) {
	r.recomputed_nodes += 1
	if n.is_leaf {
		n.height = 1
		n.byte_len = u32(n.leaf_len)
		n.summary = monoid_eval_leaf(r.dfa, n.data[:int(n.leaf_len)])
		return
	}
	lh := rope_node_height(n.left)
	rh := rope_node_height(n.right)
	n.height = max(lh, rh) + 1
	n.byte_len = rope_node_bytes(n.left) + rope_node_bytes(n.right)
	if n.left == nil {
		n.summary = n.right.summary
	} else if n.right == nil {
		n.summary = n.left.summary
	} else {
		n.summary = monoid_compose(n.left.summary, n.right.summary, int(r.dfa.num_states))
	}
}

rope_new_leaf :: proc(r: ^Monoid_Rope, src: []u8) -> ^Rope_Node {
	assert(len(src) <= ROPE_LEAF_MAX)
	n := new(Rope_Node)
	n.is_leaf = true
	n.leaf_len = u8(len(src))
	if len(src) > 0 {
		copy(n.data[:len(src)], src)
	}
	rope_node_update(r, n)
	return n
}

rope_new_branch :: proc(r: ^Monoid_Rope, left, right: ^Rope_Node) -> ^Rope_Node {
	n := new(Rope_Node)
	n.is_leaf = false
	n.left = left
	n.right = right
	rope_node_update(r, n)
	return n
}

rope_destroy_node :: proc(n: ^Rope_Node) {
	if n == nil { return }
	if !n.is_leaf {
		rope_destroy_node(n.left)
		rope_destroy_node(n.right)
	}
	free(n)
}

rope_init :: proc(dfa: ^DFA_Transducer, initial: []u8 = nil) -> Monoid_Rope {
	r := Monoid_Rope{dfa = dfa}
	if len(initial) > 0 {
		r.root = rope_build_slice(&r, initial)
	}
	return r
}

rope_destroy :: proc(r: ^Monoid_Rope) {
	rope_destroy_node(r.root)
	r^ = {}
}

rope_build_slice :: proc(r: ^Monoid_Rope, src: []u8) -> ^Rope_Node {
	if len(src) == 0 { return nil }
	if len(src) <= ROPE_LEAF_MAX {
		return rope_new_leaf(r, src)
	}
	mid := len(src) / 2
	// Keep chunk boundaries reasonable for balanced height
	left := rope_build_slice(r, src[:mid])
	right := rope_build_slice(r, src[mid:])
	return rope_new_branch(r, left, right)
}

rope_rotate_left :: proc(r: ^Monoid_Rope, x: ^Rope_Node) -> ^Rope_Node {
	y := x.right
	x.right = y.left
	y.left = x
	rope_node_update(r, x)
	rope_node_update(r, y)
	return y
}

rope_rotate_right :: proc(r: ^Monoid_Rope, y: ^Rope_Node) -> ^Rope_Node {
	x := y.left
	y.left = x.right
	x.right = y
	rope_node_update(r, y)
	rope_node_update(r, x)
	return x
}

rope_balance :: proc(r: ^Monoid_Rope, n: ^Rope_Node) -> ^Rope_Node {
	if n == nil || n.is_leaf { return n }
	if n.left == nil {
		right := n.right
		free(n)
		return right
	}
	if n.right == nil {
		left := n.left
		free(n)
		return left
	}
	rope_node_update(r, n)
	diff := int(rope_node_height(n.left)) - int(rope_node_height(n.right))
	if diff > 1 {
		if rope_node_height(n.left.left) < rope_node_height(n.left.right) {
			n.left = rope_rotate_left(r, n.left)
		}
		return rope_rotate_right(r, n)
	}
	if diff < -1 {
		if rope_node_height(n.right.right) < rope_node_height(n.right.left) {
			n.right = rope_rotate_right(r, n.right)
		}
		return rope_rotate_left(r, n)
	}
	return n
}

rope_insert_node :: proc(r: ^Monoid_Rope, n: ^Rope_Node, pos: u32, ins: []u8) -> ^Rope_Node {
	if len(ins) == 0 { return n }
	if n == nil {
		return rope_build_slice(r, ins)
	}
	if n.is_leaf {
		cur_len := int(n.leaf_len)
		if cur_len + len(ins) <= ROPE_LEAF_MAX {
			p := int(pos)
			if p < cur_len {
				copy(n.data[p + len(ins) : cur_len + len(ins)], n.data[p : cur_len])
			}
			copy(n.data[p : p + len(ins)], ins)
			n.leaf_len = u8(cur_len + len(ins))
			rope_node_update(r, n)
			return n
		}
		// Combined doesn't fit in 1 leaf: build combined slice and split cleanly
		tmp := make([]u8, cur_len + len(ins))
		defer delete(tmp)
		p := int(pos)
		copy(tmp[:p], n.data[:p])
		copy(tmp[p : p + len(ins)], ins)
		copy(tmp[p + len(ins):], n.data[p : cur_len])
		free(n)
		return rope_build_slice(r, tmp)
	}

	lbytes := rope_node_bytes(n.left)
	if pos <= lbytes {
		n.left = rope_insert_node(r, n.left, pos, ins)
	} else {
		n.right = rope_insert_node(r, n.right, pos - lbytes, ins)
	}
	return rope_balance(r, n)
}

rope_delete_node :: proc(r: ^Monoid_Rope, n: ^Rope_Node, pos: u32, del_len: u32) -> ^Rope_Node {
	if n == nil || del_len == 0 { return n }
	if n.is_leaf {
		cur_len := int(n.leaf_len)
		p := int(pos)
		end := min(cur_len, p + int(del_len))
		removed := end - p
		if removed <= 0 { return n }
		rem := cur_len - end
		if rem > 0 {
			copy(n.data[p : p + rem], n.data[end : cur_len])
		}
		n.leaf_len = u8(cur_len - removed)
		if n.leaf_len == 0 {
			free(n)
			return nil
		}
		rope_node_update(r, n)
		return n
	}

	lbytes := rope_node_bytes(n.left)
	end_pos := pos + del_len
	if end_pos <= lbytes {
		n.left = rope_delete_node(r, n.left, pos, del_len)
	} else if pos >= lbytes {
		n.right = rope_delete_node(r, n.right, pos - lbytes, del_len)
	} else {
		left_del := lbytes - pos
		right_del := del_len - left_del
		n.left = rope_delete_node(r, n.left, pos, left_del)
		n.right = rope_delete_node(r, n.right, 0, right_del)
	}
	return rope_balance(r, n)
}

rope_len :: proc "contextless" (r: ^Monoid_Rope) -> u32 {
	return rope_node_bytes(r.root)
}

rope_insert :: proc(r: ^Monoid_Rope, pos: u32, data: []u8) {
	if len(data) == 0 { return }
	clamped := min(pos, rope_len(r))
	r.root = rope_insert_node(r, r.root, clamped, data)
}

rope_delete :: proc(r: ^Monoid_Rope, pos: u32, count: u32) {
	total := rope_len(r)
	if pos >= total || count == 0 { return }
	clamped := min(count, total - pos)
	r.root = rope_delete_node(r, r.root, pos, clamped)
}

// O(1) root query returning exact final transducer state and total output byte length!
rope_summary_query :: proc "contextless" (r: ^Monoid_Rope) -> (end_state: u8, out_len: u32) {
	if r.root == nil {
		return r.dfa.init_state, 0
	}
	init := r.dfa.init_state
	return r.root.summary.end_state[init], r.root.summary.out_len[init]
}

rope_transduce :: proc(r: ^Monoid_Rope) -> []u8 {
	_, expected_len := rope_summary_query(r)
	out := make([dynamic]u8, 0, int(expected_len))
	st := r.dfa.init_state
	walk :: proc(n: ^Rope_Node, dfa: ^DFA_Transducer, st: ^u8, out: ^[dynamic]u8) {
		if n == nil { return }
		if n.is_leaf {
			s := st^
			for b in n.data[:int(n.leaf_len)] {
				if dfa.emits[s][b] != 0 {
					append(out, dfa.out_byte[s][b])
				}
				s = dfa.next_state[s][b]
			}
			st^ = s
			return
		}
		walk(n.left, dfa, st, out)
		walk(n.right, dfa, st, out)
	}
	walk(r.root, r.dfa, &st, &out)
	return out[:]
}

dfa_transduce_eager :: proc(dfa: ^DFA_Transducer, input: []u8) -> ([]u8, u8) {
	out := make([dynamic]u8, 0, len(input))
	st := dfa.init_state
	for b in input {
		if dfa.emits[st][b] != 0 {
			append(&out, dfa.out_byte[st][b])
		}
		st = dfa.next_state[st][b]
	}
	return out[:], st
}
