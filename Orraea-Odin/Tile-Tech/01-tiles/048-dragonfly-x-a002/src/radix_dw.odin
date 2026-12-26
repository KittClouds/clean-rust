package dragonfly_x_a002

import "core:math/bits"
import "core:mem"
import "core:simd"

NONE                :: max(u32)
ROOT_TRIE           :: u32(0)
MAX_PATTERNS        :: 200_000
MAX_PATTERN_BYTES   :: 256
HARD_MAX_PAT_BYTES  :: 65_535
MAX_TOTAL_PAT_BYTES :: 64 << 20
MAX_STATES          :: 1 << 26
MAX_INPUT_BYTES     :: 1 << 30
BLOCK_SLOTS         :: 256
DENSE_MAX_DEPTH     :: 2
DENSE_CAP_STATES    :: 16_384
OPEN_PROBES         :: 16

BASE_MASK           :: u32(0x03FF_FFFF) // 26 bits (up to 64M slots / tail records)
SLOT_OUT_BIT        :: u32(1) << 26
SLOT_CHILD_BIT      :: u32(1) << 27
SLOT_TAIL_BIT       :: u32(1) << 28
FAIL_MASK           :: u32(0x00FF_FFFF) // 24 bits (up to 16M tagged fail states)

Limits :: struct {
	max_pattern_bytes:       int,
	max_patterns:            int,
	max_total_pattern_bytes: int,
	max_states:              int,
}

DEFAULT_LIMITS :: Limits{
	max_pattern_bytes       = MAX_PATTERN_BYTES,
	max_patterns            = MAX_PATTERNS,
	max_total_pattern_bytes = MAX_TOTAL_PAT_BYTES,
	max_states              = MAX_STATES,
}

Build_Status :: enum u8 {
	Ok = 0,
	Empty_Pattern,
	Duplicate_Pattern,
	Pattern_Too_Long,
	Identifier_Reserved,
	Too_Many_Patterns,
	Total_Pattern_Bytes_Exceeded,
	State_Limit_Exceeded,
	Packing_Exhausted,
}

Build_Error :: struct {
	status: Build_Status,
	index:  int,
	first:  int,
	value:  int,
	limit:  int,
}

Pattern :: struct {
	bytes: []u8,
	id:    u32,
	rule:  Boundary_Rule,
}

Boundary_Rule :: enum u8 {
	None       = 0,
	Left_Word  = 1,
	Right_Word = 2,
	Both_Word  = 3,
}

Match :: struct {
	start: u32,
	end:   u32,
	id:    u32,
}

Control :: enum u8 {
	Continue = 0,
	Stop     = 1,
}

Budget :: struct {
	max_matches: u64,
}

UNLIMITED_BUDGET :: Budget{max_matches = max(u64)}

Stop_Reason :: enum u8 {
	Match_Budget = 0,
	Cancelled    = 1,
}

Completion_Kind :: enum u8 {
	Complete   = 0,
	Incomplete = 1,
}

Completion :: struct {
	kind:   Completion_Kind,
	reason: Stop_Reason,
}

Scan_Report :: struct {
	matches:    u64,
	completion: Completion,
}

Scan_Error :: enum u8 {
	None = 0,
	Input_Too_Large,
	Invalid_Automaton,
}

Build_Options :: struct {
	ascii_case_fold:  bool,
	custom_class_lut: ^[256]u8,
	custom_word_lut:  ^[256]u8,
	enable_teddy:     bool, // Default true
	enable_bigram:    bool, // Default true
}

DEFAULT_BUILD_OPTIONS :: Build_Options{
	enable_teddy  = true,
	enable_bigram = true,
}

// 8-byte hot Double-Wing slot (8 slots per 64B cache line).
DW_Slot :: struct {
	base_word: u32, // bits 0..25 = XOR base (or tail_idx if SLOT_TAIL_BIT); bit 26 = has_output; bit 27 = is_child; bit 28 = is_tail
	fail_word: u32, // bits 0..23 = tagged fail state; bits 24..31 = check byte
}

State_Output :: struct {
	depth:     u16,
	head_len:  u16,
	head_id:   u32,
	dict_next: u32, // Index into Automaton.outputs, or NONE
	rule:      Boundary_Rule,
}

Tail_Record :: struct {
	pool_off:  u32, // Offset into Automaton.tail_pool (class-folded bytes)
	tail_len:  u16, // k >= 2 (includes tail[0] for uniform debug/verification, comparison starts at [1..<k])
	total_len: u16, // depth(u) + k
	term_id:   u32, // Pattern ID at v_k
	end_fail:  u32, // Tagged fail[v_k] (< tail_base)
	dict_next: u32, // Index into Automaton.outputs for proper suffixes ending at v_k, or NONE
	rule:      Boundary_Rule,
}

Teddy_Prefilter :: struct {
	active:          bool,
	fingerprint_len: u8,
	// Duplicated [16]u8 in [0..15] and [16..31] so 32B AVX2 vpshufb + scalar work identically!
	lo_masks:        [3][32]u8,
	hi_masks:        [3][32]u8,
}

Automaton :: struct {
	class_lut:       [256]u8,
	class_identity:  bool,
	word_lut:        [256]u8,
	has_boundaries:  bool,

	use_bigram:      bool,
	bigram_filter:   [1024]u64, // 8 KiB L1d bitmap indexed by (b0<<8 | b1)

	dense_base:      u32,       // == len(dw_slots)
	tail_base:       u32,       // == dense_base + dense_states
	root_state:      u32,       // == dense_base (always depth 0 dense row!)
	dense_states:    u32,

	dense_rows:      []u32,     // dense_states * 256 tagged next states
	dense_depths:    []u8,      // dense_states depths (0..2)
	dense_out:       []u32,     // dense_states -> index in outputs, or NONE

	dw_slots:        []DW_Slot,
	slot_depths:     []u16,     // len(dw_slots)
	slot_out:        []u32,     // len(dw_slots) -> index in outputs, or NONE

	tail_records:    []Tail_Record,
	tail_pool:       []u8,      // (+16B zero padding for safe SIMD loads)
	outputs:         []State_Output,

	teddy:           Teddy_Prefilter,
	min_pattern_len: u16,
	max_pattern_len: u16,
	pattern_count:   u32,
}

Automaton_Stats :: struct {
	dw_slots:       int,
	tail_records:   int,
	tail_pool_bytes:int,
	dense_states:   int,
	outputs:        int,
	retained_bytes: u64,
}

automaton_stats :: proc(a: ^Automaton) -> Automaton_Stats {
	ret := u64(size_of(Automaton)) +
		u64(len(a.dense_rows)) * size_of(u32) +
		u64(len(a.dense_depths)) +
		u64(len(a.dense_out)) * size_of(u32) +
		u64(len(a.dw_slots)) * size_of(DW_Slot) +
		u64(len(a.slot_depths)) * size_of(u16) +
		u64(len(a.slot_out)) * size_of(u32) +
		u64(len(a.tail_records)) * size_of(Tail_Record) +
		u64(len(a.tail_pool)) +
		u64(len(a.outputs)) * size_of(State_Output)
	return Automaton_Stats{
		dw_slots        = len(a.dw_slots),
		tail_records    = len(a.tail_records),
		tail_pool_bytes = len(a.tail_pool),
		dense_states    = int(a.dense_states),
		outputs         = len(a.outputs),
		retained_bytes  = ret,
	}
}

automaton_destroy :: proc(a: ^Automaton) {
	delete(a.dense_rows)
	delete(a.dense_depths)
	delete(a.dense_out)
	delete(a.dw_slots)
	delete(a.slot_depths)
	delete(a.slot_out)
	delete(a.tail_records)
	delete(a.tail_pool)
	delete(a.outputs)
	a^ = {}
}

default_word_lut :: proc() -> [256]u8 {
	lut: [256]u8
	for c in 0..<256 {
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' {
			lut[c] = 1
		}
	}
	return lut
}

identity_class_lut :: proc() -> [256]u8 {
	lut: [256]u8
	for c in 0..<256 { lut[c] = u8(c) }
	return lut
}

ascii_fold_class_lut :: proc() -> [256]u8 {
	lut := identity_class_lut()
	for c in 'A'..='Z' { lut[c] = u8(c) + 32 }
	return lut
}

// ---- Temporary Trie & XOR Double-Wing Placer ----

Trie_Edge :: struct {
	label: u8,
	child: u32,
}

Trie_Node :: struct {
	edges:       [dynamic]Trie_Edge,
	term_id:     u32,
	term_rule:   Boundary_Rule,
	depth:       u16,
	parent_byte: u8,
	fail:        u32,
	dict:        u32,
	in_fail_deg: u32,
	compressed:  bool,
	tail_idx:    u32,
}

trie_goto :: #force_inline proc "contextless" (nodes: []Trie_Node, s: u32, b: u8) -> (u32, bool) {
	edges := nodes[s].edges
	lo := 0
	hi := len(edges)
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		lb := edges[mid].label
		if b < lb {
			hi = mid
		} else if b > lb {
			lo = mid + 1
		} else {
			return edges[mid].child, true
		}
	}
	return 0, false
}

trie_insert_edge :: proc(nodes: []Trie_Node, s: u32, b: u8, child: u32) {
	edges := &nodes[s].edges
	lo := 0
	hi := len(edges^)
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		if edges[mid].label < b { lo = mid + 1 } else { hi = mid }
	}
	resize(edges, len(edges^) + 1)
	for j := len(edges^) - 1; j > lo; j -= 1 {
		edges[j] = edges[j - 1]
	}
	edges[lo] = Trie_Edge{label = b, child = child}
}

xor_permute_256 :: #force_inline proc "contextless" (w_in: [4]u64, c: u8) -> [4]u64 {
	@(static, rodata) MASKS := [6]u64{
		0x5555_5555_5555_5555,
		0x3333_3333_3333_3333,
		0x0F0F_0F0F_0F0F_0F0F,
		0x00FF_00FF_00FF_00FF,
		0x0000_FFFF_0000_FFFF,
		0x0000_0000_FFFF_FFFF,
	}
	w := w_in
	for j in u32(0)..<6 {
		if ((c >> j) & 1) != 0 {
			m := MASKS[j]
			sh := uint(1) << j
			for k in 0..<4 {
				w[k] = ((w[k] & m) << sh) | ((w[k] >> sh) & m)
			}
		}
	}
	if ((c >> 6) & 1) != 0 {
		w[0], w[1] = w[1], w[0]
		w[2], w[3] = w[3], w[2]
	}
	if ((c >> 7) & 1) != 0 {
		w[0], w[2] = w[2], w[0]
		w[1], w[3] = w[3], w[1]
	}
	return w
}

DW_Placer :: struct {
	occ:        [dynamic][4]u64,
	bused:      [dynamic][4]u64,
	free_cnt:   [dynamic]u16,
	open:       [dynamic]int,
	cursor:     int,
	max_blocks: int,
}

dw_placer_init :: proc(max_blocks: int) -> DW_Placer {
	p := DW_Placer{
		occ        = make([dynamic][4]u64, 1, 64),
		bused      = make([dynamic][4]u64, 1, 64),
		free_cnt   = make([dynamic]u16, 1, 64),
		open       = make([dynamic]int, 0, 64),
		cursor     = 0,
		max_blocks = max_blocks,
	}
	p.occ[0] = [4]u64{max(u64), max(u64), max(u64), max(u64)} // Block 0 reserved (ROOT lives at slot 0)
	return p
}

dw_placer_destroy :: proc(p: ^DW_Placer) {
	delete(p.occ)
	delete(p.bused)
	delete(p.free_cnt)
	delete(p.open)
	p^ = {}
}

dw_open_block :: proc(p: ^DW_Placer) -> (int, bool) {
	if len(p.occ) >= p.max_blocks { return 0, false }
	blk := len(p.occ)
	append(&p.occ, [4]u64{0, 0, 0, 0})
	append(&p.bused, [4]u64{0, 0, 0, 0})
	append(&p.free_cnt, u16(BLOCK_SLOTS))
	append(&p.open, blk)
	return blk, true
}

dw_search :: proc(p: ^DW_Placer, labels: []u8) -> (u32, bool) {
	if len(p.open) == 0 { return 0, false }
	need := u16(len(labels))
	probes := min(OPEN_PROBES, len(p.open))
	n_open := len(p.open)
	for off in 0..<probes {
		idx := (p.cursor + off) % n_open
		blk := p.open[idx]
		if p.free_cnt[blk] < need { continue }
		b := p.bused[blk]
		admissible := [4]u64{~b[0], ~b[1], ~b[2], ~b[3]}
		o := p.occ[blk]
		for c in labels {
			perm := xor_permute_256(o, c)
			admissible[0] &~= perm[0]
			admissible[1] &~= perm[1]
			admissible[2] &~= perm[2]
			admissible[3] &~= perm[3]
			if (admissible[0] | admissible[1] | admissible[2] | admissible[3]) == 0 { break }
		}
		for w in 0..<4 {
			if admissible[w] != 0 {
				bit := int(bits.trailing_zeros(admissible[w]))
				low := w * 64 + bit
				p.cursor = idx
				return u32(blk * BLOCK_SLOTS + low), true
			}
		}
	}
	return 0, false
}

dw_commit :: proc(p: ^DW_Placer, base: u32, labels: []u8) {
	blk := int(base) / BLOCK_SLOTS
	low := int(base) % BLOCK_SLOTS
	p.bused[blk][low >> 6] |= u64(1) << uint(low & 63)
	for c in labels {
		slot := low ~ int(c)
		p.occ[blk][slot >> 6] |= u64(1) << uint(slot & 63)
		p.free_cnt[blk] -= 1
	}
	if p.free_cnt[blk] == 0 {
		if p.cursor < len(p.open) && p.open[p.cursor] == blk {
			ordered_remove(&p.open, p.cursor)
			if len(p.open) == 0 { p.cursor = 0 } else { p.cursor %= len(p.open) }
		} else {
			for oi in 0..<len(p.open) {
				if p.open[oi] == blk {
					ordered_remove(&p.open, oi)
					if oi < p.cursor { p.cursor -= 1 }
					if len(p.open) == 0 { p.cursor = 0 } else { p.cursor %= len(p.open) }
					break
				}
			}
		}
	}
}

dw_place :: proc(p: ^DW_Placer, labels: []u8) -> (u32, bool) {
	if len(labels) == 0 { return 0, true }
	if base, ok := dw_search(p, labels); ok {
		dw_commit(p, base, labels)
		return base, true
	}
	blk, ok := dw_open_block(p)
	if !ok { return 0, false }
	p.cursor = len(p.open) - 1
	base := u32(blk * BLOCK_SLOTS)
	dw_commit(p, base, labels)
	return base, true
}

// ---- Builder ----

build_automaton :: proc(
	patterns: []Pattern,
	limits:   Limits = DEFAULT_LIMITS,
	opts:     Build_Options = DEFAULT_BUILD_OPTIONS,
) -> (Automaton, Build_Error) {
	a: Automaton
	max_pat_bytes := min(limits.max_pattern_bytes, HARD_MAX_PAT_BYTES)

	if opts.custom_class_lut != nil {
		a.class_lut = opts.custom_class_lut^
	} else if opts.ascii_case_fold {
		a.class_lut = ascii_fold_class_lut()
	} else {
		a.class_lut = identity_class_lut()
	}
	a.class_identity = true
	for i in 0..<256 {
		if a.class_lut[i] != u8(i) { a.class_identity = false; break }
	}
	a.word_lut = opts.custom_word_lut^ if opts.custom_word_lut != nil else default_word_lut()

	if len(patterns) > limits.max_patterns {
		return {}, Build_Error{status = .Too_Many_Patterns, value = len(patterns), limit = limits.max_patterns}
	}

	total_bytes := 0
	for pat, idx in patterns {
		if len(pat.bytes) == 0 {
			return {}, Build_Error{status = .Empty_Pattern, index = idx}
		}
		if len(pat.bytes) > max_pat_bytes {
			return {}, Build_Error{status = .Pattern_Too_Long, index = idx, value = len(pat.bytes), limit = max_pat_bytes}
		}
		if pat.id == NONE {
			return {}, Build_Error{status = .Identifier_Reserved, index = idx}
		}
		if pat.rule != .None { a.has_boundaries = true }
		total_bytes += len(pat.bytes)
		if total_bytes > limits.max_total_pattern_bytes {
			return {}, Build_Error{status = .Total_Pattern_Bytes_Exceeded, value = total_bytes, limit = limits.max_total_pattern_bytes}
		}
	}

	a.pattern_count = u32(len(patterns))
	if len(patterns) == 0 {
		a.dense_states = 1
		a.dense_base = 1
		a.tail_base = 2
		a.root_state = 1
		a.dense_rows = make([]u32, 256)
		for i in 0..<256 { a.dense_rows[i] = 1 }
		a.dense_depths = make([]u8, 1)
		a.dense_out = make([]u32, 1)
		a.dense_out[0] = NONE
		a.dw_slots = make([]DW_Slot, 1)
		a.slot_depths = make([]u16, 1)
		a.slot_out = make([]u32, 1)
		a.slot_out[0] = NONE
		return a, {}
	}

	// Build temporary trie + duplicate detection on class-folded bytes
	nodes := make([dynamic]Trie_Node, 1, max(16, min(total_bytes + 1, 1 << 16)))
	defer {
		for &nd in nodes { delete(nd.edges) }
		delete(nodes)
	}
	nodes[0] = Trie_Node{term_id = NONE, dict = NONE}

	seen_end := make(map[u32]int, len(patterns))
	defer delete(seen_end)

	min_len := u16(max(u16))
	max_len := u16(0)

	for pat, idx in patterns {
		plen := u16(len(pat.bytes))
		if plen < min_len { min_len = plen }
		if plen > max_len { max_len = plen }

		cur := ROOT_TRIE
		for raw_b in pat.bytes {
			b := a.class_lut[raw_b]
			nxt, ok := trie_goto(nodes[:], cur, b)
			if !ok {
				if len(nodes) >= limits.max_states {
					return {}, Build_Error{status = .State_Limit_Exceeded, limit = limits.max_states}
				}
				nxt = u32(len(nodes))
				append(&nodes, Trie_Node{
					term_id     = NONE,
					dict        = NONE,
					depth       = nodes[cur].depth + 1,
					parent_byte = b,
				})
				trie_insert_edge(nodes[:], cur, b, nxt)
			}
			cur = nxt
		}
		if first_idx, dup := seen_end[cur]; dup {
			return {}, Build_Error{status = .Duplicate_Pattern, index = idx, first = first_idx}
		}
		seen_end[cur] = idx
		nodes[cur].term_id = pat.id
		nodes[cur].term_rule = pat.rule
	}

	a.min_pattern_len = min_len
	a.max_pattern_len = max_len

	// BFS order & failure / dictionary links over full trie
	n_nodes := len(nodes)
	bfs := make([dynamic]u32, 0, n_nodes)
	defer delete(bfs)
	append(&bfs, ROOT_TRIE)
	bh := 0
	for bh < len(bfs) {
		u := bfs[bh]
		bh += 1
		for e in nodes[u].edges {
			append(&bfs, e.child)
		}
	}

	for u in bfs {
		for e in nodes[u].edges {
			f := ROOT_TRIE
			if u != ROOT_TRIE {
				cand := nodes[u].fail
				for {
					if tgt, ok := trie_goto(nodes[:], cand, e.label); ok {
						f = tgt
						break
					}
					if cand == ROOT_TRIE {
						f = ROOT_TRIE
						break
					}
					cand = nodes[cand].fail
				}
			}
			nodes[e.child].fail = f
			if f != ROOT_TRIE { nodes[f].in_fail_deg += 1 }
			nodes[e.child].dict = f if nodes[f].term_id != NONE else nodes[f].dict
		}
	}

	// ---- Strict-O(N) Radix Tail Compression Extraction ----
	// Compress chain v_1 -> ... -> v_k (k >= 2) under u iff:
	//   1) v_1..v_{k-1} each have out_degree == 1, term_id == NONE; v_k has out_degree == 0, term_id != NONE.
	//   2) in_fail_deg == 0 for ALL v_1..v_k.
	//   3) dict == NONE for ALL v_1..v_{k-1}.
	//   4) fail[v_m] == ROOT or fail[v_m] == dense_root[tail[m-1]] for ALL v_1..v_{k-1}.
	dense_root_child: [256]u32
	for e in nodes[ROOT_TRIE].edges { dense_root_child[e.label] = e.child }

	tail_recs := make([dynamic]Tail_Record, 0, 256)
	tail_pool := make([dynamic]u8, 0, 4096)
	chain_buf := make([dynamic]u32, 0, max_pat_bytes)
	defer delete(chain_buf)

	for u in bfs {
		if nodes[u].compressed { continue }
		for ei in 0..<len(nodes[u].edges) {
			v1 := nodes[u].edges[ei].child
			if nodes[v1].compressed { continue }
			clear(&chain_buf)
			cur := v1
			valid_tail := false
			for {
				if nodes[cur].in_fail_deg != 0 { break }
				if len(nodes[cur].edges) == 0 {
					if nodes[cur].term_id != NONE && len(chain_buf) >= 1 {
						append(&chain_buf, cur)
						valid_tail = true
					}
					break
				}
				if len(nodes[cur].edges) != 1 || nodes[cur].term_id != NONE || nodes[cur].dict != NONE {
					break
				}
				expected_fail := dense_root_child[nodes[cur].parent_byte]
				if nodes[cur].fail != expected_fail {
					break
				}
				append(&chain_buf, cur)
				cur = nodes[cur].edges[0].child
			}

			if valid_tail && len(chain_buf) >= 2 {
				tidx := u32(len(tail_recs))
				poff := u32(len(tail_pool))
				for vm in chain_buf {
					nodes[vm].compressed = true
					append(&tail_pool, nodes[vm].parent_byte)
				}
				// Mark edge child v1 with tail_idx; keep u.edges[ei].child pointing to v1 with v1.compressed == true
				vk := chain_buf[len(chain_buf) - 1]
				nodes[v1].tail_idx = tidx
				append(&tail_recs, Tail_Record{
					pool_off  = poff,
					tail_len  = u16(len(chain_buf)),
					total_len = nodes[vk].depth,
					term_id   = nodes[vk].term_id,
					end_fail  = nodes[vk].fail,  // Resolved to tagged ID below
					dict_next = nodes[vk].dict,  // Resolved to outputs index below
					rule      = nodes[vk].term_rule,
				})
			}
		}
	}

	// Retain ONLY non-compressed core trie nodes for Double-Wing + Dense tables
	core_bfs := make([dynamic]u32, 0, n_nodes)
	defer delete(core_bfs)
	for u in bfs {
		if !nodes[u].compressed {
			append(&core_bfs, u)
		}
	}

	// Shallow dense rows cover core_bfs prefix of depth <= DENSE_MAX_DEPTH (up to DENSE_CAP_STATES)
	want_dense := 0
	for u in core_bfs {
		if int(nodes[u].depth) > DENSE_MAX_DEPTH || want_dense >= DENSE_CAP_STATES { break }
		want_dense += 1
	}
	dense_id := make([]u32, n_nodes)
	defer delete(dense_id)
	for i in 0..<n_nodes { dense_id[i] = NONE }
	for di in 0..<want_dense {
		dense_id[core_bfs[di]] = u32(di)
	}

	// Place remaining non-compressed nodes that have >= 1 active edge (or whose edge points to a tail) into Double-Wing!
	max_blocks := min(len(core_bfs) + 64, (1 << 24) / BLOCK_SLOTS)
	placer := dw_placer_init(max_blocks)
	defer dw_placer_destroy(&placer)

	node_slot := make([]u32, n_nodes)
	defer delete(node_slot)
	for i in 0..<n_nodes { node_slot[i] = NONE }
	node_slot[ROOT_TRIE] = 0

	node_base := make([]u32, n_nodes)
	defer delete(node_base)

	edge_bytes := make([dynamic]u8, 0, 256)
	defer delete(edge_bytes)

	for u in core_bfs {
		if len(nodes[u].edges) == 0 { continue }
		clear(&edge_bytes)
		for e in nodes[u].edges { append(&edge_bytes, e.label) }
		base, ok := dw_place(&placer, edge_bytes[:])
		if !ok {
			return {}, Build_Error{status = .Packing_Exhausted, limit = max_blocks}
		}
		node_base[u] = base
		for e in nodes[u].edges {
			c := e.child
			if !nodes[c].compressed {
				node_slot[c] = base ~ u32(e.label)
			}
		}
	}

	total_slots := len(placer.occ) * BLOCK_SLOTS
	if total_slots == 0 { total_slots = BLOCK_SLOTS }
	if total_slots + want_dense >= int(FAIL_MASK) {
		return {}, Build_Error{status = .State_Limit_Exceeded, limit = int(FAIL_MASK)}
	}

	a.dense_states = u32(want_dense)
	a.dense_base = u32(total_slots)
	a.tail_base = a.dense_base + a.dense_states
	a.root_state = a.dense_base

	// Helper: resolve any uncompressed core trie node `q` to its tagged scan state (`< tail_base`)
	core_tagged :: #force_inline proc "contextless" (q: u32, dense_id, node_slot: []u32, dense_base: u32) -> u32 {
		if dense_id[q] != NONE { return dense_base + dense_id[q] }
		return node_slot[q]
	}

	a.dw_slots = make([]DW_Slot, total_slots)
	a.slot_depths = make([]u16, total_slots)
	a.slot_out = make([]u32, total_slots)
	for i in 0..<total_slots { a.slot_out[i] = NONE }

	// Populate State_Output table for all terminal/dict-bearing core states
	outputs := make([dynamic]State_Output, 0, len(patterns) + 64)
	core_out_idx := make([]u32, n_nodes)
	defer delete(core_out_idx)
	for i in 0..<n_nodes { core_out_idx[i] = NONE }

	for u in core_bfs {
		if nodes[u].term_id != NONE || nodes[u].dict != NONE {
			// Walk to first terminal (u itself if terminal, else nodes[u].dict!)
			head_node := u if nodes[u].term_id != NONE else nodes[u].dict
			if head_node != NONE {
				oi := u32(len(outputs))
				core_out_idx[u] = oi
				nxt_dict_node := nodes[head_node].dict
				append(&outputs, State_Output{
					depth     = nodes[u].depth,
					head_len  = nodes[head_node].depth,
					head_id   = nodes[head_node].term_id,
					dict_next = nxt_dict_node, // Resolved in second pass below
					rule      = nodes[head_node].term_rule,
				})
			}
		}
	}
	for &so in outputs {
		if so.dict_next != NONE {
			so.dict_next = core_out_idx[so.dict_next]
		}
	}

	// Populate DW_Slots
	root_base := node_base[ROOT_TRIE]
	a.dw_slots[0] = DW_Slot{
		base_word = (root_base & BASE_MASK),
		fail_word = a.root_state & FAIL_MASK,
	}
	for u in core_bfs {
		us := node_slot[u]
		if us != NONE {
			has_out := core_out_idx[u] != NONE
			f_tag := core_tagged(nodes[u].fail, dense_id, node_slot, a.dense_base)
			if u != ROOT_TRIE {
				a.dw_slots[us].base_word = (node_base[u] & BASE_MASK) | SLOT_CHILD_BIT | (SLOT_OUT_BIT if has_out else 0)
				a.dw_slots[us].fail_word = (f_tag & FAIL_MASK) | (u32(nodes[u].parent_byte) << 24)
			} else if has_out {
				a.dw_slots[0].base_word |= SLOT_OUT_BIT
			}
			a.slot_depths[us] = nodes[u].depth
			a.slot_out[us] = core_out_idx[u]
		}
		// Mark compressed tail child slots in DW_Slot!
		if len(nodes[u].edges) > 0 {
			ub := node_base[u]
			for e in nodes[u].edges {
				if nodes[e.child].compressed {
					ts := ub ~ u32(e.label)
					tidx := nodes[e.child].tail_idx
					a.dw_slots[ts].base_word = (tidx & BASE_MASK) | SLOT_CHILD_BIT | SLOT_TAIL_BIT
					a.dw_slots[ts].fail_word = u32(e.label) << 24
				}
			}
		}
	}

	// Patch tail records' end_fail + dict_next
	for &tr in tail_recs {
		tr.end_fail = core_tagged(tr.end_fail, dense_id, node_slot, a.dense_base)
		if tr.dict_next != NONE {
			tr.dict_next = core_out_idx[tr.dict_next]
		}
	}
	// +16 bytes zero padding on tail_pool for safe SIMD loads
	resize(&tail_pool, len(tail_pool) + 16)
	a.tail_records = tail_recs[:]
	a.tail_pool = tail_pool[:]
	a.outputs = outputs[:]

	// Fill shallow dense rows (`0 ..< want_dense`), resolving tail transitions and fallback via BFS order!
	a.dense_rows = make([]u32, want_dense * 256)
	a.dense_depths = make([]u8, want_dense)
	a.dense_out = make([]u32, want_dense)
	for di in 0..<want_dense {
		u := core_bfs[di]
		a.dense_depths[di] = u8(nodes[u].depth)
		a.dense_out[di] = core_out_idx[u]

		row_off := di * 256
		fail_u := nodes[u].fail
		fail_row := int(dense_id[fail_u]) * 256 // Guaranteed dense since depth(fail) <= depth(u) - 1!

		for c in 0..<256 {
			if tgt, ok := trie_goto(nodes[:], u, u8(c)); ok {
				if nodes[tgt].compressed {
					a.dense_rows[row_off + c] = a.tail_base + nodes[tgt].tail_idx
				} else {
					a.dense_rows[row_off + c] = core_tagged(tgt, dense_id, node_slot, a.dense_base)
				}
			} else if u == ROOT_TRIE {
				a.dense_rows[row_off + c] = a.root_state
			} else {
				a.dense_rows[row_off + c] = a.dense_rows[fail_row + c]
			}
		}
	}

	// ---- Build 8 KiB L1 Root Bigram Filter ----
	if opts.enable_bigram {
		for pat in patterns {
			b0 := a.class_lut[pat.bytes[0]]
			if len(pat.bytes) == 1 {
				for b1 in 0..<256 {
					idx := (u32(b0) << 8) | u32(b1)
					a.bigram_filter[idx >> 6] |= u64(1) << uint(idx & 63)
				}
			} else {
				b1 := a.class_lut[pat.bytes[1]]
				idx := (u32(b0) << 8) | u32(b1)
				a.bigram_filter[idx >> 6] |= u64(1) << uint(idx & 63)
			}
		}
		set_bits := 0
		for w in a.bigram_filter { set_bits += int(bits.count_ones(w)) }
		// Auto-disable if saturated above 70% density (45,875 / 65,536 bigrams)
		a.use_bigram = set_bits < 45_875
	}

	// ---- Build Adaptive AVX2 Slim Teddy Prefilter (when <= 256 patterns and min_len >= 2) ----
	if opts.enable_teddy && a.pattern_count <= 256 && a.min_pattern_len >= 2 {
		a.teddy.active = true
		a.teddy.fingerprint_len = 2 // 2-byte Slim Teddy (fast 8-bucket nibble intersection)
		for pat, pi in patterns {
			bucket_bit := u8(1) << u8(pi & 7)
			for k in 0..<2 {
				fc := a.class_lut[pat.bytes[k]]
				// Populate masks for EVERY raw byte mapping to fc (supports both raw & ASCII-folded Teddy!)
				for raw_c in 0..<256 {
					if a.class_lut[raw_c] == fc {
						lo := raw_c & 0x0F
						hi := (raw_c >> 4) & 0x0F
						a.teddy.lo_masks[k][lo]      |= bucket_bit
						a.teddy.lo_masks[k][16 + lo] |= bucket_bit
						a.teddy.hi_masks[k][hi]      |= bucket_bit
						a.teddy.hi_masks[k][16 + hi] |= bucket_bit
					}
				}
			}
		}
	}

	return a, {}
}

// Step automaton 1 byte forward. If result >= a.tail_base, caller handles compressed Tail_Record!
ac_step :: #force_inline proc "contextless" (a: ^Automaton, state_in: u32, fc: u8) -> u32 {
	s := state_in
	if s >= a.dense_base {
		return a.dense_rows[(int(s - a.dense_base) << 8) | int(fc)]
	}
	for {
		word := a.dw_slots[s].base_word
		t := (word & BASE_MASK) ~ u32(fc)
		cand := a.dw_slots[t]
		if ((cand.base_word & SLOT_CHILD_BIT) != 0) && ((cand.fail_word >> 24) == u32(fc)) {
			if (cand.base_word & SLOT_TAIL_BIT) != 0 {
				return a.tail_base + (cand.base_word & BASE_MASK)
			}
			return t
		}
		s = a.dw_slots[s].fail_word & FAIL_MASK
		if s >= a.dense_base {
			return a.dense_rows[(int(s - a.dense_base) << 8) | int(fc)]
		}
	}
}

ac_depth_of :: #force_inline proc "contextless" (a: ^Automaton, s: u32) -> u16 {
	if s >= a.dense_base {
		return u16(a.dense_depths[s - a.dense_base])
	}
	return a.slot_depths[s]
}

ac_out_of :: #force_inline proc "contextless" (a: ^Automaton, s: u32) -> u32 {
	if s >= a.dense_base {
		return a.dense_out[s - a.dense_base]
	}
	if (a.dw_slots[s].base_word & SLOT_OUT_BIT) == 0 { return NONE }
	return a.slot_out[s]
}

// Fast compressed tail comparison starting at offset j = 1 (byte 0 already matched the entering transition!).
// Returns (matched_all, mismatch_offset_j): if !matched_all, haystack reached EOF at n or mismatched at pos + j!
ac_match_tail :: #force_inline proc "contextless" (
	a:        ^Automaton,
	tr:       ^Tail_Record,
	haystack: []u8,
	pos:      int,
) -> (matched: bool, j_stop: int) {
	k := int(tr.tail_len)
	n := len(haystack)
	limit := min(k, n - pos)
	tbytes := a.tail_pool[tr.pool_off:]

	if a.class_identity {
		j := 1
		for j + 8 <= limit {
			h_w := (^u64)(raw_data(haystack[pos + j:]))^
			t_w := (^u64)(raw_data(tbytes[j:]))^
			diff := h_w ~ t_w
			if diff != 0 {
				return false, j + int(bits.trailing_zeros(diff) >> 3)
			}
			j += 8
		}
		for j < limit {
			if haystack[pos + j] != tbytes[j] { return false, j }
			j += 1
		}
		return limit == k, limit
	}

	for j := 1; j < limit; j += 1 {
		if a.class_lut[haystack[pos + j]] != tbytes[j] {
			return false, j
		}
	}
	return limit == k, limit
}

// 32-byte SIMD Teddy candidate jump while in ROOT_STATE.
// Advances `pos` past guaranteed non-start positions!
teddy_skip_root :: #force_inline proc "contextless" (a: ^Automaton, haystack: []u8, pos_in: int) -> int {
	pos := pos_in
	n := len(haystack)
	lo0 := intrinsics_load_unaligned_u8x32(&a.teddy.lo_masks[0][0])
	hi0 := intrinsics_load_unaligned_u8x32(&a.teddy.hi_masks[0][0])
	lo1 := intrinsics_load_unaligned_u8x32(&a.teddy.lo_masks[1][0])
	hi1 := intrinsics_load_unaligned_u8x32(&a.teddy.hi_masks[1][0])
	mask_0f := (#simd[32]u8)(0x0F)
	zero := (#simd[32]u8)(0)

	for pos + 33 <= n {
		v0 := intrinsics_load_unaligned_u8x32(raw_data(haystack[pos:]))
		v1 := intrinsics_load_unaligned_u8x32(raw_data(haystack[pos + 1:]))
		c0 := simd.runtime_swizzle(lo0, v0 & mask_0f) & simd.runtime_swizzle(hi0, simd.shr(v0, 4))
		c1 := simd.runtime_swizzle(lo1, v1 & mask_0f) & simd.runtime_swizzle(hi1, simd.shr(v1, 4))
		hits := c0 & c1
		ne := simd.lanes_ne(hits, zero)
		m := transmute(u32)simd.extract_msbs(ne)
		if m != 0 {
			return pos + int(bits.trailing_zeros(m))
		}
		pos += 32
	}
	return pos
}

intrinsics_load_unaligned_u8x32 :: #force_inline proc "contextless" (p: ^u8) -> #simd[32]u8 {
	val: #simd[32]u8
	mem.copy(&val, p, 32)
	return val
}
