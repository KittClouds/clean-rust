package looking_glass_db

import "core:testing"

A006_Vector_Space :: enum u8 {
	Gemma_Q4_Frozen,
	Jina_Q4F16_Frozen,
	Bionic_Jina_Q8V_Live,
}

A006_Crosswalk_Entry :: struct {
	span_id: string,
	graptor_node_id: u32,
	vector_row: u32,
	space: A006_Vector_Space,
}

A006_Crosswalk_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Duplicate_Span,
	Duplicate_Row,
	Missing_Binding,
	Mixed_Vector_Space,
}

A006_Span_Space_Key :: struct {
	span_id: string,
	space: A006_Vector_Space,
}

A006_Row_Space_Key :: struct {
	row: u32,
	space: A006_Vector_Space,
}

a006_crosswalk_build :: proc(
	spans: []Graptor_H0_Span,
	index: ^Graptor_Index,
	allocator := context.allocator,
) -> (entries: []A006_Crosswalk_Entry, status: A006_Crosswalk_Status) {
	if index == nil || len(spans) == 0 || index.span_nodes != u32(len(spans)) || len(index.nodes) < len(spans) do return nil, .Invalid_Input
	entries = make([]A006_Crosswalk_Entry, len(spans)*3, allocator)
	if len(entries) != len(spans)*3 do return nil, .Invalid_Input
	spaces := [3]A006_Vector_Space{.Gemma_Q4_Frozen, .Jina_Q4F16_Frozen, .Bionic_Jina_Q8V_Live}
	for span, row in spans {
		if len(span.span_id) == 0 || index.nodes[row].kind != .Span || index.nodes[row].span_row != u32(row) || index.nodes[row].id != u32(row) {
			delete(entries, allocator)
			return nil, .Invalid_Input
		}
		for space, space_i in spaces {
			entries[row*len(spaces)+space_i] = A006_Crosswalk_Entry{
				span_id = span.span_id,
				graptor_node_id = index.nodes[row].id,
				vector_row = u32(row),
				space = space,
			}
		}
	}
	status = a006_crosswalk_validate(entries, spans)
	if status != .Ok { delete(entries, allocator); return nil, status }
	return entries, .Ok
}

a006_crosswalk_validate :: proc(entries: []A006_Crosswalk_Entry, spans: []Graptor_H0_Span) -> A006_Crosswalk_Status {
	if len(spans) == 0 || len(entries) != len(spans)*3 do return .Invalid_Input
	span_seen := make(map[A006_Span_Space_Key]u8, len(entries))
	defer delete(span_seen)
	row_seen := make(map[A006_Row_Space_Key]u8, len(entries))
	defer delete(row_seen)
	valid_spaces := [3]bool{}
	for entry in entries {
		if len(entry.span_id) == 0 || entry.graptor_node_id >= u32(len(spans)) || entry.vector_row >= u32(len(spans)) {
			return .Invalid_Input
		}
		if entry.graptor_node_id != entry.vector_row do return .Missing_Binding
		if entry.span_id != spans[int(entry.graptor_node_id)].span_id do return .Missing_Binding
		space_index := int(entry.space)
		if space_index < 0 || space_index >= len(valid_spaces) do return .Mixed_Vector_Space
		span_key := A006_Span_Space_Key{span_id = entry.span_id, space = entry.space}
		if _, exists := span_seen[span_key]; exists do return .Duplicate_Span
		span_seen[span_key] = 1
		row_key := A006_Row_Space_Key{row = entry.vector_row, space = entry.space}
		if _, exists := row_seen[row_key]; exists do return .Duplicate_Row
		row_seen[row_key] = 1
		valid_spaces[space_index] = true
	}
	for valid in valid_spaces { if !valid do return .Mixed_Vector_Space }
	if len(span_seen) != len(spans)*3 || len(row_seen) != len(spans)*3 do return .Missing_Binding
	return .Ok
}

@(test)
a006_crosswalk_source_spaces_are_disjoint :: proc(t: ^testing.T) {
	spans := [2]Graptor_H0_Span{{span_id = "s-a", doc_id = "d", numeric_id = 1}, {span_id = "s-b", doc_id = "d", numeric_id = 2}}
	index := Graptor_Index{nodes = make([]Graptor_Node, 2), allocator = context.allocator, span_nodes = 2}
	defer delete(index.nodes, index.allocator)
	for i in 0..<2 do index.nodes[i] = Graptor_Node{id = u32(i), span_row = u32(i)}
	entries, status := a006_crosswalk_build(spans[:], &index)
	defer delete(entries)
	testing.expect(t, status == .Ok && len(entries) == 6, "each H0 span binds independently in all three vector spaces")
	if status == .Ok {
		testing.expect(t, entries[0].space == .Gemma_Q4_Frozen && entries[1].space == .Jina_Q4F16_Frozen && entries[2].space == .Bionic_Jina_Q8V_Live,
			"source-space tags are explicit and not interchangeable")
	}
}

@(test)
a006_crosswalk_rejects_duplicate_rows :: proc(t: ^testing.T) {
	spans := [1]Graptor_H0_Span{{span_id = "s-a", doc_id = "d", numeric_id = 1}}
	entries := [3]A006_Crosswalk_Entry{
		{span_id = "s-a", graptor_node_id = 0, vector_row = 0, space = .Gemma_Q4_Frozen},
		{span_id = "s-a", graptor_node_id = 0, vector_row = 0, space = .Jina_Q4F16_Frozen},
		{span_id = "s-a", graptor_node_id = 0, vector_row = 0, space = .Jina_Q4F16_Frozen},
	}
	testing.expect(t, a006_crosswalk_validate(entries[:], spans[:]) == .Duplicate_Span, "duplicate span-space bindings fail closed")
}
