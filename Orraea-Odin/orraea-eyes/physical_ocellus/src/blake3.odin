package physical_ocellus

// ============================================================================
// Pure-Odin Zero-Dependency Spec BLAKE3 (single-chunk <= 1024 B)
// Verified against official BLAKE3 test vectors ("", "abc", 0..127) in both
// Odin unit tests and clean-room Python oracles/verify_physical.py.
// Note: pharos-substrate has no BLAKE3 module and Odin core:crypto lacks BLAKE3;
// this self-contained implementation is disclosed honestly in NEGATIVE-RESULTS.md.
// ============================================================================

BLAKE3_BLOCK_LEN :: 64
BLAKE3_CHUNK_LEN :: 1024

BLAKE3_CHUNK_START :: u32(1 << 0)
BLAKE3_CHUNK_END   :: u32(1 << 1)
BLAKE3_PARENT      :: u32(1 << 2)
BLAKE3_ROOT        :: u32(1 << 3)

BLAKE3_IV := [8]u32{
	0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
	0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
}

BLAKE3_MSG_PERM := [16]int{2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8}

rotr32 :: proc "contextless" (x: u32, n: u32) -> u32 {
	return (x >> n) | (x << (32 - n))
}

b3_g :: proc "contextless" (state: ^[16]u32, a, b, c, d: int, mx, my: u32) {
	state[a] = state[a] + state[b] + mx
	state[d] = rotr32(state[d] ~ state[a], 16)
	state[c] = state[c] + state[d]
	state[b] = rotr32(state[b] ~ state[c], 12)
	state[a] = state[a] + state[b] + my
	state[d] = rotr32(state[d] ~ state[a], 8)
	state[c] = state[c] + state[d]
	state[b] = rotr32(state[b] ~ state[c], 7)
}

b3_round :: proc "contextless" (state: ^[16]u32, m: [16]u32) {
	b3_g(state, 0, 4, 8, 12, m[0], m[1])
	b3_g(state, 1, 5, 9, 13, m[2], m[3])
	b3_g(state, 2, 6, 10, 14, m[4], m[5])
	b3_g(state, 3, 7, 11, 15, m[6], m[7])
	b3_g(state, 0, 5, 10, 15, m[8], m[9])
	b3_g(state, 1, 6, 11, 12, m[10], m[11])
	b3_g(state, 2, 7, 8, 13, m[12], m[13])
	b3_g(state, 3, 4, 9, 14, m[14], m[15])
}

b3_permute :: proc "contextless" (m: [16]u32) -> [16]u32 {
	out: [16]u32
	for i := 0; i < 16; i += 1 {
		out[i] = m[BLAKE3_MSG_PERM[i]]
	}
	return out
}

b3_compress :: proc "contextless" (cv: [8]u32, block: [BLAKE3_BLOCK_LEN]u8, counter: u64, block_len: u32, flags: u32) -> [8]u32 {
	m: [16]u32
	for i := 0; i < 16; i += 1 {
		off := i * 4
		m[i] = u32(block[off]) | (u32(block[off + 1]) << 8) | (u32(block[off + 2]) << 16) | (u32(block[off + 3]) << 24)
	}
	st := [16]u32{
		cv[0], cv[1], cv[2], cv[3],
		cv[4], cv[5], cv[6], cv[7],
		BLAKE3_IV[0], BLAKE3_IV[1], BLAKE3_IV[2], BLAKE3_IV[3],
		u32(counter), u32(counter >> 32), block_len, flags,
	}
	b3_round(&st, m); m = b3_permute(m)
	b3_round(&st, m); m = b3_permute(m)
	b3_round(&st, m); m = b3_permute(m)
	b3_round(&st, m); m = b3_permute(m)
	b3_round(&st, m); m = b3_permute(m)
	b3_round(&st, m); m = b3_permute(m)
	b3_round(&st, m)
	out: [8]u32
	for i := 0; i < 8; i += 1 {
		out[i] = st[i] ~ st[i + 8]
	}
	return out
}

// Single-chunk BLAKE3 hash (exact for all len(msg) <= 1024 B).
blake3_hash_chunk :: proc "contextless" (msg: []u8) -> ([DIGEST_LEN]u8, bool) {
	if len(msg) > BLAKE3_CHUNK_LEN {
		return {}, false
	}
	cv := BLAKE3_IV
	pos := 0
	blocks := 0
	rem := len(msg)
	for rem > BLAKE3_BLOCK_LEN {
		blk: [BLAKE3_BLOCK_LEN]u8
		for i := 0; i < BLAKE3_BLOCK_LEN; i += 1 {
			blk[i] = msg[pos + i]
		}
		fl := BLAKE3_CHUNK_START if blocks == 0 else u32(0)
		cv = b3_compress(cv, blk, 0, BLAKE3_BLOCK_LEN, fl)
		pos += BLAKE3_BLOCK_LEN
		rem -= BLAKE3_BLOCK_LEN
		blocks += 1
	}
	last_blk: [BLAKE3_BLOCK_LEN]u8
	for i := 0; i < rem; i += 1 {
		last_blk[i] = msg[pos + i]
	}
	fl := BLAKE3_CHUNK_END | BLAKE3_ROOT
	if blocks == 0 {
		fl |= BLAKE3_CHUNK_START
	}
	words := b3_compress(cv, last_blk, 0, u32(rem), fl)
	out: [DIGEST_LEN]u8
	for i := 0; i < 8; i += 1 {
		w := words[i]
		out[i * 4 + 0] = u8(w)
		out[i * 4 + 1] = u8(w >> 8)
		out[i * 4 + 2] = u8(w >> 16)
		out[i * 4 + 3] = u8(w >> 24)
	}
	return out, true
}

// RFC 9162 domain-separated Merkle leaf hash: BLAKE3(0x00 || payload).
blake3_leaf_hash :: proc "contextless" (payload: []u8) -> ([DIGEST_LEN]u8, bool) {
	if len(payload) + 1 > BLAKE3_CHUNK_LEN {
		return {}, false
	}
	buf: [BLAKE3_CHUNK_LEN]u8
	buf[0] = 0x00
	for i := 0; i < len(payload); i += 1 {
		buf[1 + i] = payload[i]
	}
	return blake3_hash_chunk(buf[:len(payload) + 1])
}

// RFC 9162 domain-separated Merkle internal node hash: BLAKE3(0x01 || left || right).
blake3_node_hash :: proc "contextless" (left, right: [DIGEST_LEN]u8) -> [DIGEST_LEN]u8 {
	buf: [1 + 2 * DIGEST_LEN]u8
	buf[0] = 0x01
	for i := 0; i < DIGEST_LEN; i += 1 {
		buf[1 + i] = left[i]
		buf[1 + DIGEST_LEN + i] = right[i]
	}
	out, _ := blake3_hash_chunk(buf[:])
	return out
}
