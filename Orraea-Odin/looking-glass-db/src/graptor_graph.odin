package looking_glass_db

import "core:mem"

Graptor_H0_Span :: struct {
	span_id: string,
	doc_id: string,
	text: string,
	start_byte: u32,
	numeric_id: u64,
	parent_numeric_id: u64,
	category: string,
	heading_path: string,
}

Graptor_Index :: struct {
	nodes: []Graptor_Node,
	edges: [dynamic]Graptor_Edge,
	allocator: mem.Allocator,
	span_nodes: u32,
	entity_nodes: u32,
	span_edge_count: u32,
	cross_chapter_links: u32,
	parent_links: u32,
	sequential_links: u32,
}

Graptor_Index_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Allocation_Failure,
	Duplicate_Span,
}

Graptor_Parent_Key :: struct {
	doc_hash: u64,
	numeric_id: u64,
}

graptor_index_destroy :: proc(index: ^Graptor_Index) {
	if index == nil do return
	delete(index.nodes, index.allocator)
	delete(index.edges)
	index^ = {}
}

// Span nodes retain source-row identity at IDs [0, len(spans)). Candidate
// entity nodes follow them and connect exact capitalized surface occurrences.
// These are lexical candidate identities, never semantic entity claims.
graptor_build_index :: proc(spans: []Graptor_H0_Span, allocator := context.allocator) -> (index: Graptor_Index, status: Graptor_Index_Status) {
	if len(spans) == 0 || len(spans) > int(max(u32)) do return {}, .Invalid_Input
	index = Graptor_Index{allocator = allocator}
	index.span_nodes = u32(len(spans))
	index.edges = make([dynamic]Graptor_Edge, 0, len(spans)*4, allocator)
	if index.edges == nil { graptor_index_destroy(&index); return {}, .Allocation_Failure }
	span_seen := make(map[string]u8, len(spans))
	defer delete(span_seen)
	by_document_numeric := make(map[Graptor_Parent_Key]u32, len(spans))
	defer delete(by_document_numeric)
	entity_ids := make(map[string]u32, len(spans)*2)
	defer delete(entity_ids)
	entity_labels := make([dynamic]string, 0, len(spans), allocator)
	defer delete(entity_labels)
	for span, row in spans {
		if len(span.span_id) == 0 || len(span.doc_id) == 0 {
			graptor_index_destroy(&index); return {}, .Invalid_Input
		}
		if _, exists := span_seen[span.span_id]; exists {
			graptor_index_destroy(&index); return {}, .Duplicate_Span
		}
		span_seen[span.span_id] = 1
		key := graptor_parent_key(span.doc_id, span.numeric_id)
		by_document_numeric[key] = u32(row)
		cursor := 0
		for cursor < len(span.text) {
			for cursor < len(span.text) && !graptor_ascii_word(span.text[cursor]) do cursor += 1
			start := cursor
			for cursor < len(span.text) && graptor_ascii_word(span.text[cursor]) do cursor += 1
			if cursor-start < 3 || !graptor_ascii_upper(span.text[start]) do continue
			token := span.text[start:cursor]
			if _, exists := entity_ids[token]; !exists {
				entity_id := u32(len(spans) + len(entity_labels))
				entity_ids[token] = entity_id
				append(&entity_labels, token)
			}
		}
	}
	index.entity_nodes = u32(len(entity_labels))
	index.nodes = make([]Graptor_Node, len(spans)+len(entity_labels), allocator)
	if len(index.nodes) != len(spans)+len(entity_labels) { graptor_index_destroy(&index); return {}, .Allocation_Failure }
	for span, row in spans {
		index.nodes[row] = Graptor_Node{
			id = u32(row), span_row = u32(row), doc_hash = graptor_fnv1a64(span.doc_id),
			parent_id = max(u32), start_byte = span.start_byte, end_byte = span.start_byte+u32(len(span.text)), kind = .Span,
		}
	}
	for label, i in entity_labels {
		entity_id := u32(len(spans)+i)
		index.nodes[int(entity_id)] = Graptor_Node{id = entity_id, span_row = max(u32), entity_label = label, kind = .Entity}
	}
	for span, row in spans {
		if span.parent_numeric_id != 0 {
			parent_key := graptor_parent_key(span.doc_id, span.parent_numeric_id)
			if parent, found := by_document_numeric[parent_key]; found {
				if parent != u32(row) {
					index.nodes[row].parent_id = parent
					append(&index.edges, Graptor_Edge{src = parent, dst = u32(row), kind = .Contains, weight = 1})
					index.parent_links += 1
				}
			}
		}
		if row > 0 && spans[row-1].doc_id == span.doc_id {
			append(&index.edges, Graptor_Edge{src = u32(row-1), dst = u32(row), kind = .Next_Sibling, weight = 1})
			index.sequential_links += 1
		}
	}
	index.span_edge_count = u32(len(index.edges))
	first_heading := make(map[string]string, len(entity_labels))
	defer delete(first_heading)
	for span, row in spans {
		cursor := 0
		for cursor < len(span.text) {
			for cursor < len(span.text) && !graptor_ascii_word(span.text[cursor]) do cursor += 1
			start := cursor
			for cursor < len(span.text) && graptor_ascii_word(span.text[cursor]) do cursor += 1
			if cursor-start < 3 || !graptor_ascii_upper(span.text[start]) do continue
			token := span.text[start:cursor]
			entity_id := entity_ids[token]
			append(&index.edges, Graptor_Edge{src = entity_id, dst = u32(row), kind = .Entity_Mention, weight = 1})
			if heading, found := first_heading[token]; found {
				if heading != span.heading_path do index.cross_chapter_links += 1
			} else {
				first_heading[token] = span.heading_path
			}
		}
	}
	return index, .Ok
}

@(private)
graptor_parent_key :: #force_inline proc(doc_id: string, numeric_id: u64) -> Graptor_Parent_Key {
	return Graptor_Parent_Key{doc_hash = graptor_fnv1a64(doc_id), numeric_id = numeric_id}
}

@(private)
graptor_ascii_word :: #force_inline proc "contextless" (c: u8) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-'
}

@(private)
graptor_ascii_upper :: #force_inline proc "contextless" (c: u8) -> bool { return c >= 'A' && c <= 'Z' }
