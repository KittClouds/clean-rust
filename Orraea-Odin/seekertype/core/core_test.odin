package seeker_core

import "core:slice"
import "core:math"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import "core:unicode/utf8"

SAMPLE :: `# Chapter 1: Quicksave

It was May 8th for the **third** time, and Ryan had *already* caused two accidents.

He blamed the people of New Rome for this. Use ` + "`code`" + ` and ~~strike~~ and <u>under</u> and a [link](https://example.com).

- first item
- second **bold** item
  - nested item
1. one
2. two
- [ ] open task
- [x] done task

> A quote line
> second line

> [!WARNING]
> Careful now.

---

` + "```odin\nmain :: proc() {}\n```" + `

| a | b |
| --- | --- |
| 1 | 2 |

Paragraph with snake_case and 2 * 3 and a ![image](x.png) inside.
`

@(private)
md_of :: proc(ed: ^Editor) -> string {
	return editor_markdown(ed, context.temp_allocator)
}

@(test)
test_roundtrip_idempotent :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, SAMPLE)
	a := strings.clone(md_of(&ed), context.temp_allocator)
	editor_load(&ed, a)
	b := md_of(&ed)
	testing.expect_value(t, b, a)
	// structure
	testing.expect_value(t, ed.doc.blocks[0].kind, Block_Kind.Heading)
	testing.expect_value(t, string(ed.doc.blocks[0].text[:]), "Chapter 1: Quicksave")
	p := &ed.doc.blocks[1]
	testing.expect_value(t, string(p.text[:]), "It was May 8th for the third time, and Ryan had already caused two accidents.")
	bold_at := strings.index(string(p.text[:]), "third")
	testing.expect(t, .Bold in p.style[bold_at])
	kinds := make([dynamic]Block_Kind, context.temp_allocator)
	for blk in ed.doc.blocks do append(&kinds, blk.kind)
	want := []Block_Kind{.Heading, .Paragraph, .Paragraph, .Bullet, .Bullet, .Bullet, .Ordered, .Ordered, .Task, .Task, .Quote, .Callout, .Separator, .Code, .Raw, .Raw}
	testing.expect_value(t, len(kinds), len(want))
	for k, i in want do if i < len(kinds) do testing.expectf(t, kinds[i] == k, "block %d: %v want %v", i, kinds[i], k)
	testing.expect_value(t, ed.doc.blocks[5].level, u8(1))
	testing.expect_value(t, ed.doc.blocks[7].ordinal, u32(2))
	testing.expect(t, ed.doc.blocks[9].checked)
	testing.expect_value(t, ed.doc.blocks[11].callout, Callout_Kind.Warning)
	testing.expect_value(t, string(ed.doc.blocks[13].lang[:]), "odin")
	// raw paragraph keeps its exact source (image syntax is not modelled natively)
	testing.expect(t, strings.contains(b, "![image](x.png)"))
	testing.expect(t, strings.contains(b, "snake_case"))
}

@(test)
test_inline_styles_roundtrip :: proc(t: ^testing.T) {
	cases := []string{
		"plain *it* **bo** ***both*** ~~s~~ `c` <u>u</u>",
		"a [link **bold** text](http://x.y/z_(1)) end",
		"escaped \\*not em\\* and \\[x\\]",
		"intra_word_underscores stay",
		"code with backtick `` a`b `` ok",
		"**bold with trailing space** after",
	}
	for c in cases {
		ed: Editor
		editor_init(&ed)
		editor_load(&ed, c)
		once := strings.clone(md_of(&ed), context.temp_allocator)
		vis := strings.clone(string(ed.doc.blocks[0].text[:]), context.temp_allocator)
		editor_load(&ed, once)
		testing.expectf(t, md_of(&ed) == once, "not idempotent: %q -> %q -> %q", c, once, md_of(&ed))
		testing.expectf(t, string(ed.doc.blocks[0].text[:]) == vis, "visible text changed for %q", c)
		editor_destroy(&ed)
	}
}

@(test)
test_editing_and_history :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "Hello world")
	editor_set_selection(&ed, Selection{{0, 5}, {0, 5}})
	for c in ", dear" do editor_insert_text(&ed, string([]u8{u8(c)}))
	testing.expect_value(t, string(ed.doc.blocks[0].text[:]), "Hello, dear world")
	editor_enter(&ed, false)
	testing.expect_value(t, len(ed.doc.blocks), 2)
	testing.expect_value(t, string(ed.doc.blocks[1].text[:]), " world")
	editor_backspace(&ed, false)
	testing.expect_value(t, len(ed.doc.blocks), 1)
	testing.expect(t, editor_undo(&ed))
	testing.expect_value(t, len(ed.doc.blocks), 2)
	testing.expect(t, editor_undo(&ed))
	testing.expect(t, editor_undo(&ed))
	testing.expect_value(t, string(ed.doc.blocks[0].text[:]), "Hello world")
	testing.expect(t, editor_redo(&ed))
	testing.expect_value(t, string(ed.doc.blocks[0].text[:]), "Hello, dear world")
	// markdown shortcut
	editor_load(&ed, "")
	for c in "## Title" do editor_insert_text(&ed, string([]u8{u8(c)}))
	testing.expect_value(t, ed.doc.blocks[0].kind, Block_Kind.Heading)
	testing.expect_value(t, ed.doc.blocks[0].level, u8(2))
	testing.expect_value(t, string(ed.doc.blocks[0].text[:]), "Title")
	// style toggle over a selection
	editor_set_selection(&ed, Selection{{0, 0}, {0, 5}})
	editor_toggle_style(&ed, .Italic)
	testing.expect_value(t, md_of(&ed), "## *Title*\n")
	// list continuation and exit
	editor_load(&ed, "- a")
	editor_set_selection(&ed, Selection{{0, 1}, {0, 1}})
	editor_enter(&ed, false)
	testing.expect_value(t, ed.doc.blocks[1].kind, Block_Kind.Bullet)
	editor_enter(&ed, false)
	testing.expect_value(t, ed.doc.blocks[1].kind, Block_Kind.Paragraph)
	// multi-block delete
	editor_load(&ed, "one\n\ntwo\n\nthree")
	editor_set_selection(&ed, Selection{{0, 1}, {2, 2}})
	editor_backspace(&ed, false)
	testing.expect_value(t, md_of(&ed), "oree\n")
}

@(test)
test_block_commands :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "alpha\n\nbeta")
	editor_set_selection(&ed, Selection{{0, 0}, {1, 1}})
	testing.expect_value(t, editor_transform_blocks(&ed, .Ordered), Block_Command_Error.None)
	testing.expect_value(t, md_of(&ed), "1. alpha\n2. beta\n")
	testing.expect_value(t, editor_transform_blocks(&ed, .Callout_Tip), Block_Command_Error.None)
	testing.expect_value(t, md_of(&ed), "> [!TIP]\n> alpha\n\n> [!TIP]\n> beta\n")
	testing.expect_value(t, editor_insert_block(&ed, .Table, 0, 3), Block_Command_Error.Bad_Dimensions)
	testing.expect_value(t, editor_insert_block(&ed, .Separator), Block_Command_Error.None)
	testing.expect(t, strings.contains(md_of(&ed), "---"))
	testing.expect(t, editor_undo(&ed))
	testing.expect(t, !strings.contains(md_of(&ed), "---"))
}

@(test)
test_source_projection_and_tags :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "Ryan met **Ryan** in New Rome.\n\n`Ryan` in code")
	md := strings.clone(md_of(&ed), context.temp_allocator)
	// producer gives source spans; marker bytes and code are unmapped or mapped exactly
	r0 := strings.index(md, "Ryan")
	r1 := strings.index(md, "**Ryan**")
	nr := strings.index(md, "New Rome")
	spans := []Source_Span{
		{start = u32(r0), end = u32(r0 + 4), color = 1},
		{start = u32(r1 + 2), end = u32(r1 + 6), color = 1},
		{start = u32(r1), end = u32(r1 + 6), color = 1}, // starts on a marker: unmapped
		{start = u32(nr), end = u32(nr + 8), color = 2},
	}
	rep := highlight_project_from_source(&ed, .Semantic, spans, ed.doc.revision)
	testing.expect_value(t, rep.applied, 3)
	testing.expect_value(t, rep.unmapped, 1)
	got := highlight_block_spans(&ed, .Semantic, 0)
	testing.expect_value(t, len(got), 3)
	if len(got) == 3 {
		vis := string(ed.doc.blocks[0].text[:])
		testing.expect_value(t, vis[got[1].lo:got[1].hi], "Ryan")
		testing.expect_value(t, vis[got[2].lo:got[2].hi], "New Rome")
	}
	stale := highlight_project_from_source(&ed, .Semantic, spans, ed.doc.revision - 1)
	testing.expect_value(t, stale.rejected, 4)

	// tag request -> host admission -> registry projection
	reg: Entity_Registry
	registry_init(&reg)
	defer registry_destroy(&reg)
	editor_set_selection(&ed, Selection{{0, 9}, {0, 13}})
	testing.expect_value(t, editor_request_entity_tag(&ed, .Character, ""), Tag_Error.None)
	editor_set_selection(&ed, Selection{{0, 8}, {0, 13}})
	testing.expect_value(t, editor_request_entity_tag(&ed, .Character, ""), Tag_Error.Not_Trimmed)
	ev := ed.events[len(ed.events) - 1]
	testing.expect_value(t, ev.kind, Editor_Event_Kind.Entity_Tag_Requested)
	surface, err := registry_admit_tag(&reg, &ed, ev)
	testing.expect_value(t, err, Tag_Admit_Error.None)
	testing.expect_value(t, surface, "Ryan")
	registry_put(&reg, .Location, "New Rome", "")
	scratch := make([dynamic]Paint_Span, context.temp_allocator)
	registry_project(&reg, &ed, &scratch)
	testing.expect_value(t, len(highlight_block_spans(&ed, .Semantic, 0)), 3)
	testing.expect_value(t, len(highlight_block_spans(&ed, .Semantic, 1)), 0) // inline code is never painted
	// an edit makes the semantic layer stale until reprojected
	editor_set_selection(&ed, Selection{{0, 0}, {0, 0}})
	editor_insert_text(&ed, "X")
	testing.expect_value(t, len(highlight_block_spans(&ed, .Semantic, 0)), 0)
	// stale tag request is refused by the host
	_, err2 := registry_admit_tag(&reg, &ed, ev)
	testing.expect_value(t, err2, Tag_Admit_Error.Stale_Revision)
	// registry text round trip
	sb := make_builder_temp()
	registry_serialize(&reg, &sb)
	reg2: Entity_Registry
	registry_init(&reg2)
	defer registry_destroy(&reg2)
	registry_parse(&reg2, strings.to_string(sb))
	testing.expect_value(t, len(reg2.entities), 2)
}

@(test)
test_registry_editor_create_edit_delete :: proc(t: ^testing.T) {
	reg: Entity_Registry
	registry_init(&reg)
	defer registry_destroy(&reg)
	i, err := registry_create(&reg, .Character, "  Mara Venn  ")
	testing.expect_value(t, err, Registry_Edit_Error.None)
	testing.expect_value(t, reg.entities[i].surface, "Mara Venn") // trimmed
	_, err = registry_create(&reg, .Location, "Mara Venn")
	testing.expect_value(t, err, Registry_Edit_Error.Duplicate)
	_, err = registry_create(&reg, .Location, "   ")
	testing.expect_value(t, err, Registry_Edit_Error.Empty_Name)
	_, err = registry_create(&reg, .Location, "two\nlines")
	testing.expect_value(t, err, Registry_Edit_Error.Line_Break)
	registry_create(&reg, .Location, "Vellmoor")
	// retype in place, then rename (the old name stops matching, the new one is found)
	testing.expect_value(t, registry_edit(&reg, "Mara Venn", .NPC, "Mara Venn"), Registry_Edit_Error.None)
	testing.expect_value(t, reg.entities[registry_find(&reg, "Mara Venn")].kind, Entity_Kind.NPC)
	testing.expect_value(t, registry_edit(&reg, "Mara Venn", .NPC, "Vellmoor"), Registry_Edit_Error.Duplicate)
	testing.expect_value(t, registry_edit(&reg, "Mara Venn", .Custom, "Mara"), Registry_Edit_Error.None)
	testing.expect_value(t, registry_find(&reg, "Mara Venn"), -1)
	m := registry_find(&reg, "Mara")
	testing.expect(t, m >= 0)
	testing.expect_value(t, reg.entities[m].kind, Entity_Kind.Custom)
	testing.expect_value(t, reg.entities[m].label, "Entity")
	testing.expect_value(t, registry_edit(&reg, "Nobody", .NPC, "X"), Registry_Edit_Error.Not_Found)
	// the longest-first buckets still find every surface after the edits
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "Mara reached Vellmoor.")
	scratch := make([dynamic]Paint_Span, context.temp_allocator)
	registry_project(&reg, &ed, &scratch)
	testing.expect_value(t, len(highlight_block_spans(&ed, .Semantic, 0)), 2)
	testing.expect(t, registry_remove(&reg, "Mara"))
	testing.expect_value(t, len(reg.entities), 1)
}

@(test)
test_agent_ops :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "First paragraph.")
	anchor := editor_capture_anchor(&ed)
	drafts := []Agent_Block_Draft{{kind = .Paragraph, text = "Agent **says** hi."}, {kind = .Heading, level = 2, text = "Next"}}
	op := Agent_Op{kind = .Insert_After, anchor = anchor, blocks = drafts, invocation = 7, model = "local-test"}
	rc, err := editor_execute_agent_op(&ed, op)
	testing.expect_value(t, err, Agent_Error.None)
	testing.expect_value(t, rc.count, 2)
	testing.expect_value(t, md_of(&ed), "First paragraph.\n\nAgent **says** hi.\n\n## Next\n")
	testing.expect_value(t, ed.doc.blocks[1].disposition, Agent_Disposition.Provisional)
	// stale anchor
	_, err = editor_execute_agent_op(&ed, op)
	testing.expect_value(t, err, Agent_Error.Stale_Anchor)
	bad := Agent_Op{kind = .Insert_After, anchor = editor_capture_anchor(&ed), blocks = []Agent_Block_Draft{{kind = .Raw, text = "x"}}, invocation = 8, model = "m"}
	_, err = editor_execute_agent_op(&ed, bad)
	testing.expect_value(t, err, Agent_Error.Kind_Not_Allowed)
	// remove the provisional blocks, then undo restores them
	_, err = editor_execute_agent_op(&ed, Agent_Op{kind = .Remove, invocation = 7})
	testing.expect_value(t, err, Agent_Error.None)
	testing.expect_value(t, md_of(&ed), "First paragraph.\n")
	testing.expect(t, editor_undo(&ed))
	testing.expect_value(t, len(ed.doc.blocks), 3)
}

@(test)
test_narration_plan :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "One sentence. Two? Three!\n\n```\ncode. skipped.\n```\n\n“Quoted.” Done")
	plan: Narration_Plan
	defer narration_plan_destroy(&plan)
	narration_plan_build(&plan, &ed)
	testing.expect_value(t, len(plan.passages), 5)
	testing.expect(t, narration_paint(&ed, &plan, 1, 0, 3))
	spans := highlight_block_spans(&ed, .Narration, 0)
	testing.expect_value(t, len(spans), 2)
	editor_insert_text(&ed, "z")
	testing.expect(t, !narration_paint(&ed, &plan, 1, 0, 3))
}

@(test)
test_workspace_lease :: proc(t: ^testing.T) {
	root := "C:/seekertype-target/test-ws"
	_ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	defer workspace_close(&ws)
	rel, ok := workspace_create_note(&ws, "Welcome", "# Hi\n")
	testing.expect(t, ok)
	content, lease, ok2 := workspace_acquire(&ws, rel)
	testing.expect(t, ok2)
	testing.expect_value(t, content, "# Hi\n")
	testing.expect_value(t, workspace_save(&ws, &lease, "# Hi there\n"), Save_Error.None)
	testing.expect_value(t, lease.revision, u64(2))
	// external modification -> conflict, file untouched
	testing.expect(t, write_atomic(workspace_abs(&ws, rel), transmute([]u8)string("outside\n")))
	testing.expect_value(t, workspace_save(&ws, &lease, "mine\n"), Save_Error.Conflict)
	data, _ := os.read_entire_file(workspace_abs(&ws, rel), context.temp_allocator)
	testing.expect_value(t, string(data), "outside\n")
}

@(test)
test_workspace_conflict_keeps_both :: proc(t: ^testing.T) {
	root := "C:/seekertype-target/test-ws-conflict"
	_ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	defer workspace_close(&ws)
	read :: proc(ws: ^Workspace, rel: string) -> string {
		data, _ := os.read_entire_file(workspace_abs(ws, rel), context.temp_allocator)
		return string(data)
	}
	_, fok := workspace_create_folder(&ws, "World")
	testing.expect(t, fok)
	rel, ok := workspace_create_note(&ws, "Tides", "one\n", "World")
	testing.expect(t, ok)
	_, lease, _ := workspace_acquire(&ws, rel)
	id := workspace_entry_id(&ws, rel, .Note)
	testing.expect_value(t, workspace_lease_state(&ws, Document_Lease{}), Lease_State.None)
	testing.expect_value(t, workspace_lease_state(&ws, lease), Lease_State.Held)

	for round in 1 ..= 2 { // the second copy must not replace the first
		outside := round == 1 ? "outside 1\n" : "outside 2\n"
		testing.expect(t, write_atomic(workspace_abs(&ws, "World/Tides.md"), transmute([]u8)outside))
		testing.expect_value(t, workspace_lease_state(&ws, lease), Lease_State.Changed)
		testing.expect_value(t, workspace_save(&ws, &lease, "mine\n"), Save_Error.Conflict)
		copy_rel, err := workspace_keep_mine(&ws, &lease, "mine\n")
		testing.expect_value(t, err, Save_Error.None)
		testing.expect_value(t, copy_rel, round == 1 ? "World/Tides (from disk).md" : "World/Tides (from disk 2).md")
		testing.expect_value(t, read(&ws, copy_rel), outside)
		testing.expect_value(t, read(&ws, "World/Tides.md"), "mine\n")
		testing.expect_value(t, lease.rel, "World/Tides.md")
		testing.expect_value(t, workspace_lease_state(&ws, lease), Lease_State.Held)
	}
	testing.expect_value(t, read(&ws, "World/Tides (from disk).md"), "outside 1\n")
	testing.expect_value(t, workspace_entry_id(&ws, "World/Tides.md", .Note), id)

	// gone from disk: saving writes it back, with nothing to copy
	testing.expect(t, os.remove(workspace_abs(&ws, "World/Tides.md")) == nil)
	testing.expect_value(t, workspace_lease_state(&ws, lease), Lease_State.Missing)
	none, err := workspace_keep_mine(&ws, &lease, "back\n")
	testing.expect_value(t, err, Save_Error.None)
	testing.expect_value(t, none, "")
	testing.expect_value(t, read(&ws, "World/Tides.md"), "back\n")

	// a long name is shortened on a character boundary, never refused
	long := strings.repeat("é", 58, context.temp_allocator)
	lrel, lok := workspace_create_note(&ws, long, "x\n")
	testing.expect(t, lok)
	lcopy, cok := workspace_write_copy(&ws, lrel, "my edits", "edits\n")
	testing.expect(t, cok)
	testing.expect_value(t, lcopy, strings.concatenate({strings.repeat("é", 45, context.temp_allocator), " (my edits).md"}, context.temp_allocator))
}

@(test)
test_shell_layout :: proc(t: ^testing.T) {
	// round trip through the workspace file; no file means defaults
	root := "C:/seekertype-target/test-ws-layout"
	_ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	defer workspace_close(&ws)
	testing.expect_value(t, workspace_load_layout(&ws), LAYOUT_DEFAULT)
	l := Shell_Layout{true, 412, true, 300, 2, false, 2, 333, 3, false, 401, 1, 4, true, false, true}
	testing.expect(t, workspace_save_layout(&ws, l))
	testing.expect_value(t, workspace_load_layout(&ws), l)

	// damage: other formats are refused, bad values keep defaults, sizes are held in range
	testing.expect_value(t, layout_parse(""), LAYOUT_DEFAULT)
	testing.expect_value(t, layout_parse("SEEKERTYPE-LAYOUT 9\nleft 1 400\n"), LAYOUT_DEFAULT)
	bad := layout_parse("SEEKERTYPE-LAYOUT 1\r\nleft 1 9999\r\nright yes nan -4\ndock x inf\nlist 0\nunknown 1\ngraph")
	want := LAYOUT_DEFAULT
	want.left_open, want.left_w, want.list_open = true, LEFT_W_MAX, false
	testing.expect_value(t, bad, want)

	// widths: kept when there is room, shrunk together when not, never past the window
	open := LAYOUT_DEFAULT
	open.left_open, open.right_open = true, true
	left, right := shell_widths(1600, 6, open)
	testing.expect_value(t, left, 344)
	testing.expect_value(t, right, 320)
	for window in ([]f32{1100, 900, 700, 600, 320, 120}) {
		left, right = shell_widths(window, 6, open)
		testing.expect(t, left >= 0 && right >= 0 && left + right <= window)
		if window >= 480 do testing.expect(t, window - left - right >= CENTER_HARD_MIN)
	}
	testing.expect(t, left < 344)
	open.left_open = false
	left, _ = shell_widths(1600, 6, open)
	testing.expect_value(t, left, 0)
	testing.expect_value(t, list_width(1000, 336), 336)
	for w in ([]f32{900, 600, 420, 240, 100}) do testing.expect(t, list_width(w, 336) >= 0 && list_width(w, 336) <= w)
}

@(test)
test_reader_timeline_and_passages :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "# Title\n\nYes. Yes. A longer line here.\n\n## Two\n\nYes.\n\n### Minor\n\nEnd.\n")
	plan: Narration_Plan
	defer narration_plan_destroy(&plan)
	narration_plan_build(&plan, &ed)
	keys: [dynamic]u64
	chapters: [dynamic]int
	defer delete(keys)
	defer delete(chapters)
	passage_keys(&plan, &ed, &keys)
	passage_chapters(&plan, &ed, &chapters)
	testing.expect_value(t, len(plan.passages), 8)
	testing.expect_value(t, len(chapters), 2) // the level 3 heading is not a chapter
	testing.expect_value(t, chapters[1], 4)
	testing.expect_value(t, chapter_of(chapters[:], 3), 0)
	testing.expect_value(t, chapter_of(chapters[:], 7), 1)
	for k, i in keys do for q in keys[i + 1:] do testing.expect(t, k != q, "repeated lines keep their own identity")

	tl: Timeline
	defer timeline_destroy(&tl)
	timeline_reset(&tl, &plan)
	guess := timeline_total(&tl)
	timeline_learn(&tl, 0, 2)
	timeline_learn(&tl, 0, 9) // the first measurement stands
	testing.expect_value(t, timeline_start(&tl, 1), 2)
	testing.expect(t, timeline_total(&tl) > guess, "a slower voice lengthens the estimate")
	k, off := timeline_locate(&tl, 1.5)
	testing.expect(t, k == 0 && off == 1.5)
	k, _ = timeline_locate(&tl, timeline_start(&tl, 5) + 0.01)
	testing.expect_value(t, k, 5)
	k, _ = timeline_locate(&tl, 1e6)
	testing.expect_value(t, k, 7)
	k, off = timeline_locate(&tl, -3)
	testing.expect(t, k == 0 && off == 0)
}

@(test)
test_reader_stretch :: proc(t: ^testing.T) {
	src := make([]i16, 48_000)
	defer delete(src)
	for &v, n in src do v = i16(16000 * math.sin(f32(n) * math.TAU * 240 / 24_000))
	for speed in ([]f64{0.85, 1.15, 1.3}) {
		whole, parts: Stretch
		defer delete(whole.out)
		defer delete(parts.out)
		stretch_reset(&whole, speed)
		stretch_push(&whole, src, true, max(int))
		testing.expect(t, whole.done)
		want := 48_000 / speed
		testing.expect(t, abs(f64(len(whole.out)) - want) < 1200, fmt.tprintf("%v: %d samples", speed, len(whole.out)))
		crossings, jump := 0, 0
		for i in 6000 ..< 30_000 {
			a, b := int(whole.out[i]), int(whole.out[i + 1])
			if a <= 0 && b > 0 do crossings += 1
			jump = max(jump, abs(b - a))
		}
		testing.expect(t, crossings >= 236 && crossings <= 244, fmt.tprintf("pitch moved: %d", crossings))
		testing.expect(t, jump < 1400, fmt.tprintf("click: %d", jump)) // the tone itself moves 1005 a sample
		// audio arriving in pieces gives the same result
		stretch_reset(&parts, speed)
		for n := 1000; n < len(src); n += 1700 do stretch_push(&parts, src[:n], false, max(int))
		stretch_push(&parts, src, true, max(int))
		testing.expect(t, slice.equal(parts.out[:], whole.out[:]))
	}
	short: Stretch
	defer delete(short.out)
	stretch_reset(&short, 1.3)
	stretch_push(&short, src[:100], true, max(int))
	testing.expect(t, short.done && len(short.out) == 100)
}

@(test)
test_reader_book :: proc(t: ^testing.T) {
	root := "C:/seekertype-target/test-ws-reader"
	_ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	defer workspace_close(&ws)
	b := workspace_load_reader(&ws)
	testing.expect_value(t, b.speed, 1000)
	reader_narrator_set(&b, "abc")
	b.speed = 1150
	append(&b.designs, Voice_Design{strings.clone("Dusk"), strings.clone("Low and warm.")})
	reader_cast(&b, 7, 100, "Mara", "v1")
	reader_cast(&b, 7, 101, "Mara", "v2") // one voice per character
	reader_cast(&b, 7, 101, "Tobin", "v3")
	reader_cast(&b, 8, 100, "Mara", "v9")
	reader_mark_set(&b, 7, 100)
	reader_mark_set(&b, 7, 101)
	testing.expect(t, workspace_save_reader(&ws, &b))
	reader_book_destroy(&b)

	b = workspace_load_reader(&ws)
	defer reader_book_destroy(&b)
	testing.expect(t, b.narrator == "abc" && b.speed == 1150 && len(b.designs) == 1 && len(b.marks) == 1)
	name, voice := reader_speaker(&b, 7, 100)
	testing.expect(t, name == "Mara" && voice == "v2")
	name, voice = reader_speaker(&b, 7, 101)
	testing.expect(t, name == "Tobin" && voice == "v3")
	reader_uncast(&b, 0)
	name, _ = reader_speaker(&b, 7, 100)
	testing.expect_value(t, name, "")
	name, _ = reader_speaker(&b, 8, 100)
	testing.expect_value(t, name, "Mara")

	bad := reader_parse("SEEKERTYPE-READER 1\nspeed\t9000\ncast\tx\tA\tv\nmark\t0\t4\ndesign\tonly\n\x00\nline")
	defer reader_book_destroy(&bad)
	testing.expect(t, bad.speed == 1000 && len(bad.members) == 0 && len(bad.marks) == 0 && len(bad.designs) == 0)
}

@(test)
test_inline_shortcuts :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "x")
	editor_select_all(&ed)
	type :: proc(ed: ^Editor, s: string) {
		for r in s {
			buf, n := utf8.encode_rune(r)
			editor_insert_text(ed, string(buf[:n]))
		}
	}
	type(&ed, "a *b* **c** `d` ~~e~~ x_y_ 2*3")
	md := editor_markdown(&ed, context.temp_allocator)
	testing.expect_value(t, md, "a *b* **c** `d` ~~e~~ x_y\\_ 2\\*3\n")
	b := &ed.doc.blocks[0]
	testing.expect_value(t, string(b.text[:]), "a b c d e x_y_ 2*3")
	// first undo drops the trailing typing run, the second restores the literal markers
	editor_undo(&ed)
	testing.expect_value(t, string(ed.doc.blocks[0].text[:]), "a b c d e")
	editor_undo(&ed)
	testing.expect_value(t, string(ed.doc.blocks[0].text[:]), "a b c d ~~e~~")
}

@(test)
test_provisional_not_persisted :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "# Title\n\nBody text.\n")
	editor_set_selection(&ed, Selection{{1, 0}, {1, 0}})
	drafts := []Agent_Block_Draft{{kind = .Paragraph, text = "Agent *draft*."}}
	op := Agent_Op{kind = .Insert_After, anchor = editor_capture_anchor(&ed), blocks = drafts, invocation = 7, model = "test", context_digest = editor_context_digest(&ed)}
	_, err := editor_execute_agent_op(&ed, op)
	testing.expect_value(t, err, Agent_Error.None)
	full := editor_markdown(&ed, context.temp_allocator)
	saved := editor_markdown_persisted(&ed, context.temp_allocator)
	testing.expect(t, strings.contains(full, "Agent *draft*."))
	testing.expect_value(t, saved, "# Title\n\nBody text.\n")
	_, err = editor_execute_agent_op(&ed, Agent_Op{kind = .Adopt, invocation = 7})
	testing.expect_value(t, err, Agent_Error.None)
	saved = editor_markdown_persisted(&ed, context.temp_allocator)
	testing.expect_value(t, saved, "# Title\n\nBody text.\n\nAgent *draft*.\n")
}

@(test)
test_meter_english_and_japanese :: proc(t: ^testing.T) {
	// ports of meter-analysis.spec.ts
	m := meter_analyze("I waited under silent rain\nFire above the ocean", .En, "8 / 7", context.temp_allocator)
	testing.expect_value(t, m.counted_lines, 2)
	testing.expect_value(t, m.target_len, 2)
	testing.expect_value(t, m.target[0], 8)
	testing.expect_value(t, m.target[1], 7)
	l0 := m.lines[0]
	testing.expect_value(t, l0.line_number, 1)
	testing.expect_value(t, l0.units, 8)
	testing.expect_value(t, l0.target, 8)
	testing.expect_value(t, l0.delta, 0)
	testing.expect_value(t, l0.status, Meter_Status.Clean)
	l1 := m.lines[1]
	testing.expect_value(t, l1.tokens[0].from, 27)
	testing.expect_value(t, l1.tokens[0].units, 1) // "Fire"
	testing.expect(t, .Ambiguous in l1.warnings)
	testing.expect_value(t, l1.from, 27)

	j := meter_analyze("がっこうへいこう\nきぼうのうた", .Ja, "", context.temp_allocator)
	testing.expect_value(t, j.lines[0].units, 8)
	testing.expect_value(t, j.lines[0].unit, Meter_Unit.Mora)
	testing.expect_value(t, j.lines[0].confidence, f32(0.99))
	testing.expect_value(t, j.lines[0].status, Meter_Status.Clean)
	testing.expect_value(t, j.lines[1].units, 6)

	k := meter_analyze("希望の歌を歌う", .Ja, "", context.temp_allocator)
	testing.expect_value(t, k.lines[0].units, 3)
	testing.expect_value(t, k.lines[0].status, Meter_Status.Review)
	testing.expect(t, .Kanji in k.lines[0].warnings)

	s := meter_analyze("first line\n\nsecond line", .Auto, "", context.temp_allocator)
	testing.expect_value(t, s.total_lines, 3)
	testing.expect_value(t, s.counted_lines, 2)
	testing.expect_value(t, s.lines[1].line_number, 3)
	testing.expect_value(t, s.lines[1].stanza, 1)

	tp: [32]int
	n := meter_parse_target("7-7-8-6", &tp)
	testing.expect_value(t, n, 4)
	testing.expect(t, tp[0] == 7 && tp[1] == 7 && tp[2] == 8 && tp[3] == 6)
	n = meter_parse_target("0 / 99 / 12", &tp)
	testing.expect_value(t, n, 1)
	testing.expect_value(t, tp[0], 12)

	// auto mode: a mixed line is estimated, flagged, and capped in confidence
	x := meter_analyze("Tokyo の夜", .Auto, "", context.temp_allocator)
	testing.expect_value(t, x.lines[0].language, Meter_Detected.Mixed)
	testing.expect(t, .Mixed in x.lines[0].warnings && .Kanji in x.lines[0].warnings)
}

@(test)
test_prose_analytics :: proc(t: ^testing.T) {
	text := "The lantern burned low. The lantern burned low again, and she did not move.\n\nShe felt the silence settle like a weight of old memory through the narrow hall. Never had the lantern burned so low."
	r := prose_analyze(text, context.temp_allocator)
	testing.expect_value(t, r.words, 36)
	testing.expect_value(t, r.sentences, 4)
	testing.expect_value(t, r.paragraphs, 2)
	testing.expect_value(t, len(r.cadence), 4)
	testing.expect_value(t, r.cadence[2].paragraph, 1)
	// three-word echoes tie at 3 uses; first seen wins, as in the TS stable sort
	testing.expect(t, len(r.lenses[.Repetition]) > 0)
	testing.expect_value(t, r.lenses[.Repetition][0].label, "the lantern burned")
	testing.expect_value(t, r.lenses[.Repetition][0].count, 3)
	for rg in r.lenses[.Repetition][0].ranges do testing.expect_value(t, strings.to_lower(text[rg.from:rg.to], context.temp_allocator), "the lantern burned")
	// negation finds not and never; distance finds felt; ornament flags the long sentence
	neg := 0
	for it in r.lenses[.Negation] do neg += it.count
	testing.expect_value(t, neg, 2)
	testing.expect_value(t, r.lenses[.Distance][0].label, "felt")
	testing.expect(t, len(r.lenses[.Ornament]) >= 1)
	testing.expect_value(t, r.lenses[.Keyword][0].label, "burned") // 3 uses, ties sort alphabetically
	testing.expect_value(t, r.lenses[.Keyword][0].count, 3)
	testing.expect_value(t, len(r.lenses[.Keyword][0].ranges), 3)
	testing.expect_value(t, r.overview[0].label, "Flow")
}

@(test)
test_ner_found_sources :: proc(t: ^testing.T) {
	ws: Workspace
	registry_init(&ws.registry)
	defer workspace_close(&ws)
	registry_put(&ws.registry, .Character, "Mara", "")

	rc := workspace_publish_ner(&ws, "a.md", {
		{.Character, "Mara", 0.9}, {.Location, "Vellmoor", 0.8}, {.Location, "Vellmoor", 0.7},
		{.Location, "Mara", 0.6}, {.Concept, "  ", 0.9}, {.Faction, "\"Lantern Guild\".", 0.75},
	})
	testing.expect_value(t, rc.mentions, 6)
	testing.expect_value(t, rc.rejected, 1)
	testing.expect_value(t, rc.rows, 3) // Mara, Vellmoor, Lantern Guild
	testing.expect_value(t, rc.added, 2)
	testing.expect_value(t, rc.found, 3)
	mi := registry_find(&ws.registry, "Mara")
	testing.expect(t, ws.registry.entities[mi].tagged && ws.registry.entities[mi].found)
	testing.expect_value(t, ws.registry.entities[mi].kind, Entity_Kind.Character) // the owner's kind wins
	gi := registry_find(&ws.registry, "Lantern Guild")
	testing.expect(t, gi >= 0 && !ws.registry.entities[gi].tagged && ws.registry.entities[gi].found)

	// the same entity in a second note, then a re-run of the first note that no longer finds it
	workspace_publish_ner(&ws, "b.md", {{.Location, "Vellmoor", 0.9}})
	rc = workspace_publish_ner(&ws, "a.md", {{.Character, "Mara", 0.9}})
	testing.expect_value(t, rc.dropped, 1) // Lantern Guild: named by no note now
	testing.expect(t, registry_find(&ws.registry, "Vellmoor") >= 0) // still found in b.md
	testing.expect(t, registry_find(&ws.registry, "Lantern Guild") < 0)

	// entities.tsv keeps owner tags only; ner.tsv round-trips the rows
	sb := make_builder_temp()
	registry_serialize(&ws.registry, &sb)
	testing.expect_value(t, strings.to_string(sb), "Character\tMara\t\n")
	sb2 := make_builder_temp()
	ner_serialize(&ws, &sb2)
	ws2: Workspace
	registry_init(&ws2.registry)
	defer workspace_close(&ws2)
	registry_parse(&ws2.registry, strings.to_string(sb))
	ner_parse(&ws2, strings.to_string(sb2))
	added, _, found := workspace_apply_found(&ws2)
	testing.expect_value(t, added, 1)
	testing.expect_value(t, found, 2)

	// the gate: pronouns, headings and lower-case names are refused; lower-case items pass
	rc = workspace_publish_ner(&ws, "c.md", {
		{.Character, "She", 0.85}, {.Character, "Chapter One", 0.6}, {.Location, "hall", 0.88},
		{.Custom, "sealed letter", 0.97}, {.Character, "Oren Vale", 0.99},
	})
	testing.expect_value(t, rc.rejected, 3)
	testing.expect_value(t, rc.rows, 2)

	// the owner deletes a Found entity: its rows go too
	workspace_forget_found(&ws2, "Vellmoor")
	registry_remove(&ws2.registry, "Vellmoor")
	_, _, found = workspace_apply_found(&ws2)
	testing.expect_value(t, found, 1)
	testing.expect(t, registry_find(&ws2.registry, "Vellmoor") < 0)
}

@(test)
test_workspace_tree :: proc(t: ^testing.T) {
	root := "C:/seekertype-target/test-ws-tree"
	_ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	folder, fok := workspace_create_folder(&ws, "Drafts")
	testing.expect(t, fok)
	rel, ok := workspace_create_note(&ws, "Lantern", "# Lantern\n", folder)
	testing.expect(t, ok)
	_, lease, _ := workspace_acquire(&ws, rel)
	testing.expect_value(t, workspace_save(&ws, &lease, "# Lantern road\n"), Save_Error.None)
	workspace_publish_ner(&ws, rel, {{.Location, "Vellmoor", 0.9}})
	note_id := workspace_entry_id(&ws, rel, .Note)
	folder_id := workspace_entry_id(&ws, folder, .Folder)
	testing.expect(t, note_id != 0 && folder_id != 0 && note_id != folder_id)
	rev0 := ws.ws_rev

	// rename the note: same id, revision and NER rows follow it
	r2, err := workspace_rename(&ws, rel, .Note, "Lantern Road")
	testing.expect_value(t, err, Tree_Error.None)
	testing.expect_value(t, r2, "Drafts/Lantern Road.md")
	testing.expect_value(t, workspace_entry_id(&ws, r2, .Note), note_id)
	testing.expect_value(t, ws.revs[r2] or_else 0, u64(2))
	testing.expect_value(t, ws.ner[0].rel, r2)
	testing.expect(t, ws.ws_rev > rev0)

	// rename the folder: the note inside keeps its id under the new path
	f2, ferr := workspace_rename(&ws, folder, .Folder, "Chapters")
	testing.expect_value(t, ferr, Tree_Error.None)
	moved := "Chapters/Lantern Road.md"
	testing.expect_value(t, workspace_entry_id(&ws, f2, .Folder), folder_id)
	testing.expect_value(t, workspace_entry_id(&ws, moved, .Note), note_id)
	testing.expect(t, workspace_find(&ws, moved) >= 0)

	// refused: bad name, taken name, root
	other, _ := workspace_create_note(&ws, "Other", "x\n", f2)
	_, e1 := workspace_rename(&ws, other, .Note, "a/b")
	testing.expect_value(t, e1, Tree_Error.Bad_Name)
	_, e2 := workspace_rename(&ws, other, .Note, "Lantern Road")
	testing.expect_value(t, e2, Tree_Error.Exists)
	_, e3 := workspace_rename(&ws, "", .Folder, "x")
	testing.expect_value(t, e3, Tree_Error.Root)

	// delete moves the folder to the trash; restore brings back ids and revisions
	stamp, terr := workspace_trash(&ws, f2, .Folder)
	testing.expect_value(t, terr, Tree_Error.None)
	testing.expect(t, workspace_find(&ws, moved) < 0)
	testing.expect(t, !os.exists(workspace_abs(&ws, f2)))
	testing.expect_value(t, len(ws.ner), 0)
	stamp_owned := strings.clone(stamp)
	defer delete(stamp_owned)
	testing.expect(t, registry_find(&ws.registry, "Vellmoor") < 0) // its only mention left
	// the trash outlives the session: the newest entry is the folder just deleted
	ls, lrel, lkind, lok := workspace_trash_latest(&ws)
	testing.expect(t, lok)
	testing.expect_value(t, ls, stamp_owned)
	testing.expect_value(t, lrel, "Chapters")
	testing.expect_value(t, lkind, Entry_Kind.Folder)
	back, kind, rerr := workspace_restore(&ws, stamp_owned)
	testing.expect_value(t, rerr, Tree_Error.None)
	testing.expect_value(t, back, "Chapters")
	testing.expect_value(t, kind, Entry_Kind.Folder)
	testing.expect_value(t, workspace_entry_id(&ws, moved, .Note), note_id)
	testing.expect_value(t, ws.revs[moved] or_else 0, u64(2))
	// the found entity is back, on the note, with its kind, count and score
	testing.expect_value(t, len(ws.ner), 1)
	if len(ws.ner) == 1 {
		row := ws.ner[0]
		testing.expect_value(t, row.rel, moved)
		testing.expect_value(t, row.surface, "Vellmoor")
		testing.expect_value(t, row.kind, Entity_Kind.Location)
		testing.expect_value(t, row.count, u32(1))
		testing.expect(t, abs(row.score - 0.9) < 0.0005)
	}
	vi := registry_find(&ws.registry, "Vellmoor")
	testing.expect(t, vi >= 0 && ws.registry.entities[vi].found && !ws.registry.entities[vi].tagged)
	data, _ := os.read_entire_file(workspace_abs(&ws, moved), context.temp_allocator)
	testing.expect_value(t, string(data), "# Lantern road\n")
	_, _, _, still := workspace_trash_latest(&ws)
	testing.expect(t, !still) // restored: the trash is empty again

	// two deletes undo newest first
	n1, _ := workspace_create_note(&ws, "One", "1\n")
	n1 = strings.clone(n1, context.temp_allocator)
	n2, _ := workspace_create_note(&ws, "Two", "2\n")
	n2 = strings.clone(n2, context.temp_allocator)
	workspace_trash(&ws, n1, .Note)
	workspace_trash(&ws, n2, .Note)
	s1, r1, _, _ := workspace_trash_latest(&ws)
	testing.expect_value(t, r1, "Two.md")
	workspace_restore(&ws, s1)
	s2, rr2, _, _ := workspace_trash_latest(&ws)
	testing.expect_value(t, rr2, "One.md")
	workspace_restore(&ws, s2)
	testing.expect(t, workspace_find(&ws, "One.md") >= 0 && workspace_find(&ws, "Two.md") >= 0)

	// ids persist across a reopen
	workspace_close(&ws)
	ws2: Workspace
	testing.expect(t, workspace_open(&ws2, root))
	defer workspace_close(&ws2)
	testing.expect_value(t, workspace_entry_id(&ws2, moved, .Note), note_id)
	testing.expect_value(t, workspace_entry_id(&ws2, "Chapters", .Folder), folder_id)
}

@(test)
test_workspace_trash_skips_zombie_and_avoids_stamp_collision :: proc(t: ^testing.T) {
	root := "C:/seekertype-target/test-ws-trash-hardening"
	_ = os.remove_all(root)
	defer _ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	defer workspace_close(&ws)

	n1, ok1 := workspace_create_note(&ws, "Alpha", "alpha\n")
	testing.expect(t, ok1)
	n1 = strings.clone(n1, context.temp_allocator)
	n2, ok2 := workspace_create_note(&ws, "Beta", "beta\n")
	testing.expect(t, ok2)
	n2 = strings.clone(n2, context.temp_allocator)

	st1, e1 := workspace_trash(&ws, n1, .Note)
	testing.expect_value(t, e1, Tree_Error.None)
	st1_own := strings.clone(st1, context.temp_allocator)
	st2, e2 := workspace_trash(&ws, n2, .Note)
	testing.expect_value(t, e2, Tree_Error.None)
	testing.expect(t, st1_own != st2)

	// Inject a newer zombie trash entry (manifest present, payload missing)
	zdir := trash_dir(&ws, "9999999999999999999")
	testing.expect_value(t, os.make_directory_all(zdir), nil)
	zmf, _ := filepath.join({zdir, "manifest.tsv"}, context.temp_allocator)
	testing.expect(t, write_atomic(zmf, transmute([]u8)string("#note\tGhost.md\nGhost.md\t99\t1\n")))

	// Must skip zombie and still surface Beta, then Alpha
	ls, lrel, _, lok := workspace_trash_latest(&ws)
	testing.expect(t, lok)
	testing.expect_value(t, lrel, "Beta.md")
	_, _, rerr := workspace_restore(&ws, ls)
	testing.expect_value(t, rerr, Tree_Error.None)
	ls2, lrel2, _, lok2 := workspace_trash_latest(&ws)
	testing.expect(t, lok2)
	testing.expect_value(t, lrel2, "Alpha.md")
	_, _, rerr2 := workspace_restore(&ws, ls2)
	testing.expect_value(t, rerr2, Tree_Error.None)
	_, _, _, still := workspace_trash_latest(&ws)
	testing.expect(t, !still)
}

// Undo never gets stuck: the folder was renamed, is gone, or the name was taken.
@(test)
test_workspace_restore_destination :: proc(t: ^testing.T) {
	root := "C:/seekertype-target/test-ws-restore"
	_ = os.remove_all(root)
	defer _ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	defer workspace_close(&ws)

	undo :: proc(t: ^testing.T, ws: ^Workspace, want: string, id: u64, kind: Entry_Kind = .Note) {
		stamp, _, _, ok := workspace_trash_latest(ws)
		testing.expect(t, ok)
		rel, _, err := workspace_restore(ws, stamp)
		testing.expect_value(t, err, Tree_Error.None)
		testing.expect_value(t, rel, want)
		testing.expect_value(t, workspace_entry_id(ws, want, kind), id)
	}

	// renamed folder, with a new folder at the old path: the id decides
	workspace_create_folder(&ws, "Drafts")
	workspace_create_note(&ws, "One", "1\n", "Drafts")
	_, lease, _ := workspace_acquire(&ws, "Drafts/One.md")
	testing.expect_value(t, workspace_save(&ws, &lease, "1b\n"), Save_Error.None)
	id := workspace_entry_id(&ws, "Drafts/One.md", .Note)
	workspace_publish_ner(&ws, "Drafts/One.md", {{.Character, "Mara", 0.8}})
	workspace_trash(&ws, "Drafts/One.md", .Note)
	workspace_rename(&ws, "Drafts", .Folder, "Chapters")
	workspace_create_folder(&ws, "Drafts")
	undo(t, &ws, "Chapters/One.md", id)
	testing.expect(t, len(ws.ner) == 1 && ws.ner[0].rel == "Chapters/One.md") // found names follow
	testing.expect_value(t, ws.revs["Chapters/One.md"] or_else 0, u64(2))

	// folder erased outside the app: the note comes back in the root
	workspace_trash(&ws, "Chapters/One.md", .Note)
	testing.expect(t, os.remove_all(workspace_abs(&ws, "Chapters")) == nil)
	workspace_refresh(&ws)
	undo(t, &ws, "One.md", id)

	// name taken, twice: both survive beside the new note
	workspace_trash(&ws, "One.md", .Note)
	workspace_create_note(&ws, "One", "new\n")
	id2 := workspace_entry_id(&ws, "One.md", .Note)
	workspace_trash(&ws, "One.md", .Note)
	workspace_create_note(&ws, "One", "newer\n")
	undo(t, &ws, "One (restored).md", id2)
	undo(t, &ws, "One (restored 2).md", id)
	data, _ := os.read_entire_file(workspace_abs(&ws, "One.md"), context.temp_allocator)
	testing.expect_value(t, string(data), "newer\n")

	// a folder whose name was taken keeps the ids of everything inside it
	workspace_create_note(&ws, "Inner", "x\n", "Drafts")
	fid := workspace_entry_id(&ws, "Drafts", .Folder)
	nid := workspace_entry_id(&ws, "Drafts/Inner.md", .Note)
	workspace_trash(&ws, "Drafts", .Folder)
	workspace_create_folder(&ws, "Drafts")
	undo(t, &ws, "Drafts (restored)", fid, .Folder)
	testing.expect_value(t, workspace_entry_id(&ws, "Drafts (restored)/Inner.md", .Note), nid)
	_, _, _, left := workspace_trash_latest(&ws)
	testing.expect(t, !left)
}

@(test)
test_flow_rows_keep_every_control :: proc(t: ^testing.T) {
	// the graph toolbar at the width two open side panels leave it
	widths := [?]f32{60, 58, 50, 46, 68, 56, 38, 44, 76, 38, 46, 66, 54, 58, 64, 52, 92}
	items: [len(widths)]Flow_Item
	for w, i in widths do items[i] = {w = w, gap = 4}
	testing.expect_value(t, flow_rows(items[:], 2000), 1)
	for avail in ([]f32{1100, 700, 476, 240}) {
		rows := flow_rows(items[:], avail)
		testing.expect_value(t, items[len(items) - 1].row, rows - 1)
		for it, i in items {
			testing.expect(t, it.x >= 0 && it.x + it.w <= avail, "a control was cut off")
			if i == 0 do continue
			p := items[i - 1]
			testing.expect(t, it.row == p.row ? it.x >= p.x + p.w + it.gap : it.row == p.row + 1 && it.x == 0)
		}
	}
	// too narrow for anything: one control a row, never a loop or a lost control
	testing.expect_value(t, flow_rows(items[:], 10), len(items))
	testing.expect_value(t, flow_rows(nil, 100), 1)

	testing.expect(t, view_outgrown(0, 5) && view_outgrown(10, 20) && view_outgrown(10, 5))
	testing.expect(t, !view_outgrown(10, 11) && !view_outgrown(10, 8))
	fit := View_Fit{{1, 2, 3}, 50, 20, 1.6}
	narrow, zoomed := fit, fit
	narrow.aspect = 0.8
	zoomed.aspect, zoomed.dist = 0.8, 30
	testing.expect(t, view_refits(fit, narrow))
	testing.expect(t, !view_refits(fit, fit) && !view_refits(fit, zoomed) && !view_refits({}, {aspect = 1}))
}

@(test)
test_field_keys_stay_out_of_the_note :: proc(t: ^testing.T) {
	for vk in ([]u32{'0', '1', '6', 'A', 'B', 'D', 'E', 'I', 'U', 'V', 'X', 'Y', 'Z', 0x0D, 0x08, 0x2E}) {
		testing.expect(t, !field_passes_key(true, false, vk))
	}
	for vk in ([]u32{0x08, 0x09, 0x0D, 0x25, 0x26, 0x28, 'S'}) do testing.expect(t, !field_passes_key(false, false, vk))
	for vk in ([]u32{'S', 'N', 'J', 0xDC}) do testing.expect(t, field_passes_key(true, false, vk))
	testing.expect(t, field_passes_key(false, false, 0x71)) // F2
	testing.expect(t, !field_passes_key(true, true, 'S')) // AltGr types a letter
}

@(test)
test_reader_replays_the_selection :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	editor_load(&ed, "# Title\n\nFirst line here.\n\nSecond line here.\n")
	plan: Narration_Plan
	defer narration_plan_destroy(&plan)
	editor_set_selection(&ed, {{1, 0}, {1, 5}})
	narration_plan_build(&plan, &ed, 0, true)
	testing.expect_value(t, len(plan.passages), 1)
	// the selection is gone by the time Replay is pressed; the plan still names its text
	editor_set_selection(&ed, {{2, 3}, {2, 3}})
	testing.expect(t, reader_repeats(&plan, ed.doc.revision, true, true))
	p := plan.passages[0]
	testing.expect_value(t, string(ed.doc.blocks[p.block].text[p.lo:p.hi]), "First")
	testing.expect(t, !reader_repeats(&plan, ed.doc.revision, false, true), "a whole-note reading starts at the cursor")
	testing.expect(t, !reader_repeats(&plan, ed.doc.revision, true, false), "nothing has ended")
	editor_insert_text(&ed, "x")
	testing.expect(t, !reader_repeats(&plan, ed.doc.revision, true, true), "the text changed")
}

@(test)
test_ner_follows_a_renamed_note :: proc(t: ^testing.T) {
	root := "C:/seekertype-target/test-ws-ner-move"
	_ = os.remove_all(root)
	ws: Workspace
	testing.expect(t, workspace_open(&ws, root))
	defer workspace_close(&ws)
	rel, ok := workspace_create_note(&ws, "Before", "# Before\n")
	testing.expect(t, ok)
	id := workspace_entry_id(&ws, rel, .Note)
	// the finder starts on Before.md; the note is renamed while it runs
	_, err := workspace_rename(&ws, rel, .Note, "After")
	testing.expect_value(t, err, Tree_Error.None)
	at, found := workspace_note_by_id(&ws, id)
	testing.expect(t, found)
	testing.expect_value(t, at, "After.md")
	workspace_publish_ner(&ws, at, {{.Location, "Vellmoor", 0.9}})
	testing.expect_value(t, ws.ner[0].rel, "After.md")

	// deleted meanwhile: nowhere to file it, even when a new note takes the old name
	stamp, terr := workspace_trash(&ws, "After.md", .Note)
	testing.expect_value(t, terr, Tree_Error.None)
	_, _ = workspace_create_note(&ws, "After", "# Another\n")
	_, found = workspace_note_by_id(&ws, id)
	testing.expect(t, !found)
	// deleted and brought back under another name: found again
	back, _, rerr := workspace_restore(&ws, stamp)
	testing.expect_value(t, rerr, Tree_Error.None)
	at, found = workspace_note_by_id(&ws, id)
	testing.expect(t, found)
	testing.expect_value(t, at, back)
	_, found = workspace_note_by_id(&ws, 0)
	testing.expect(t, !found)
}
