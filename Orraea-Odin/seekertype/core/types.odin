// SeekerType core: a headless, data-oriented Markdown block document.
//
// One package owns the document, Markdown import/export, editing, history and the
// extension seams (block commands, entity tags, semantic/narration paint, agent ops).
// The app package renders it; nothing here touches Win32, COM or the file system
// except workspace.odin, which is the only durable-state owner.
package seeker_core

import "core:mem"

Block_Id :: distinct u64

Block_Kind :: enum u8 {
	Paragraph,
	Heading,     // level 1..6
	Quote,
	Bullet,      // level = nesting depth
	Ordered,     // ordinal = displayed number
	Task,        // checked
	Callout,     // callout kind
	Code,        // lang
	Separator,
	Raw,         // verbatim Markdown we do not edit natively (tables, HTML, math, ...)
}

Callout_Kind :: enum u8 {
	Note,
	Tip,
	Important,
	Warning,
	Caution,
}

// Per-byte inline style. Text is stored as visible UTF-8 with a parallel style array,
// so every edit is a splice of three parallel arrays and serialization walks runs.
Style_Flag :: enum u8 {
	Bold,
	Italic,
	Underline,
	Strike,
	Code,
}
Style :: bit_set[Style_Flag; u8]

Agent_Disposition :: enum u8 {
	None,
	Provisional,
	Adopted,
}

Block :: struct {
	id:          Block_Id,
	kind:        Block_Kind,
	level:       u8,
	checked:     bool,
	callout:     Callout_Kind,
	ordinal:     u32,
	text:        [dynamic]u8,    // visible UTF-8 text
	style:       [dynamic]Style, // one per byte of text
	link:        [dynamic]u16,   // one per byte; 0 = none, else index+1 into Document.links
	lang:        [dynamic]u8,    // code fence info string
	invocation:  u64,            // agent provenance; 0 = human
	disposition: Agent_Disposition,
	struck_by:   u64,            // agent turn that deleted this block; it stays (and saves) until kept
}

Document :: struct {
	blocks:    [dynamic]Block,
	links:     [dynamic]string, // owned URLs; append-only within a document lifetime
	next_id:   Block_Id,
	revision:  u64,            // bumps on every mutation
	allocator: mem.Allocator,
}

Doc_Pos :: struct {
	block: int,
	off:   int, // UTF-8 byte offset into blocks[block].text
}

Selection :: struct {
	anchor: Doc_Pos,
	head:   Doc_Pos,
}

pos_less :: #force_inline proc "contextless" (a, b: Doc_Pos) -> bool {
	return a.block < b.block || (a.block == b.block && a.off < b.off)
}

pos_equal :: #force_inline proc "contextless" (a, b: Doc_Pos) -> bool {
	return a.block == b.block && a.off == b.off
}

selection_ordered :: proc "contextless" (s: Selection) -> (lo, hi: Doc_Pos) {
	if pos_less(s.head, s.anchor) do return s.head, s.anchor
	return s.anchor, s.head
}

selection_empty :: #force_inline proc "contextless" (s: Selection) -> bool {
	return pos_equal(s.anchor, s.head)
}

// Outward events: requests and notifications the host validates and acts on. The core
// never persists, tags or speaks on its own; it only packages intent with a revision.
Entity_Kind :: enum u8 {
	Character,
	Location,
	NPC,
	Faction,
	Event,
	Concept,
	Custom,
}

Editor_Event_Kind :: enum u8 {
	Document_Changed,
	Save_Requested,
	Entity_Tag_Requested,
	Read_Selection_Requested,
}

Editor_Event :: struct {
	kind:        Editor_Event_Kind,
	revision:    u64,
	src_start:   int, // source byte range (serialized Markdown) for tag requests
	src_end:     int,
	entity_kind: Entity_Kind,
	custom:      [64]u8,
	custom_len:  int,
}

editor_text_is_continuation :: #force_inline proc "contextless" (b: u8) -> bool {
	return b & 0xC0 == 0x80
}
