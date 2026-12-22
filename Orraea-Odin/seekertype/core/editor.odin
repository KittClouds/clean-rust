package seeker_core

// The headless editor: document + selection + history + outward events. Every
// mutation goes through here so undo, revision and dirty tracking stay consistent.

import "core:strings"

Editor :: struct {
	doc:          Document,
	sel:          Selection,
	history:      History,
	events:       [dynamic]Editor_Event,
	dirty:        bool,
	saved_rev:    u64,
	typing_style: Style, // pending style for the next inserted text at a collapsed caret
	has_typing:   bool,
	goal_x:       f32,   // remembered x for vertical caret motion (owned by the view)
	highlights:   Highlight_State,
	agent:        Agent_State,
	changes:      Change_Log,
	pending:      Pending_Edit,
}

editor_init :: proc(ed: ^Editor, allocator := context.allocator) {
	document_init(&ed.doc, allocator)
	history_init(&ed.history, allocator)
	ed.events = make([dynamic]Editor_Event, 0, 16, allocator)
	highlight_state_init(&ed.highlights, allocator)
	append(&ed.doc.blocks, block_make(&ed.doc, .Paragraph))
}

editor_destroy :: proc(ed: ^Editor) {
	document_destroy(&ed.doc)
	history_destroy(&ed.history)
	delete(ed.events)
	highlight_state_destroy(&ed.highlights)
	agent_state_destroy(&ed.agent)
	ed^ = {}
}

editor_load :: proc(ed: ^Editor, markdown: string) {
	document_load_markdown(&ed.doc, markdown)
	history_clear(&ed.history)
	ed.sel = {}
	ed.dirty = false
	ed.saved_rev = ed.doc.revision
	highlight_clear(&ed.highlights, .Semantic)
	highlight_clear(&ed.highlights, .Narration)
	ed.has_typing = false
	ed.pending = {}
	agent_page_reset(&ed.agent.page)
	change_log_reset(&ed.changes)
}

editor_mark_saved :: proc(ed: ^Editor) {
	ed.dirty = false
	ed.saved_rev = ed.doc.revision
}

// Ends a mutation: records the splice it declared in edit_begin (or a full change if it
// declared none), renumbers the list run around it and bumps the revision.
@(private)
changed :: proc(ed: ^Editor) {
	if ed.pending.active {
		p := ed.pending
		ed.pending = {}
		history_commit(&ed.history, &ed.doc)
		d := len(ed.doc.blocks) - p.len_before
		c := Block_Change{p.lo, p.hi, p.hi + d}
		olds := make([dynamic]Ordinal_Change, 0, 8, context.temp_allocator)
		if rlo, rhi, any := renumber_range(&ed.doc, c.lo, c.new_hi, &olds); any {
			// renumbering reached past the edit: the undo entry must cover those blocks
			if rlo < c.lo || rhi > c.new_hi do history_widen(&ed.history, &ed.doc, rlo, rhi, olds[:])
			c = change_compose(c, Block_Change{rlo, rhi, rhi})
		}
		change_log_record(&ed.changes, c)
		bump(ed)
	} else {
		renumber_ordered(&ed.doc)
		change_log_reset(&ed.changes)
		bump(ed)
	}
}

@(private)
changed_range :: proc(ed: ^Editor, c: Block_Change) {
	cc := c
	if rlo, rhi, any := renumber_range(&ed.doc, c.lo, c.new_hi); any {
		cc = change_compose(cc, Block_Change{rlo, rhi, rhi})
	}
	change_log_record(&ed.changes, cc)
	bump(ed)
}

@(private)
bump :: proc(ed: ^Editor) {
	ed.doc.revision += 1
	ed.dirty = true
	ed.has_typing = false
	// stale paint must never drift onto new text
	highlight_clear(&ed.highlights, .Narration)
	highlight_invalidate(&ed.highlights)
	append(&ed.events, Editor_Event{kind = .Document_Changed, revision = ed.doc.revision})
}

editor_clamp :: proc(ed: ^Editor, p: Doc_Pos) -> Doc_Pos {
	q := p
	q.block = clamp(q.block, 0, len(ed.doc.blocks) - 1)
	q.off = clamp(q.off, 0, len(ed.doc.blocks[q.block].text))
	for q.off > 0 && q.off < len(ed.doc.blocks[q.block].text) && editor_text_is_continuation(ed.doc.blocks[q.block].text[q.off]) do q.off -= 1
	return q
}

editor_set_selection :: proc(ed: ^Editor, s: Selection) {
	ed.sel = Selection{editor_clamp(ed, s.anchor), editor_clamp(ed, s.head)}
	ed.has_typing = false
	history_break_group(&ed.history)
}

editor_caret :: #force_inline proc(ed: ^Editor) -> Doc_Pos {
	return ed.sel.head
}

// Deletes the selected range (possibly spanning blocks). No history capture.
@(private)
delete_range :: proc(ed: ^Editor, lo, hi: Doc_Pos) {
	doc := &ed.doc
	if lo.block == hi.block {
		block_delete(&doc.blocks[lo.block], lo.off, hi.off)
	} else {
		first := &doc.blocks[lo.block]
		last := &doc.blocks[hi.block]
		block_truncate(first, lo.off)
		block_append_range(first, last, hi.off, len(last.text))
		for k := hi.block; k > lo.block; k -= 1 do document_remove_block(doc, k)
	}
	ed.sel = Selection{lo, lo}
}

editor_selected_text :: proc(ed: ^Editor, allocator := context.allocator) -> string {
	lo, hi := selection_ordered(ed.sel)
	sb := strings.builder_make(0, 64, allocator)
	for bi in lo.block ..= hi.block {
		b := &ed.doc.blocks[bi]
		a := bi == lo.block ? lo.off : 0
		z := bi == hi.block ? hi.off : len(b.text)
		if bi > lo.block do strings.write_byte(&sb, '\n')
		strings.write_string(&sb, string(b.text[a:z]))
	}
	return strings.to_string(sb)
}

editor_style_at :: proc(ed: ^Editor, p: Doc_Pos) -> (Style, u16) {
	b := &ed.doc.blocks[p.block]
	if len(b.text) == 0 do return {}, 0
	i := p.off > 0 ? p.off - 1 : 0
	if i >= len(b.text) do i = len(b.text) - 1
	return b.style[i], b.link[i]
}

editor_insert_text :: proc(ed: ^Editor, s: string) {
	if len(s) == 0 do return
	group := Edit_Group.Typing
	if !selection_empty(ed.sel) || strings.contains_rune(s, '\n') || len(s) > 1 && strings.index_byte(s, ' ') >= 0 do group = .None
	{
		lo, hi := selection_ordered(ed.sel)
		edit_begin(ed, lo.block, hi.block + 1, group)
	}
	typing, has := ed.typing_style, ed.has_typing
	if !selection_empty(ed.sel) {
		lo, hi := selection_ordered(ed.sel)
		delete_range(ed, lo, hi)
	}
	p := ed.sel.head
	b := &ed.doc.blocks[p.block]
	st, lk := editor_style_at(ed, p)
	// links do not extend past their end
	if lk != 0 && p.off == len(b.text) do lk = 0
	if has do st = typing
	if b.kind == .Code || b.kind == .Raw do st, lk = {}, 0
	// multi-line text: split into blocks for paragraphs, keep '\n' in code/raw
	if b.kind != .Code && b.kind != .Raw && strings.contains_rune(s, '\n') {
		rest := s
		first := true
		for len(rest) > 0 || first {
			nl := strings.index_byte(rest, '\n')
			piece := nl < 0 ? rest : rest[:nl]
			piece = strings.trim_suffix(piece, "\r")
			if !first do split_block_at_caret(ed)
			b = &ed.doc.blocks[ed.sel.head.block]
			block_insert(b, ed.sel.head.off, piece, st, lk)
			ed.sel.head.off += len(piece)
			ed.sel.anchor = ed.sel.head
			first = false
			if nl < 0 do break
			rest = rest[nl + 1:]
		}
	} else {
		block_insert(b, p.off, s, st, lk)
		ed.sel.head.off += len(s)
		ed.sel.anchor = ed.sel.head
	}
	changed(ed)
	if len(s) == 1 && s[0] == ' ' do apply_markdown_shortcut(ed)
	if len(s) == 1 && (s[0] == '*' || s[0] == '_' || s[0] == '`' || s[0] == '~') do apply_inline_shortcut(ed)
}

// Typing the closing delimiter of `**x**`, `*x*`, `_x_`, `~~x~~` or `` `x` `` turns the
// span into styled text, as a separate undo step so Ctrl+Z restores the literal markers.
@(private)
apply_inline_shortcut :: proc(ed: ^Editor) -> bool {
	p := ed.sel.head
	b := &ed.doc.blocks[p.block]
	if b.kind == .Code || b.kind == .Raw || b.kind == .Separator do return false
	t := b.text[:p.off]
	n := len(t)
	c := t[n - 1]
	dl := 1
	if (c == '*' || c == '~') && n >= 2 && t[n - 2] == c do dl = 2
	if c == '~' && dl != 2 do return false
	close_lo := n - dl
	if close_lo < 1 do return false
	// the closing marker must follow content, not whitespace
	if t[close_lo - 1] == ' ' do return false
	if .Code in b.style[close_lo - 1] && c != '`' do return false
	for o := close_lo - 1; o - dl + 1 >= 0; o -= 1 {
		open_lo := o - dl + 1
		match := true
		for k in 0 ..< dl do if t[open_lo + k] != c do match = false
		if !match do continue
		// opening marker: not doubled beyond its length, followed by non-space content
		if open_lo > 0 && t[open_lo - 1] == c do return false
		content_lo := open_lo + dl
		if content_lo >= close_lo do return false
		if t[content_lo] == ' ' do return false
		if c == '_' && open_lo > 0 && is_word_byte(t[open_lo - 1]) do return false
		for j in open_lo ..< close_lo do if .Code in b.style[j] do return false
		if c == '*' && dl == 1 {
			// a single '*' must not be half of an unfinished '**'
			if close_lo + 1 < len(b.text) && b.text[close_lo + 1] == '*' do return false
		}
		flag: Style_Flag
		switch {
		case c == '`':           flag = .Code
		case c == '~':           flag = .Strike
		case c == '*' && dl == 2: flag = .Bold
		case:                    flag = .Italic
		}
		edit_begin(ed, p.block, p.block + 1, .None)
		block_delete(b, close_lo, close_lo + dl)
		block_delete(b, open_lo, open_lo + dl)
		lo := open_lo
		hi := close_lo - dl
		for j in lo ..< hi {
			if flag == .Code do b.style[j] = {.Code}
			else do b.style[j] += {flag}
		}
		ed.sel = Selection{{p.block, hi}, {p.block, hi}}
		changed(ed)
		// keep typing plain after the converted span
		ed.typing_style = flag == .Code ? {} : b.style[hi - 1] - {flag}
		ed.has_typing = true
		return true
	}
	return false
}

// Typing "# ", "- ", "1. ", "> ", "[ ] " at the start of a paragraph converts it.
@(private)
apply_markdown_shortcut :: proc(ed: ^Editor) {
	p := ed.sel.head
	b := &ed.doc.blocks[p.block]
	if b.kind != .Paragraph do return
	t := string(b.text[:p.off])
	kind := Block_Kind.Paragraph
	level: u8 = 0
	checked := false
	switch t {
	case "# ":      kind, level = .Heading, 1
	case "## ":     kind, level = .Heading, 2
	case "### ":    kind, level = .Heading, 3
	case "#### ":   kind, level = .Heading, 4
	case "##### ":  kind, level = .Heading, 5
	case "###### ": kind, level = .Heading, 6
	case "- ", "* ", "+ ": kind = .Bullet
	case "1. ", "1) ": kind = .Ordered
	case "> ":      kind = .Quote
	case "[ ] ", "- [ ] ": kind = .Task
	case "[x] ", "- [x] ": kind, checked = .Task, true
	case:
		return
	}
	history_break_group(&ed.history)
	edit_begin(ed, p.block, p.block + 1, .None)
	block_delete(b, 0, p.off)
	b.kind = kind
	if kind == .Heading do b.level = level
	else do b.level = 0
	b.checked = checked
	b.ordinal = 1
	ed.sel = Selection{{p.block, 0}, {p.block, 0}}
	changed(ed)
}

@(private)
split_block_at_caret :: proc(ed: ^Editor) {
	doc := &ed.doc
	p := ed.sel.head
	b := &doc.blocks[p.block]
	nb_kind := b.kind
	#partial switch b.kind {
	case .Heading, .Separator, .Raw, .Code, .Callout, .Quote:
		nb_kind = .Paragraph
	}
	nb := block_make(doc, nb_kind)
	nb.level = b.kind == .Heading ? 0 : b.level
	nb.ordinal = b.ordinal + 1
	block_append_range(&nb, b, p.off, len(b.text))
	block_truncate(b, p.off)
	// heading split at the very start keeps the heading below
	if b.kind == .Heading && p.off == 0 && len(nb.text) > 0 {
		nb.kind = .Heading
		nb.level = b.level
		b.kind = .Paragraph
		b.level = 0
	}
	document_insert_block(doc, p.block + 1, nb)
	ed.sel = Selection{{p.block + 1, 0}, {p.block + 1, 0}}
}

editor_enter :: proc(ed: ^Editor, soft: bool) {
	{
		lo, hi := selection_ordered(ed.sel)
		edit_begin(ed, lo.block, hi.block + 1, .None)
	}
	if !selection_empty(ed.sel) {
		lo, hi := selection_ordered(ed.sel)
		delete_range(ed, lo, hi)
	}
	p := ed.sel.head
	b := &ed.doc.blocks[p.block]
	switch {
	case b.kind == .Code || b.kind == .Raw || soft:
		if b.kind == .Code && !soft && strings.has_suffix(string(b.text[:p.off]), "\n\n") && p.off == len(b.text) {
			// two blank lines at the end of a code block leave it
			block_truncate(b, p.off - 2)
			nb := block_make(&ed.doc, .Paragraph)
			document_insert_block(&ed.doc, p.block + 1, nb)
			ed.sel = Selection{{p.block + 1, 0}, {p.block + 1, 0}}
		} else {
			block_insert(b, p.off, "\n", {}, 0)
			ed.sel.head.off += 1
			ed.sel.anchor = ed.sel.head
		}
	case is_list_kind(b.kind) && len(b.text) == 0:
		// empty list item: outdent, then leave the list
		if b.level > 0 {
			b.level -= 1
		} else {
			b.kind = .Paragraph
		}
	case b.kind == .Paragraph && string(b.text[:]) == "```":
		block_truncate(b, 0)
		b.kind = .Code
	case b.kind == .Paragraph && (string(b.text[:]) == "---" || string(b.text[:]) == "***"):
		block_truncate(b, 0)
		b.kind = .Separator
		nb := block_make(&ed.doc, .Paragraph)
		document_insert_block(&ed.doc, p.block + 1, nb)
		ed.sel = Selection{{p.block + 1, 0}, {p.block + 1, 0}}
	case:
		split_block_at_caret(ed)
		nb := &ed.doc.blocks[ed.sel.head.block]
		if nb.kind == .Task do nb.checked = false
	}
	changed(ed)
}

editor_backspace :: proc(ed: ^Editor, word: bool) {
	if !selection_empty(ed.sel) {
		lo, hi := selection_ordered(ed.sel)
		edit_begin(ed, lo.block, hi.block + 1, .None)
		delete_range(ed, lo, hi)
		changed(ed)
		return
	}
	p := ed.sel.head
	b := &ed.doc.blocks[p.block]
	if p.off > 0 {
		edit_begin(ed, p.block, p.block + 1, word ? .None : .Deleting)
		lo := word ? word_left(b.text[:], p.off) : utf8_prev(b.text[:], p.off)
		block_delete(b, lo, p.off)
		ed.sel = Selection{{p.block, lo}, {p.block, lo}}
		changed(ed)
		return
	}
	// at block start: unwrap structure first, then merge
	if b.kind != .Paragraph && b.kind != .Separator {
		edit_begin(ed, p.block, p.block + 1, .None)
		if is_list_kind(b.kind) && b.level > 0 {
			b.level -= 1
		} else {
			b.kind = .Paragraph
			b.level = 0
		}
		changed(ed)
		return
	}
	if p.block == 0 do return
	edit_begin(ed, p.block - 1, p.block + 1, .None)
	b = &ed.doc.blocks[p.block]
	prev := &ed.doc.blocks[p.block - 1]
	if prev.kind == .Separator {
		document_remove_block(&ed.doc, p.block - 1)
		ed.sel = Selection{{p.block - 1, 0}, {p.block - 1, 0}}
		changed(ed)
		return
	}
	join := len(prev.text)
	block_append_range(prev, b, 0, len(b.text))
	document_remove_block(&ed.doc, p.block)
	ed.sel = Selection{{p.block - 1, join}, {p.block - 1, join}}
	changed(ed)
}

editor_delete_forward :: proc(ed: ^Editor, word: bool) {
	if !selection_empty(ed.sel) {
		editor_backspace(ed, false)
		return
	}
	p := ed.sel.head
	b := &ed.doc.blocks[p.block]
	if p.off < len(b.text) {
		edit_begin(ed, p.block, p.block + 1, word ? .None : .Deleting)
		hi := word ? word_right(b.text[:], p.off) : utf8_next(b.text[:], p.off)
		block_delete(b, p.off, hi)
		changed(ed)
		return
	}
	if p.block + 1 >= len(ed.doc.blocks) do return
	edit_begin(ed, p.block, p.block + 2, .None)
	b = &ed.doc.blocks[p.block]
	next := &ed.doc.blocks[p.block + 1]
	if next.kind == .Separator {
		document_remove_block(&ed.doc, p.block + 1)
	} else {
		block_append_range(b, next, 0, len(next.text))
		document_remove_block(&ed.doc, p.block + 1)
	}
	changed(ed)
}

editor_undo :: proc(ed: ^Editor) -> bool {
	c, ok := history_undo(&ed.history, &ed.doc, &ed.sel)
	if !ok do return false
	ed.pending = {}
	ed.sel = Selection{editor_clamp(ed, ed.sel.anchor), editor_clamp(ed, ed.sel.head)}
	changed_range(ed, c)
	return true
}

editor_redo :: proc(ed: ^Editor) -> bool {
	c, ok := history_redo(&ed.history, &ed.doc, &ed.sel)
	if !ok do return false
	ed.pending = {}
	ed.sel = Selection{editor_clamp(ed, ed.sel.anchor), editor_clamp(ed, ed.sel.head)}
	changed_range(ed, c)
	return true
}

// Toggles an inline style over the selection (or the pending typing style).
editor_toggle_style :: proc(ed: ^Editor, f: Style_Flag) {
	if selection_empty(ed.sel) {
		st, _ := editor_style_at(ed, ed.sel.head)
		if ed.has_typing do st = ed.typing_style
		if f in st do st -= {f}
		else do st += {f}
		ed.typing_style = st
		ed.has_typing = true
		return
	}
	lo, hi := selection_ordered(ed.sel)
	all_on := true
	for bi in lo.block ..= hi.block {
		b := &ed.doc.blocks[bi]
		a := bi == lo.block ? lo.off : 0
		z := bi == hi.block ? hi.off : len(b.text)
		for i in a ..< z do if f not_in b.style[i] && !is_space(b.text[i]) do all_on = false
	}
	edit_begin(ed, lo.block, hi.block + 1, .None)
	for bi in lo.block ..= hi.block {
		b := &ed.doc.blocks[bi]
		if b.kind == .Code || b.kind == .Raw do continue
		a := bi == lo.block ? lo.off : 0
		z := bi == hi.block ? hi.off : len(b.text)
		for i in a ..< z {
			if all_on do b.style[i] -= {f}
			else do b.style[i] += {f}
		}
	}
	changed(ed)
}

editor_style_state :: proc(ed: ^Editor) -> Style {
	if selection_empty(ed.sel) {
		if ed.has_typing do return ed.typing_style
		st, _ := editor_style_at(ed, ed.sel.head)
		return st
	}
	lo, hi := selection_ordered(ed.sel)
	acc := Style{.Bold, .Italic, .Underline, .Strike, .Code}
	any := false
	for bi in lo.block ..= hi.block {
		b := &ed.doc.blocks[bi]
		a := bi == lo.block ? lo.off : 0
		z := bi == hi.block ? hi.off : len(b.text)
		for i in a ..< z {
			if is_space(b.text[i]) do continue
			acc &= b.style[i]
			any = true
		}
	}
	return any ? acc : {}
}

editor_set_link :: proc(ed: ^Editor, url: string) {
	if selection_empty(ed.sel) do return
	lo, hi := selection_ordered(ed.sel)
	if lo.block != hi.block do return
	edit_begin(ed, lo.block, lo.block + 1, .None)
	id: u16 = 0
	if len(url) > 0 do id = document_intern_link(&ed.doc, url)
	b := &ed.doc.blocks[lo.block]
	for i in lo.off ..< hi.off do b.link[i] = id
	changed(ed)
}

editor_toggle_task :: proc(ed: ^Editor, block: int) {
	if block < 0 || block >= len(ed.doc.blocks) || ed.doc.blocks[block].kind != .Task do return
	edit_begin(ed, block, block + 1, .None)
	ed.doc.blocks[block].checked = !ed.doc.blocks[block].checked
	changed(ed)
}

editor_indent :: proc(ed: ^Editor, delta: int) {
	lo, hi := selection_ordered(ed.sel)
	edit_begin(ed, lo.block, hi.block + 1, .None)
	any := false
	for bi in lo.block ..= hi.block {
		b := &ed.doc.blocks[bi]
		if !is_list_kind(b.kind) do continue
		nl := clamp(int(b.level) + delta, 0, 8)
		if nl != int(b.level) {
			b.level = u8(nl)
			any = true
		}
	}
	if any do changed(ed)
}

editor_select_all :: proc(ed: ^Editor) {
	last := len(ed.doc.blocks) - 1
	editor_set_selection(ed, Selection{{0, 0}, {last, len(ed.doc.blocks[last].text)}})
}

editor_request_save :: proc(ed: ^Editor) {
	append(&ed.events, Editor_Event{kind = .Save_Requested, revision = ed.doc.revision})
}

editor_markdown :: proc(ed: ^Editor, allocator := context.allocator) -> string {
	return document_to_markdown_string(&ed.doc, allocator)
}

// What a save writes: the document without unadopted (Provisional) agent blocks.
editor_markdown_persisted :: proc(ed: ^Editor, allocator := context.allocator) -> string {
	sb := strings.builder_make(allocator)
	document_to_markdown(&ed.doc, &sb, nil, true)
	return strings.to_string(sb)
}
