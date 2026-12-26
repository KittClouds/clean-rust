package kitsune_trace_a002

import "core:math/bits"
import "core:mem"
import "core:slice"
import "core:strings"
import kitsune "kitsune_a002:."

Footprint_Oracle :: struct {
	fn:        proc(user_data: rawptr, r: rune) -> Footprint,
	user_data: rawptr,
}

eval_footprint_oracle :: #force_inline proc(o: Footprint_Oracle, r: rune) -> Footprint {
	if o.fn == nil {
		// Default non-commuting resource 0 write if no independence oracle supplied
		return Footprint{writes = 1}
	}
	return o.fn(o.user_data, r)
}

Confluence_Status :: enum u8 {
	Confluent                = 0,
	State_Divergence         = 1, // later text is accepted differently, or gives different output
	Output_Divergence        = 2,
	Accept_Reject_Divergence = 3,
	Budget_Exceeded          = 4,
}

Confluence_Counterexample :: struct {
	state_id:  u32,
	minterm_a: u32,
	minterm_b: u32,
	witness_a: rune,
	witness_b: rune,
	reason:    Confluence_Status,
}

Confluence_Report :: struct {
	status:         Confluence_Status,
	states_checked: int,
	pairs_checked:  int, // pairs of letters whose outputs were compared
	counterexample: Confluence_Counterexample,
}

// ---- Diamond confluence ----
//
// Two neighbouring letters may be swapped when their input footprints do not conflict. The program is
// confluent when no such swap can be noticed: the same texts are accepted and the outputs are equal
// up to swapping outputs that do not conflict either.
//
// The check runs on the transition table that lazy_trace_transduce uses. A minterm is a set of letters the
// table treats alike, but the oracles may still tell them apart. So each minterm is split into classes of
// letters with equal footprints, for the letter itself and for every shifted copy of it that can be output.
// Pairs inside one minterm count as well.
//
// `.Confluent` is a proof for the given oracles, which must return the same footprint for the same letter.
// Accept_Reject_Divergence and Output_Divergence are always real. State_Divergence is cautious: it also
// covers programs whose two orders give their output at different steps and even out later.

@(private = "file")
Step :: struct {
	next: i32, // -1: no text is accepted from there
	word: u32, // index into Checker.words
}

@(private = "file")
Letter_Class :: struct {
	fp:      Footprint,
	letters: [dynamic]rune,
}

@(private = "file")
Swap :: struct {
	mi, mj:          u32,
	a, ab, b, ba: u32, // words: a first then b, and b first then a
}

@(private = "file")
Letter_Pair :: struct {
	a, b: rune,
	ok:   bool,
}

@(private = "file")
Checker :: struct {
	in_oracle:  Footprint_Oracle,
	out_oracle: Footprint_Oracle,
	words:      [dynamic][]kitsune.Out_Piece,
	word_ids:   map[string]u32,
	steps:      []Step,
	classes:    [][dynamic]Letter_Class, // for each minterm
	safe:       map[Swap]bool,           // swaps already shown to be harmless
	swappable:  map[[2]int]Letter_Pair,  // answers of find_swappable
	pairs:      int,
	work:       int,
	max_work:   int,
}

@(private = "file")
intern_word :: proc(c: ^Checker, word: []kitsune.Out_Piece) -> u32 {
	key := string(slice.to_bytes(word))
	if id, ok := c.word_ids[key]; ok { return id }
	owned := slice.clone(word)
	id := u32(len(c.words))
	append(&c.words, owned)
	c.word_ids[string(slice.to_bytes(owned))] = id
	return id
}

@(private = "file")
step_word :: proc(c: ^Checker, g: ^kitsune.Lazy_sFT, tr: kitsune.Lazy_Trans, single: bool, letter: rune, buf: ^[dynamic]kitsune.Out_Piece) -> u32 {
	clear(buf)
	s, n := int(tr.const_start), int(tr.const_len)
	switch tr.out_kind {
	case .Drop:
	case .Echo, .Offset:
		append(buf, kitsune.Out_Piece{rel = true, value = tr.delta})
	case .Constant:
		for ch in g.const_pool[s:][:n] { append(buf, kitsune.Out_Piece{value = i32(ch)}) }
	case .Template:
		append(buf, ..g.tmpl_pool[s:][:n])
	}
	// With a single letter, a copy of it and the same letter written as a constant are the same output.
	if single {
		for &p in buf { if p.rel { p = {value = i32(letter) + p.value} } }
	}
	return intern_word(c, buf[:])
}

// Gives two states the same number when they accept the same texts with the same output at every step.
@(private = "file")
state_blocks :: proc(c: ^Checker, g: ^kitsune.Lazy_sFT) -> []u32 {
	n, M := len(g.states), g.num_minterms
	block, next := make([]u32, n), make([]u32, n)
	defer delete(next)
	ids := make(map[string]u32)
	key := make([dynamic]u32)
	defer { delete(ids); delete(key) }
	count := 0
	for {
		// The keys are copied into one arena for each round.
		arena: mem.Dynamic_Arena
		mem.dynamic_arena_init(&arena)
		defer mem.dynamic_arena_destroy(&arena)
		clear(&ids)
		for s in 0 ..< n {
			clear(&key)
			append(&key, block[s], u32(g.state_final[s]))
			if g.state_final[s] {
				fs := int(g.state_final_start[s])
				append(&key, g.state_final_len[s])
				for ch in g.const_pool[fs:][:int(g.state_final_len[s])] { append(&key, u32(ch)) }
			}
			for st in c.steps[s * M:][:M] {
				if st.next < 0 { append(&key, max(u32)) } else { append(&key, st.word, block[st.next]) }
			}
			k := string(slice.to_bytes(key[:]))
			id, ok := ids[k]
			if !ok {
				id = u32(len(ids))
				ids[strings.clone(k, mem.dynamic_arena_allocator(&arena))] = id
			}
			next[s] = id
		}
		copy(block, next)
		if len(ids) == count { return block }
		count = len(ids)
	}
}

@(private = "file")
footprint_hash :: proc(h: u64, f: Footprint) -> u64 {
	h := h
	mix :: proc(h: ^u64, v: u64) { h^ = (h^ ~ v) * 0x9e37_79b9_7f4a_7c15; h^ ~= h^ >> 29 }
	mix(&h, f.reads)
	mix(&h, f.writes)
	mix(&h, u64(len(f.ext_reads)) << 32 | u64(len(f.ext_writes)))
	for id in f.ext_reads { mix(&h, id) }
	for id in f.ext_writes { mix(&h, id) }
	return h
}

// Splits the letters of one minterm by the footprints of the letter and of its copies shifted by `deltas`.
@(private = "file")
split_minterm :: proc(c: ^Checker, ranges: []kitsune.Char_Range, deltas: []i32) -> (classes: [dynamic]Letter_Class) {
	k := len(deltas) + 1
	sigs := make([dynamic]Footprint) // k for each class
	by_hash := make(map[u64][dynamic]u32)
	cur := make([]Footprint, k)
	defer {
		for f, i in sigs { if i % k != 0 { f := f; footprint_destroy(&f) } } // the first is kept in the class
		for _, &list in by_hash { delete(list) }
		delete(sigs); delete(by_hash); delete(cur)
	}
	same :: proc(a, b: []Footprint) -> bool {
		for f, i in a { if !footprint_equals(f, b[i]) { return false } }
		return true
	}
	last := -1
	for rg in ranges {
		for r := rg.lo; r <= rg.hi; r += 1 {
			c.work += k
			cur[0] = eval_footprint_oracle(c.in_oracle, r)
			for d, i in deltas { cur[i + 1] = eval_footprint_oracle(c.out_oracle, rune(i32(r) + d)) }
			found := last if last >= 0 && same(cur, sigs[last * k:][:k]) else -1
			if found < 0 {
				h := u64(1)
				for f in cur { h = footprint_hash(h, f) }
				if _, ok := by_hash[h]; !ok { by_hash[h] = make([dynamic]u32) }
				list := &by_hash[h]
				for id in list { if same(cur, sigs[int(id) * k:][:k]) { found = int(id); break } }
				if found < 0 {
					found = len(classes)
					append(list, u32(found))
					append(&classes, Letter_Class{fp = cur[0]})
					append(&sigs, ..cur)
					slice.zero(cur)
				}
			}
			for &f in cur { footprint_destroy(&f) }
			append(&classes[found].letters, r)
			last = found
		}
	}
	return classes
}

// Finds two different letters, one from each minterm, that may be swapped.
@(private = "file")
find_swappable :: proc(c: ^Checker, mi, mj: int) -> (res: Letter_Pair) {
	if known, ok := c.swappable[{mi, mj}]; ok { return known }
	defer c.swappable[{mi, mj}] = res
	for x, i in c.classes[mi] {
		for y, j in c.classes[mj] {
			if mi == mj && j < i { continue }
			c.work += 1
			if c.work > c.max_work { return }
			if footprints_conflict(x.fp, y.fp) { continue }
			if mi != mj || i != j { return {x.letters[0], y.letters[0], true} }
			if len(x.letters) > 1 { return {x.letters[0], x.letters[1], true} }
		}
	}
	return
}

// Are the outputs of "a then b" and "b then a" equal, up to swapping outputs that do not conflict?
@(private = "file")
same_output :: proc(c: ^Checker, sw: Swap, a, b: rune, out: ^[2][dynamic]rune, fps: ^[dynamic]Footprint) -> bool {
	write :: proc(out: ^[dynamic]rune, word: []kitsune.Out_Piece, r: rune) {
		for p in word { append(out, rune(i32(r) + p.value) if p.rel else rune(p.value)) }
	}
	clear(&out[0])
	clear(&out[1])
	write(&out[0], c.words[sw.a], a)
	write(&out[0], c.words[sw.ab], b)
	write(&out[1], c.words[sw.b], b)
	write(&out[1], c.words[sw.ba], a)
	if len(out[0]) != len(out[1]) { return false }
	if slice.equal(out[0][:], out[1][:]) { return true }

	// Take the letters of the first output one by one. Each must be next in the second one,
	// or be able to move past everything still in front of it.
	rest := &out[1]
	clear(fps)
	for r in rest { append(fps, eval_footprint_oracle(c.out_oracle, r)) }
	defer for &f in fps { footprint_destroy(&f) }
	for r in out[0] {
		at := -1
		for x, i in rest { if x == r { at = i; break } }
		if at < 0 { return false }
		for i in 0 ..< at { if footprints_conflict(fps[i], fps[at]) { return false } }
		footprint_destroy(&fps[at])
		ordered_remove(rest, at)
		ordered_remove(fps, at)
	}
	return true
}

// Checks one swap for every pair of letters it covers. Within two classes the footprints are fixed, so the
// answer can only depend on which outputs happen to be the same letter. A pair without such a coincidence
// therefore settles all the others; until one is found, the pairs are tried one by one.
@(private = "file")
check_swap :: proc(c: ^Checker, sw: Swap) -> (a, b: rune, ok: bool) {
	if sw in c.safe { return 0, 0, true }
	fixed, rel_a, rel_b := make([dynamic]i32), make([dynamic]i32), make([dynamic]i32)
	out := [2][dynamic]rune{make([dynamic]rune), make([dynamic]rune)}
	fps := make([dynamic]Footprint)
	defer { delete(fixed); delete(rel_a); delete(rel_b); delete(out[0]); delete(out[1]); delete(fps) }
	collect :: proc(word: []kitsune.Out_Piece, rel, fixed: ^[dynamic]i32) {
		for p in word {
			list := rel if p.rel else fixed
			if !slice.contains(list[:], p.value) { append(list, p.value) }
		}
	}
	collect(c.words[sw.a], &rel_a, &fixed)
	collect(c.words[sw.ba], &rel_a, &fixed)
	collect(c.words[sw.b], &rel_b, &fixed)
	collect(c.words[sw.ab], &rel_b, &fixed)
	meets :: proc(r: rune, rel, fixed: []i32) -> bool {
		for d in rel { if slice.contains(fixed, i32(r) + d) { return true } }
		return false
	}

	for x, i in c.classes[sw.mi] {
		for y, j in c.classes[sw.mj] {
			if sw.mi == sw.mj && j < i { continue }
			c.work += 1
			if c.work > c.max_work { return 0, 0, true } // the caller sees the spent budget
			if footprints_conflict(x.fp, y.fp) { continue }

			swapped := len(y.letters) < len(x.letters) // the smaller class goes in the outer loop
			outer, inner := x.letters[:], y.letters[:]
			rel_o, rel_i := rel_a[:], rel_b[:]
			if swapped { outer, inner, rel_o, rel_i = inner, outer, rel_i, rel_o }
			for o in outer {
				settled := false
				for n in inner {
					if o == n { continue }
					la, lb := o, n
					if swapped { la, lb = n, o }
					c.pairs += 1
					c.work += 1
					if c.work > c.max_work { return 0, 0, true }
					if !same_output(c, sw, la, lb, &out, &fps) { return la, lb, false }
					if meets(n, rel_i, fixed[:]) { continue }
					clash := false
					for d in rel_o { clash |= slice.contains(rel_i, i32(o) + d - i32(n)) }
					if !clash { settled = true; break }
				}
				if settled && !meets(o, rel_o, fixed[:]) { break }
			}
		}
	}
	c.safe[sw] = true
	return 0, 0, true
}

// Proves diamond confluence over all reachable states, for every letter. `max_states` limits the table and
// `max_work` the letters and pairs looked at; past either limit the answer is .Budget_Exceeded.
verify_diamond_confluence :: proc(
	u:          ^kitsune.Universe,
	root:       kitsune.Expr_Id,
	in_oracle:  Footprint_Oracle,
	out_oracle: Footprint_Oracle,
	max_states: int = 4096,
	max_work:   int = 20_000_000,
) -> (rep: Confluence_Report) {
	g := kitsune.lazy_sft_init(u, root)
	defer kitsune.lazy_sft_destroy(&g)
	M := g.num_minterms

	// 1. The whole transition table.
	for s := 0; s < len(g.states); s += 1 {
		for m in 0 ..< M {
			if g.delta[s * M + m].next_state == kitsune.LAZY_UNCOMPUTED { kitsune.lazy_fill_transition(u, &g, u32(s), m) }
		}
		if len(g.states) > max_states {
			return Confluence_Report{status = .Budget_Exceeded, states_checked = s + 1}
		}
	}
	n := len(g.states)

	c := Checker{in_oracle = in_oracle, out_oracle = out_oracle, max_work = max_work}
	c.steps = make([]Step, n * M)
	c.classes = make([][dynamic]Letter_Class, M)
	defer {
		for w in c.words { delete(w) }
		for &list in c.classes {
			for &cl in list { footprint_destroy(&cl.fp); delete(cl.letters) }
			delete(list)
		}
		delete(c.words); delete(c.word_ids); delete(c.steps); delete(c.classes); delete(c.safe); delete(c.swappable)
	}

	// 2. States from which some text is accepted. Going anywhere else counts as rejecting.
	useful := make([]bool, n)
	defer delete(useful)
	{
		from := make([][dynamic]u32, n)
		todo := make([dynamic]u32)
		defer {
			for l in from { delete(l) }
			delete(from); delete(todo)
		}
		for s in 0 ..< n {
			for tr in g.delta[s * M:][:M] { if tr.next_state != kitsune.LAZY_DEAD { append(&from[tr.next_state], u32(s)) } }
			if g.state_final[s] { useful[s] = true; append(&todo, u32(s)) }
		}
		for len(todo) > 0 {
			for p in from[pop(&todo)] { if !useful[p] { useful[p] = true; append(&todo, p) } }
		}
	}

	// 3. Outputs as words over "this letter plus d" and fixed letters, then classes of letters and of states.
	buf := make([dynamic]kitsune.Out_Piece)
	deltas := make([dynamic]i32)
	defer { delete(buf); delete(deltas) }
	for m in 0 ..< M {
		ranges := g.minterms[m].pred.ranges
		single := len(ranges) == 1 && ranges[0].lo == ranges[0].hi
		live := false
		clear(&deltas)
		for s in 0 ..< n {
			tr := g.delta[s * M + m]
			st := &c.steps[s * M + m]
			st.next = -1
			if tr.next_state == kitsune.LAZY_DEAD || !useful[tr.next_state] { continue }
			live = true
			st^ = {next = i32(tr.next_state), word = step_word(&c, &g, tr, single, ranges[0].lo, &buf)}
			for p in c.words[st.word] { if p.rel && !slice.contains(deltas[:], p.value) { append(&deltas, p.value) } }
		}
		if live { c.classes[m] = split_minterm(&c, ranges, deltas[:]) }
	}
	block := state_blocks(&c, &g)
	defer delete(block)

	// 4. Every swap in every state.
	for s in 0 ..< n {
		if !useful[s] { continue }
		for mi in 0 ..< M {
			for mj in mi ..< M {
				after :: proc(c: ^Checker, M: int, st: Step, m: int) -> Step { return c.steps[int(st.next) * M + m] if st.next >= 0 else {next = -1} }
				a, b := c.steps[s * M + mi], c.steps[s * M + mj]
				ab, ba := after(&c, M, a, mj), after(&c, M, b, mi)
				if ab.next < 0 && ba.next < 0 { continue }

				status := Confluence_Status.Confluent
				ra, rb: rune
				if (ab.next < 0) != (ba.next < 0) {
					status = .Accept_Reject_Divergence
				} else if block[ab.next] != block[ba.next] {
					status = .State_Divergence
				}
				if status != .Confluent {
					found := find_swappable(&c, mi, mj)
					ra, rb = found.a, found.b
					if !found.ok { status = .Confluent }
				} else {
					ok: bool
					ra, rb, ok = check_swap(&c, Swap{u32(mi), u32(mj), a.word, ab.word, b.word, ba.word})
					if !ok { status = .Output_Divergence }
				}
				if status == .Confluent && c.work > c.max_work { status = .Budget_Exceeded }
				if status == .Confluent { continue }
				rep = Confluence_Report{status = status, states_checked = s + 1, pairs_checked = c.pairs}
				if status != .Budget_Exceeded {
					rep.counterexample = {state_id = u32(s), minterm_a = u32(mi), minterm_b = u32(mj), witness_a = ra, witness_b = rb, reason = status}
				}
				return rep
			}
		}
	}
	return Confluence_Report{status = .Confluent, states_checked = n, pairs_checked = c.pairs}
}

// ---- Tier 1: Verified Lazy Trace Transducer ----

Lazy_Trace_sFT :: struct {
	u:          ^kitsune.Universe,
	dfa:        kitsune.Lazy_sFT,
	in_oracle:  Footprint_Oracle,
	out_oracle: Footprint_Oracle,
	verified:   bool,
}

lazy_trace_init :: proc(
	u:          ^kitsune.Universe,
	root:       kitsune.Expr_Id,
	in_oracle:  Footprint_Oracle,
	out_oracle: Footprint_Oracle,
	max_states: int = 4096,
) -> (lt: Lazy_Trace_sFT, report: Confluence_Report) {
	report = verify_diamond_confluence(u, root, in_oracle, out_oracle, max_states)
	lt.u = u
	lt.dfa = kitsune.lazy_sft_init(u, root)
	lt.in_oracle = in_oracle
	lt.out_oracle = out_oracle
	lt.verified = report.status == .Confluent
	return lt, report
}

lazy_trace_destroy :: proc(lt: ^Lazy_Trace_sFT) {
	kitsune.lazy_sft_destroy(&lt.dfa)
	lt^ = {}
}

// Runs FNF canonicalization then executes canonical layers through the cached Lazy_sFT.
lazy_trace_transduce :: proc(lt: ^Lazy_Trace_sFT, events: []Trace_Event) -> (out: []Trace_Event, ok: bool, states_used: int) {
	fn := fnf_normalize_slice(events)
	defer fnf_destroy(&fn)

	out_runes := make([dynamic]rune, 0, len(events))
	defer delete(out_runes)

	st := u32(0)
	M := lt.dfa.num_minterms
	for &L in fn.layers {
		for ev in L.events {
			r := rune(ev.op)
			mt := kitsune.lazy_find_minterm(&lt.dfa, r)
			if mt < 0 {
				return nil, false, len(lt.dfa.states)
			}
			tr := &lt.dfa.delta[int(st) * M + mt]
			if tr.next_state == kitsune.LAZY_UNCOMPUTED {
				tr = kitsune.lazy_fill_transition(lt.u, &lt.dfa, st, mt)
			}
			if tr.next_state == kitsune.LAZY_DEAD {
				return nil, false, len(lt.dfa.states)
			}
			switch tr.out_kind {
			case .Drop:
			case .Echo:
				append(&out_runes, r)
			case .Offset:
				append(&out_runes, rune(i32(r) + tr.delta))
			case .Constant:
				cs := int(tr.const_start)
				append(&out_runes, ..lt.dfa.const_pool[cs : cs + int(tr.const_len)])
			case .Template:
				ts := int(tr.const_start)
				kitsune.append_pieces(&out_runes, lt.dfa.tmpl_pool[ts : ts + int(tr.const_len)], r)
			}
			st = tr.next_state
		}
	}

	if !lt.dfa.state_final[int(st)] {
		return nil, false, len(lt.dfa.states)
	}
	fl := int(lt.dfa.state_final_len[int(st)])
	if fl > 0 {
		fs := int(lt.dfa.state_final_start[int(st)])
		append(&out_runes, ..lt.dfa.const_pool[fs : fs + fl])
	}

	res := make([]Trace_Event, len(out_runes))
	for r, i in out_runes {
		res[i] = Trace_Event{
			op        = u16(u32(r)),
			payload   = u64(u32(r)),
			footprint = eval_footprint_oracle(lt.out_oracle, r),
		}
	}
	return res, true, len(lt.dfa.states)
}

// ---- Tier 2: Factored Zielonka-Style Asynchronous Product Transducer ----

ASYNC_MAX_STATES :: 16
ASYNC_MAX_OPS    :: 16

Sync_Rule :: struct {
	op:           u16,
	participants: u64,
	guard_states: [MAX_FAST_RESOURCES]u8,
	next_states:  [MAX_FAST_RESOURCES]u8,
	emits:        bool,
	emit_op:      u16,
	emit_writes:  u64,
}

Async_Trace_sFT :: struct {
	num_channels: u8,
	num_states:   u8,
	num_ops:      u8,
	local_next:   [MAX_FAST_RESOURCES][ASYNC_MAX_STATES][ASYNC_MAX_OPS]u8, // 0xFF = dead
	local_emit:   [MAX_FAST_RESOURCES][ASYNC_MAX_STATES][ASYNC_MAX_OPS]bool,
	local_out_op: [MAX_FAST_RESOURCES][ASYNC_MAX_STATES][ASYNC_MAX_OPS]u16,
	init_state:   [MAX_FAST_RESOURCES]u8,
	accept_mask:  [MAX_FAST_RESOURCES]u16,
	sync_rules:   [dynamic]Sync_Rule,
}

async_trace_init :: proc(num_channels, num_states, num_ops: u8) -> Async_Trace_sFT {
	m: Async_Trace_sFT
	m.num_channels = num_channels
	m.num_states = num_states
	m.num_ops = num_ops
	for c in 0..<MAX_FAST_RESOURCES {
		for s in 0..<ASYNC_MAX_STATES {
			for o in 0..<ASYNC_MAX_OPS {
				m.local_next[c][s][o] = 0xFF
			}
		}
		m.accept_mask[c] = 1 // state 0 accepting by default
	}
	m.sync_rules = make([dynamic]Sync_Rule)
	return m
}

async_trace_destroy :: proc(m: ^Async_Trace_sFT) {
	delete(m.sync_rules)
	m^ = {}
}

async_trace_transduce :: proc(m: ^Async_Trace_sFT, events: []Trace_Event) -> (out: []Trace_Event, ok: bool, coord_ops: int) {
	state := m.init_state // 64 bytes total!
	res := make([dynamic]Trace_Event, 0, len(events))
	op_mod := int(max(m.num_ops, 1))

	for ev in events {
		touched := ev.footprint.writes | ev.footprint.reads
		if touched == 0 { continue }

		if bits.count_ones(touched) == 1 {
			ch := int(bits.trailing_zeros(touched))
			st := int(state[ch])
			opc := int(ev.op) % op_mod
			nxt := m.local_next[ch][st][opc]
			if nxt == 0xFF {
				delete(res)
				return nil, false, coord_ops
			}
			coord_ops += 1
			state[ch] = nxt
			if m.local_emit[ch][st][opc] {
				append(&res, Trace_Event{
					op        = m.local_out_op[ch][st][opc],
					payload   = ev.payload,
					footprint = Footprint{writes = u64(1) << uint(ch)},
				})
			}
		} else {
			matched := false
			for &sr in m.sync_rules {
				if sr.op != ev.op || sr.participants != touched { continue }
				guard_ok := true
				for pm := touched; pm != 0; pm &= pm - 1 {
					ch := bits.trailing_zeros(pm)
					if state[ch] != sr.guard_states[ch] {
						guard_ok = false
						break
					}
				}
				if !guard_ok { continue }
				for pm := touched; pm != 0; pm &= pm - 1 {
					ch := bits.trailing_zeros(pm)
					state[ch] = sr.next_states[ch]
				}
				coord_ops += int(bits.count_ones(touched))
				if sr.emits {
					append(&res, Trace_Event{
						op        = sr.emit_op,
						payload   = ev.payload,
						footprint = Footprint{writes = sr.emit_writes},
					})
				}
				matched = true
				break
			}
			if !matched {
				delete(res)
				return nil, false, coord_ops
			}
		}
	}

	for c in 0..<int(m.num_channels) {
		if (m.accept_mask[c] & (u16(1) << uint(state[c]))) == 0 {
			delete(res)
			return nil, false, coord_ops
		}
	}
	return res[:], true, coord_ops
}

// Verify confluence for sync rules on non-conflicting coordinates; disjoint single-coord moves commute by construction.
verify_async_confluence :: proc(m: ^Async_Trace_sFT) -> bool {
	for i in 0..<len(m.sync_rules) {
		a := &m.sync_rules[i]
		for j in i + 1..<len(m.sync_rules) {
			b := &m.sync_rules[j]
			if (a.participants & b.participants) != 0 { continue }
			// Disjoint barrier participants cannot conflict unless their emitted outputs write the same target.
			if a.emits && b.emits && (a.emit_writes & b.emit_writes) != 0 {
				return false
			}
		}
	}
	return true
}
