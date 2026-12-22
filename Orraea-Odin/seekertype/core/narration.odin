package seeker_core

// Narration planning: the reader speaks passages (sentences) bound to one editor
// revision. Each passage maps back to visible block ranges for narration paint.

Passage :: struct {
	block:  int,
	lo, hi: u32, // visible byte range within the block
}

Narration_Plan :: struct {
	revision: u64,
	passages: [dynamic]Passage,
}

narration_plan_destroy :: proc(p: ^Narration_Plan) {
	delete(p.passages)
}

@(private)
is_sentence_end :: #force_inline proc "contextless" (c: u8) -> bool {
	return c == '.' || c == '!' || c == '?'
}

// Splits prose blocks [from_block, end) into sentence passages.
narration_plan_build :: proc(p: ^Narration_Plan, ed: ^Editor, from_block := 0, only_selection := false) {
	clear(&p.passages)
	p.revision = ed.doc.revision
	lo_pos, hi_pos := selection_ordered(ed.sel)
	for bi in from_block ..< len(ed.doc.blocks) {
		b := &ed.doc.blocks[bi]
		if b.struck_by != 0 || b.kind == .Code || b.kind == .Raw || b.kind == .Separator do continue
		t := b.text[:]
		a := 0
		z := len(t)
		if only_selection {
			if bi < lo_pos.block || bi > hi_pos.block do continue
			if bi == lo_pos.block do a = lo_pos.off
			if bi == hi_pos.block do z = hi_pos.off
		}
		i := a
		for i < z {
			// skip leading whitespace
			for i < z && is_space(t[i]) do i += 1
			if i >= z do break
			start := i
			for i < z {
				c := t[i]
				i += 1
				if c == '\n' do break
				if is_sentence_end(c) {
					// absorb closing quotes/brackets and repeated punctuation
					for i < z && (is_sentence_end(t[i]) || t[i] == '"' || t[i] == '\'' || t[i] == ')' || t[i] == ']') do i += 1
					// UTF-8 right quotes (U+2019, U+201D)
					for i + 2 < z + 1 && i + 2 <= z && t[i] == 0xE2 && t[i + 1] == 0x80 && (t[i + 2] == 0x99 || t[i + 2] == 0x9D) do i += 3
					if i >= z || is_space(t[i]) do break
				}
			}
			end := i
			for end > start && is_space(t[end - 1]) do end -= 1
			if end > start do append(&p.passages, Passage{block = bi, lo = u32(start), hi = u32(end)})
		}
	}
}

// Paints the active passage and (optionally) the active word inside it.
narration_paint :: proc(ed: ^Editor, p: ^Narration_Plan, index: int, word_lo, word_hi: int) -> bool {
	if p.revision != ed.doc.revision || index < 0 || index >= len(p.passages) {
		highlight_clear(&ed.highlights, .Narration)
		return false
	}
	ps := p.passages[index]
	spans: [2]Paint_Span
	n := 1
	spans[0] = Paint_Span{block = ps.block, lo = ps.lo, hi = ps.hi}
	if word_hi > word_lo {
		wl := ps.lo + u32(word_lo)
		wh := min(ps.lo + u32(word_hi), ps.hi)
		if wl < wh {
			spans[1] = Paint_Span{block = ps.block, lo = wl, hi = wh, strong = true}
			n = 2
		}
	}
	highlight_set_visible(ed, .Narration, spans[:n])
	return true
}
