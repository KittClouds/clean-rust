package looking_glass_db

import "core:mem"

GRAPTOR_DEFAULT_LEAF_BYTES :: 2048
GRAPTOR_DEFAULT_OVERLAP_BYTES :: 128
GRAPTOR_MAX_LEAF_BYTES :: 8192

Graptor_Node_Kind :: enum u8 {
	Span,
	Entity,
	Message,
}

Graptor_Edge_Kind :: enum u8 {
	Contains,
	Next_Sibling,
	Entity_Cooccurrence,
	Entity_Mention,
	Reply_To,
}

Graptor_Node :: struct {
	id: u32,
	span_row: u32,
	doc_hash: u64,
	parent_id: u32,
	start_byte: u32,
	end_byte: u32,
	entity_label: string,
	kind: Graptor_Node_Kind,
}

Graptor_Edge :: struct {
	src: u32,
	dst: u32,
	kind: Graptor_Edge_Kind,
	weight: f32,
}

Graptor_Chunk :: struct {
	start_byte: u32,
	end_byte: u32,	// Half-open byte offsets into the source document.
	ordinal: u32,
}

Graptor_Message :: struct {
	message_id: string,
	thread_id: string,
	speaker: string,
	text: string,
	ordinal: u32,
	reply_to_message_id: string,
}

Graptor_Thread_Result :: struct {
	thread_hash: u64,
	message_count: u32,
	text: string,
	text_storage: []u8,
	message_nodes: []Graptor_Node,
	chunks: [dynamic]Graptor_Chunk,
	edges: [dynamic]Graptor_Edge,
	allocator: mem.Allocator,
}

graptor_thread_result_destroy :: proc(result: ^Graptor_Thread_Result) {
	if result == nil do return
	delete(result.text_storage, result.allocator)
	delete(result.message_nodes, result.allocator)
	delete(result.chunks)
	delete(result.edges)
	result^ = {}
}

graptor_fnv1a64 :: #force_inline proc "contextless" (text: string) -> u64 {
	h := u64(0xcbf29ce484222325)
	for b in text {
		h ~= u64(b)
		h *= 0x100000001b3
	}
	return h if h != 0 else 1
}
