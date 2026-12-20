package looking_glass_db

import "core:mem"
import ph "../../pharos-substrate/src"

Doc_Binding_Row :: struct {
	path_id:          u64,
	scope_id:         u32,
	content_id:       u32,
	acl_mask:         u64,
	born_clock:       u64,
	retired_clock:    u64,
	valid_from_tick:  u64,
	next_change_tick: u64,
}

Content_Entry :: struct {
	content_id:       u32,
	ref_count:        u32,
	cold_start_chunk: u32,
	cold_chunk_offset:u32,
	raw_byte_len:     u64,
	canopy_node_start:u32,
	canopy_node_count:u32,
	csr_edge_start:   u32,
	csr_edge_count:   u32,
	vector_row_start: u32,
	vector_row_count: u32,
	content_blake3:   [32]u8,
}

#assert(size_of(Doc_Binding_Row) == 56)
#assert(size_of(Content_Entry) == 80)

Content_Store_Error :: enum u8 {
	Ok,
	Invalid_Input,
	Allocation_Failure,
	Content_Capacity,
}

Content_Dedup_Store :: struct {
	allocator: mem.Allocator,
	contents: [dynamic]Content_Entry,
	bindings: [dynamic]Doc_Binding_Row,
	by_digest: map[[32]u8]u32,
}

content_dedup_store_init :: proc(allocator := context.allocator) -> Content_Dedup_Store {
	return Content_Dedup_Store{
		allocator = allocator,
		contents = make([dynamic]Content_Entry, 0, 256, allocator),
		bindings = make([dynamic]Doc_Binding_Row, 0, 512, allocator),
		by_digest = make(map[[32]u8]u32, 512, allocator),
	}
}

content_dedup_store_destroy :: proc(store: ^Content_Dedup_Store) {
	if store == nil do return
	delete(store.contents)
	delete(store.bindings)
	delete(store.by_digest)
	store^ = {}
}

// Binds one logical path to an immutable content digest. Repeated byte-identical
// content shares the same content row; replacing a path retires its old binding
// and updates active reference counts without mutating the content payload.
content_dedup_bind :: proc(
	store: ^Content_Dedup_Store,
	canonical_path: string,
	scope_id: u32,
	acl_mask, causal_clock, valid_from_tick, next_change_tick: u64,
	content_bytes: []u8,
	cold_start_chunk, cold_chunk_offset: u32,
) -> (row_index: int, content_id: u32, is_new_content: bool, status: Content_Store_Error) {
	if store == nil || len(canonical_path) == 0 || len(content_bytes) == 0 || next_change_tick <= valid_from_tick do return -1, 0, false, .Invalid_Input
	digest := ph.blake3_hash(content_bytes)
	found_id, found := store.by_digest[digest]
	if !found {
		if len(store.contents) >= int(max(u32)) do return -1, 0, false, .Content_Capacity
		content_id = u32(len(store.contents))
		entry := Content_Entry{content_id = content_id, ref_count = 0, cold_start_chunk = cold_start_chunk,
			cold_chunk_offset = cold_chunk_offset, raw_byte_len = u64(len(content_bytes)), content_blake3 = digest}
		append(&store.contents, entry)
		store.by_digest[digest] = content_id
		is_new_content = true
	} else if found_id >= u32(len(store.contents)) {
		return -1, 0, false, .Content_Capacity
	} else {
		content_id = found_id
	}

	path_digest := ph.blake3_hash(transmute([]u8)canonical_path)
	path_id := u64(0)
	for i in 0..<8 { path_id |= u64(path_digest[i]) << (8*u64(i)) }
	for i in 0..<len(store.bindings) {
		old := &store.bindings[i]
		if old.path_id == path_id && old.retired_clock == 0 {
			old.retired_clock = causal_clock
			if old.content_id < u32(len(store.contents)) && store.contents[int(old.content_id)].ref_count > 0 {
				store.contents[int(old.content_id)].ref_count -= 1
			}
		}
	}
	row := Doc_Binding_Row{path_id = path_id, scope_id = scope_id, content_id = content_id, acl_mask = acl_mask,
		born_clock = causal_clock, retired_clock = 0, valid_from_tick = valid_from_tick, next_change_tick = next_change_tick}
	append(&store.bindings, row)
	store.contents[int(content_id)].ref_count += 1
	return len(store.bindings)-1, content_id, is_new_content, .Ok
}

content_dedup_retire :: proc(store: ^Content_Dedup_Store, binding_index: int, causal_clock: u64) -> bool {
	if store == nil || binding_index < 0 || binding_index >= len(store.bindings) do return false
	row := &store.bindings[binding_index]
	if row.retired_clock != 0 || causal_clock < row.born_clock || row.content_id >= u32(len(store.contents)) do return false
	row.retired_clock = causal_clock
	if store.contents[int(row.content_id)].ref_count > 0 do store.contents[int(row.content_id)].ref_count -= 1
	return true
}

content_dedup_set_artifact_ranges :: proc(
	store: ^Content_Dedup_Store,
	content_id: u32,
	canopy_start, canopy_count, csr_start, csr_count, vector_start, vector_count: u32,
) -> bool {
	if store == nil || content_id >= u32(len(store.contents)) do return false
	entry := &store.contents[int(content_id)]
	entry.canopy_node_start, entry.canopy_node_count = canopy_start, canopy_count
	entry.csr_edge_start, entry.csr_edge_count = csr_start, csr_count
	entry.vector_row_start, entry.vector_row_count = vector_start, vector_count
	return true
}
