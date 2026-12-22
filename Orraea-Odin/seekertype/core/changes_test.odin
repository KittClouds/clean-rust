package seeker_core

// Property tests for a002's incremental machinery. A seeded random edit script drives
// every mutation path; after each step the change log, the local renumbering, the
// incremental entity projection and the delta undo history are checked against
// whole-document oracles.

import "core:strings"
import "core:testing"

@(private = "file")
CHANGE_SAMPLE :: SAMPLE + `
1. alpha with Mara
2. beta
   1. nested one
   2. nested two
3. gamma at Port Saline

Mara walked to Port Saline, and the Lantern Guild watched Mara go.

- [ ] task about Mara
- bullet

4. starts at four
5. five
`

@(private = "file")
Rng :: struct {
	s: u64,
}

@(private = "file")
next :: proc(r: ^Rng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

@(private = "file")
pick :: proc(r: ^Rng, n: int) -> int {
	return n <= 0 ? 0 : int(next(r) % u64(n))
}

// Everything a consumer could observe about a block.
@(private = "file")
fingerprint :: proc(b: ^Block) -> u64 {
	h: u64 = 0xcbf29ce484222325
	mix :: proc(h: ^u64, v: u64) {
		h^ ~= v
		h^ *= 0x100000001b3
		h^ ~= h^ >> 29
	}
	mix(&h, u64(b.id))
	mix(&h, u64(b.kind) | u64(b.level) << 8 | u64(b.checked ? 1 : 0) << 16 | u64(b.callout) << 24 | u64(b.ordinal) << 32)
	mix(&h, b.invocation)
	mix(&h, u64(b.disposition))
	for c in b.text do mix(&h, u64(c))
	for s in b.style do mix(&h, u64(transmute(u8)s) | 0x100)
	for l in b.link do mix(&h, u64(l) | 0x20000)
	for c in b.lang do mix(&h, u64(c) | 0x400)
	return h
}

@(private = "file")
fingerprints :: proc(ed: ^Editor) -> []u64 {
	out := make([]u64, len(ed.doc.blocks), context.temp_allocator)
	for &b, i in ed.doc.blocks do out[i] = fingerprint(&b)
	return out
}

@(private = "file")
random_pos :: proc(r: ^Rng, ed: ^Editor) -> Doc_Pos {
	bi := pick(r, len(ed.doc.blocks))
	return editor_clamp(ed, Doc_Pos{bi, pick(r, len(ed.doc.blocks[bi].text) + 1)})
}

// One random edit through the public editor API. Returns false if it was a no-op kind.
@(private = "file")
random_op :: proc(r: ^Rng, ed: ^Editor, invocation: ^u64, forced := -1) -> int {
	CHARS := "ab Mara*_`~#1. -"
	op := forced >= 0 ? forced : pick(r, 17)
	defer last_op = op
	switch op {
	case 0, 1, 2:
		if pick(r, 3) == 0 {
			p := random_pos(r, ed)
			editor_set_selection(ed, Selection{p, p})
		}
		c := pick(r, len(CHARS))
		editor_insert_text(ed, CHARS[c:c + 1])
	case 3:
		editor_insert_text(ed, "x\ny Mara\n- z")
	case 4:
		editor_enter(ed, pick(r, 4) == 0)
	case 5:
		editor_backspace(ed, pick(r, 5) == 0)
	case 6:
		editor_delete_forward(ed, pick(r, 5) == 0)
	case 7:
		editor_set_selection(ed, Selection{random_pos(r, ed), random_pos(r, ed)})
		editor_backspace(ed, false)
	case 8:
		editor_set_selection(ed, Selection{random_pos(r, ed), random_pos(r, ed)})
		editor_toggle_style(ed, pick(r, 2) == 0 ? .Bold : .Code)
	case 9:
		editor_set_selection(ed, Selection{random_pos(r, ed), random_pos(r, ed)})
		editor_indent(ed, pick(r, 2) == 0 ? 1 : -1)
	case 10:
		editor_undo(ed)
	case 11:
		editor_redo(ed)
	case 12:
		editor_set_selection(ed, Selection{random_pos(r, ed), random_pos(r, ed)})
		editor_transform_blocks(ed, Block_Transform(pick(r, len(Block_Transform))))
	case 13:
		p := random_pos(r, ed)
		editor_set_selection(ed, Selection{p, p})
		editor_insert_block(ed, Block_Insert(pick(r, len(Block_Insert))))
	case 14:
		p := random_pos(r, ed)
		q := p
		q.off = min(p.off + 1 + pick(r, 4), len(ed.doc.blocks[p.block].text))
		editor_set_selection(ed, Selection{p, editor_clamp(ed, q)})
		editor_set_link(ed, pick(r, 3) == 0 ? "" : "https://example.com/x")
	case 15:
		editor_toggle_task(ed, pick(r, len(ed.doc.blocks)))
	case 16:
		if pick(r, 2) == 0 {
			p := random_pos(r, ed)
			editor_set_selection(ed, Selection{p, p})
			invocation^ += 1
			drafts := []Agent_Block_Draft{{kind = .Paragraph, text = "Agent saw Mara."}, {kind = .Ordered, text = "listed"}}
			editor_execute_agent_op(ed, Agent_Op{kind = .Insert_After, anchor = editor_capture_anchor(ed), blocks = drafts, invocation = invocation^, model = "prop"})
		} else if invocation^ > 0 {
			editor_execute_agent_op(ed, Agent_Op{kind = pick(r, 2) == 0 ? .Adopt : .Remove, invocation = u64(1 + pick(r, int(invocation^)))})
		}
	}
	return op
}

@(private = "file", thread_local)
last_op: int

// Blocks outside a reported splice must be unchanged, shifted by the count delta.
@(private = "file")
check_splice :: proc(t: ^testing.T, before, after: []u64, cs: Change_Set, step: int) -> bool {
	c := cs.change
	if !(0 <= c.lo && c.lo <= c.old_hi && c.old_hi <= len(before) && c.lo <= c.new_hi && c.new_hi <= len(after)) {
		testing.expectf(t, false, "step %d: change %v out of bounds (%d -> %d blocks)", step, c, len(before), len(after))
		return false
	}
	if len(before) - c.old_hi != len(after) - c.new_hi {
		testing.expectf(t, false, "step %d: change %v does not account for %d -> %d blocks", step, c, len(before), len(after))
		return false
	}
	for k in 0 ..< c.lo do if before[k] != after[k] {
		testing.expectf(t, false, "step %d (op %d): block %d changed before reported range %v", step, last_op, k, c)
		return false
	}
	for k in c.old_hi ..< len(before) do if before[k] != after[k - c.old_hi + c.new_hi] {
		testing.expectf(t, false, "step %d (op %d): block %d changed after reported range %v", step, last_op, k, c)
		return false
	}
	return true
}

@(private = "file")
spans_equal :: proc(a, b: []Paint_Span) -> bool {
	if len(a) != len(b) do return false
	for i in 0 ..< len(a) do if a[i] != b[i] do return false
	return true
}

@(test)
test_change_log_is_sound :: proc(t: ^testing.T) {
	for seed in ([]u64{0x9e3779b97f4a7c15, 0x2545f4914f6cdd1d, 0xd1b54a32d192ed03, 7}) {
		ed: Editor
		editor_init(&ed)
		defer editor_destroy(&ed)
		reg: Entity_Registry
		registry_init(&reg)
		defer registry_destroy(&reg)
		registry_put(&reg, .Character, "Mara", "")
		registry_put(&reg, .Location, "Port Saline", "")
		registry_put(&reg, .Faction, "Lantern Guild", "")
		scratch := make([dynamic]Paint_Span)
		defer delete(scratch)
		oracle := make([dynamic]Paint_Span)
		defer delete(oracle)

		editor_load(&ed, CHANGE_SAMPLE)
		r := Rng{seed}
		invocation: u64 = 0
		cur, lag: Change_Cursor
		proj: Projection_Cursor
		editor_changes_since(&ed, &cur)
		editor_changes_since(&ed, &lag)
		registry_project_changes(&reg, &ed, &proj, &scratch)
		lag_fp := make([dynamic]u64)
		defer delete(lag_fp)
		append(&lag_fp, ..fingerprints(&ed))
		fulls, splices, lag_checks := 0, 0, 0
		for step in 0 ..< 600 {
			before := fingerprints(&ed)
			random_op(&r, &ed, &invocation)
			after := fingerprints(&ed)

			cs := editor_changes_since(&ed, &cur)
			if cs.full {
				fulls += 1
			} else if cs.any {
				splices += 1
				if !check_splice(t, before, after, cs, step) do return
			} else {
				// no record means no change at all
				testing.expect(t, len(before) == len(after), "unrecorded block-count change")
				for k in 0 ..< min(len(before), len(after)) do if before[k] != after[k] {
					testing.expectf(t, false, "step %d: block %d changed with no change recorded", step, k)
					return
				}
			}

			// a cursor read every 7 steps sees the composed splice
			if step % 7 == 6 {
				ls := editor_changes_since(&ed, &lag)
				if !ls.full && ls.any {
					lag_checks += 1
					if !check_splice(t, lag_fp[:], after, ls, step) do return
				}
				clear(&lag_fp)
				append(&lag_fp, ..after)
			}

			// local renumbering leaves the document a fixed point of the global pass
			ords := make([]u32, len(ed.doc.blocks), context.temp_allocator)
			for b, i in ed.doc.blocks do ords[i] = b.ordinal
			renumber_ordered(&ed.doc)
			for b, i in ed.doc.blocks do if b.ordinal != ords[i] {
				testing.expectf(t, false, "step %d: block %d ordinal %d, global renumber says %d", step, i, ords[i], b.ordinal)
				return
			}

			// incremental entity paint equals a whole-document scan
			registry_project_changes(&reg, &ed, &proj, &scratch)
			clear(&oracle)
			for &b, bi in ed.doc.blocks do scan_block(&reg, &b, bi, &oracle)
			if !spans_equal(ed.highlights.layers[.Semantic][:], oracle[:]) {
				testing.expectf(t, false, "step %d: incremental paint %d spans, full scan %d", step, len(ed.highlights.layers[.Semantic]), len(oracle))
				return
			}
			free_all(context.temp_allocator)
		}
		testing.expect_value(t, fulls, 0) // every edit path names its range
		testing.expect(t, splices > 300)
		testing.expect(t, lag_checks > 50)
	}
}

@(test)
test_change_log_overflow_reads_full :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "one\n\ntwo\n")
	cur: Change_Cursor
	testing.expect(t, editor_changes_since(&ed, &cur).full) // never read
	testing.expect(t, !editor_changes_since(&ed, &cur).any)
	for _ in 0 ..< CHANGE_RING + 1 do editor_insert_text(&ed, "x")
	testing.expect(t, editor_changes_since(&ed, &cur).full) // fell behind the ring
	editor_insert_text(&ed, "y")
	cs := editor_changes_since(&ed, &cur)
	testing.expect(t, !cs.full && cs.lo == 0 && cs.old_hi == 1 && cs.new_hi == 1)
	editor_load(&ed, "fresh\n")
	testing.expect(t, editor_changes_since(&ed, &cur).full) // a load starts a new epoch
}

// Undo must restore exactly the state before each history entry, redo the state after.
// The oracle records the whole document at the moment each entry opens.
@(private = "file", thread_local)
probe_states: [dynamic][]u64

@(private = "file")
probe :: proc(doc: ^Document) {
	out := make([]u64, len(doc.blocks))
	for &b, i in doc.blocks do out[i] = fingerprint(&b)
	append(&probe_states, out)
}

@(test)
test_delta_history_matches_snapshots :: proc(t: ^testing.T) {
	same :: proc(a, b: []u64) -> bool {
		if len(a) != len(b) do return false
		for i in 0 ..< len(a) do if a[i] != b[i] do return false
		return true
	}
	for seed in ([]u64{0x51ed270b7a1f3c95, 0x8cb92ba72f3d8dd7, 11}) {
		ed: Editor
		editor_init(&ed)
		defer editor_destroy(&ed)
		editor_load(&ed, CHANGE_SAMPLE)
		ed.history.max_entries = 100000
		ed.history.max_bytes = 1 << 40
		probe_states = make([dynamic][]u64)
		history_capture_probe = probe
		defer {
			history_capture_probe = nil
			for s in probe_states do delete(s)
			delete(probe_states)
		}
		r := Rng{seed}
		invocation: u64 = 0
		for _ in 0 ..< 400 {
			op := pick(&r, 17)
			if op == 10 || op == 11 do continue // undo/redo would pop the oracle; exercised below
			random_op(&r, &ed, &invocation, op)
			free_all(context.temp_allocator)
		}
		history_capture_probe = nil
		states := probe_states[:]
		final := make([]u64, len(ed.doc.blocks))
		defer delete(final)
		for &b, i in ed.doc.blocks do final[i] = fingerprint(&b)
		testing.expect_value(t, len(ed.history.undo), len(states))
		for i := len(states) - 1; i >= 0; i -= 1 {
			testing.expect(t, editor_undo(&ed))
			if !same(fingerprints(&ed), states[i]) {
				testing.expectf(t, false, "seed %x: undo to entry %d does not restore its state", seed, i)
				return
			}
			free_all(context.temp_allocator)
		}
		testing.expect(t, !editor_undo(&ed))
		for i in 0 ..< len(states) {
			testing.expect(t, editor_redo(&ed))
			want := i + 1 < len(states) ? states[i + 1] : final
			if !same(fingerprints(&ed), want) {
				testing.expectf(t, false, "seed %x: redo of entry %d does not restore the state after it", seed, i)
				return
			}
			free_all(context.temp_allocator)
		}
	}
}

// A long note keeps a deep undo history: entries hold edited blocks, not the note.
@(test)
test_history_memory_is_per_edit :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	sb := make_builder_temp()
	for i in 0 ..< 5000 do write_para(&sb, i)
	editor_load(&ed, string(sb.buf[:]))
	for k in 0 ..< 200 {
		bi := (k * 37) % len(ed.doc.blocks)
		e := len(ed.doc.blocks[bi].text)
		editor_set_selection(&ed, Selection{{bi, e}, {bi, e}})
		editor_insert_text(&ed, "x")
		editor_enter(&ed, false)
	}
	testing.expect_value(t, len(ed.history.undo), HISTORY_MAX_ENTRIES) // capped by count, not bytes
	testing.expect(t, ed.history.bytes < 1 << 20)
}

@(private = "file")
write_para :: proc(sb: ^strings.Builder, i: int) {
	for _ in 0 ..< 6 do strings.write_string(sb, "Mara walked the long harbor road again. ")
	strings.write_string(sb, "\n\n")
	_ = i
}
