package dragonfly_x_a002

import "core:unicode/utf8"
import slp "kitsune_origin_slp:."

// Compressed scanning for automata that have word-boundary rules.
//
// A match is decided one byte late, once the byte after it is known, or at the end of the text. The byte
// before it comes from `hist`, which keeps only the bits the automaton can still ask about, so nodes that
// are reached in the same situation still share one memo entry.

SLP_WORD_MAX_PATTERN :: 127 // Longer patterns need more history than `hist` holds and use slp_scan_expanded.

SLP_Word_Cursor :: struct {
	state:    u32,
	tail_off: u32,    // Same meaning as SLP_AC_Cursor.tail_off
	pend:     u32,    // 0, or 1 + index of the tail record completed by the last byte
	hist:     [2]u64, // Bit i is set when the byte i places before the last one is a word byte
}

SLP_Word_Key :: struct {
	node: u32,
	cur:  SLP_Word_Cursor,
}

SLP_Word_Summary :: struct {
	end_cur:        SLP_Word_Cursor,
	expanded_bytes: u64,
	matches:        SLP_Word_Matches,
}

// Offsets are relative to the start of the node. A start is negative when the match began in an earlier node.
SLP_Word_Matches :: struct {
	count:       u64,
	first_start: i64,
	first_end:   u64,
	first_id:    u32,
}

@(private)
slp_word_flush :: proc "contextless" (a: ^Automaton, cur: ^SLP_Word_Cursor, end: u64, next_is_word: bool, m: ^SLP_Word_Matches) {
	accept :: #force_inline proc "contextless" (cur: ^SLP_Word_Cursor, end: u64, len: u16, id: u32, rule: Boundary_Rule, next_is_word: bool, m: ^SLP_Word_Matches) {
		if (rule == .Right_Word || rule == .Both_Word) && next_is_word { return }
		if (rule == .Left_Word || rule == .Both_Word) && (cur.hist[len >> 6] >> uint(len & 63)) & 1 != 0 { return }
		if m.count == 0 {
			m.first_start = i64(end) - i64(len)
			m.first_end = end
			m.first_id = id
		}
		m.count += 1
	}
	oi := NONE
	if cur.pend != 0 {
		tr := &a.tail_records[cur.pend - 1]
		accept(cur, end, tr.total_len, tr.term_id, tr.rule, next_is_word, m)
		oi = tr.dict_next
	} else if cur.tail_off == 0 {
		oi = ac_out_of(a, cur.state)
	}
	for oi != NONE {
		so := &a.outputs[oi]
		accept(cur, end, so.head_len, so.head_id, so.rule, next_is_word, m)
		oi = so.dict_next
	}
}

@(private)
slp_word_step :: proc "contextless" (a: ^Automaton, cur: ^SLP_Word_Cursor, raw: u8, pos: u64, m: ^SLP_Word_Matches) {
	is_word := a.word_lut[raw] != 0
	slp_word_flush(a, cur, pos, is_word, m)
	cur.pend = 0
	fc := raw if a.class_identity else a.class_lut[raw]

	stepped := false
	if cur.tail_off > 0 {
		tr := &a.tail_records[cur.state - a.tail_base]
		if fc == a.tail_pool[tr.pool_off + cur.tail_off] {
			cur.tail_off += 1
			if cur.tail_off == u32(tr.tail_len) {
				cur.pend = cur.state - a.tail_base + 1
				cur.state = tr.end_fail
				cur.tail_off = 0
			}
			stepped = true
		} else {
			cur.state = a.dense_rows[a.tail_pool[tr.pool_off + cur.tail_off - 1]]
			cur.tail_off = 0
		}
	}
	if !stepped {
		cur.state = ac_step(a, cur.state, fc)
		if cur.state >= a.tail_base { cur.tail_off = 1 }
	}

	reach: u32 // longest suffix of the text that a match can still start in
	if cur.tail_off > 0 {
		tr := &a.tail_records[cur.state - a.tail_base]
		reach = u32(tr.total_len) - u32(tr.tail_len) + cur.tail_off
	} else {
		reach = u32(ac_depth_of(a, cur.state))
		if cur.pend != 0 { reach = max(reach, u32(a.tail_records[cur.pend - 1].total_len)) }
	}
	hi := (cur.hist[1] << 1) | (cur.hist[0] >> 63)
	lo := (cur.hist[0] << 1) | (1 if is_word else 0)
	bits := reach + 1 // 1..=128
	if bits < 64 {
		lo &= (u64(1) << bits) - 1
		hi = 0
	} else if bits < 128 {
		hi &= (u64(1) << (bits - 64)) - 1
	}
	cur.hist = {lo, hi}
}

@(private)
slp_scan_ac_words :: proc(a: ^Automaton, in_dag: ^slp.SLP_DAG, in_root: u32) -> (rep: SLP_AC_Report, err: Scan_Error) {
	if a.max_pattern_len > SLP_WORD_MAX_PATTERN { return slp_scan_expanded(a, in_dag, in_root) }

	Frame :: struct {
		key:   SLP_Word_Key,
		stage: u8, // 0 = start, 1 = left child done, 2 = right child done
		left:  SLP_Word_Summary,
	}
	memo := make(map[SLP_Word_Key]SLP_Word_Summary, max(64, len(in_dag.nodes) * 2))
	defer delete(memo)
	stack := make([dynamic]Frame, 0, max(64, int(in_dag.nodes[in_root].depth) + 8))
	defer delete(stack)
	append(&stack, Frame{key = {node = in_root, cur = {state = a.root_state}}})

	ret: SLP_Word_Summary
	for len(stack) > 0 {
		f := &stack[len(stack) - 1]
		nd := &in_dag.nodes[f.key.node]
		switch f.stage {
		case 0:
			if val, ok := memo[f.key]; ok {
				rep.memo_hits += 1
				ret = val
				pop(&stack)
				continue
			}
			rep.memo_miss += 1
			if nd.kind == .Leaf {
				ret = SLP_Word_Summary{end_cur = f.key.cur}
				for r in nd.leaf_runes[:nd.leaf_len] {
					enc, n := utf8.encode_rune(r)
					for b in enc[:n] {
						slp_word_step(a, &ret.end_cur, b, ret.expanded_bytes, &ret.matches)
						ret.expanded_bytes += 1
					}
				}
				memo[f.key] = ret
				pop(&stack)
				continue
			}
			f.stage = 1
			append(&stack, Frame{key = {node = nd.left, cur = f.key.cur}})
		case 1:
			f.left = ret
			f.stage = 2
			append(&stack, Frame{key = {node = nd.right, cur = ret.end_cur}})
		case 2:
			l, r := f.left, ret
			ret = SLP_Word_Summary{end_cur = r.end_cur, expanded_bytes = l.expanded_bytes + r.expanded_bytes, matches = l.matches}
			if l.matches.count == 0 && r.matches.count > 0 {
				ret.matches = r.matches
				ret.matches.first_start += i64(l.expanded_bytes)
				ret.matches.first_end += l.expanded_bytes
			} else {
				ret.matches.count += r.matches.count
			}
			memo[f.key] = ret
			pop(&stack)
		}
	}

	slp_word_flush(a, &ret.end_cur, ret.expanded_bytes, false, &ret.matches)
	rep.expanded_bytes = ret.expanded_bytes
	rep.match_count = ret.matches.count
	rep.has_first_match = ret.matches.count > 0
	rep.first_match_start = u64(ret.matches.first_start)
	rep.first_match_end = ret.matches.first_end
	rep.first_match_id = ret.matches.first_id
	return rep, .None
}

// Expands the text and scans it directly. Used only for boundary rules with patterns over 127 bytes.
@(private)
slp_scan_expanded :: proc(a: ^Automaton, in_dag: ^slp.SLP_DAG, in_root: u32) -> (rep: SLP_AC_Report, err: Scan_Error) {
	if in_dag.nodes[in_root].expanded_len > MAX_INPUT_BYTES { return {}, .Input_Too_Large }
	text := make([dynamic]u8, 0, int(in_dag.nodes[in_root].expanded_len))
	defer delete(text)
	stack := make([dynamic]u32)
	defer delete(stack)
	append(&stack, in_root)
	for len(stack) > 0 {
		nd := &in_dag.nodes[pop(&stack)]
		if nd.kind == .Leaf {
			for r in nd.leaf_runes[:nd.leaf_len] {
				enc, n := utf8.encode_rune(r)
				append(&text, ..enc[:n])
			}
			if len(text) > MAX_INPUT_BYTES { return {}, .Input_Too_Large }
		} else {
			append(&stack, nd.right, nd.left)
		}
	}
	scan := scan_overlapping_single(a, text[:], UNLIMITED_BUDGET, proc(m: Match, user: rawptr) -> Control {
		rep := (^SLP_AC_Report)(user)
		if !rep.has_first_match {
			rep.has_first_match = true
			rep.first_match_start = u64(m.start)
			rep.first_match_end = u64(m.end)
			rep.first_match_id = m.id
		}
		return .Continue
	}, &rep) or_return
	rep.expanded_bytes = u64(len(text))
	rep.match_count = scan.matches
	return rep, .None
}
