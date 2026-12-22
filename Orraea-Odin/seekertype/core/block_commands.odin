package seeker_core

// Typed block commands. The selection toolbar, the block menu, keyboard shortcuts and
// agents all call this one path: validate, capture one undo step, mutate, mark dirty.

import "core:strings"

Block_Transform :: enum u8 {
	Paragraph,
	Heading1,
	Heading2,
	Heading3,
	Heading4,
	Heading5,
	Heading6,
	Bullet,
	Ordered,
	Task,
	Quote,
	Callout_Note,
	Callout_Tip,
	Callout_Important,
	Callout_Warning,
	Callout_Caution,
	Code,
}

Block_Insert :: enum u8 {
	Task,
	Quote,
	Callout,
	Separator,
	Code,
	Table,
}

Block_Command_Error :: enum u8 {
	None,
	Bad_Target,
	Bad_Dimensions,
	Not_Transformable,
}

MAX_TABLE_ROWS :: 64
MAX_TABLE_COLS :: 16

block_transform_label :: proc(t: Block_Transform) -> string {
	switch t {
	case .Paragraph:         return "Paragraph"
	case .Heading1:          return "Heading 1"
	case .Heading2:          return "Heading 2"
	case .Heading3:          return "Heading 3"
	case .Heading4:          return "Heading 4"
	case .Heading5:          return "Heading 5"
	case .Heading6:          return "Heading 6"
	case .Bullet:            return "Bulleted list"
	case .Ordered:           return "Numbered list"
	case .Task:              return "Task list"
	case .Quote:             return "Quote"
	case .Callout_Note:      return "Note"
	case .Callout_Tip:       return "Tip"
	case .Callout_Important: return "Important"
	case .Callout_Warning:   return "Warning"
	case .Callout_Caution:   return "Caution"
	case .Code:              return "Code block"
	}
	return ""
}

// The transform that describes a block's current kind (for the toolbar label).
block_current_transform :: proc(b: ^Block) -> Block_Transform {
	switch b.kind {
	case .Heading:
		return Block_Transform(int(Block_Transform.Heading1) + int(clamp(b.level, 1, 6)) - 1)
	case .Bullet:    return .Bullet
	case .Ordered:   return .Ordered
	case .Task:      return .Task
	case .Quote:     return .Quote
	case .Callout:   return Block_Transform(int(Block_Transform.Callout_Note) + int(b.callout))
	case .Code:      return .Code
	case .Paragraph, .Separator, .Raw:
	}
	return .Paragraph
}

@(private)
apply_transform :: proc(b: ^Block, t: Block_Transform) {
	was_list := is_list_kind(b.kind)
	if b.kind == .Code && t != .Code {
		// leaving code: inline styles start empty
		for &s in b.style do s = {}
	}
	switch t {
	case .Paragraph:
		b.kind = .Paragraph
	case .Heading1, .Heading2, .Heading3, .Heading4, .Heading5, .Heading6:
		b.kind = .Heading
		b.level = u8(int(t) - int(Block_Transform.Heading1) + 1)
	case .Bullet:
		b.kind = .Bullet
	case .Ordered:
		b.kind = .Ordered
		b.ordinal = 1
	case .Task:
		b.kind = .Task
	case .Quote:
		b.kind = .Quote
	case .Callout_Note, .Callout_Tip, .Callout_Important, .Callout_Warning, .Callout_Caution:
		b.kind = .Callout
		b.callout = Callout_Kind(int(t) - int(Block_Transform.Callout_Note))
	case .Code:
		b.kind = .Code
		for &s in b.style do s = {}
		for &l in b.link do l = 0
	}
	if b.kind != .Heading && !(is_list_kind(b.kind) && was_list) do b.level = 0
}

// Transforms every block touched by the selection.
editor_transform_blocks :: proc(ed: ^Editor, t: Block_Transform) -> Block_Command_Error {
	lo, hi := selection_ordered(ed.sel)
	if lo.block < 0 || hi.block >= len(ed.doc.blocks) do return .Bad_Target
	for bi in lo.block ..= hi.block {
		k := ed.doc.blocks[bi].kind
		if k == .Separator || k == .Raw do return .Not_Transformable
	}
	edit_begin(ed, lo.block, hi.block + 1, .None)
	for bi in lo.block ..= hi.block do apply_transform(&ed.doc.blocks[bi], t)
	changed(ed)
	return .None
}

// Inserts a structural block after the caret's block and moves the caret into it.
editor_insert_block :: proc(ed: ^Editor, what: Block_Insert, rows := 3, cols := 3) -> Block_Command_Error {
	at := ed.sel.head.block
	if at < 0 || at >= len(ed.doc.blocks) do return .Bad_Target
	if what == .Table && (rows < 1 || rows > MAX_TABLE_ROWS || cols < 1 || cols > MAX_TABLE_COLS) do return .Bad_Dimensions
	edit_begin(ed, at, at + 1, .None)
	doc := &ed.doc
	nb: Block
	switch what {
	case .Task:      nb = block_make(doc, .Task)
	case .Quote:     nb = block_make(doc, .Quote)
	case .Callout:   nb = block_make(doc, .Callout)
	case .Separator: nb = block_make(doc, .Separator)
	case .Code:      nb = block_make(doc, .Code)
	case .Table:
		nb = block_make(doc, .Raw)
		sb := make_builder_temp()
		for r in 0 ..< rows + 1 {
			if r > 0 do strings.write_byte(&sb, '\n')
			strings.write_byte(&sb, '|')
			for c in 0 ..< cols {
				if r == 0 do strings.write_string(&sb, " Header |")
				else if r == 1 do strings.write_string(&sb, " --- |")
				else do strings.write_string(&sb, "  |")
				_ = c
			}
			if r == 1 && rows == 1 do break
		}
		block_insert(&nb, 0, strings.to_string(sb), {}, 0)
	}
	// replace an empty paragraph instead of leaving a blank behind
	cur := &doc.blocks[at]
	if cur.kind == .Paragraph && len(cur.text) == 0 {
		document_remove_block(doc, at)
		document_insert_block(doc, at, nb)
	} else {
		at += 1
		document_insert_block(doc, at, nb)
	}
	if what == .Separator {
		pb := block_make(doc, .Paragraph)
		document_insert_block(doc, at + 1, pb)
		at += 1
	}
	ed.sel = Selection{{at, 0}, {at, 0}}
	changed(ed)
	return .None
}
