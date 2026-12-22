package bionic_nli

// Pure-Odin streaming BLAKE3-256 hasher (constant ~2 KiB stack, zero heap allocs).
// Supports both slice hashing and chunked file streaming for zero-mmap crystal custody verification.

@(private = "file") B3_BLOCK_LEN   :: 64
@(private = "file") B3_CHUNK_LEN   :: 1024
@(private = "file") B3_CHUNK_START :: u32(1)
@(private = "file") B3_CHUNK_END   :: u32(2)
@(private = "file") B3_PARENT      :: u32(4)
@(private = "file") B3_ROOT        :: u32(8)

@(private = "file")
B3_IV :: [8]u32{
	0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
	0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
}

@(private = "file")
B3_PERM :: [16]int{2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8}

@(private = "file")
B3_Output :: struct {
	cv:        [8]u32,
	block:     [16]u32,
	counter:   u64,
	block_len: u32,
	flags:     u32,
}

@(private = "file")
b3_rotr :: proc "contextless" (v, n: u32) -> u32 { return (v >> n) | (v << (32 - n)) }

@(private = "file")
b3_g :: proc "contextless" (st: ^[16]u32, a, b, c, d: int, x, y: u32) {
	st[a] = st[a] + st[b] + x
	st[d] = b3_rotr(st[d] ~ st[a], 16)
	st[c] += st[d]
	st[b] = b3_rotr(st[b] ~ st[c], 12)
	st[a] = st[a] + st[b] + y
	st[d] = b3_rotr(st[d] ~ st[a], 8)
	st[c] += st[d]
	st[b] = b3_rotr(st[b] ~ st[c], 7)
}

@(private = "file")
b3_compress :: proc "contextless" (out: B3_Output, root: bool) -> [16]u32 {
	st: [16]u32
	for i in 0 ..< 8 do st[i] = out.cv[i]
	iv := B3_IV
	for i in 0 ..< 4 do st[8 + i] = iv[i]
	st[12] = u32(out.counter)
	st[13] = u32(out.counter >> 32)
	st[14] = out.block_len
	st[15] = out.flags | (root ? B3_ROOT : 0)

	m := out.block
	perm := B3_PERM
	for r in 0 ..< 7 {
		b3_g(&st, 0, 4, 8, 12, m[0], m[1])
		b3_g(&st, 1, 5, 9, 13, m[2], m[3])
		b3_g(&st, 2, 6, 10, 14, m[4], m[5])
		b3_g(&st, 3, 7, 11, 15, m[6], m[7])
		b3_g(&st, 0, 5, 10, 15, m[8], m[9])
		b3_g(&st, 1, 6, 11, 12, m[10], m[11])
		b3_g(&st, 2, 7, 8, 13, m[12], m[13])
		b3_g(&st, 3, 4, 9, 14, m[14], m[15])
		if r < 6 {
			next: [16]u32
			for i in 0 ..< 16 do next[i] = m[perm[i]]
			m = next
		}
	}
	res: [16]u32
	for i in 0 ..< 8 {
		res[i] = st[i] ~ st[i + 8]
		res[i + 8] = st[i + 8] ~ out.cv[i]
	}
	return res
}

@(private = "file")
b3_cv :: proc "contextless" (out: B3_Output) -> [8]u32 {
	w := b3_compress(out, false)
	c: [8]u32
	for i in 0 ..< 8 do c[i] = w[i]
	return c
}

@(private = "file")
b3_words :: proc "contextless" (b: []u8) -> [16]u32 {
	w: [16]u32
	for i in 0 ..< len(b) do w[i / 4] |= u32(b[i]) << u32((i % 4) * 8)
	return w
}

@(private = "file")
b3_parent :: proc "contextless" (l, r: [8]u32) -> B3_Output {
	blk: [16]u32
	for i in 0 ..< 8 { blk[i] = l[i]; blk[8 + i] = r[i] }
	return B3_Output{cv = B3_IV, block = blk, counter = 0, block_len = 64, flags = B3_PARENT}
}

@(private = "file")
b3_chunk_out :: proc "contextless" (b: []u8, counter: u64) -> B3_Output {
	n_blocks := max(1, (len(b) + B3_BLOCK_LEN - 1) / B3_BLOCK_LEN)
	cv := B3_IV
	for bi in 0 ..< n_blocks - 1 {
		s := bi * B3_BLOCK_LEN
		fl := bi == 0 ? B3_CHUNK_START : u32(0)
		cv = b3_cv(B3_Output{cv = cv, block = b3_words(b[s : s + B3_BLOCK_LEN]), counter = counter, block_len = B3_BLOCK_LEN, flags = fl})
	}
	last_s := (n_blocks - 1) * B3_BLOCK_LEN
	last_n := len(b) - last_s
	last_slice: []u8
	if last_n > 0 do last_slice = b[last_s : last_s + last_n]
	fl := B3_CHUNK_END | (n_blocks == 1 ? B3_CHUNK_START : 0)
	return B3_Output{cv = cv, block = b3_words(last_slice), counter = counter, block_len = u32(last_n), flags = fl}
}

Blake3_Hasher :: struct {
	cv_stack:      [54][8]u32,
	stack_len:     int,
	chunk_buf:     [B3_CHUNK_LEN]u8,
	chunk_len:     int,
	chunks_pushed: u64,
}

blake3_init :: proc "contextless" (h: ^Blake3_Hasher) {
	h.stack_len = 0
	h.chunk_len = 0
	h.chunks_pushed = 0
}

blake3_update :: proc "contextless" (h: ^Blake3_Hasher, input: []u8) {
	data := input
	for len(data) > 0 {
		if h.chunk_len == B3_CHUNK_LEN {
			cv := b3_cv(b3_chunk_out(h.chunk_buf[:], h.chunks_pushed))
			h.chunks_pushed += 1
			t := h.chunks_pushed
			for (t & 1) == 0 {
				h.stack_len -= 1
				cv = b3_cv(b3_parent(h.cv_stack[h.stack_len], cv))
				t >>= 1
			}
			h.cv_stack[h.stack_len] = cv
			h.stack_len += 1
			h.chunk_len = 0
		}
		take := min(B3_CHUNK_LEN - h.chunk_len, len(data))
		copy(h.chunk_buf[h.chunk_len : h.chunk_len + take], data[:take])
		h.chunk_len += take
		data = data[take:]
	}
}

blake3_finalize :: proc "contextless" (h: ^Blake3_Hasher) -> [32]u8 {
	cur := b3_chunk_out(h.chunk_buf[:h.chunk_len], h.chunks_pushed)
	sl := h.stack_len
	for sl > 0 {
		sl -= 1
		cur = b3_parent(h.cv_stack[sl], b3_cv(cur))
	}
	words := b3_compress(cur, true)
	out: [32]u8
	for i in 0 ..< 32 do out[i] = u8(words[i / 4] >> u32((i % 4) * 8))
	return out
}

blake3_sum_256 :: proc "contextless" (data: []u8) -> [32]u8 {
	h: Blake3_Hasher
	blake3_init(&h)
	blake3_update(&h, data)
	return blake3_finalize(&h)
}

blake3_to_hex :: proc "contextless" (digest: [32]u8, out: ^[64]u8) -> string {
	hex := "0123456789abcdef"
	for i in 0 ..< 32 {
		out[i * 2]     = hex[digest[i] >> 4]
		out[i * 2 + 1] = hex[digest[i] & 0x0F]
	}
	return string(out[:])
}
