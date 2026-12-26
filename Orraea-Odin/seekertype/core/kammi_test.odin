package seeker_core

import "core:strings"
import "core:testing"

@(private = "file")
PAGE :: "# Road\n\nMara reached the gate at dusk.\n\n- one\n- two\n\nTODO fix\n"

@(private = "file")
start :: proc(ed: ^Editor, md := PAGE) {
	editor_init(ed)
	editor_load(ed, md)
	page_turn_begin(ed, "test")
}

@(private = "file")
call :: proc(name: string, kv: ..string) -> Kammi_Call {
	c := Kammi_Call{name = name, done = true, params = make([dynamic]Kammi_Param, context.temp_allocator)}
	for i := 0; i + 1 < len(kv); i += 2 do append(&c.params, Kammi_Param{kv[i], kv[i + 1], true})
	return c
}

@(private = "file")
seen :: proc(ed: ^Editor) -> string {
	sb := strings.builder_make(context.temp_allocator)
	page_view(ed, &sb)
	return strings.to_string(sb)
}

@(test)
test_page_write_streams_and_settles :: proc(t: ^testing.T) {
	ed: Editor
	start(&ed)
	defer editor_destroy(&ed)
	editor_set_selection(&ed, {{4, 4}, {4, 4}}) // the person's caret, in the TODO line
	mine := ed.doc.blocks[4].id
	testing.expect_value(t, page_goto(&ed, 2), Page_Error.None)
	testing.expect_value(t, page_write_begin(&ed), Page_Error.None)
	src := "The rain **came** later.\n\n## Next\n\nMore words here."
	ids: [2]Block_Id
	for i in 0 ..< len(src) {
		testing.expect_value(t, page_write_push(&ed, src[i:i + 1]), Page_Error.None)
		if i == 30 do ids[0] = ed.doc.blocks[2].id
	}
	ids[1] = ed.doc.blocks[2].id
	page_write_end(&ed)
	testing.expect_value(t, ids[0], ids[1]) // blocks keep their identity as text arrives
	testing.expect_value(t, md_of(&ed), "# Road\n\nMara reached the gate at dusk.\n\nThe rain **came** later.\n\n## Next\n\nMore words here.\n\n- one\n- two\n\nTODO fix\n")
	// nothing reaches the disk, and the person's caret stayed where it was
	testing.expect_value(t, editor_markdown_persisted(&ed, context.temp_allocator), PAGE)
	testing.expect_value(t, ed.doc.blocks[ed.sel.head.block].id, mine)
	testing.expect_value(t, ed.sel.head.off, 4)
	testing.expect_value(t, page_line_of_block(&ed, page_cursor(&ed).block), 5)
	// one undo takes the whole write back
	testing.expect(t, editor_undo(&ed))
	testing.expect_value(t, md_of(&ed), PAGE)
	testing.expect(t, editor_redo(&ed))
	testing.expect_value(t, editor_agent_settle(&ed, true), 3)
	testing.expect(t, strings.contains(editor_markdown_persisted(&ed, context.temp_allocator), "The rain **came** later."))
	testing.expect_value(t, ed.doc.blocks[ed.sel.head.block].id, mine)
}

@(test)
test_page_delete_and_edit_wait_for_the_person :: proc(t: ^testing.T) {
	ed: Editor
	start(&ed)
	defer editor_destroy(&ed)
	c := call("delete", "from", "5", "to", "5")
	_, _, ok := kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	c = call("edit", "find", "at dusk", "with", "at **midnight**")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	testing.expect_value(t, seen(&ed), "1| # Road\n2| Mara reached the gate at **midnight**.\n3| - one\n4| - two\n")
	testing.expect_value(t, editor_markdown_persisted(&ed, context.temp_allocator), PAGE)
	added, struck := editor_agent_pending(&ed)
	testing.expect_value(t, added, 1)
	testing.expect_value(t, struck, 2)
	// a second edit works on the draft, not on another copy
	c = call("edit", "find", "midnight", "with", "dawn")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	added, struck = editor_agent_pending(&ed)
	testing.expect_value(t, added, 1)
	testing.expect_value(t, struck, 2)
	editor_agent_settle(&ed, false)
	testing.expect_value(t, md_of(&ed), PAGE)
	testing.expect(t, editor_undo(&ed))
	editor_agent_settle(&ed, true)
	testing.expect_value(t, md_of(&ed), "# Road\n\nMara reached the gate at **dawn**.\n\n- one\n- two\n")
	testing.expect_value(t, editor_markdown_persisted(&ed, context.temp_allocator), md_of(&ed))
}

@(test)
test_page_replace_insert_and_ends :: proc(t: ^testing.T) {
	ed: Editor
	start(&ed)
	defer editor_destroy(&ed)
	c := call("replace", "from", "3", "to", "5", "text", "1. first\n2. second")
	_, _, ok := kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	testing.expect_value(t, seen(&ed), "1| # Road\n2| Mara reached the gate at dusk.\n3| 1. first\n4| 2. second\n")
	c = call("goto", "line", "0")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	c = call("write", "text", "Before everything.")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	c = call("select", "text", "the gate")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	c = call("insert", "text", "a wall")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	c = call("insert", "text", " and stopped")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	testing.expect_value(t, seen(&ed), "1| Before everything.\n2| # Road\n3| Mara reached a wall and stopped at dusk.\n4| 1. first\n5| 2. second\n")
	c = call("goto", "line", "9")
	reply: string
	reply, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, !ok)
	testing.expect_value(t, reply, "There is no such line. The page has 5 lines.")
	c = call("delete", "from", "1", "to", "5")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	testing.expect_value(t, page_line_count(&ed), 0)
	c = call("write", "text", "Fresh start.")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	testing.expect_value(t, seen(&ed), "1| Fresh start.\n")
	c = call("undo")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect_value(t, md_of(&ed), PAGE)
	// an empty note
	editor_load(&ed, "")
	page_turn_begin(&ed, "test")
	c = call("write", "text", "Hello.")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	editor_agent_settle(&ed, true)
	testing.expect_value(t, md_of(&ed), "Hello.\n")
}

@(test)
test_page_cursor_and_person_typing :: proc(t: ^testing.T) {
	ed: Editor
	start(&ed)
	defer editor_destroy(&ed)
	_, err := page_find(&ed, "the gate")
	testing.expect_value(t, err, Page_Error.None)
	at := page_cursor(&ed)
	editor_set_selection(&ed, {{1, 0}, {1, 0}})
	editor_insert_text(&ed, "So ")
	testing.expect_value(t, page_cursor(&ed).off, at.off + 3)
	editor_enter(&ed, false) // splits the line above the agent's cursor
	testing.expect(t, page_cursor(&ed).block <= 2)
	// typing into what the agent is still writing keeps the person's words
	testing.expect_value(t, page_goto(&ed, page_line_count(&ed)), Page_Error.None)
	page_write_begin(&ed)
	page_write_push(&ed, "The bell ")
	last := len(ed.doc.blocks) - 1
	editor_set_selection(&ed, {{last, 3}, {last, 3}})
	editor_insert_text(&ed, " old")
	page_write_push(&ed, "rang twice.")
	page_write_end(&ed)
	md := md_of(&ed)
	testing.expect(t, strings.contains(md, "The old bell"))
	testing.expect(t, strings.contains(md, "rang twice."))
}

@(test)
test_kammi_parse_partial :: proc(t: ^testing.T) {
	end, none := kammi_parse("Twelve [1].</s>\n")
	testing.expect(t, end == "Twelve [1]." && len(none) == 0)
	out := "On it.\n<function name=\"write\"><param name=\"text\"><![CDATA[Café <b>\n\nTwo]]></param></function>"
	longest := 0
	for n in 0 ..= len(out) {
		say, calls := kammi_parse(out[:n])
		testing.expect(t, strings.has_prefix("On it.", say))
		if len(calls) == 0 do continue
		v, done, ok := kammi_param(&calls[0], "text")
		if !ok do continue
		testing.expectf(t, strings.has_prefix("Café <b>\n\nTwo", v), "%q", v)
		testing.expect(t, len(v) >= longest) // never takes back what it gave
		longest = len(v)
		if n == len(out) do testing.expect(t, done && calls[0].done && v == "Café <b>\n\nTwo")
	}
	say, calls := kammi_parse("<think>\nhm\n</think>\n\n<function name=\"delete\"><param name=\"from\">7</param><param name=\"to\">8</param></function>Gone.")
	testing.expect_value(t, say, "Gone.")
	testing.expect_value(t, len(calls), 1)
	v, _, _ := kammi_param(&calls[0], "to")
	testing.expect_value(t, v, "8")
}

@(test)
test_page_context_window :: proc(t: ^testing.T) {
	ed: Editor
	editor_init(&ed)
	defer editor_destroy(&ed)
	sb := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 200 {
		if i % 50 == 0 do strings.write_string(&sb, "## Part\n\n")
		strings.write_string(&sb, "A line of the story that goes on for a while.\n\n")
	}
	editor_load(&ed, strings.to_string(sb))
	page_goto(&ed, 100)
	c := page_context(&ed, "Long", 2000)
	testing.expect(t, len(c) < 2600)
	testing.expect(t, strings.contains(c, "The page \"Long\" has 204 lines."))
	testing.expect(t, strings.contains(c, "\n100| "))
	testing.expect(t, strings.contains(c, "\n1| Part\n"))
	testing.expect(t, strings.contains(c, "Your cursor is at the end of line 100."))
}

@(test)
test_kammi_book_roundtrip :: proc(t: ^testing.T) {
	th := Kammi_Thread{title = strings.clone("A\ttitle")}
	defer kammi_thread_destroy(&th)
	append(&th.messages, Kammi_Message{role = .User, time = 5, note = strings.clone("a.md"), text = strings.clone("line\nback\\slash\\n")})
	m := Kammi_Message{role = .Agent, state = .Streaming, time = 6, model = strings.clone("m"), text = strings.clone("ok")}
	append(&m.steps, Kammi_Step{true, strings.clone("moved to line 3")})
	m.library, m.words = true, strings.clone("ferry\tauction")
	append(&m.sources, Kammi_Source{strings.clone("research:run:a"), strings.clone("r-1"), strings.clone("A\nrun"), strings.clone("failed · proposed · HOLD")})
	append(&th.messages, m)
	sb := strings.builder_make(context.temp_allocator)
	kammi_thread_serialize(&th, &sb)
	back, ok := kammi_thread_parse(strings.to_string(sb))
	defer kammi_thread_destroy(&back)
	testing.expect(t, ok)
	testing.expect_value(t, back.title, th.title)
	testing.expect_value(t, back.messages[0].text, th.messages[0].text)
	testing.expect_value(t, back.messages[1].state, Kammi_State.Interrupted)
	testing.expect_value(t, back.messages[1].steps[0].text, "moved to line 3")
	testing.expect(t, !back.messages[0].library && back.messages[1].library)
	testing.expect_value(t, back.messages[1].words, "ferry\tauction")
	testing.expect_value(t, back.messages[1].sources[0], m.sources[0])
	b := Kammi_Book{instructions = strings.clone("Be\nbrief"), direct = true}
	defer kammi_book_destroy(&b)
	append(&b.proposals, Kammi_Proposal{9, .Approved, strings.clone("n.md"), strings.clone("text")})
	kammi_feed(&b, 3, "hello")
	sb2 := strings.builder_make(context.temp_allocator)
	kammi_book_serialize(&b, &sb2)
	b2 := kammi_book_parse(strings.to_string(sb2))
	defer kammi_book_destroy(&b2)
	testing.expect_value(t, b2.instructions, "Be\nbrief")
	testing.expect(t, b2.direct && !b2.note_out)
	testing.expect_value(t, b2.proposals[0].state, Proposal_State.Approved)
	testing.expect_value(t, b2.feed[0].text, "hello")
	testing.expect(t, kammi_secret("use sk-abcdefghijklmnopqrstu please"))
	testing.expect(t, !kammi_secret("the sk-y was grey; my password was forgotten"))
}

@(test)
test_page_draft_survives_reopen :: proc(t: ^testing.T) {
	ed: Editor
	start(&ed)
	defer editor_destroy(&ed)
	c := call("delete", "from", "5", "to", "5")
	kammi_call_run(&ed, &c)
	c = call("replace", "from", "3", "to", "3", "text", "- uno\n  - nested [link](http://x.y)")
	kammi_call_run(&ed, &c)
	c = call("goto", "line", "2")
	kammi_call_run(&ed, &c)
	c = call("write", "text", "```\ncode\tx\n\nmore\n```\n\nPara.")
	kammi_call_run(&ed, &c)
	want := seen(&ed)
	text, ok := page_draft_serialize(&ed, PAGE)
	testing.expect(t, ok)
	re: Editor
	editor_init(&re)
	defer editor_destroy(&re)
	editor_load(&re, PAGE)
	testing.expect(t, !page_draft_apply(&re, "other text", text)) // the note moved on
	testing.expect(t, page_draft_apply(&re, PAGE, text))
	testing.expect_value(t, seen(&re), want)
	testing.expect_value(t, page_cursor(&re), page_cursor(&ed))
	testing.expect_value(t, editor_markdown_persisted(&re, context.temp_allocator), PAGE)
	testing.expect(t, !re.dirty)
	editor_agent_settle(&re, false)
	testing.expect_value(t, md_of(&re), PAGE)
}

// Typing in a struck line takes it back; blank lines left behind don't stop the draft.
@(test)
test_person_reclaims_struck_line :: proc(t: ^testing.T) {
	ed: Editor
	start(&ed)
	defer editor_destroy(&ed)
	c := call("delete", "from", "3", "to", "3")
	kammi_call_run(&ed, &c)
	c = call("delete", "from", "4", "to", "4") // line 5 of the note
	kammi_call_run(&ed, &c)
	_, struck := editor_agent_pending(&ed)
	testing.expect_value(t, struck, 2)
	at := -1
	for b, i in ed.doc.blocks do if b.struck_by != 0 {
		at = i
		break
	}
	ed.sel = {{at, len(ed.doc.blocks[at].text)}, {at, len(ed.doc.blocks[at].text)}}
	editor_insert_text(&ed, " Mine.")
	editor_enter(&ed, false)
	editor_enter(&ed, false)
	_, struck = editor_agent_pending(&ed)
	testing.expect_value(t, struck, 1)
	saved := editor_markdown_persisted(&ed, context.temp_allocator)
	text, ok := page_draft_serialize(&ed, saved)
	testing.expect(t, ok)
	re: Editor
	editor_init(&re)
	defer editor_destroy(&re)
	editor_load(&re, saved)
	testing.expect(t, page_draft_apply(&re, saved, text))
	_, struck = editor_agent_pending(&re)
	testing.expect_value(t, struck, 1)
	editor_agent_settle(&ed, true)
	testing.expect(t, strings.contains(md_of(&ed), " Mine."))
}

// "after" places new lines without moving first; copied line labels never reach the page.
@(test)
test_kammi_write_after_and_labels :: proc(t: ^testing.T) {
	ed: Editor
	start(&ed)
	defer editor_destroy(&ed)
	c := call("goto", "line", "2")
	kammi_call_run(&ed, &c)
	c = call("write", "after", "end", "text", "8| The last line.\n\n9| Truly 10| last.")
	_, _, ok := kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	n := len(ed.doc.blocks)
	testing.expect_value(t, string(ed.doc.blocks[n - 2].text[:]), "The last line.")
	testing.expect_value(t, string(ed.doc.blocks[n - 1].text[:]), "Truly 10| last.")
	c = call("write", "after", "top", "text", "First.")
	kammi_call_run(&ed, &c)
	testing.expect_value(t, page_line_of_block(&ed, page_cursor(&ed).block), 1)
	c = call("write", "after", "999", "text", "Past the end.")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, ok)
	testing.expect_value(t, string(ed.doc.blocks[len(ed.doc.blocks) - 1].text[:]), "Past the end.")
	c = call("write", "after", "-3", "text", "Nowhere.")
	_, _, ok = kammi_call_run(&ed, &c)
	testing.expect(t, !ok)

	// however it is cut while arriving, the text only ever grows
	whole := "<function name=\"write\"><param name=\"after\">end</param><param name=\"text\">12| One\n13| Two\n1999 was cold.</param></function>"
	last := ""
	for i in 0 ..= len(whole) {
		_, calls := kammi_parse(whole[:i])
		if len(calls) == 0 do continue
		text, _, has := kammi_text(&calls[0])
		if !has do continue
		testing.expect(t, strings.has_prefix(text, last))
		last = text
	}
	testing.expect_value(t, last, "One\nTwo\n1999 was cold.")
}
