package kitsune_vault

import "core:crypto/hash"
import "core:math/bits"
import "core:sys/windows"
import ps "../../pharos-substrate/src"

// ── Unified Digest Helpers (Reusing pharos-substrate BLAKE3 + core:crypto/hash SHA-256) ──

compute_blake3 :: #force_inline proc "contextless" (data: []u8) -> [32]u8 {
	return ps.blake3_hash(data)
}

compute_sha256 :: proc(data: []u8) -> [32]u8 {
	out: [32]u8
	hash.hash_bytes_to_buffer(.SHA256, data, out[:])
	return out
}

compute_digest :: proc(alg: Digest_Alg, data: []u8) -> [32]u8 {
	switch alg {
	case .Blake3: return ps.blake3_hash(data)
	case .Sha256: return compute_sha256(data)
	}
	return ps.blake3_hash(data)
}

// ── FastCDC (Gear-table Content-Defined Chunking) ────────────────────────────

CDC_MIN_SIZE :: 4096
CDC_AVG_SIZE :: 16384
CDC_MAX_SIZE :: 65536

// 15-bit mask before avg (~32 KiB target suppression), 13-bit mask after avg (~8 KiB target)
CDC_MASK_S :: u64(0x0001_5953_0353_0000)
CDC_MASK_L :: u64(0x0000_5951_0353_0000)

@(rodata)
CDC_GEAR_TABLE := [256]u64{
	0x5c95c078d4a7c873, 0x91e4f0e819a2d6b5, 0x3b72f56b4e91c409, 0x7a129c84d603f217,
	0xc8d94e1f2730b5a1, 0x1e6b839a5074d2c3, 0xa45f128c6e93b705, 0x67d024e9a1b8c35f,
	0xe28361f0459a7d1b, 0x49b7c823d0e6f519, 0x8f01a375c42e9d67, 0x25c6e490b3871a4d,
	0xd1749b28a65c3e0f, 0x53a8d601f9427c8b, 0xbf4217c683d509e1, 0x06e95d34721fa8b9,
	0x9d30c4e71865f2a3, 0x34f8a16b9e20c75d, 0x7c16b842d395e0af, 0xc0a539f86471b2d9,
	0x19d27e4c0b86a537, 0xae6405b397d1c82f, 0x61b8f2d450e93a71, 0xeb074c91285f6d39,
	0x4279d3a6c1e80b57, 0x86f12e587493c0ad, 0x2d48a7c09b61f3e5, 0xd8b3601fe2498a7b,
	0x572ec9843a0d16f9, 0xb495713dc8f26043, 0x0fa3b6e24719d851, 0x946c805af3d72e1b,
	0x3f821d9460c5a7e3, 0x75d94a2be816f0c9, 0xc306f78194b2d567, 0x16b482e50d793c4f,
	0xa9e7351c8240f6b3, 0x6c21d94f35a87e09, 0xe75a0c82b16493d7, 0x4e8361b9d702f4a5,
	0x8219f4d06b5c3e71, 0x29c0a83e54f71b6d, 0xd43752e819a6c0f3, 0x5b6e9043f28d71a9,
	0xb804c71a653fe287, 0x039f2b68d14a5c79, 0x985174c30e7b96d5, 0x31c8e90742b6a15f,
	0x79f206a4d58c3e1b, 0xc649b37e102f8d57, 0x13805ec97b4a26f1, 0xa5d61934e80c7b29,
	0x683c72f05194a8e3, 0xe095a41b86d73c0f, 0x476138d2c905e4b7, 0x8b2ef7406319a5d1,
	0x209741a8f5e2c63b, 0xdf40b8653c7190e7, 0x50a36f9c81d42b75, 0xb17d24e309a8f659,
	0x08e69b174520c3df, 0x9f12c58a7b6e4031, 0x368970f412d5a8c7, 0x725e136b89f0c4a3,
	0xcf0486d1532b9e79, 0x1a7b3928e04f5c63, 0xa1d0f46b37928e57, 0x64289e50c816d3b9,
	0xec713b94a5f06283, 0x43a6502fd189c7e5, 0x875d8c160b42f93b, 0x2e0917a474d68c5f,
	0xd7826e3c915fa0b1, 0x5e34b9082a7c1649, 0xb5f9207463e8d1a5, 0x0c4185de90b3672f,
	0x93b6f14a5c27e803, 0x3a6d48b1e9053c77, 0x7615a2f834c9d0eb, 0xc9c207318b5e4a95,
	0x14789d65f201b3c7, 0xab2f409ce7681d35, 0x6e9673d018a4f259, 0xe341e8254d9b670f,
	0x4a073c6892f1a5d3, 0x8e5c9140376d2b97, 0x27b306e9c4a581f3, 0xd06a5f1279c84e3b,
	0x591ec84b063d72a1, 0xb2857396f1e0c45d, 0x07f01a6cd8439b25, 0x9c4861b3257af0e9,
	0x35d1c48790e2635b, 0x71892e3fc654a901, 0xc43095a871b6d2e7, 0x1f674b02d48f3c95,
	0xa69e1857302c6b49, 0x695482f1b7d0e383, 0xe8c3f70642951a6d, 0x412869b4a5e3c70f,
	0x859f027160b8d4c5, 0x2c46b5e8931a7f03, 0xd31d7c4208659a87, 0x5482e09b71c36f4d,
	0xbb395614e60d82a9, 0x02e4c97359b1f467, 0x975b30e8a427c915, 0x3e029d4c17865b73,
	0x7a7964b0d2e13f89, 0xcf201857849c6e3b, 0x18c7a3624b0f95d1, 0xad7e491f3260c857,
	0x6035d089e5a471b3, 0xef8c26401c3b9e25, 0x4613b978754ef0c9, 0x8a6a4e2138d7635f,
	0x21c183f69f20d87b, 0xd878ea5304b91c45, 0x5f2f51b76182a903, 0xb696082ec75f4361,
	0x094d7f9530e86b2d, 0x90b4146c8d71f5e9, 0x376b8b03542a9c41, 0x7312f27a1b93078b,
	0xc8c969d140f7e237, 0x1570d048f9627b9d, 0xa22747df201b5463, 0x65dede36d784c909,
	0xe495459d82f137b5, 0x4b4cbcf43968a071, 0x8f032350c0df1839, 0x26ba9a1977468f05,
	0xdf7101802ebfd6c1, 0x522878e7d5364f8d, 0xb9dfd04e8c9d0847, 0x049647154304b103,
	0x9b4dbedcfaa369cf, 0x320425a3b11a208b, 0x78bbbcead881d947, 0xc77223519ff84201,
	0x10299ab8566fcbcd, 0xafe0017f0de67489, 0x629778e6c45dfdc5, 0xeb4eef4d7bc46681,
	0x44055614323bdf4d, 0x8d7ccd7be9a24809, 0x24333442a019d1c5, 0xdda9aa0957904a81,
	0x506011700e07c34d, 0xb7178837c57e3c09, 0x0ecefffe7cf5b5c5, 0x958566c5336c2e81,
	0x3c3cd92ceaeb974d, 0x75f34093a1621009, 0xc2aaabfa58d989c5, 0x196112c10f500281,
	0xa8188988c6c78b4d, 0x6fcf00ef7d3e0409, 0xe68677b634b57dc5, 0x4f3dee7deb2cf681,
	0x84f45544a2a36f4d, 0x2daac00b591ae809, 0xd46137d2109161c5, 0x5d18ae99c708da81,
	0xb4cf15607e7f534d, 0x0b868c2735f6cc09, 0x923df3eeec6d45c5, 0x39f46aa5a3e4be81,
	0x72aba16c5a5b374d, 0xc962183311d2b009, 0x10198ffac84929c5, 0xa9cff6c17fc0a281,
	0x60866d8836372b4d, 0xe73de44fedaea409, 0x4ef45b16a4251dc5, 0x85abcc7d5b9c9681,
	0x2c623d4412130f4d, 0xd319a40bc98a8809, 0x5ad01b72800101c5, 0xb187923937787a81,
	0x083e0900eeeff34d, 0x9ff57fc7a5666c09, 0x36acf68e5cdde5c5, 0x7f636d5513545e81,
	0xc61ad41ccaebd74d, 0x1dd14be381625009, 0xa488b2aa38d9c9c5, 0x6b3f2971ef504281,
	0xe2f6a038a6c7bb4d, 0x49ad17ff5d3e3409, 0x80648ec614b5adc5, 0x271bf58dcb2c2681,
	0xded26c5482a39f4d, 0x5589e31b391a1809, 0xbc405ae2f09191c5, 0x03f7c1a9a7080a81,
	0x9aaec8705e7f834d, 0x31653f3715f6fc09, 0x781cb6fecc6d75c5, 0xc7d32dc583e4ee81,
	0x1e8aa48c3a5b674d, 0xa5411b53f1d2e009, 0x6cf8921aa84959c5, 0xe3af09e15fc0d281,
	0x4a6680a816375b4d, 0x811df76fcdaed409, 0x28d46e3684254dc5, 0xd18be5fd3b9cc681,
	0x58425cc4f2133f4d, 0xbff9d38ba98ab809, 0x06b04a52600131c5, 0x9d67c1191778aa81,
	0x341e38e0ceef234d, 0x7bd5afa785669c09, 0xc28c266e3cdd15c5, 0x19439d35f3548e81,
	0xa0fa14fcabeb074d, 0x67b18bc362628009, 0xee68028a19d9f9c5, 0x451f7951d0507281,
	0x8cd6f01887c7eb4d, 0x238d67df3e3e6409, 0xda44dea6f5b5ddc5, 0x51fb556dac2c5681,
	0xb8b2cc3463a3cf4d, 0x0f6943fb1a1a4809, 0x9620b0c2d191c1c5, 0x3dd7278988083a81,
	0x748e9e503f7fb34d, 0xc3451517f6f62c09, 0x1afc8cdeaddda5c5, 0xa1b303a564541e81,
	0x686a7a6c1bcbd74d, 0xef21f133d2425009, 0x46d868fa89b9c9c5, 0x8d8fdfc140304281,
	0x24465688f7a7bb4d, 0xddfdcd4fae1e3409, 0x54b444166595adc5, 0xbb6bcbdd1c0c2681,
	0x022242a4d3839f4d, 0x99d9b96b8afa1809, 0x30903032417191c5, 0x7747a7f9f8e80a81,
	0xcdfe1ec0af5f834d, 0x14b5958766d6fc09, 0xab6c0c4e1d4d75c5, 0x62238315d4c4ee81,
	0xe9da5adc8b3b674d, 0x4091d1a342b2e009, 0x8748486af92959c5, 0x2effbf31b0a0d281,
	0xd5b636f867175b4d, 0x5c6dadbf1e8ed409, 0xb3242486d5054dc5, 0x0add9b4d8c7cc681,
}

CDC_Chunk :: struct {
	offset:    u64,
	length:    u32,
	blake3_32: [32]u8,
}

fastcdc_cut_next :: proc "contextless" (data: []u8, start: int) -> int {
	rem := len(data) - start
	if rem <= CDC_MIN_SIZE do return len(data)

	max_end := start + min(rem, CDC_MAX_SIZE)
	mid_end := start + min(rem, CDC_AVG_SIZE)

	fp: u64 = 0
	i := start + CDC_MIN_SIZE
	for i < mid_end {
		fp = (fp << 1) + CDC_GEAR_TABLE[data[i]]
		if (fp & CDC_MASK_S) == 0 {
			return i + 1
		}
		i += 1
	}
	for i < max_end {
		fp = (fp << 1) + CDC_GEAR_TABLE[data[i]]
		if (fp & CDC_MASK_L) == 0 {
			return i + 1
		}
		i += 1
	}
	return max_end
}

fastcdc_chunk :: proc(data: []u8, allocator := context.allocator) -> []CDC_Chunk {
	if len(data) == 0 {
		out := make([]CDC_Chunk, 1, allocator)
		out[0] = CDC_Chunk{offset = 0, length = 0, blake3_32 = ps.blake3_hash(nil)}
		return out
	}

	est := (len(data) / CDC_AVG_SIZE) + 4
	chunks := make([dynamic]CDC_Chunk, 0, est, allocator)
	pos := 0
	for pos < len(data) {
		end := fastcdc_cut_next(data, pos)
		slice_bytes := data[pos:end]
		append(&chunks, CDC_Chunk{
			offset    = u64(pos),
			length    = u32(end - pos),
			blake3_32 = ps.blake3_hash(slice_bytes),
		})
		pos = end
	}
	return chunks[:]
}

// ── BLAKE3 Bao Merkle Tree (1 KiB Leaf Chunks, Pre-Order Outboard Format) ─────

Bao_Node :: struct #packed {
	left_cv:  [32]u8,
	right_cv: [32]u8,
}
#assert(size_of(Bao_Node) == 64)

@(private)
BAO_IV := [8]u32{
	0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
	0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
}
@(private)
BAO_MSG_PERM := [16]u8{2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8}

@(private)
BAO_CHUNK_START :: u32(1 << 0)
@(private)
BAO_CHUNK_END   :: u32(1 << 1)
@(private)
BAO_PARENT      :: u32(1 << 2)
@(private)
BAO_ROOT        :: u32(1 << 3)

@(private)
bao_rotr32 :: #force_inline proc "contextless" (x, k: u32) -> u32 {
	return (x >> k) | (x << (32 - k))
}

@(private)
bao_g :: #force_inline proc "contextless" (s: ^[16]u32, a, b, c, d: int, mx, my: u32) {
	s[a] = s[a] + s[b] + mx
	s[d] = bao_rotr32(s[d] ~ s[a], 16)
	s[c] = s[c] + s[d]
	s[b] = bao_rotr32(s[b] ~ s[c], 12)
	s[a] = s[a] + s[b] + my
	s[d] = bao_rotr32(s[d] ~ s[a], 8)
	s[c] = s[c] + s[d]
	s[b] = bao_rotr32(s[b] ~ s[c], 7)
}

@(private)
bao_round :: proc "contextless" (s: ^[16]u32, m: ^[16]u32) {
	bao_g(s, 0, 4, 8,  12, m[0],  m[1])
	bao_g(s, 1, 5, 9,  13, m[2],  m[3])
	bao_g(s, 2, 6, 10, 14, m[4],  m[5])
	bao_g(s, 3, 7, 11, 15, m[6],  m[7])
	bao_g(s, 0, 5, 10, 15, m[8],  m[9])
	bao_g(s, 1, 6, 11, 12, m[10], m[11])
	bao_g(s, 2, 7, 8,  13, m[12], m[13])
	bao_g(s, 3, 4, 9,  14, m[14], m[15])
}

@(private)
bao_compress :: proc "contextless" (
	cv: [8]u32,
	block_words: [16]u32,
	counter: u64,
	block_len: u32,
	flags: u32,
) -> [8]u32 {
	s := [16]u32{
		cv[0], cv[1], cv[2], cv[3],
		cv[4], cv[5], cv[6], cv[7],
		BAO_IV[0], BAO_IV[1], BAO_IV[2], BAO_IV[3],
		u32(counter), u32(counter >> 32), block_len, flags,
	}
	m := block_words
	bao_round(&s, &m)
	for _ in 0 ..< 6 {
		p: [16]u32
		for i in 0 ..< 16 {
			p[i] = m[BAO_MSG_PERM[i]]
		}
		m = p
		bao_round(&s, &m)
	}
	return [8]u32{
		s[0] ~ s[8],  s[1] ~ s[9],  s[2] ~ s[10], s[3] ~ s[11],
		s[4] ~ s[12], s[5] ~ s[13], s[6] ~ s[14], s[7] ~ s[15],
	}
}

@(private)
bao_words_to_bytes :: proc "contextless" (w: [8]u32) -> [32]u8 {
	out: [32]u8
	for i in 0 ..< 8 {
		v := w[i]
		o := i * 4
		out[o]     = u8(v)
		out[o + 1] = u8(v >> 8)
		out[o + 2] = u8(v >> 16)
		out[o + 3] = u8(v >> 24)
	}
	return out
}

@(private)
bao_bytes_to_words :: proc "contextless" (b: [32]u8) -> [8]u32 {
	w: [8]u32
	for i in 0 ..< 8 {
		o := i * 4
		w[i] = u32(b[o]) | (u32(b[o + 1]) << 8) | (u32(b[o + 2]) << 16) | (u32(b[o + 3]) << 24)
	}
	return w
}

@(private)
bao_load_le_words :: proc "contextless" (block: []u8) -> [16]u32 {
	buf: [64]u8
	copy(buf[:], block)
	words: [16]u32
	for i in 0 ..< 16 {
		o := i * 4
		words[i] = u32(buf[o]) | (u32(buf[o + 1]) << 8) | (u32(buf[o + 2]) << 16) | (u32(buf[o + 3]) << 24)
	}
	return words
}

bao_leaf_cv :: proc "contextless" (chunk: []u8, chunk_index: u64, is_root: bool) -> [32]u8 {
	c_len := len(chunk)
	if c_len == 0 {
		words: [16]u32
		flags := BAO_CHUNK_START | BAO_CHUNK_END | (BAO_ROOT if is_root else 0)
		return bao_words_to_bytes(bao_compress(BAO_IV, words, chunk_index, 0, flags))
	}
	cv := BAO_IV
	num_blocks := (c_len + 63) / 64
	for blk_idx := 0; blk_idx < num_blocks; blk_idx += 1 {
		b_start := blk_idx * 64
		b_end := min(c_len, b_start + 64)
		words := bao_load_le_words(chunk[b_start:b_end])
		flags: u32 = 0
		if blk_idx == 0 do flags |= BAO_CHUNK_START
		if blk_idx == num_blocks - 1 {
			flags |= BAO_CHUNK_END
			if is_root do flags |= BAO_ROOT
		}
		cv = bao_compress(cv, words, chunk_index, u32(b_end - b_start), flags)
	}
	return bao_words_to_bytes(cv)
}

bao_parent_cv :: proc "contextless" (left_cv, right_cv: [32]u8, is_root: bool) -> [32]u8 {
	lw := bao_bytes_to_words(left_cv)
	rw := bao_bytes_to_words(right_cv)
	words: [16]u32
	for i in 0 ..< 8 {
		words[i] = lw[i]
		words[i + 8] = rw[i]
	}
	flags := BAO_PARENT | (BAO_ROOT if is_root else 0)
	return bao_words_to_bytes(bao_compress(BAO_IV, words, 0, 64, flags))
}

bao_largest_pow2_lt :: #force_inline proc "contextless" (n: u64) -> u64 {
	// Largest power of 2 strictly less than n (requires n >= 2)
	return u64(1) << u64(63 - bits.count_leading_zeros(n - 1))
}

bao_num_chunks :: #force_inline proc "contextless" (byte_length: u64) -> u64 {
	if byte_length == 0 do return 1
	return (byte_length + BAO_LEAF_SIZE - 1) / BAO_LEAF_SIZE
}

@(private)
bao_build_subtree :: proc(
	data: []u8,
	chunk_start: u64,
	chunk_count: u64,
	is_root: bool,
	nodes: []Bao_Node,
	cursor: ^u64,
) -> [32]u8 {
	if chunk_count == 1 {
		b_start := int(chunk_start * BAO_LEAF_SIZE)
		b_end := min(len(data), b_start + int(BAO_LEAF_SIZE))
		chunk := data[b_start:b_end] if b_start < len(data) else nil
		return bao_leaf_cv(chunk, chunk_start, is_root)
	}
	node_idx := cursor^
	cursor^ += 1
	left_count := bao_largest_pow2_lt(chunk_count)
	left_cv := bao_build_subtree(data, chunk_start, left_count, false, nodes, cursor)
	right_cv := bao_build_subtree(data, chunk_start + left_count, chunk_count - left_count, false, nodes, cursor)
	nodes[node_idx] = Bao_Node{left_cv = left_cv, right_cv = right_cv}
	return bao_parent_cv(left_cv, right_cv, is_root)
}

// Builds the outboard Bao pre-order node array (N-1 nodes for N 1-KiB chunks) and returns root digest.
bao_build_tree :: proc(data: []u8, allocator := context.allocator) -> ([]Bao_Node, [32]u8) {
	num_chunks := bao_num_chunks(u64(len(data)))
	if num_chunks <= 1 {
		return nil, bao_leaf_cv(data, 0, true)
	}
	nodes := make([]Bao_Node, int(num_chunks - 1), allocator)
	cursor := u64(0)
	root := bao_build_subtree(data, 0, num_chunks, true, nodes, &cursor)
	return nodes, root
}

Bao_Verify_Ctx :: struct {
	bao_handle:      windows.HANDLE,
	session:         ^Read_Session,
	nodes_base_off:  u64,
	total_byte_len:  u64,
	lo_chunk:        u64,
	hi_chunk:        u64,
	leaf_bytes:      []u8, // Covers [lo_chunk * 1024 .. min(total_byte_len, (hi_chunk+1)*1024))
	nodes_visited:   u64,
}

@(private)
bao_verify_subtree :: proc(
	ctx: ^Bao_Verify_Ctx,
	chunk_start: u64,
	chunk_count: u64,
	node_idx: u64,
	is_root: bool,
) -> ([32]u8, Vault_Error) {
	if chunk_count == 1 {
		rel_start := int((chunk_start - ctx.lo_chunk) * BAO_LEAF_SIZE)
		c_end_abs := min(ctx.total_byte_len, (chunk_start + 1) * BAO_LEAF_SIZE)
		c_start_abs := chunk_start * BAO_LEAF_SIZE
		c_len := int(c_end_abs - c_start_abs) if c_end_abs > c_start_abs else 0
		if rel_start < 0 || rel_start + c_len > len(ctx.leaf_bytes) {
			return {}, .Corrupt_Bao_Tree
		}
		chunk := ctx.leaf_bytes[rel_start : rel_start + c_len]
		return bao_leaf_cv(chunk, chunk_start, is_root), .None
	}

	node: Bao_Node
	node_bytes := (^[size_of(Bao_Node)]u8)(&node)[:]
	err := win_read_positional(
		ctx.bao_handle,
		ctx.session,
		ctx.nodes_base_off + node_idx * BAO_NODE_SIZE,
		node_bytes,
	)
	if err != .None do return {}, .Io_Read_Failed
	ctx.nodes_visited += 1

	left_count := bao_largest_pow2_lt(chunk_count)
	mid := chunk_start + left_count
	need_left := ctx.lo_chunk < mid
	need_right := ctx.hi_chunk >= mid

	if need_left {
		calc_left, err_l := bao_verify_subtree(ctx, chunk_start, left_count, node_idx + 1, false)
		if err_l != .None do return {}, err_l
		if calc_left != node.left_cv do return {}, .Digest_Mismatch
	}
	if need_right {
		right_node_idx := node_idx + left_count
		calc_right, err_r := bao_verify_subtree(ctx, mid, chunk_count - left_count, right_node_idx, false)
		if err_r != .None do return {}, err_r
		if calc_right != node.right_cv do return {}, .Digest_Mismatch
	}

	return bao_parent_cv(node.left_cv, node.right_cv, is_root), .None
}

// Verifies an arbitrary byte slice [start_byte .. end_byte) using O(log N) outboard Bao Merkle proof reads.
// `leaf_bytes` must cover [lo_chunk * 1024 .. min(total_byte_len, (hi_chunk + 1) * 1024)).
bao_verify_range :: proc(
	bao_handle: windows.HANDLE,
	session: ^Read_Session,
	bao_offset: u64,
	total_byte_len: u64,
	expected_blake3_root: [32]u8,
	start_byte: u64,
	end_byte: u64,
	leaf_bytes: []u8,
) -> (u64, Vault_Error) {
	// Read 16-byte Bao entry header first
	hdr: Bao_Entry_Header
	hdr_bytes := (^[size_of(Bao_Entry_Header)]u8)(&hdr)[:]
	if err := win_read_positional(bao_handle, session, bao_offset, hdr_bytes); err != .None {
		return 0, .Io_Read_Failed
	}
	if hdr.magic != KBAO_MAGIC || hdr.byte_length != total_byte_len {
		return 0, .Corrupt_Bao_Tree
	}

	num_chunks := bao_num_chunks(total_byte_len)
	lo_chunk := start_byte / BAO_LEAF_SIZE
	hi_chunk := (end_byte - 1) / BAO_LEAF_SIZE if end_byte > start_byte else lo_chunk

	ctx := Bao_Verify_Ctx{
		bao_handle     = bao_handle,
		session        = session,
		nodes_base_off = bao_offset + BAO_FILE_HEADER_SIZE,
		total_byte_len = total_byte_len,
		lo_chunk       = lo_chunk,
		hi_chunk       = hi_chunk,
		leaf_bytes     = leaf_bytes,
		nodes_visited  = 0,
	}

	root_cv, err := bao_verify_subtree(&ctx, 0, num_chunks, 0, true)
	if err != .None do return ctx.nodes_visited, err
	if root_cv != expected_blake3_root do return ctx.nodes_visited, .Digest_Mismatch
	return ctx.nodes_visited, .None
}
