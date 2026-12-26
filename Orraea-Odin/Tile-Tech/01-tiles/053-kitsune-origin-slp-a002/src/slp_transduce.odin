package kitsune_origin_slp_a002

import "core:mem"
import kitsune "kitsune_a002:."

SLP_EMPTY   :: max(u32)
MERSENNE_61 :: u64((1 << 61) - 1)
HASH_BASE   :: u64(1315423911)
SLP_LEAF_MAX :: 16

SLP_Kind :: enum u8 {
	Leaf   = 0, // Contiguous micro-chunk (0..=16 runes; 0 = pure Skip_Span preserving in_span_len)
	Concat = 1, // Binary DAG concatenation of left ++ right
}

SLP_Node :: struct {
	kind:         SLP_Kind,
	eof_leaf:     bool,    // True when leaf was emitted at EOF (origin resolves to ORIGIN_EOF)
	depth:        u16,     // DAG height
	leaf_len:     u8,      // 0..=16 when kind == .Leaf
	left:         u32,     // Child node ID when kind == .Concat
	right:        u32,
	expanded_len: u64,     // Exact uncompressed rune length (checked overflow!)
	in_span_len:  u64,     // Exact input scalars consumed to produce this node (#7+#8 fusion)
	hash_mod:     u64,     // Rolling polynomial hash mod (2^61 - 1)
	pow_mod:      u64,     // HASH_BASE^(expanded_len) mod (2^61 - 1)
	leaf_runes:   [16]rune,
	leaf_origins: [16]u8,  // Local offset within leaf's in_span_len
}

SLP_DAG :: struct {
	nodes:    [dynamic]SLP_Node,
	cons_map: map[u64]u32, // (left, right) -> node_id
	skip_map: map[u64]u32, // in_span_len -> Skip_Span node_id
	leaf_map: map[u64]u32, // leaf content hash -> deduplicated Leaf node_id
}

SLP_Memo_Key :: struct {
	in_node: u32,
	state:   u32,
}

SLP_Memo_Val :: struct {
	end_state: u32,
	out_node:  u32, // SLP_EMPTY only when input rejected / invalid
}

SLP_Error :: enum u8 {
	None,
	Length_Overflow, // expanded_len or in_span_len would exceed u64
	Invalid_Node,
	Empty_Input,
	Rejected_Input,
}

// ---- Exact 128-bit Division-Free Mersenne (2^61 - 1) Arithmetic ----

add_mod61 :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	s := a + b
	if s >= MERSENNE_61 { s -= MERSENNE_61 }
	return s
}

mul_mod61 :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	prod := u128(a) * u128(b)
	lo := u64(prod & u128(MERSENNE_61))
	hi := u64(prod >> 61)
	sum := lo + hi
	if sum >= MERSENNE_61 { sum -= MERSENNE_61 }
	if sum >= MERSENNE_61 { sum -= MERSENNE_61 }
	return sum
}

rolling_hash61 :: proc "contextless" (rs: []rune) -> (hash_mod: u64, pow_mod: u64) {
	h := u64(0)
	p := u64(1)
	for r in rs {
		v := (u64(u32(r)) + 1) % MERSENNE_61
		h = add_mod61(mul_mod61(h, HASH_BASE), v)
		p = mul_mod61(p, HASH_BASE)
	}
	return h, p
}

// ---- DAG Construction & Hash-Consing ----

slp_dag_init :: proc() -> SLP_DAG {
	return SLP_DAG{
		nodes    = make([dynamic]SLP_Node, 0, 64),
		cons_map = make(map[u64]u32, 64),
		skip_map = make(map[u64]u32, 16),
		leaf_map = make(map[u64]u32, 64),
	}
}

slp_dag_destroy :: proc(dag: ^SLP_DAG) {
	delete(dag.nodes)
	delete(dag.cons_map)
	delete(dag.skip_map)
	delete(dag.leaf_map)
	dag^ = {}
}

slp_make_skip :: proc(dag: ^SLP_DAG, span_len: u64) -> u32 {
	if id, ok := dag.skip_map[span_len]; ok {
		return id
	}
	id := u32(len(dag.nodes))
	append(&dag.nodes, SLP_Node{
		kind         = .Leaf,
		eof_leaf     = false,
		depth        = 0,
		leaf_len     = 0,
		expanded_len = 0,
		in_span_len  = span_len,
		hash_mod     = 0,
		pow_mod      = 1,
	})
	dag.skip_map[span_len] = id
	return id
}

slp_make_leaf_with_origins :: proc(
	dag:      ^SLP_DAG,
	runes:    []rune,
	origins:  []u8,
	span_len: u64,
	eof_leaf: bool = false,
) -> u32 {
	assert(len(runes) <= SLP_LEAF_MAX && len(runes) == len(origins))
	if len(runes) == 0 {
		return slp_make_skip(dag, span_len)
	}

	// Fast FNV hash-cons for identical output leaves
	lh := u64(0xcbf29ce484222325) ~ (span_len * 0x9e37_79b9_7f4a_7c15) ~ u64(eof_leaf)
	for i in 0..<len(runes) {
		lh = (lh ~ u64(u32(runes[i]))) * 0x94d0_49bb_1331_11eb
		lh = (lh ~ u64(origins[i])) * 0x9e37_79b9_7f4a_7c15
	}
	lh ~= lh >> 31

	if bucket_id, ok := dag.leaf_map[lh]; ok {
		nd := &dag.nodes[bucket_id]
		if nd.kind == .Leaf && nd.eof_leaf == eof_leaf && int(nd.leaf_len) == len(runes) && nd.in_span_len == span_len {
			same := true
			for i in 0..<len(runes) {
				if nd.leaf_runes[i] != runes[i] || nd.leaf_origins[i] != origins[i] { same = false; break }
			}
			if same { return bucket_id }
		}
	}

	hm, pm := rolling_hash61(runes)
	nd := SLP_Node{
		kind         = .Leaf,
		eof_leaf     = eof_leaf,
		depth        = 0,
		leaf_len     = u8(len(runes)),
		expanded_len = u64(len(runes)),
		in_span_len  = span_len,
		hash_mod     = hm,
		pow_mod      = pm,
	}
	for i in 0..<len(runes) {
		nd.leaf_runes[i] = runes[i]
		nd.leaf_origins[i] = origins[i]
	}
	id := u32(len(dag.nodes))
	append(&dag.nodes, nd)
	if !(lh in dag.leaf_map) {
		dag.leaf_map[lh] = id
	}
	return id
}

slp_make_leaf :: proc(dag: ^SLP_DAG, runes: []rune) -> u32 {
	assert(len(runes) > 0 && len(runes) <= SLP_LEAF_MAX)
	origins: [16]u8
	for i in 0..<len(runes) { origins[i] = u8(i) }
	return slp_make_leaf_with_origins(dag, runes, origins[:len(runes)], u64(len(runes)), false)
}

slp_concat :: proc(dag: ^SLP_DAG, left, right: u32) -> (u32, SLP_Error) {
	if left == SLP_EMPTY { return right, .None }
	if right == SLP_EMPTY { return left, .None }
	if int(left) >= len(dag.nodes) || int(right) >= len(dag.nodes) {
		return SLP_EMPTY, .Invalid_Node
	}

	key := (u64(left) << 32) | u64(right)
	if cached, ok := dag.cons_map[key]; ok {
		return cached, .None
	}

	L := dag.nodes[left]
	R := dag.nodes[right]
	if L.expanded_len > max(u64) - R.expanded_len {
		return SLP_EMPTY, .Length_Overflow
	}
	if L.in_span_len > max(u64) - R.in_span_len {
		return SLP_EMPTY, .Length_Overflow
	}

	exp_len := L.expanded_len + R.expanded_len
	in_span := L.in_span_len + R.in_span_len
	hm := add_mod61(mul_mod61(L.hash_mod, R.pow_mod), R.hash_mod)
	pm := mul_mod61(L.pow_mod, R.pow_mod)
	d := u16(min(max(int(L.depth), int(R.depth)) + 1, int(max(u16))))

	id := u32(len(dag.nodes))
	append(&dag.nodes, SLP_Node{
		kind         = .Concat,
		depth        = d,
		left         = left,
		right        = right,
		expanded_len = exp_len,
		in_span_len  = in_span,
		hash_mod     = hm,
		pow_mod      = pm,
	})
	dag.cons_map[key] = id
	return id, .None
}

// Balanced SLP builder from a flat rune slice.
slp_from_runes :: proc(dag: ^SLP_DAG, input: []rune) -> (u32, SLP_Error) {
	if len(input) == 0 { return SLP_EMPTY, .Empty_Input }
	leaves := make([dynamic]u32, 0, (len(input) + SLP_LEAF_MAX - 1) / SLP_LEAF_MAX)
	defer delete(leaves)
	for off := 0; off < len(input); off += SLP_LEAF_MAX {
		end := min(off + SLP_LEAF_MAX, len(input))
		append(&leaves, slp_make_leaf(dag, input[off:end]))
	}
	for len(leaves) > 1 {
		nxt := make([dynamic]u32, 0, (len(leaves) + 1) / 2)
		for i := 0; i < len(leaves); i += 2 {
			if i + 1 < len(leaves) {
				cid, err := slp_concat(dag, leaves[i], leaves[i + 1])
				if err != .None { delete(nxt); return SLP_EMPTY, err }
				append(&nxt, cid)
			} else {
				append(&nxt, leaves[i])
			}
		}
		delete(leaves)
		leaves = nxt
	}
	return leaves[0], .None
}

// ---- Random Access & #7 + #8 Global Origin Resolution ----

// Resolves byte/rune index `out_idx` in O(depth) time with zero decompression and zero DAG sharing loss!
slp_resolve_origin :: #force_inline proc "contextless" (dag: ^SLP_DAG, root: u32, out_idx_in: u64) -> (ch: rune, global_in_pos: u64, ok: bool) {
	if root == SLP_EMPTY || int(root) >= len(dag.nodes) { return 0, 0, false }
	out_idx := out_idx_in
	if out_idx >= dag.nodes[root].expanded_len { return 0, 0, false }

	cur := root
	in_acc: u64 = 0
	for {
		nd := &dag.nodes[cur]
		if nd.kind == .Leaf {
			if nd.eof_leaf {
				return nd.leaf_runes[out_idx], u64(ORIGIN_EOF), true
			}
			return nd.leaf_runes[out_idx], in_acc + u64(nd.leaf_origins[out_idx]), true
		}
		left_nd := &dag.nodes[nd.left]
		if out_idx < left_nd.expanded_len {
			cur = nd.left
		} else {
			out_idx -= left_nd.expanded_len
			in_acc += left_nd.in_span_len
			cur = nd.right
		}
	}
}

slp_read_slice :: proc(dag: ^SLP_DAG, root: u32, offset: u64, dst: []rune) -> int {
	if root == SLP_EMPTY || int(root) >= len(dag.nodes) || len(dst) == 0 { return 0 }
	total := dag.nodes[root].expanded_len
	if offset >= total { return 0 }
	want := min(u64(len(dst)), total - offset)

	Slice_Task :: struct {
		node:    u32,
		sub_off: u64,
		sub_len: u64,
	}
	stack := make([dynamic]Slice_Task, 0, 64)
	defer delete(stack)
	append(&stack, Slice_Task{node = root, sub_off = offset, sub_len = want})

	written := 0
	for len(stack) > 0 {
		t := pop(&stack)
		if t.sub_len == 0 { continue }
		nd := &dag.nodes[t.node]
		if nd.kind == .Leaf {
			s := int(t.sub_off)
			n := int(t.sub_len)
			for i in 0..<n {
				dst[written + i] = nd.leaf_runes[s + i]
			}
			written += n
			continue
		}
		left_len := dag.nodes[nd.left].expanded_len
		if t.sub_off < left_len {
			take_l := min(t.sub_len, left_len - t.sub_off)
			take_r := t.sub_len - take_l
			if take_r > 0 {
				append(&stack, Slice_Task{node = nd.right, sub_off = 0, sub_len = take_r})
			}
			append(&stack, Slice_Task{node = nd.left, sub_off = t.sub_off, sub_len = take_l})
		} else {
			append(&stack, Slice_Task{node = nd.right, sub_off = t.sub_off - left_len, sub_len = t.sub_len})
		}
	}
	return written
}

slp_decompress_all :: proc(dag: ^SLP_DAG, root: u32) -> ([]rune, bool) {
	if root == SLP_EMPTY || int(root) >= len(dag.nodes) { return nil, false }
	exp := dag.nodes[root].expanded_len
	out := make([]rune, int(exp))
	got := slp_read_slice(dag, root, 0, out)
	return out[:got], true
}

// ---- Zero-Decompression Iterative Lazy_sFT Transduction Over Shared SLP DAGs ----

SLP_Trans_Stats :: struct {
	memo_hits:  u64,
	memo_miss:  u64,
	leaf_steps: u64,
	out_nodes:  u32,
}

build_out_from_leaf :: proc(
	u:       ^kitsune.Universe,
	g:       ^kitsune.Lazy_sFT,
	in_nd:   ^SLP_Node,
	st_in:   u32,
	out_dag: ^SLP_DAG,
) -> (end_state: u32, out_node: u32, ok: bool, err: SLP_Error) {
	n := int(in_nd.leaf_len)
	if n == 0 {
		// Propagate zero-output Skip_Span transparently
		return st_in, slp_make_skip(out_dag, in_nd.in_span_len), true, .None
	}

	M := g.num_minterms
	st := st_in

	// Accumulate emitted runes partitioned along input boundaries so every chunk stays <= 16 runes with exact origins
	runes_buf:   [16]rune
	origins_buf: [16]u8
	buf_len := 0
	chunk_in_start := u8(0)
	cur_node := SLP_EMPTY

	flush_chunk :: proc(
		out_dag:  ^SLP_DAG,
		cur_node: ^u32,
		rs:       []rune,
		orgs:     []u8,
		span:     u64,
	) -> SLP_Error {
		leaf := slp_make_leaf_with_origins(out_dag, rs, orgs, span, false)
		if cur_node^ == SLP_EMPTY {
			cur_node^ = leaf
			return .None
		}
		joined, e := slp_concat(out_dag, cur_node^, leaf)
		if e != .None { return e }
		cur_node^ = joined
		return .None
	}

	step_rs: [dynamic]rune
	defer delete(step_rs)

	for i in 0..<n {
		r := in_nd.leaf_runes[i]
		mt := kitsune.lazy_find_minterm(g, r)
		if mt < 0 { return 0, SLP_EMPTY, false, .Rejected_Input }
		tr := &g.delta[int(st) * M + mt]
		if tr.next_state == kitsune.LAZY_UNCOMPUTED {
			tr = kitsune.lazy_fill_transition(u, g, st, mt)
		}
		if tr.next_state == kitsune.LAZY_DEAD {
			return 0, SLP_EMPTY, false, .Rejected_Input
		}

		clear(&step_rs)
		switch tr.out_kind {
		case .Drop:
		case .Echo:
			append(&step_rs, r)
		case .Offset:
			append(&step_rs, rune(i32(r) + tr.delta))
		case .Constant:
			cs := int(tr.const_start)
			append(&step_rs, ..g.const_pool[cs : cs + int(tr.const_len)])
		case .Template:
			ts := int(tr.const_start)
			kitsune.append_pieces(&step_rs, g.tmpl_pool[ts : ts + int(tr.const_len)], r)
		}
		st = tr.next_state

		m := len(step_rs)
		if m == 0 { continue }

		if m <= SLP_LEAF_MAX {
			if buf_len + m > SLP_LEAF_MAX {
				span := u64(u8(i) - chunk_in_start)
				if fe := flush_chunk(out_dag, &cur_node, runes_buf[:buf_len], origins_buf[:buf_len], span); fe != .None {
					return 0, SLP_EMPTY, false, fe
				}
				buf_len = 0
				chunk_in_start = u8(i)
			}
			local_org := u8(i) - chunk_in_start
			for k in 0..<m {
				runes_buf[buf_len] = step_rs[k]
				origins_buf[buf_len] = local_org
				buf_len += 1
			}
		} else {
			// Scalar emitted > 16 runes: flush pending prefix [chunk_in_start..<i], then emit 16-rune sub-chunks for scalar i
			if buf_len > 0 || u8(i) > chunk_in_start {
				if fe := flush_chunk(out_dag, &cur_node, runes_buf[:buf_len], origins_buf[:buf_len], u64(u8(i) - chunk_in_start)); fe != .None {
					return 0, SLP_EMPTY, false, fe
				}
				buf_len = 0
			}
			for off := 0; off < m; off += SLP_LEAF_MAX {
				end := min(off + SLP_LEAF_MAX, m)
				cnt := end - off
				mem.zero(&origins_buf, cnt)
				span := u64(1) if end == m else u64(0)
				if fe := flush_chunk(out_dag, &cur_node, step_rs[off:end], origins_buf[:cnt], span); fe != .None {
					return 0, SLP_EMPTY, false, fe
				}
			}
			chunk_in_start = u8(i + 1)
		}
	}

	// Flush remaining buffer + any trailing dropped input scalars so total in_span_len == n!
	tail_span := u64(u8(n) - chunk_in_start)
	if buf_len > 0 || tail_span > 0 || cur_node == SLP_EMPTY {
		if fe := flush_chunk(out_dag, &cur_node, runes_buf[:buf_len], origins_buf[:buf_len], tail_span); fe != .None {
			return 0, SLP_EMPTY, false, fe
		}
	}

	return st, cur_node, true, .None
}

// Evaluates Lazy_sFT directly over `in_dag` without decompressing!
// Strictly O(g * |Q_reached|) work regardless of uncompressed byte count N.
// Uses an explicit work stack to safely support arbitrarily deep/skewed DAGs.
slp_transduce_lazy :: proc(
	u:       ^kitsune.Universe,
	g:       ^kitsune.Lazy_sFT,
	in_dag:  ^SLP_DAG,
	in_root: u32,
	out_dag: ^SLP_DAG,
	stats:   ^SLP_Trans_Stats = nil,
) -> (out_root: u32, ok: bool, err: SLP_Error) {
	if in_root == SLP_EMPTY || int(in_root) >= len(in_dag.nodes) {
		return SLP_EMPTY, false, .Invalid_Node
	}

	memo := make(map[SLP_Memo_Key]SLP_Memo_Val, max(64, len(in_dag.nodes) * 2))
	defer delete(memo)

	Trans_Frame :: struct {
		in_node:     u32,
		start_state: u32,
		stage:       u8, // 0=start, 1=wait_left, 2=wait_right
		mid_state:   u32,
		out_left:    u32,
	}
	stack := make([dynamic]Trans_Frame, 0, max(64, int(in_dag.nodes[in_root].depth) + 8))
	defer delete(stack)

	append(&stack, Trans_Frame{in_node = in_root, start_state = 0})
	has_ret := false
	ret_val: SLP_Memo_Val

	for len(stack) > 0 {
		if has_ret {
			p := &stack[len(stack) - 1]
			if p.stage == 1 {
				p.mid_state = ret_val.end_state
				p.out_left = ret_val.out_node
				p.stage = 2
				rchild := in_dag.nodes[p.in_node].right
				rkey := SLP_Memo_Key{in_node = rchild, state = p.mid_state}
				if rval, cached := memo[rkey]; cached {
					if stats != nil { stats.memo_hits += 1 }
					ret_val = rval
					has_ret = true
				} else {
					if stats != nil { stats.memo_miss += 1 }
					has_ret = false
					append(&stack, Trans_Frame{in_node = rchild, start_state = p.mid_state})
				}
				continue
			} else {
				joined, cerr := slp_concat(out_dag, p.out_left, ret_val.out_node)
				if cerr != .None { return SLP_EMPTY, false, cerr }
				res := SLP_Memo_Val{end_state = ret_val.end_state, out_node = joined}
				memo[SLP_Memo_Key{in_node = p.in_node, state = p.start_state}] = res
				pop(&stack)
				ret_val = res
				continue
			}
		}

		f := &stack[len(stack) - 1]
		key := SLP_Memo_Key{in_node = f.in_node, state = f.start_state}
		if cval, cached := memo[key]; cached {
			if stats != nil { stats.memo_hits += 1 }
			pop(&stack)
			ret_val = cval
			has_ret = true
			continue
		}

		if stats != nil { stats.memo_miss += 1 }
		in_nd := &in_dag.nodes[f.in_node]
		if in_nd.kind == .Leaf {
			if stats != nil { stats.leaf_steps += 1 }
			end_st, out_id, lok, lerr := build_out_from_leaf(u, g, in_nd, f.start_state, out_dag)
			if !lok { return SLP_EMPTY, false, lerr }
			res := SLP_Memo_Val{end_state = end_st, out_node = out_id}
			memo[key] = res
			pop(&stack)
			ret_val = res
			has_ret = true
			continue
		}

		// Concat node: evaluate left subtree (or grab from memo)
		lkey := SLP_Memo_Key{in_node = in_nd.left, state = f.start_state}
		if lval, cached := memo[lkey]; cached {
			if stats != nil { stats.memo_hits += 1 }
			f.mid_state = lval.end_state
			f.out_left = lval.out_node
			f.stage = 2
			rkey := SLP_Memo_Key{in_node = in_nd.right, state = f.mid_state}
			if rval, rcached := memo[rkey]; rcached {
				if stats != nil { stats.memo_hits += 1 }
				ret_val = rval
				has_ret = true
			} else {
				if stats != nil { stats.memo_miss += 1 }
				append(&stack, Trans_Frame{in_node = in_nd.right, start_state = f.mid_state})
			}
		} else {
			if stats != nil { stats.memo_miss += 1 }
			f.stage = 1
			append(&stack, Trans_Frame{in_node = in_nd.left, start_state = f.start_state})
		}
	}

	if !has_ret { return SLP_EMPTY, false, .Invalid_Node }
	final_st := ret_val.end_state
	if int(final_st) >= len(g.state_final) || !g.state_final[final_st] {
		return SLP_EMPTY, false, .Rejected_Input
	}

	out_res := ret_val.out_node
	fl := int(g.state_final_len[final_st])
	if fl > 0 {
		fs := int(g.state_final_start[final_st])
		eof_runes := g.const_pool[fs : fs + fl]
		orgs: [16]u8
		for off := 0; off < len(eof_runes); off += SLP_LEAF_MAX {
			end := min(off + SLP_LEAF_MAX, len(eof_runes))
			eof_leaf := slp_make_leaf_with_origins(out_dag, eof_runes[off:end], orgs[:end - off], 0, true)
			joined, jerr := slp_concat(out_dag, out_res, eof_leaf)
			if jerr != .None { return SLP_EMPTY, false, jerr }
			out_res = joined
		}
	}

	if stats != nil { stats.out_nodes = u32(len(out_dag.nodes)) }
	return out_res, true, .None
}
