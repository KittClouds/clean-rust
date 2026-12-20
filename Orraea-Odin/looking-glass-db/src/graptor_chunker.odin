package looking_glass_db

// Byte-bounded deterministic leaf chunking. Boundaries only move to ASCII
// whitespace, which is also a UTF-8 code-point boundary; output offsets are
// exact half-open byte coordinates into the original input.
graptor_chunk_text :: proc(
	text: string,
	max_bytes := GRAPTOR_DEFAULT_LEAF_BYTES,
	overlap_bytes := GRAPTOR_DEFAULT_OVERLAP_BYTES,
	allocator := context.allocator,
) -> (chunks: [dynamic]Graptor_Chunk, ok: bool) {
	if max_bytes <= 0 || max_bytes > GRAPTOR_MAX_LEAF_BYTES || overlap_bytes < 0 || overlap_bytes >= max_bytes {
		return nil, false
	}
	chunks = make([dynamic]Graptor_Chunk, 0, max(1, len(text)/max_bytes+1), allocator)
	if len(text) == 0 do return chunks, true
	start := 0
	ordinal: u32 = 0
	for start < len(text) {
		limit := min(len(text), start+max_bytes)
		end := limit
		if limit < len(text) {
			for end > start && text[end-1] != ' ' && text[end-1] != '\n' && text[end-1] != '\r' && text[end-1] != '\t' {
				end -= 1
			}
			if end == start { end = limit }
		}
		append(&chunks, Graptor_Chunk{start_byte = u32(start), end_byte = u32(end), ordinal = ordinal})
		ordinal += 1
		if end >= len(text) do break
		next := max(start+1, end-overlap_bytes)
		for next < end && (text[next] == ' ' || text[next] == '\n' || text[next] == '\r' || text[next] == '\t') do next += 1
		start = next
	}
	return chunks, len(chunks) > 0
}

graptor_thread_chunks :: proc(
	messages: []Graptor_Message,
	allocator := context.allocator,
) -> (result: Graptor_Thread_Result, ok: bool) {
	if len(messages) == 0 do return {}, false
	thread_id := messages[0].thread_id
	seen := make(map[string]u32, len(messages), allocator)
	defer delete(seen)
	total_bytes := 0
	for message, i in messages {
		if message.thread_id != thread_id || len(message.message_id) == 0 || len(message.speaker) == 0 do return {}, false
		if i > 0 && messages[i-1].ordinal >= message.ordinal do return {}, false
		if _, exists := seen[message.message_id]; exists do return {}, false
		if len(message.reply_to_message_id) > 0 {
			if _, found := seen[message.reply_to_message_id]; !found do return {}, false
		}
		seen[message.message_id] = u32(i)
		total_bytes += len(message.speaker) + 2 + len(message.text) + 1
	}
	if total_bytes > int(max(u32)) do return {}, false
	result.allocator = allocator
	result.thread_hash = graptor_fnv1a64(thread_id)
	result.message_count = u32(len(messages))
	result.text_storage = make([]u8, total_bytes, allocator)
	result.message_nodes = make([]Graptor_Node, len(messages), allocator)
	result.chunks = make([dynamic]Graptor_Chunk, 0, len(messages), allocator)
	result.edges = make([dynamic]Graptor_Edge, 0, len(messages)-1, allocator)
	if len(result.text_storage) != total_bytes || len(result.message_nodes) != len(messages) || result.chunks == nil || result.edges == nil {
		graptor_thread_result_destroy(&result); return {}, false
	}
	message_rows := make(map[string]u32, len(messages), allocator)
	defer delete(message_rows)
	byte_offset, write_offset := 0, 0
	for message, ordinal in messages {
		// The owned view has deterministic separators and exact byte ranges.
		prefix_bytes := len(message.speaker) + 2
		message_len := prefix_bytes + len(message.text)
		copy(result.text_storage[write_offset:], message.speaker)
		write_offset += len(message.speaker)
		result.text_storage[write_offset] = ':'
		result.text_storage[write_offset+1] = ' '
		write_offset += 2
		copy(result.text_storage[write_offset:], message.text)
		write_offset += len(message.text)
		append(&result.chunks, Graptor_Chunk{
			start_byte = u32(byte_offset),
			end_byte = u32(byte_offset+message_len),
			ordinal = u32(ordinal),
		})
		message_id := u32(ordinal)
		parent_id := max(u32)
		if len(message.reply_to_message_id) > 0 {
			parent_id = message_rows[message.reply_to_message_id]
			append(&result.edges, Graptor_Edge{src = message_id, dst = parent_id, kind = .Reply_To, weight = 1})
		}
		result.message_nodes[ordinal] = Graptor_Node{
			id = message_id, span_row = max(u32), doc_hash = result.thread_hash, parent_id = parent_id,
			start_byte = u32(byte_offset), end_byte = u32(byte_offset+message_len), kind = .Message,
		}
		message_rows[message.message_id] = message_id
		result.text_storage[write_offset] = '\n'
		write_offset += 1
		byte_offset += message_len + 1
	}
	result.text = string(result.text_storage)
	return result, true
}
