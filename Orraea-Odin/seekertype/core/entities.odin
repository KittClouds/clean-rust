package seeker_core

// Entity tags. The editor packages a tag request (exact trimmed selection + source
// range + revision); the host validates it against the live revision and owns the
// registry. The registry projects mentions back as semantic paint.

import "core:mem"
import "core:strings"

MAX_CUSTOM_KIND_BYTES :: 64
MAX_TAG_BYTES :: 4096

Entity :: struct {
	kind:    Entity_Kind,
	surface: string, // owned
	label:   string, // owned; custom kind label (empty otherwise)
	tagged:  bool,   // the owner tagged or created it (persisted in entities.tsv)
	found:   bool,   // dynamic NER found it in at least one note (derived from ner.tsv)
}

Entity_Registry :: struct {
	entities:   [dynamic]Entity,
	by_first:   [256][dynamic]i32, // entity indices bucketed by first surface byte, longest first
	generation: u64,
	allocator:  mem.Allocator,
}

// Phoenix graph palette (scene contract), by entity family.
ENTITY_COLORS := [Entity_Kind]u32{
	.Character = 0x2450e6,
	.Location  = 0x00c48c,
	.NPC       = 0xa855f7,
	.Faction   = 0x17b7a3,
	.Event     = 0x9a68ff,
	.Concept   = 0x00a896,
	.Custom    = 0x71817b,
}

entity_kind_name :: proc(k: Entity_Kind) -> string {
	switch k {
	case .Character: return "Character"
	case .Location:  return "Location"
	case .NPC:       return "NPC"
	case .Faction:   return "Faction"
	case .Event:     return "Event"
	case .Concept:   return "Concept"
	case .Custom:    return "Custom"
	}
	return "Custom"
}

entity_kind_parse :: proc(s: string) -> (Entity_Kind, bool) {
	for k in Entity_Kind do if entity_kind_name(k) == s do return k, true
	return .Custom, false
}

registry_init :: proc(r: ^Entity_Registry, allocator := context.allocator) {
	r.allocator = allocator
	r.entities = make([dynamic]Entity, 0, 32, allocator)
	for &b in r.by_first do b = make([dynamic]i32, 0, 0, allocator)
}

registry_destroy :: proc(r: ^Entity_Registry) {
	for e in r.entities {
		delete(e.surface, r.allocator)
		delete(e.label, r.allocator)
	}
	delete(r.entities)
	for b in r.by_first do delete(b)
	r^ = {}
}

registry_clear :: proc(r: ^Entity_Registry) {
	for e in r.entities {
		delete(e.surface, r.allocator)
		delete(e.label, r.allocator)
	}
	clear(&r.entities)
	for &b in r.by_first do clear(&b)
	r.generation += 1
}

registry_find :: proc(r: ^Entity_Registry, surface: string) -> int {
	for e, i in r.entities do if e.surface == surface do return i
	return -1
}

// Adds or retypes an entity. Returns its index.
registry_put :: proc(r: ^Entity_Registry, kind: Entity_Kind, surface: string, label: string) -> int {
	if i := registry_find(r, surface); i >= 0 {
		e := &r.entities[i]
		e.kind = kind
		e.tagged = true
		delete(e.label, r.allocator)
		e.label = strings.clone(label, r.allocator)
		r.generation += 1
		return i
	}
	append(&r.entities, Entity{
		kind    = kind,
		surface = strings.clone(surface, r.allocator),
		label   = strings.clone(label, r.allocator),
		tagged  = true,
	})
	idx := i32(len(r.entities) - 1)
	bucket := &r.by_first[surface[0]]
	// keep each bucket longest-first so the scan prefers the longest surface
	at := len(bucket)
	for k in 0 ..< len(bucket) {
		if len(r.entities[bucket[k]].surface) < len(surface) {
			at = k
			break
		}
	}
	inject_at(bucket, at, idx)
	r.generation += 1
	return int(idx)
}

registry_remove :: proc(r: ^Entity_Registry, surface: string) -> bool {
	i := registry_find(r, surface)
	if i < 0 do return false
	delete(r.entities[i].surface, r.allocator)
	delete(r.entities[i].label, r.allocator)
	ordered_remove(&r.entities, i)
	for &b in r.by_first do clear(&b)
	for e, k in r.entities {
		bucket := &r.by_first[e.surface[0]]
		at := len(bucket)
		for x in 0 ..< len(bucket) {
			if len(r.entities[bucket[x]].surface) < len(e.surface) {
				at = x
				break
			}
		}
		inject_at(bucket, at, i32(k))
	}
	r.generation += 1
	return true
}

// ------------------------------------------------------------------ registry editor

Registry_Edit_Error :: enum u8 {
	None,
	Empty_Name,
	Too_Long,
	Line_Break,
	Duplicate,  // another entity already owns this exact name
	Not_Found,
}

REGISTRY_EDIT_ERROR_TEXT := [Registry_Edit_Error]string{
	.None       = "",
	.Empty_Name = "A name is required.",
	.Too_Long   = "That name is too long.",
	.Line_Break = "A name stays on one line.",
	.Duplicate  = "Another entity already has this name.",
	.Not_Found  = "That entity is no longer in the registry.",
}

// Trimmed name, checked the way a tag is: one line, not empty, bounded.
registry_name_clean :: proc(name: string) -> (string, Registry_Edit_Error) {
	n := strings.trim_space(name)
	if n == "" do return "", .Empty_Name
	if len(n) > MAX_TAG_BYTES do return "", .Too_Long
	if strings.contains_any(n, "\r\n") do return "", .Line_Break
	return n, .None
}

// The custom-kind label an entity keeps: its own when it stays Custom, "Entity" otherwise.
@(private = "file")
custom_label :: proc(kind: Entity_Kind, current: string) -> string {
	if kind != .Custom do return ""
	return current != "" ? current : "Entity"
}

registry_create :: proc(r: ^Entity_Registry, kind: Entity_Kind, name: string) -> (int, Registry_Edit_Error) {
	n, err := registry_name_clean(name)
	if err != .None do return -1, err
	if registry_find(r, n) >= 0 do return -1, .Duplicate
	return registry_put(r, kind, n, custom_label(kind, "")), .None
}

// Renames and/or retypes an entity. The name is what notes are matched against, so a rename
// changes which text is painted; the entity's position in the registry may change.
registry_edit :: proc(r: ^Entity_Registry, surface: string, kind: Entity_Kind, name: string) -> Registry_Edit_Error {
	i := registry_find(r, surface)
	if i < 0 do return .Not_Found
	n, err := registry_name_clean(name)
	if err != .None do return err
	label := strings.clone(custom_label(kind, r.entities[i].label), context.temp_allocator)
	if n == surface {
		registry_put(r, kind, surface, label)
		return .None
	}
	if registry_find(r, n) >= 0 do return .Duplicate
	n = strings.clone(n, context.temp_allocator) // surface may alias the entry removed next
	registry_remove(r, surface)
	registry_put(r, kind, n, label)
	return .None
}

// Scans one prose block for registered surfaces (case-sensitive, word-bounded, longest
// match wins) and appends its spans in order.
@(private)
scan_block :: proc(r: ^Entity_Registry, b: ^Block, bi: int, out: ^[dynamic]Paint_Span) {
	if b.kind == .Code || b.kind == .Raw || b.kind == .Separator do return
	t := b.text[:]
	i := 0
	for i < len(t) {
		if i > 0 && is_word_byte(t[i - 1]) && is_word_byte(t[i]) {
			i += 1
			continue
		}
		matched := false
		for ei in r.by_first[t[i]] {
			e := &r.entities[ei]
			n := len(e.surface)
			if i + n > len(t) do continue
			if string(t[i:i + n]) != e.surface do continue
			if i + n < len(t) && is_word_byte(t[i + n]) && is_word_byte(t[i + n - 1]) do continue
			in_code := false
			for x in i ..< i + n do if .Code in b.style[x] do in_code = true
			if in_code do continue
			append(out, Paint_Span{block = bi, lo = u32(i), hi = u32(i + n), color = ENTITY_COLORS[e.kind], kind = e.kind})
			i += n
			matched = true
			break
		}
		if !matched do i += 1
	}
}

// Projects every block and installs the result as semantic paint for this revision.
registry_project :: proc(r: ^Entity_Registry, ed: ^Editor, scratch: ^[dynamic]Paint_Span) {
	clear(scratch)
	for &b, bi in ed.doc.blocks do scan_block(r, &b, bi, scratch)
	highlight_set_visible(ed, .Semantic, scratch[:])
}

// Spans in the semantic layer that differ from a fresh whole-document scan (0 when the
// incremental projection is exact). Diagnostic; does not touch the layer.
registry_verify_projection :: proc(r: ^Entity_Registry, ed: ^Editor, scratch: ^[dynamic]Paint_Span) -> int {
	clear(scratch)
	for &b, bi in ed.doc.blocks do scan_block(r, &b, bi, scratch)
	l := ed.highlights.layers[.Semantic][:]
	bad := abs(len(l) - len(scratch))
	for i in 0 ..< min(len(l), len(scratch)) do if l[i] != scratch[i] do bad += 1
	return bad
}

// Where an incremental projection left off: the editor's change log, the registry
// generation and the semantic layer's whole-write generation it last saw.
Projection_Cursor :: struct {
	changes:  Change_Cursor,
	reg_gen:  u64,
	full_gen: u64,
}

// Brings semantic paint up to date by rescanning only the blocks the change log names.
// Falls back to a full projection after a load, a registry change, or another writer.
// Returns true when it had to project the whole document.
registry_project_changes :: proc(r: ^Entity_Registry, ed: ^Editor, cur: ^Projection_Cursor, scratch: ^[dynamic]Paint_Span) -> (full: bool) {
	h := &ed.highlights
	cs := editor_changes_since(ed, &cur.changes)
	full = cs.full || cur.reg_gen != r.generation || cur.full_gen != h.full_gen[.Semantic]
	if full {
		registry_project(r, ed, scratch)
	} else if cs.any {
		clear(scratch)
		for bi in cs.lo ..< cs.new_hi do scan_block(r, &ed.doc.blocks[bi], bi, scratch)
		highlight_splice(ed, .Semantic, cs.change, scratch[:])
	} else {
		h.revision[.Semantic] = ed.doc.revision
		h.stale = false
	}
	cur.reg_gen = r.generation
	cur.full_gen = h.full_gen[.Semantic]
	return
}

Tag_Error :: enum u8 {
	None,
	Empty_Selection,
	Multi_Block,
	Not_Trimmed,
	Too_Long,
	Not_Prose,
	Bad_Custom_Label,
}

// Packages the current selection as an entity tag request (an outward event).
editor_request_entity_tag :: proc(ed: ^Editor, kind: Entity_Kind, custom: string) -> Tag_Error {
	if selection_empty(ed.sel) do return .Empty_Selection
	lo, hi := selection_ordered(ed.sel)
	if lo.block != hi.block do return .Multi_Block
	b := &ed.doc.blocks[lo.block]
	if b.kind == .Code || b.kind == .Raw do return .Not_Prose
	if hi.off - lo.off > MAX_TAG_BYTES do return .Too_Long
	t := string(b.text[lo.off:hi.off])
	if strings.trim_space(t) != t || len(t) == 0 do return .Not_Trimmed
	if kind == .Custom {
		if len(custom) < 1 || len(custom) > MAX_CUSTOM_KIND_BYTES do return .Bad_Custom_Label
		for c in transmute([]u8)custom do if c < 0x20 || c == 0x7f do return .Bad_Custom_Label
	}
	sb := make_builder_temp()
	document_to_markdown(&ed.doc, &sb, &ed.highlights.smap)
	s0, ok0 := visible_to_source(&ed.highlights.smap, lo.block, u32(lo.off))
	s1, ok1 := visible_to_source(&ed.highlights.smap, lo.block, u32(hi.off - 1))
	if !ok0 || !ok1 do return .Not_Prose
	ev := Editor_Event{
		kind        = .Entity_Tag_Requested,
		revision    = ed.doc.revision,
		src_start   = int(s0),
		src_end     = int(s1) + 1,
		entity_kind = kind,
	}
	ev.custom_len = copy(ev.custom[:], custom)
	append(&ed.events, ev)
	return .None
}

// Host side: validate a tag request against the live editor and admit it.
Tag_Admit_Error :: enum u8 {
	None,
	Stale_Revision,
	Range_Invalid,
}

registry_admit_tag :: proc(r: ^Entity_Registry, ed: ^Editor, ev: Editor_Event) -> (surface: string, err: Tag_Admit_Error) {
	if ev.revision != ed.doc.revision do return "", .Stale_Revision
	sb := make_builder_temp()
	document_to_markdown(&ed.doc, &sb, &ed.highlights.smap)
	b0, v0, ok0 := source_to_visible(&ed.highlights.smap, u32(ev.src_start))
	b1, v1, ok1 := source_to_visible(&ed.highlights.smap, u32(ev.src_end - 1))
	if !ok0 || !ok1 || b0 != b1 do return "", .Range_Invalid
	text := string(ed.doc.blocks[b0].text[v0:v1 + 1])
	evc := ev
	label := string(evc.custom[:evc.custom_len])
	i := registry_put(r, ev.entity_kind, text, label)
	return r.entities[i].surface, .None
}

// Registry persistence: one "Kind<TAB>surface<TAB>label" line per entity.
registry_serialize :: proc(r: ^Entity_Registry, sb: ^strings.Builder) {
	for e in r.entities {
		if !e.tagged do continue // Found-only entities are derived from ner.tsv
		strings.write_string(sb, entity_kind_name(e.kind))
		strings.write_byte(sb, '\t')
		strings.write_string(sb, e.surface)
		strings.write_byte(sb, '\t')
		strings.write_string(sb, e.label)
		strings.write_byte(sb, '\n')
	}
}

registry_parse :: proc(r: ^Entity_Registry, data: string) {
	registry_clear(r)
	rest := data
	for len(rest) > 0 {
		nl := strings.index_byte(rest, '\n')
		line := nl < 0 ? rest : rest[:nl]
		rest = nl < 0 ? "" : rest[nl + 1:]
		line = strings.trim_suffix(line, "\r")
		t1 := strings.index_byte(line, '\t')
		if t1 < 0 do continue
		kind, ok := entity_kind_parse(line[:t1])
		if !ok do continue
		after := line[t1 + 1:]
		t2 := strings.index_byte(after, '\t')
		surface := t2 < 0 ? after : after[:t2]
		label := t2 < 0 ? "" : after[t2 + 1:]
		if len(surface) == 0 || len(surface) > MAX_TAG_BYTES do continue
		registry_put(r, kind, surface, label)
	}
}
