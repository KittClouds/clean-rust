package main

// Block layout and painting. Blocks near the viewport own a cached DirectWrite layout
// keyed by a content hash (text, styles, kind, paint, width); unchanged blocks are never
// re-laid out, and a frame with no edits creates no layouts at all. Blocks far from the
// viewport carry an estimated height until they scroll into range; scroll is anchored to
// the first visible block so measuring never moves what is on screen.

import core "../core"
import gx "../gfx"
import win "core:sys/windows"

Block_View :: struct {
	id:     core.Block_Id,
	hash:   u64,
	layout: ^gx.IDWriteTextLayout,
	map16:  [dynamic]u32, // UTF-16 index -> UTF-8 offset (+1 trailing entry)
	x, y:   f32,          // block box (document coordinates)
	w, h:   f32,
	tx, ty: f32,          // text layout origin
	tw:     f32,          // text layout width
	role:   gx.Font_Role,
	color:  u32,          // base text color
	th:     f32,          // text height: measured when layout != nil, else estimated
	kind:   core.Block_Kind,
	level:  u8,
}

View :: struct {
	blocks:     [dynamic]Block_View,
	spare:      [dynamic]Block_View,
	scroll:     f32,
	content_h:  f32,
	cx, cw:     f32, // content column in window coordinates
	vx, vy:     f32, // editor viewport origin in window coordinates
	vw, vh:     f32,
	laid_rev:   u64,
	laid_w:     f32,
	paint_gen:  u64,
	hits:       [64]gx.DWRITE_HIT_TEST_METRICS,
	relayouts:  u64, // layouts created (telemetry; steady state must not grow)
	pending:    int, // blocks without a layout (estimated height)
	changes:    core.Change_Cursor, // where this view is in the editor's change log
	sem_gen:    u64,                // semantic paint whole-write generation it was built from
	rebuilds:   u64, // full rebuilds (telemetry)
	splices:    u64, // incremental splices (telemetry)
}

MEASURE_MARGIN :: 900 // DIPs above and below the viewport that are laid out for real

view_destroy :: proc(v: ^View) {
	for &bv in v.blocks {
		gx.com_release(&bv.layout)
		delete(bv.map16)
	}
	for &bv in v.spare {
		gx.com_release(&bv.layout)
		delete(bv.map16)
	}
	delete(v.blocks)
	delete(v.spare)
}

@(private = "file")
fnv :: #force_inline proc "contextless" (h: ^u64, data: []u8) {
	x := h^
	for c in data {
		x ~= u64(c)
		x *= 0x100000001b3
	}
	h^ = x
}

@(private = "file")
fnv_u64 :: #force_inline proc "contextless" (h: ^u64, v: u64) {
	x := h^
	x ~= v
	x *= 0x100000001b3
	x ~= v >> 32
	x *= 0x100000001b3
	h^ = x
}

@(private = "file")
block_hash :: proc(ed: ^core.Editor, bi: int, width: f32, mode: core.Highlight_Mode) -> u64 {
	b := &ed.doc.blocks[bi]
	h: u64 = 0xcbf29ce484222325
	fnv_u64(&h, u64(b.kind) | u64(b.level) << 8 | u64(b.checked ? 1 : 0) << 16 | u64(b.callout) << 24 | u64(b.ordinal) << 32)
	fnv_u64(&h, u64(transmute(u32)width) | u64(mode) << 32 | u64(b.disposition) << 40)
	fnv(&h, b.text[:])
	fnv(&h, transmute([]u8)b.style[:])
	fnv(&h, transmute([]u8)b.link[:])
	fnv(&h, b.lang[:])
	for s in core.highlight_block_spans(ed, .Semantic, bi) do fnv_u64(&h, u64(s.lo) | u64(s.hi) << 32 ~ u64(s.color) << 7)
	return h
}

u8_to_u16 :: proc(m: []u32, off: int) -> u32 {
	// first UTF-16 index whose UTF-8 offset >= off
	lo, hi := 0, len(m) - 1
	for lo < hi {
		mid := (lo + hi) / 2
		if int(m[mid]) < off do lo = mid + 1
		else do hi = mid
	}
	return u32(lo)
}

@(private = "file")
role_for :: proc(b: ^core.Block) -> gx.Font_Role {
	#partial switch b.kind {
	case .Heading:
		return gx.Font_Role(int(gx.Font_Role.H1) + int(clamp(b.level, 1, 6)) - 1)
	case .Code, .Raw:
		return .Code
	}
	return .Body
}

@(private = "file")
apply_styles :: proc(a: ^App, layout: ^gx.IDWriteTextLayout, b: ^core.Block, bi: int, m: []u32) {
	if b.kind == .Code || b.kind == .Raw do return
	n := len(b.text)
	i := 0
	for i < n {
		st := b.style[i]
		lk := b.link[i]
		j := i + 1
		for j < n && b.style[j] == st && b.link[j] == lk do j += 1
		r := gx.text_range(u8_to_u16(m, i), u8_to_u16(m, j) - u8_to_u16(m, i))
		if .Bold in st do layout.vt.SetFontWeight(layout, b.kind == .Heading ? 800 : gx.DWRITE_FONT_WEIGHT_BOLD, r)
		if .Italic in st do layout.vt.SetFontStyle(layout, gx.DWRITE_FONT_STYLE_ITALIC, r)
		if .Underline in st || lk != 0 do layout.vt.SetUnderline(layout, true, r)
		if .Strike in st do layout.vt.SetStrikethrough(layout, true, r)
		if .Code in st {
			layout.vt.SetFontFamilyName(layout, win.LPCWSTR(&a.gfx.family_buf[gx.Font_Role.Code][0]), r)
			size := a.gfx.specs[role_for(b)].size * 0.88
			layout.vt.SetFontSize(layout, size, r)
			layout.vt.SetDrawingEffect(layout, gx.gfx_effect(&a.gfx, CODE_TEXT), r)
		}
		if lk != 0 do layout.vt.SetDrawingEffect(layout, gx.gfx_effect(&a.gfx, TEXT_LINK), r)
		i = j
	}
	mode := a.ed.highlights.mode
	for s in core.highlight_block_spans(&a.ed, .Semantic, bi) {
		r := gx.text_range(u8_to_u16(m, int(s.lo)), u8_to_u16(m, int(s.hi)) - u8_to_u16(m, int(s.lo)))
		c := lighten(s.color, mode == .Vivid ? 0.55 : 0.3)
		layout.vt.SetDrawingEffect(layout, gx.gfx_effect(&a.gfx, c), r)
		if mode == .Vivid do layout.vt.SetFontWeight(layout, gx.DWRITE_FONT_WEIGHT_SEMIBOLD, r)
	}
}

content_column :: proc(a: ^App) -> (x, w: f32) {
	v := &a.view
	avail := v.vw
	ratio: f32 = 1
	if avail > CENTER_SHRINK_START {
		t := min((avail - CENTER_SHRINK_START) / (CENTER_SHRINK_END - CENTER_SHRINK_START), 1)
		ratio = 1 - t * (1 - CENTER_MIN_RATIO)
	}
	w = avail * ratio - 2 * EDITOR_PAD - 24
	x = (avail - w) / 2
	return
}

@(private = "file")
estimate_height :: proc(a: ^App, b: ^core.Block, role: gx.Font_Role, tw: f32) -> f32 {
	spec := a.gfx.specs[role]
	line := spec.size * spec.line
	cpl := max(tw / (spec.size * 0.48), 8)
	lines := 1
	run := 0
	for c in b.text {
		if c == '\n' {
			lines += 1 + run / int(cpl)
			run = 0
		} else if c < 0x80 || c >= 0xC0 {
			run += 1
		}
	}
	lines += run / int(cpl)
	return f32(lines) * line
}

// Paddings around the text box for a block kind.
@(private = "file")
block_pads :: proc(b: ^core.Block, bi: int) -> (top, bottom: f32) {
	top, bottom = BLOCK_PAD_Y, BLOCK_PAD_Y
	switch b.kind {
	case .Heading:
		if b.level <= 2 do bottom += 4 + 1 + 4
		if bi > 0 do top += b.level <= 2 ? 10 : 6
	case .Callout:
		top = CALLOUT_PAD_Y + 22
		bottom = CALLOUT_PAD_Y
	case .Code, .Raw:
		top = CODE_PAD_Y + (b.kind == .Code ? 4 : 0)
		bottom = CODE_PAD_Y
	case .Separator:
		top, bottom = SEPARATOR_MARGIN, SEPARATOR_MARGIN + 1
	case .Paragraph, .Quote, .Bullet, .Ordered, .Task:
	}
	return
}

// Recompute y positions from block `from` onward. Pure arithmetic over cached heights.
@(private = "file")
place_from :: proc(a: ^App, from: int) {
	v := &a.view
	blocks := a.ed.doc.blocks[:]
	y: f32 = EDITOR_PAD
	if from > 0 {
		prev := &v.blocks[from - 1]
		y = prev.y + prev.h
		if !(is_list(prev.kind) && is_list(blocks[from].kind)) do y += BLOCK_GAP
	}
	for k in from ..< len(v.blocks) {
		bv := &v.blocks[k]
		b := &blocks[k]
		top, bottom := block_pads(b, k)
		th := b.kind == .Separator ? 0 : bv.th
		bv.y = y
		bv.ty = y + top
		bv.h = top + th + bottom
		y += bv.h
		next_list := k + 1 < len(blocks) && is_list(blocks[k + 1].kind)
		if !(is_list(b.kind) && next_list) do y += BLOCK_GAP
	}
	v.content_h = y + EDITOR_PAD + v.vh * 0.4
}

// First block whose box reaches below document y.
block_at_y :: proc(v: ^View, y: f32) -> int {
	lo, hi := 0, len(v.blocks)
	for lo < hi {
		mid := (lo + hi) / 2
		bv := &v.blocks[mid]
		if bv.y + bv.h + BLOCK_GAP <= y do lo = mid + 1
		else do hi = mid
	}
	return min(lo, max(len(v.blocks) - 1, 0))
}

@(private = "file")
measure :: proc(a: ^App, bi: int) {
	v := &a.view
	bv := &v.blocks[bi]
	b := &a.ed.doc.blocks[bi]
	if bv.map16 == nil do bv.map16 = make([dynamic]u32, 0, len(b.text) + 1)
	bv.layout = gx.gfx_layout(&a.gfx, bv.role, string(b.text[:]), bv.tw, &bv.map16)
	if bv.layout != nil do apply_styles(a, bv.layout, b, bi, bv.map16[:])
	bv.th = gx.layout_metrics(bv.layout).height
	v.relayouts += 1
	v.pending -= 1
}

// Lay out every unmeasured block within the viewport window, keeping the first visible
// block fixed on screen.
@(private = "file")
measure_window :: proc(a: ^App, anchor_id: core.Block_Id, anchor_off: f32, has_anchor: bool) {
	v := &a.view
	if len(v.blocks) == 0 do return
	for _ in 0 ..< 4 {
		lo := block_at_y(v, max(v.scroll - MEASURE_MARGIN, 0))
		first_changed := -1
		k := lo
		for k < len(v.blocks) && v.blocks[k].y <= v.scroll + v.vh + MEASURE_MARGIN {
			if v.blocks[k].layout == nil {
				old_th := v.blocks[k].th
				measure(a, k)
				if first_changed < 0 do first_changed = k
				// keep positions current so the window end is judged on real heights
				if v.blocks[k].th != old_th do place_from(a, k)
			}
			k += 1
		}
		if first_changed < 0 do break
		if has_anchor {
			for &bv in v.blocks[max(first_changed - 1, 0):] {
				if bv.id == anchor_id {
					v.scroll = bv.y + anchor_off
					break
				}
			}
		}
	}
	v.scroll = clamp(v.scroll, 0, max(v.content_h - v.vh, 0))
}

// Fills a block view from block `bi`, recycling `bv`'s layout when its content hash is
// unchanged. `keep_th` keeps the old measured height as the estimate until remeasured.
@(private = "file")
build_view :: proc(a: ^App, bi: int, bv: ^Block_View, keep_th: bool) {
	v := &a.view
	b := &a.ed.doc.blocks[bi]
	cx, cw := v.cx, v.cw
	bv.id = b.id
	bv.kind = b.kind
	bv.level = b.level
	indent: f32 = 0
	marker: f32 = 0
	switch b.kind {
	case .Bullet:  indent, marker = f32(b.level) * NEST_INDENT, LIST_MARKER_W + LIST_MARKER_GAP
	case .Ordered: indent, marker = f32(b.level) * NEST_INDENT, ORDERED_MARKER_W + LIST_MARKER_GAP
	case .Task:    indent, marker = f32(b.level) * NEST_INDENT, TASK_BOX + LIST_MARKER_GAP
	case .Quote:   marker = QUOTE_BAR + QUOTE_PAD
	case .Callout: marker = CALLOUT_BAR + CALLOUT_PAD_X
	case .Code, .Raw: marker = CODE_PAD_X
	case .Paragraph, .Heading, .Separator:
	}
	bv.x = cx
	bv.w = cw
	bv.tx = cx + BLOCK_PAD_X + indent + marker
	bv.tw = cw - 2 * BLOCK_PAD_X - indent - marker - (b.kind == .Callout || b.kind == .Code || b.kind == .Raw ? CODE_PAD_X : 0)
	role := role_for(b)
	bv.color = TEXT_DEFAULT
	if b.kind == .Quote do bv.color = TEXT_QUOTE
	if b.kind == .Code || b.kind == .Raw do bv.color = CODE_TEXT
	key := block_hash(&a.ed, bi, bv.tw, a.ed.highlights.mode)
	if bv.layout == nil || bv.hash != key || bv.role != role {
		measured := bv.layout != nil && bv.role == role
		gx.com_release(&bv.layout)
		bv.hash = key
		bv.role = role
		if !(keep_th && measured) do bv.th = estimate_height(a, b, role, bv.tw)
		v.pending += 1
	}
}

// Brings the block views up to date. With the same width and paint, only the blocks the
// editor's change log names are rebuilt (O(edited blocks)); anything else rebuilds all.
view_layout :: proc(a: ^App) {
	v := &a.view
	ed := &a.ed
	cx, cw := content_column(a)
	if a.ed.highlights.stale do project_entities(a)

	// scroll anchor: the first block on screen and its offset
	anchor_i := -1
	anchor_id: core.Block_Id
	anchor_off: f32
	if len(v.blocks) > 0 && v.scroll > 0 {
		anchor_i = block_at_y(v, v.scroll)
		anchor_id = v.blocks[anchor_i].id
		anchor_off = v.scroll - v.blocks[anchor_i].y
	}
	has_anchor := anchor_i >= 0

	same_frame := v.laid_w == cw && v.cx == cx && v.paint_gen == a.paint_gen && v.sem_gen == ed.highlights.full_gen[.Semantic] && v.changes.valid
	if same_frame && v.laid_rev == ed.doc.revision && len(v.blocks) == len(ed.doc.blocks) {
		if v.pending > 0 do measure_window(a, anchor_id, anchor_off, has_anchor)
		v.scroll = clamp(v.scroll, 0, max(v.content_h - v.vh, 0)) // the pane may have grown
		return
	}
	v.cx, v.cw = cx, cw
	if same_frame {
		cs := core.editor_changes_since(ed, &v.changes)
		if !cs.full && cs.old_hi <= len(v.blocks) && len(v.blocks) - cs.old_hi + cs.new_hi == len(ed.doc.blocks) {
			if cs.any do splice_views(a, cs.change, anchor_i, anchor_id, anchor_off)
			v.laid_rev = ed.doc.revision
			v.scroll = clamp(v.scroll, 0, max(v.content_h - v.vh, 0))
			measure_window(a, anchor_id, anchor_off, has_anchor)
			return
		}
	}
	rebuild_views(a)
	if has_anchor {
		for &bv in v.blocks do if bv.id == anchor_id {
			v.scroll = bv.y + anchor_off
			break
		}
	}
	v.scroll = clamp(v.scroll, 0, max(v.content_h - v.vh, 0))
	measure_window(a, anchor_id, anchor_off, has_anchor)
}

@(private = "file")
rebuild_views :: proc(a: ^App) {
	v := &a.view
	ed := &a.ed
	v.rebuilds += 1
	core.change_cursor_sync(ed, &v.changes)
	// recycle old views by id
	v.spare, v.blocks = v.blocks, v.spare
	clear(&v.blocks)
	hint := 0
	for &b, bi in ed.doc.blocks {
		bv: Block_View
		found := -1
		for k in max(hint - 2, 0) ..< min(hint + 3, len(v.spare)) {
			if v.spare[k].id == b.id {
				found = k
				break
			}
		}
		if found < 0 do for k in 0 ..< len(v.spare) do if v.spare[k].id == b.id {
			found = k
			break
		}
		if found >= 0 {
			bv = v.spare[found]
			v.spare[found] = {}
			hint = found + 1
		}
		build_view(a, bi, &bv, false)
		append(&v.blocks, bv)
	}
	for &bv in v.spare {
		gx.com_release(&bv.layout)
		delete(bv.map16)
	}
	clear(&v.spare)
	v.pending = 0
	for &bv in v.blocks do if bv.layout == nil do v.pending += 1
	place_from(a, 0)
	v.laid_rev = ed.doc.revision
	v.laid_w = v.cw
	v.paint_gen = a.paint_gen
	v.sem_gen = ed.highlights.full_gen[.Semantic]
}

// Old views [c.lo, c.old_hi) become [c.lo, c.new_hi): rebuild just those, keep the rest.
@(private = "file")
splice_views :: proc(a: ^App, c: core.Block_Change, anchor_i: int, anchor_id: core.Block_Id, anchor_off: f32) {
	v := &a.view
	v.splices += 1
	n_old := c.old_hi - c.lo
	n_new := c.new_hi - c.lo
	place := n_old != n_new
	old_th := make([]f32, n_old, context.temp_allocator)
	old_kind := make([]core.Block_Kind, n_old, context.temp_allocator)
	clear(&v.spare)
	for k in c.lo ..< c.old_hi {
		bv := v.blocks[k]
		old_th[k - c.lo] = bv.th
		old_kind[k - c.lo] = bv.kind
		if bv.layout == nil do v.pending -= 1
		append(&v.spare, bv)
	}
	// make room
	d := n_new - n_old
	n := len(v.blocks)
	if d > 0 {
		resize(&v.blocks, n + d)
		copy(v.blocks[c.old_hi + d:], v.blocks[c.old_hi:n])
	} else if d < 0 {
		copy(v.blocks[c.new_hi:], v.blocks[c.old_hi:n])
		resize(&v.blocks, n + d)
	}
	for bi in c.lo ..< c.new_hi {
		bv: Block_View
		id := a.ed.doc.blocks[bi].id
		for &sp in v.spare do if sp.id == id {
			bv = sp
			sp = {}
			break
		}
		pend := v.pending
		build_view(a, bi, &bv, true)
		if v.pending == pend && bv.layout == nil do v.pending += 1
		v.blocks[bi] = bv
		if !place {
			k := bi - c.lo
			if bv.th != old_th[k] || bv.kind != old_kind[k] do place = true
		}
	}
	for &sp in v.spare {
		gx.com_release(&sp.layout)
		delete(sp.map16)
	}
	clear(&v.spare)
	if place do place_from(a, c.lo)
	if anchor_i >= c.old_hi {
		v.scroll = v.blocks[anchor_i + d].y + anchor_off
	} else if anchor_i >= c.lo {
		for k in c.lo ..< c.new_hi do if v.blocks[k].id == anchor_id {
			v.scroll = v.blocks[k].y + anchor_off
			break
		}
	}
}

// Block views that differ from what a full rebuild would produce: wrong block, a stale
// content hash on a measured layout, a position that re-placing from 0 would move, or a
// wrong pending count. Diagnostic for the bench; 0 when incremental splicing is exact.
view_verify :: proc(a: ^App) -> int {
	v := &a.view
	ed := &a.ed
	bad := abs(len(v.blocks) - len(ed.doc.blocks))
	ys := make([]f32, len(v.blocks), context.temp_allocator)
	pend := 0
	for &bv, k in v.blocks {
		ys[k] = bv.y
		if bv.layout == nil do pend += 1
		if k >= len(ed.doc.blocks) do continue
		b := &ed.doc.blocks[k]
		if bv.id != b.id || bv.kind != b.kind || bv.level != b.level do bad += 1
		else if bv.layout != nil && bv.hash != block_hash(ed, k, bv.tw, ed.highlights.mode) do bad += 1
	}
	if pend != v.pending do bad += 1
	place_from(a, 0)
	for &bv, k in v.blocks do if bv.y != ys[k] do bad += 1
	return bad
}

is_list :: #force_inline proc "contextless" (k: core.Block_Kind) -> bool {
	return k == .Bullet || k == .Ordered || k == .Task
}

// --------------------------------------------------------------------- geometry

Caret_Rect :: struct {x, y, h: f32}

caret_rect :: proc(a: ^App, p: core.Doc_Pos) -> Caret_Rect {
	v := &a.view
	if p.block < 0 || p.block >= len(v.blocks) do return {}
	bv := &v.blocks[p.block]
	if bv.layout == nil do return Caret_Rect{bv.tx, bv.ty, 20}
	pos := u8_to_u16(bv.map16[:], p.off)
	x, y: f32
	m: gx.DWRITE_HIT_TEST_METRICS
	bv.layout.vt.HitTestTextPosition(bv.layout, pos, false, &x, &y, &m)
	return Caret_Rect{bv.tx + x, bv.ty + m.top, m.height}
}

// Document position under a point given in document coordinates.
hit_test :: proc(a: ^App, x, y: f32) -> core.Doc_Pos {
	v := &a.view
	if len(v.blocks) == 0 do return {}
	bi := block_at_y(v, y)
	for bi > 0 && y < v.blocks[bi].y do bi -= 1
	bv := &v.blocks[bi]
	if bv.layout == nil do return {bi, 0}
	ly := clamp(y - bv.ty, 0, max(bv.th - 1, 0))
	trailing, inside: win.BOOL
	m: gx.DWRITE_HIT_TEST_METRICS
	bv.layout.vt.HitTestPoint(bv.layout, x - bv.tx, ly, &trailing, &inside, &m)
	pos := m.text_position
	if trailing do pos += m.length
	pos = min(pos, u32(len(bv.map16) - 1))
	return {bi, int(bv.map16[pos])}
}

// Same visual line, x = goal. dir = -1 (up) or +1 (down).
vertical_move :: proc(a: ^App, p: core.Doc_Pos, dir: int, goal_x: f32) -> core.Doc_Pos {
	c := caret_rect(a, p)
	ty := dir < 0 ? c.y - 2 : c.y + c.h + 2
	v := &a.view
	if dir < 0 && ty < v.blocks[0].ty do return {0, 0}
	last := len(v.blocks) - 1
	if dir > 0 && ty > v.blocks[last].ty + v.blocks[last].th {
		return {last, len(a.ed.doc.blocks[last].text)}
	}
	// skip vertical gaps between blocks
	target := ty
	for k in max(block_at_y(v, target) - 1, 0) ..< len(v.blocks) {
		bv := &v.blocks[k]
		th := bv.th
		if target >= bv.ty && target <= bv.ty + th do return hit_test(a, goal_x, target)
		if dir > 0 && bv.ty > target do return hit_test(a, goal_x, bv.ty + 1)
		if dir < 0 && k + 1 < len(v.blocks) && v.blocks[k + 1].ty > target && bv.ty + th < target {
			return hit_test(a, goal_x, bv.ty + th - 1)
		}
	}
	return hit_test(a, goal_x, target)
}

line_edge :: proc(a: ^App, p: core.Doc_Pos, end: bool) -> core.Doc_Pos {
	c := caret_rect(a, p)
	bv := &a.view.blocks[p.block]
	x := end ? bv.tx + bv.tw + 1000 : bv.tx - 1000
	q := hit_test(a, x, c.y + c.h / 2)
	q.block = p.block
	// do not land after a soft line break's newline
	t := a.ed.doc.blocks[p.block].text[:]
	if end && q.off > 0 && q.off <= len(t) && t[q.off - 1] == '\n' && q.off != p.off do q.off -= 1
	return q
}

ensure_caret_visible :: proc(a: ^App) {
	ensure_visible(a, a.ed.sel.head)
}

ensure_visible :: proc(a: ^App, p: core.Doc_Pos, below: f32 = 40) {
	v := &a.view
	margin: f32 = 40
	// a far jump lands on an estimated block: scroll there, measure, then settle
	for _ in 0 ..< 3 {
		view_layout(a)
		c := caret_rect(a, p)
		before := v.scroll
		if c.y - margin < v.scroll do v.scroll = max(c.y - margin, 0)
		if c.y + c.h + below > v.scroll + v.vh do v.scroll = c.y + c.h + below - v.vh
		v.scroll = clamp(v.scroll, 0, max(v.content_h - v.vh, 0))
		if v.scroll == before && v.blocks[p.block].layout != nil do break
		if v.pending == 0 && v.scroll == before do break
	}
}

// --------------------------------------------------------------------- painting

paint_ranges :: proc(a: ^App, bv: ^Block_View, lo, hi: int, ox, oy: f32, color: u32, alpha: f32, pad_x, pad_y, radius: f32) {
	if bv.layout == nil || hi <= lo do return
	s := u8_to_u16(bv.map16[:], lo)
	e := u8_to_u16(bv.map16[:], hi)
	n: u32
	bv.layout.vt.HitTestTextRange(bv.layout, s, e - s, 0, 0, &a.view.hits[0], len(a.view.hits), &n)
	for k in 0 ..< int(n) {
		h := a.view.hits[k]
		w := h.width
		if w <= 0 do w = 6 // selected newline / empty line
		gx.fill_round(&a.gfx, ox + bv.tx + h.left - pad_x, oy + bv.ty + h.top - pad_y, w + 2 * pad_x, h.height + 2 * pad_y, radius, color, alpha)
	}
}

view_paint :: proc(a: ^App) {
	g := &a.gfx
	v := &a.view
	ed := &a.ed
	ox := v.vx
	oy := v.vy - v.scroll
	gx.fill_rect(g, v.vx, v.vy, v.vw, v.vh, EDITOR_BG)
	gx.clip_push(g, v.vx, v.vy, v.vw, v.vh)
	lo, hi := core.selection_ordered(ed.sel)
	has_sel := !core.selection_empty(ed.sel)
	for &bv, bi in v.blocks {
		if bv.y + bv.h + oy < v.vy do continue
		if bv.y + oy > v.vy + v.vh do break
		b := &ed.doc.blocks[bi]
		x := ox + bv.x
		y := oy + bv.y
		if bv.layout == nil && b.kind != .Separator do continue
		th := bv.th
		// block decorations
		switch b.kind {
		case .Heading:
			if b.level <= 2 {
				ly := oy + bv.ty + th + 4
				gx.line(g, x + BLOCK_PAD_X, ly, x + bv.w - BLOCK_PAD_X, ly, 1, BORDER_H1, b.level == 1 ? 0.35 : 0.22)
			}
		case .Quote:
			gx.fill_rect(g, x + BLOCK_PAD_X, oy + bv.ty, QUOTE_BAR, th, BORDER_QUOTE)
		case .Callout:
			c := CALLOUT_BORDER[int(b.callout)]
			gx.fill_round(g, x + BLOCK_PAD_X, y, bv.w - 2 * BLOCK_PAD_X, bv.h, CALLOUT_RADIUS, c, CALLOUT_ALPHA)
			gx.clip_push(g, x + BLOCK_PAD_X, y, CALLOUT_BAR, bv.h)
			gx.fill_round(g, x + BLOCK_PAD_X, y, CALLOUT_RADIUS * 2, bv.h, CALLOUT_RADIUS, c)
			gx.clip_pop(g)
			label := core.callout_tag(b.callout)
			gx.draw_text(g, .UI_Bold, CALLOUT_LABELS[int(b.callout)], ox + bv.tx, y + CALLOUT_PAD_Y, c)
			_ = label
		case .Code, .Raw:
			gx.fill_round(g, x + BLOCK_PAD_X, y, bv.w - 2 * BLOCK_PAD_X, bv.h, 8, b.kind == .Code ? CODE_BG : RAW_BG)
			if b.kind == .Code && len(b.lang) > 0 {
				lw, _ := gx.measure_text(g, .UI_Small, string(b.lang[:]))
				gx.draw_text(g, .UI_Small, string(b.lang[:]), x + bv.w - BLOCK_PAD_X - CODE_PAD_X - lw, y + 4, CODE_LANG_TEXT)
			}
			if b.kind == .Raw {
				mw, _ := gx.measure_text(g, .UI_Small, "MARKDOWN")
				gx.draw_text(g, .UI_Small, "MARKDOWN", x + bv.w - BLOCK_PAD_X - CODE_PAD_X - mw, y + 4, CODE_LANG_TEXT, 0.7)
			}
		case .Separator:
			sy := y + SEPARATOR_MARGIN + 0.5
			gx.line(g, x + SEPARATOR_INSET, sy, x + bv.w - SEPARATOR_INSET, sy, 1, SEPARATOR)
		case .Bullet:
			cy := oy + bv.ty + a.gfx.specs[.Body].size * 1.6 / 2
			mx := ox + bv.tx - LIST_MARKER_GAP - LIST_MARKER_W / 2
			if b.level % 3 == 0 do gx.fill_circle(g, mx, cy, 2.6, TEXT_DEFAULT)
			else if b.level % 3 == 1 do gx.stroke_round(g, mx - 2.8, cy - 2.8, 5.6, 5.6, 2.8, 1.1, TEXT_DEFAULT)
			else do gx.fill_rect(g, mx - 2.4, cy - 2.4, 4.8, 4.8, TEXT_DEFAULT)
		case .Ordered:
			buf: [16]u8
			s := ordinal_text(b.ordinal, buf[:])
			w, _ := gx.measure_text(g, .Body, s)
			gx.draw_text(g, .Body, s, ox + bv.tx - LIST_MARKER_GAP - w, oy + bv.ty, TEXT_MUTED + 0x303030)
		case .Task:
			bx := ox + bv.tx - LIST_MARKER_GAP - TASK_BOX
			by := oy + bv.ty + (a.gfx.specs[.Body].size * 1.6 - TASK_BOX) / 2
			if b.checked {
				gx.fill_round(g, bx, by, TASK_BOX, TASK_BOX, 4, TASK_CHECKED)
				gx.line(g, bx + 3.2, by + 7.2, bx + 6, by + 10, 1.8, TASK_CHECK)
				gx.line(g, bx + 6, by + 10, bx + 11, by + 4, 1.8, TASK_CHECK)
			} else {
				gx.stroke_round(g, bx, by, TASK_BOX, TASK_BOX, 4, 1, TASK_BORDER)
			}
		case .Paragraph:
		}
		if b.disposition == .Provisional {
			gx.fill_rect(g, x + 2, y + 2, 2, bv.h - 4, AGENT_BAR, 0.8)
		}
		// analytics: the lens row, sentence bucket or meter line picked in the rail
		for s in core.highlight_block_spans(ed, .Analytics, bi) {
			paint_ranges(a, &bv, int(s.lo), int(s.hi), ox, oy, s.color, 0.26, 1, 2, 4)
		}
		// narration: passage background, then the active word
		for s in core.highlight_block_spans(ed, .Narration, bi) {
			paint_ranges(a, &bv, int(s.lo), int(s.hi), ox, oy, s.strong ? NARRATION_WORD : NARRATION_BG, 1, s.strong ? 1 : 6, s.strong ? 0 : 4, s.strong ? 3 : 6)
		}
		// vivid semantic pills
		if ed.highlights.mode == .Vivid {
			for s in core.highlight_block_spans(ed, .Semantic, bi) {
				paint_ranges(a, &bv, int(s.lo), int(s.hi), ox, oy, s.color, 0.22, 3, 1, 4)
			}
		}
		// inline code pills
		if b.kind != .Code && b.kind != .Raw {
			i := 0
			for i < len(b.text) {
				if .Code not_in b.style[i] {
					i += 1
					continue
				}
				j := i
				for j < len(b.text) && (.Code in b.style[j]) do j += 1
				paint_ranges(a, &bv, i, j, ox, oy, CODE_BG, 1, 3, 0, 4)
				i = j
			}
		}
		// selection
		if has_sel && bi >= lo.block && bi <= hi.block {
			s0 := bi == lo.block ? lo.off : 0
			s1 := bi == hi.block ? hi.off : len(b.text)
			if s1 > s0 {
				paint_ranges(a, &bv, s0, s1, ox, oy, SELECTION, 1, 0, 0, 2)
			} else if b.kind == .Separator || len(b.text) == 0 {
				gx.fill_rect(g, ox + bv.tx, oy + bv.ty, 8, max(th, 8), SELECTION)
			}
			if b.kind == .Separator do gx.fill_rect(g, x + SEPARATOR_INSET, y, bv.w - 2 * SEPARATOR_INSET, bv.h, SELECTION, 0.6)
		}
		if b.kind != .Separator do gx.draw_layout(g, bv.layout, ox + bv.tx, oy + bv.ty, bv.color)
		if b.struck_by != 0 do paint_struck(a, &bv, len(b.text), ox, oy)
		// placeholder for the empty document
		if len(ed.doc.blocks) == 1 && len(b.text) == 0 && b.kind == .Paragraph {
			gx.draw_text(g, .Body, "Start writing…", ox + bv.tx, oy + bv.ty, TEXT_MUTED, 0.7)
		}
	}
	paint_agent_cursor(a, ox, oy)
	// caret
	if a.focused && a.atlas.focus == .Editor && a.caret_on && core.selection_empty(ed.sel) && len(v.blocks) > 0 {
		c := caret_rect(a, ed.sel.head)
		gx.fill_rect(g, ox + c.x - CURSOR_W / 2, oy + c.y, CURSOR_W, c.h, CURSOR)
	}
	// scrollbar
	if v.content_h - v.vh * 0.4 > v.vh {
		track := v.vh - 8
		th := max(track * v.vh / v.content_h, 32)
		ty := v.vy + 4 + (track - th) * (v.scroll / max(v.content_h - v.vh, 1))
		gx.fill_round(g, v.vx + v.vw - SCROLLBAR_W - 6, ty, SCROLLBAR_W, th, 3, SCROLL_THUMB, a.scroll_hot ? 0.55 : 0.28)
	}
	gx.clip_pop(g)
}

CALLOUT_LABELS := [5]string{"ⓘ  Note", "✦  Tip", "❖  Important", "⚠  Warning", "⛔  Caution"}

ordinal_text :: proc(n: u32, buf: []u8) -> string {
	tmp: [12]u8
	k := 0
	v := n
	for {
		tmp[k] = u8('0' + v % 10)
		k += 1
		v /= 10
		if v == 0 do break
	}
	i := 0
	for k > 0 {
		k -= 1
		buf[i] = tmp[k]
		i += 1
	}
	buf[i] = '.'
	return string(buf[:i + 1])
}
