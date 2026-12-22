package seeker_core

// Paint layers. Semantic paint (entity/graph anchors) and narration paint (the passage
// being spoken) are separate stores, so one never overwrites the other. Paint is a
// projection: it never creates entities or edits text.

import "core:slice"
import "core:strings"

Paint_Layer :: enum u8 {
	Semantic,
	Narration,
	Analytics, // editing-lens and meter ranges the owner picked in the analytics rail
}

Highlight_Mode :: enum u8 {
	Off,
	Subtle,
	Vivid,
}

Paint_Span :: struct {
	block:  int,
	lo, hi: u32,    // visible UTF-8 offsets within the block
	color:  u32,    // 0xRRGGBB
	kind:   Entity_Kind,
	strong: bool,   // narration: the active word inside the active passage
}

Highlight_State :: struct {
	layers:   [Paint_Layer][dynamic]Paint_Span,
	revision: [Paint_Layer]u64, // editor revision the layer was projected for
	stale:    bool,             // semantic layer must be reprojected before painting
	full_gen: [Paint_Layer]u64, // bumps on every whole-layer write (not on block splices)
	mode:     Highlight_Mode,
	smap:     Source_Map,
}

Projection_Report :: struct {
	requested: int,
	applied:   int,
	unmapped:  int,
	rejected:  int,
}

highlight_state_init :: proc(h: ^Highlight_State, allocator := context.allocator) {
	for l in Paint_Layer do h.layers[l] = make([dynamic]Paint_Span, 0, 64, allocator)
	h.mode = .Subtle
	h.smap.blocks = make([dynamic]Block_Source, 0, 64, allocator)
	h.smap.segs = make([dynamic]Source_Seg, 0, 1024, allocator)
}

highlight_state_destroy :: proc(h: ^Highlight_State) {
	for l in Paint_Layer do delete(h.layers[l])
	source_map_destroy(&h.smap)
}

highlight_clear :: proc(h: ^Highlight_State, layer: Paint_Layer) {
	clear(&h.layers[layer])
	h.full_gen[layer] += 1
}

highlight_invalidate :: proc(h: ^Highlight_State) {
	h.stale = true
}

highlight_set_visible :: proc(ed: ^Editor, layer: Paint_Layer, spans: []Paint_Span) {
	h := &ed.highlights
	clear(&h.layers[layer])
	append(&h.layers[layer], ..spans)
	slice.sort_by(h.layers[layer][:], proc(a, b: Paint_Span) -> bool {
		return a.block < b.block || (a.block == b.block && a.lo < b.lo)
	})
	h.revision[layer] = ed.doc.revision
	h.full_gen[layer] += 1
	if layer == .Semantic do h.stale = false
}

// First span index whose block >= `block` (spans are sorted by block).
@(private)
span_lower_bound :: proc(spans: []Paint_Span, block: int) -> int {
	a, z := 0, len(spans)
	for a < z {
		mid := (a + z) / 2
		if spans[mid].block < block do a = mid + 1
		else do z = mid
	}
	return a
}

// Replaces the spans of blocks [c.lo, c.old_hi) with `fresh` (already in new block
// coordinates, sorted) and shifts every later span by the block-count delta.
highlight_splice :: proc(ed: ^Editor, layer: Paint_Layer, c: Block_Change, fresh: []Paint_Span) {
	h := &ed.highlights
	l := &h.layers[layer]
	a := span_lower_bound(l[:], c.lo)
	z := span_lower_bound(l[:], c.old_hi)
	d := c.new_hi - c.old_hi
	if d != 0 do for &s in l[z:] do s.block += d
	n_old := len(l)
	g := len(fresh) - (z - a)
	if g > 0 {
		resize(l, n_old + g)
		copy(l[z + g:], l[z:n_old])
	} else if g < 0 {
		copy(l[a + len(fresh):], l[z:n_old])
		resize(l, n_old + g)
	}
	copy(l[a:a + len(fresh)], fresh)
	h.revision[layer] = ed.doc.revision
	if layer == .Semantic do h.stale = false
}

// Paint spans for one block, in order. Returns an empty slice for stale layers.
highlight_block_spans :: proc(ed: ^Editor, layer: Paint_Layer, block: int) -> []Paint_Span {
	h := &ed.highlights
	if layer == .Semantic && (h.stale || h.mode == .Off) do return nil
	if h.revision[layer] != ed.doc.revision do return nil
	spans := h.layers[layer][:]
	lo, _ := slice.binary_search_by(spans, block, proc(s: Paint_Span, b: int) -> slice.Ordering {
		if s.block < b do return .Less
		if s.block > b do return .Greater
		return .Equal
	})
	// binary_search finds any match; walk back to the first
	for lo > 0 && spans[lo - 1].block == block do lo -= 1
	hi := lo
	for hi < len(spans) && spans[hi].block == block do hi += 1
	return spans[lo:hi]
}

// Maps an absolute source offset in the canonical Markdown to (block, visible offset).
source_to_visible :: proc(m: ^Source_Map, src: u32) -> (block: int, vis: u32, ok: bool) {
	// block containing src
	bl := m.blocks[:]
	// last block whose start <= src
	a0, z0 := 0, len(bl)
	for a0 < z0 {
		mid := (a0 + z0) / 2
		if bl[mid].start <= src do a0 = mid + 1
		else do z0 = mid
	}
	if a0 == 0 do return
	lo := a0 - 1
	if src >= bl[lo].end do return
	bs := bl[lo]
	segs := m.segs[bs.seg_start:bs.seg_end]
	if len(segs) == 0 do return
	// last seg whose src <= target
	a, z := 0, len(segs)
	for a < z {
		mid := (a + z) / 2
		if segs[mid].src <= src do a = mid + 1
		else do z = mid
	}
	if a == 0 do return
	s := segs[a - 1]
	cand := s.vis + (src - s.src)
	// only contiguous runs map: a marker byte after the run would overrun the next seg
	if a < len(segs) && cand >= segs[a].vis do return
	if cand >= bs.vis_len do return
	return lo, cand, true
}

make_builder_temp :: proc() -> strings.Builder {
	return strings.builder_make(0, 4096, context.temp_allocator)
}

Source_Span :: struct {
	start, end: u32, // byte range in the canonical Markdown
	color:      u32,
	kind:       Entity_Kind,
}

// Projects producer spans given in canonical source offsets. Spans bound to another
// revision are rejected; spans that land on syntax (markers, raw source) are reported
// as unmapped rather than painted at a guessed place.
highlight_project_from_source :: proc(ed: ^Editor, layer: Paint_Layer, spans: []Source_Span, expected_revision: u64) -> Projection_Report {
	rep := Projection_Report{requested = len(spans)}
	if expected_revision != ed.doc.revision {
		rep.rejected = len(spans)
		return rep
	}
	h := &ed.highlights
	sb := make_builder_temp()
	document_to_markdown(&ed.doc, &sb, &h.smap)
	total := u32(len(sb.buf))
	clear(&h.layers[layer])
	for s in spans {
		if s.end <= s.start || s.end > total {
			rep.unmapped += 1
			continue
		}
		b0, v0, ok0 := source_to_visible(&h.smap, s.start)
		b1, v1, ok1 := source_to_visible(&h.smap, s.end - 1)
		if !ok0 || !ok1 || b0 != b1 || ed.doc.blocks[b0].kind == .Raw {
			rep.unmapped += 1
			continue
		}
		append(&h.layers[layer], Paint_Span{block = b0, lo = v0, hi = v1 + 1, color = s.color, kind = s.kind})
		rep.applied += 1
	}
	slice.sort_by(h.layers[layer][:], proc(a, b: Paint_Span) -> bool {
		return a.block < b.block || (a.block == b.block && a.lo < b.lo)
	})
	h.revision[layer] = ed.doc.revision
	h.full_gen[layer] += 1
	if layer == .Semantic do h.stale = false
	return rep
}

// Visible position -> canonical source offset (used by tag requests).
visible_to_source :: proc(m: ^Source_Map, block: int, vis: u32) -> (u32, bool) {
	if block < 0 || block >= len(m.blocks) do return 0, false
	bs := m.blocks[block]
	segs := m.segs[bs.seg_start:bs.seg_end]
	a, z := 0, len(segs)
	for a < z {
		mid := (a + z) / 2
		if segs[mid].vis <= vis do a = mid + 1
		else do z = mid
	}
	if a == 0 do return 0, false
	s := segs[a - 1]
	return s.src + (vis - s.vis), true
}
