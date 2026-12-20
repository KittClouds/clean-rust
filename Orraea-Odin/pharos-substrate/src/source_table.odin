package pharos_substrate

// ── UTF-8 Boundary Helper ────────────────────────────────────────────────────

is_utf8_boundary :: #force_inline proc "contextless" (bytes: []u8, idx: u32) -> bool {
	if idx == 0 || int(idx) == len(bytes) do return true
	if int(idx) > len(bytes) do return false
	// Continuation bytes have top two bits 10xxxxxx (0x80..0xBF)
	return (bytes[idx] & 0xC0) != 0x80
}

// ── Pure Native BLAKE3-256 Implementation (Zero Dependencies) ────────────────

@(private)
BLAKE3_IV := [8]u32{
	0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
	0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
}

@(private)
BLAKE3_MSG_PERM := [16]u8{2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8}

@(private)
B3_CHUNK_START :: u32(1 << 0)
@(private)
B3_CHUNK_END   :: u32(1 << 1)
@(private)
B3_PARENT      :: u32(1 << 2)
@(private)
B3_ROOT        :: u32(1 << 3)
@(private)
B3_CHUNK_LEN   :: 1024
@(private)
B3_BLOCK_LEN   :: 64

@(private)
rotr32 :: #force_inline proc "contextless" (x, k: u32) -> u32 {
	return (x >> k) | (x << (32 - k))
}

@(private)
b3_g :: #force_inline proc "contextless" (state: ^[16]u32, a, b, c, d: int, mx, my: u32) {
	state[a] = state[a] + state[b] + mx
	state[d] = rotr32(state[d] ~ state[a], 16)
	state[c] = state[c] + state[d]
	state[b] = rotr32(state[b] ~ state[c], 12)
	state[a] = state[a] + state[b] + my
	state[d] = rotr32(state[d] ~ state[a], 8)
	state[c] = state[c] + state[d]
	state[b] = rotr32(state[b] ~ state[c], 7)
}

@(private)
b3_round :: proc "contextless" (state: ^[16]u32, m: ^[16]u32) {
	b3_g(state, 0, 4, 8,  12, m[0],  m[1])
	b3_g(state, 1, 5, 9,  13, m[2],  m[3])
	b3_g(state, 2, 6, 10, 14, m[4],  m[5])
	b3_g(state, 3, 7, 11, 15, m[6],  m[7])
	b3_g(state, 0, 5, 10, 15, m[8],  m[9])
	b3_g(state, 1, 6, 11, 12, m[10], m[11])
	b3_g(state, 2, 7, 8,  13, m[12], m[13])
	b3_g(state, 3, 4, 9,  14, m[14], m[15])
}

@(private)
b3_compress :: proc "contextless" (
	cv: [8]u32,
	block_words: [16]u32,
	counter: u64,
	block_len: u32,
	flags: u32,
) -> [16]u32 {
	state := [16]u32{
		cv[0], cv[1], cv[2], cv[3],
		cv[4], cv[5], cv[6], cv[7],
		BLAKE3_IV[0], BLAKE3_IV[1], BLAKE3_IV[2], BLAKE3_IV[3],
		u32(counter), u32(counter >> 32), block_len, flags,
	}
	m := block_words
	b3_round(&state, &m)
	for _ in 0 ..< 6 {
		permuted: [16]u32
		for i in 0 ..< 16 {
			permuted[i] = m[BLAKE3_MSG_PERM[i]]
		}
		m = permuted
		b3_round(&state, &m)
	}
	for i in 0 ..< 8 {
		state[i] ~= state[i + 8]
		state[i + 8] ~= cv[i]
	}
	return state
}

@(private)
b3_load_le_words :: proc "contextless" (block: []u8) -> [16]u32 {
	buf: [64]u8
	copy(buf[:], block)
	words: [16]u32
	for i in 0 ..< 16 {
		off := i * 4
		words[i] = u32(buf[off]) | (u32(buf[off + 1]) << 8) | (u32(buf[off + 2]) << 16) | (u32(buf[off + 3]) << 24)
	}
	return words
}

@(private)
b3_first_8 :: #force_inline proc "contextless" (x: [16]u32) -> [8]u32 {
	return [8]u32{x[0], x[1], x[2], x[3], x[4], x[5], x[6], x[7]}
}

@(private)
b3_words_to_bytes :: proc "contextless" (w: [8]u32) -> [32]u8 {
	out: [32]u8
	for i in 0 ..< 8 {
		v := w[i]
		off := i * 4
		out[off]     = u8(v)
		out[off + 1] = u8(v >> 8)
		out[off + 2] = u8(v >> 16)
		out[off + 3] = u8(v >> 24)
	}
	return out
}

@(private)
b3_parent_cv :: proc "contextless" (left_cv, right_cv: [8]u32, flags: u32) -> [8]u32 {
	words: [16]u32
	for i in 0 ..< 8 {
		words[i] = left_cv[i]
		words[i + 8] = right_cv[i]
	}
	return b3_first_8(b3_compress(BLAKE3_IV, words, 0, B3_BLOCK_LEN, B3_PARENT | flags))
}

blake3_hash :: proc "contextless" (input: []u8) -> [32]u8 {
	cv_stack: [64][8]u32
	stack_len := 0

	total := len(input)
	if total == 0 {
		words: [16]u32
		out := b3_compress(BLAKE3_IV, words, 0, 0, B3_CHUNK_START | B3_CHUNK_END | B3_ROOT)
		return b3_words_to_bytes(b3_first_8(out))
	}

	num_chunks := (total + B3_CHUNK_LEN - 1) / B3_CHUNK_LEN
	for chunk_idx := 0; chunk_idx < num_chunks; chunk_idx += 1 {
		c_start := chunk_idx * B3_CHUNK_LEN
		c_end := min(total, c_start + B3_CHUNK_LEN)
		chunk := input[c_start:c_end]

		cv := BLAKE3_IV
		c_len := len(chunk)
		num_blocks := (c_len + B3_BLOCK_LEN - 1) / B3_BLOCK_LEN

		for blk_idx := 0; blk_idx < num_blocks; blk_idx += 1 {
			b_start := blk_idx * B3_BLOCK_LEN
			b_end := min(c_len, b_start + B3_BLOCK_LEN)
			words := b3_load_le_words(chunk[b_start:b_end])
			b_len := u32(b_end - b_start)

			flags: u32 = 0
			if blk_idx == 0 do flags |= B3_CHUNK_START
			if blk_idx == num_blocks - 1 do flags |= B3_CHUNK_END

			// Fast path: single chunk total & final block -> emit ROOT directly
			if num_chunks == 1 && blk_idx == num_blocks - 1 {
				out := b3_compress(cv, words, u64(chunk_idx), b_len, flags | B3_ROOT)
				return b3_words_to_bytes(b3_first_8(out))
			}

			cv = b3_first_8(b3_compress(cv, words, u64(chunk_idx), b_len, flags))
		}

		// Push chunk CV onto Merkle stack & merge balanced subtrees
		cv_stack[stack_len] = cv
		stack_len += 1
		finished_chunks := u64(chunk_idx + 1)
		// Merge while there are trailing pairs in finished_chunks (and don't set ROOT yet; final merge below sets ROOT)
		if chunk_idx < num_chunks - 1 {
			t := finished_chunks
			for (t & 1) == 0 && stack_len >= 2 {
				right := cv_stack[stack_len - 1]
				left := cv_stack[stack_len - 2]
				stack_len -= 2
				cv_stack[stack_len] = b3_parent_cv(left, right, 0)
				stack_len += 1
				t >>= 1
			}
		}
	}

	// Merge remaining stack entries right-to-left; final compression gets ROOT flag
	for stack_len > 2 {
		right := cv_stack[stack_len - 1]
		left := cv_stack[stack_len - 2]
		stack_len -= 2
		cv_stack[stack_len] = b3_parent_cv(left, right, 0)
		stack_len += 1
	}
	return b3_words_to_bytes(b3_parent_cv(cv_stack[0], cv_stack[1], B3_ROOT))
}

// ── Source Revision Table & Lazy Verified Excerpts ───────────────────────────

source_table_init :: proc() -> Source_Table {
	st := Source_Table{
		revisions      = make([dynamic]Source_Revision, 1, 64), // slot 0 = sentinel invalid
		current_by_src = make([dynamic]Rev_Id, 1, 64),          // slot 0 = sentinel invalid
		blob_arena     = make([dynamic]u8, 0, 65536),
		dedup_map      = make(map[[32]u8]u64, 64),
		generation     = 1,
	}
	return st
}

source_table_destroy :: proc(st: ^Source_Table) {
	delete(st.revisions)
	delete(st.current_by_src)
	delete(st.blob_arena)
	delete(st.dedup_map)
	st^ = {}
}

// Register or update a logical source, returning immutable Rev_Id & BLAKE3 digest.
// Content-identical bytes are deduplicated inside blob_arena automatically.
source_put_revision :: proc(
	st: ^Source_Table,
	source_id: Source_Id,
	bytes: []u8,
) -> (Rev_Id, [32]u8, bool) {
	if source_id == 0 do return 0, {}, false
	if u64(len(bytes)) > u64(max(u32)) do return 0, {}, false

	digest := blake3_hash(bytes)

	// Grow current_by_src if needed
	if int(source_id) >= len(st.current_by_src) {
		old_len := len(st.current_by_src)
		resize(&st.current_by_src, int(source_id) + 1)
		for i in old_len ..< len(st.current_by_src) {
			st.current_by_src[i] = 0
		}
	}

	parent_rev := st.current_by_src[source_id]
	if parent_rev != 0 && int(parent_rev) < len(st.revisions) {
		prev := &st.revisions[parent_rev]
		prev.is_current = false
	}

	data_off, found := st.dedup_map[digest]
	if !found || data_off + u64(len(bytes)) > u64(len(st.blob_arena)) {
		data_off = u64(len(st.blob_arena))
		append(&st.blob_arena, ..bytes)
		st.dedup_map[digest] = data_off
	} else {
		// Verify exact byte equality on hash lookup before deduplicating
		existing := st.blob_arena[data_off : data_off + u64(len(bytes))]
		eq := true
		for i in 0 ..< len(bytes) {
			if existing[i] != bytes[i] {
				eq = false
				break
			}
		}
		if !eq {
			data_off = u64(len(st.blob_arena))
			append(&st.blob_arena, ..bytes)
		}
	}

	st.generation += 1
	rev_id := Rev_Id(len(st.revisions))
	append(&st.revisions, Source_Revision{
		source_id     = source_id,
		rev_id        = rev_id,
		blake3_digest = digest,
		byte_len      = u32(len(bytes)),
		generation    = st.generation,
		parent_rev_id = parent_rev,
		is_current    = true,
		is_withdrawn  = false,
		data_off      = data_off,
	})
	st.current_by_src[source_id] = rev_id
	return rev_id, digest, true
}

source_withdraw_revision :: proc(st: ^Source_Table, rev_id: Rev_Id) -> bool {
	if rev_id == 0 || int(rev_id) >= len(st.revisions) do return false
	rev := &st.revisions[rev_id]
	rev.is_withdrawn = true
	rev.is_current = false
	if int(rev.source_id) < len(st.current_by_src) && st.current_by_src[rev.source_id] == rev_id {
		st.current_by_src[rev.source_id] = 0
	}
	st.generation += 1
	return true
}

source_get_revision :: #force_inline proc "contextless" (st: ^Source_Table, rev_id: Rev_Id) -> (^Source_Revision, bool) {
	if rev_id == 0 || int(rev_id) >= len(st.revisions) do return nil, false
	return &st.revisions[rev_id], true
}

source_get_bytes :: #force_inline proc "contextless" (st: ^Source_Table, rev_id: Rev_Id) -> ([]u8, bool) {
	if rev_id == 0 || int(rev_id) >= len(st.revisions) do return nil, false
	rev := st.revisions[rev_id]
	end_off := rev.data_off + u64(rev.byte_len)
	if end_off > u64(len(st.blob_arena)) do return nil, false
	return st.blob_arena[rev.data_off : end_off], true
}

// Lazy Verified Excerpt Resolver: ZERO snippet copies downstream.
// Enforces Read_Policy (.Require_Current vs .Allow_Historical) with explicit refusals.
resolve_excerpt :: proc(
	st: ^Source_Table,
	handle: Text_Handle,
	policy: Read_Policy = .Require_Current,
	verify_digest := false,
) -> ([]u8, Resolve_Status) {
	if handle.rev_id == 0 || int(handle.rev_id) >= len(st.revisions) {
		return nil, .Unbound
	}
	rev := st.revisions[handle.rev_id]
	if rev.is_withdrawn {
		return nil, .Withdrawn
	}
	if policy == .Require_Current {
		if !rev.is_current || int(rev.source_id) >= len(st.current_by_src) || st.current_by_src[rev.source_id] != rev.rev_id {
			return nil, .Stale
		}
	}
	if handle.start_byte > handle.end_byte || handle.end_byte > rev.byte_len {
		return nil, .Out_Of_Bounds
	}
	end_off := rev.data_off + u64(rev.byte_len)
	if end_off > u64(len(st.blob_arena)) {
		return nil, .Unbound
	}
	full := st.blob_arena[rev.data_off : end_off]
	if verify_digest {
		if blake3_hash(full) != rev.blake3_digest {
			return nil, .Digest_Mismatch
		}
	}
	if !is_utf8_boundary(full, handle.start_byte) || !is_utf8_boundary(full, handle.end_byte) {
		return nil, .Invalid_Utf8_Boundary
	}
	return full[handle.start_byte : handle.end_byte], .Ok
}
