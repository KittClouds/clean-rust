package palindromia

import "core:math/bits"

// One file: header, cell planes, vault, the journal of receipts, SHA-256 of everything before it.
// The digest finds damage, not forgery: anyone can recompute it. journal_replay checks the content itself.

STORE_MAGIC   :: u64(0x3130_4C41_504C_4150) // "PALPAL01"
STORE_VERSION :: u32(1)
STORE_FIXED   :: 16 + 64 + 32

Store_Error :: enum u8 {
	None = 0,
	Wrong_Size,
	Wrong_Header,
	Wrong_Checksum,
	Wrong_Receipt, // a field out of range, or a broken chain
	Wrong_Cell,    // the last receipt does not describe the cell
}

store_size :: #force_inline proc "contextless" (receipts: int) -> int { return STORE_FIXED + 64 * receipts }

@(private)
put_u64 :: #force_inline proc "contextless" (dst: []u8, at: int, v: u64) { for i in 0 ..< 8 { dst[at + i] = u8(v >> uint(8 * i)) } }
@(private)
get_u64 :: #force_inline proc "contextless" (src: []u8, at: int) -> (v: u64) {
	for i in 0 ..< 8 { v |= u64(src[at + i]) << uint(8 * i) }
	return v
}

// Writes into the caller's buffer; returns the bytes used, or 0 if the input or buffer is unsuitable.
// The journal must start with the receipt of cell_init and end with cell.last.
pal_store_write :: proc "contextless" (dst: []u8, cell: ^Palindromia_Cell_128, journal: []Palindromia_Receipt_64) -> int {
	size := store_size(len(journal))
	if len(dst) < size || u64(len(journal)) > u64(max(u32)) || check_journal(cell, journal) != .None { return 0 }
	put_u64(dst, 0, STORE_MAGIC)
	put_u64(dst, 8, u64(STORE_VERSION) | u64(len(journal)) << 32)
	for k in 0 ..< 4 {
		put_u64(dst, 16 + 8 * k, cell.planes[k])
		put_u64(dst, 48 + 8 * k, cell.vault_mask[k])
	}
	for r, i in journal {
		for w, k in transmute([8]u64)r { put_u64(dst, 80 + 64 * i + 8 * k, w) }
	}
	sum := sha256(dst[:size - 32])
	copy(dst[size - 32:size], sum[:])
	return size
}

// `journal` must have room for every receipt in the file; store_receipts gives the number.
pal_store_read :: proc "contextless" (src: []u8, journal: []Palindromia_Receipt_64) -> (cell: Palindromia_Cell_128, count: int, err: Store_Error) {
	count, err = store_receipts(src)
	if err != .None { return {}, 0, err }
	if len(journal) < count { return {}, 0, .Wrong_Size }
	sum := sha256(src[:len(src) - 32])
	for b, i in sum { if src[len(src) - 32 + i] != b { return {}, 0, .Wrong_Checksum } }
	for k in 0 ..< 4 {
		cell.planes[k] = get_u64(src, 16 + 8 * k)
		cell.vault_mask[k] = get_u64(src, 48 + 8 * k)
	}
	for i in 0 ..< count {
		w: [8]u64
		for k in 0 ..< 8 { w[k] = get_u64(src, 80 + 64 * i + 8 * k) }
		journal[i] = transmute(Palindromia_Receipt_64)w
	}
	cell.last = journal[count - 1]
	err = check_journal(&cell, journal[:count])
	if err != .None { return {}, 0, err }
	return cell, count, .None
}

store_receipts :: proc "contextless" (src: []u8) -> (int, Store_Error) {
	if len(src) < store_size(1) { return 0, .Wrong_Size }
	if get_u64(src, 0) != STORE_MAGIC { return 0, .Wrong_Header }
	w := get_u64(src, 8)
	if u32(w) != STORE_VERSION { return 0, .Wrong_Header }
	count := int(w >> 32)
	if len(src) != store_size(count) { return 0, .Wrong_Size }
	return count, .None
}

@(private)
check_journal :: proc "contextless" (cell: ^Palindromia_Cell_128, journal: []Palindromia_Receipt_64) -> Store_Error {
	if len(journal) == 0 { return .Wrong_Receipt }
	root := planes_digest(cell.vault_mask)
	for r, i in journal {
		if u8(r.rule_mode) > u8(max(Rule_Mode)) || (r.status != .OK_EVOLVED && r.status != .OK_REVERSED) { return .Wrong_Receipt }
		if !receipt_verify(r, root) || r.contract_mask != RULE_CONTRACT[r.rule_mode] || r.phase != u8(r.tick_u64 & 1) { return .Wrong_Receipt }
		if i > 0 {
			before := journal[i - 1]
			from := r.tick_u64 - u64(r.eval_cost) if r.status == .OK_EVOLVED else r.tick_u64 + u64(r.eval_cost)
			if r.aux_digest != before.state_digest || r.rule_mode != before.rule_mode || from != before.tick_u64 { return .Wrong_Receipt }
		} else if r.eval_cost != 0 || r.aux_digest != r.state_digest || r.status != .OK_EVOLVED {
			return .Wrong_Receipt
		}
		root = r.origin_root
	}
	last := journal[len(journal) - 1]
	if last != cell.last { return .Wrong_Cell }
	facts := receipt_describe(cell.planes, cell.planes, last.rule_mode, last.tick_u64)
	same := last.state_digest == facts.state_digest && last.mass_n == facts.mass_n && last.sublattice_par == facts.sublattice_par &&
		last.momentum_px == facts.momentum_px && last.momentum_py == facts.momentum_py &&
		int(last.vault_leak) == popcount(cell.planes & ~cell.vault_mask)
	return .None if same else .Wrong_Cell
}

// Because every rule runs backwards, the final cell is enough to recompute the whole history.
// Walks the journal from the end and rebuilds each receipt from scratch. Takes as many steps as the journal bills.
journal_replay :: proc "contextless" (cell: ^Palindromia_Cell_128, journal: []Palindromia_Receipt_64) -> bool {
	if check_journal(cell, journal) != .None { return false }
	now := cell.planes
	for i := len(journal) - 1; i >= 0; i -= 1 {
		r := journal[i]
		before := now
		if r.status == .OK_EVOLVED {
			before = reverse_planes(r.rule_mode, now, r.tick_u64, r.eval_cost)
		} else {
			before = evolve_planes(r.rule_mode, now, r.tick_u64, r.eval_cost)
		}
		again := receipt_describe(now, before, r.rule_mode, r.tick_u64)
		again.status = r.status
		again.vault_leak = u16(popcount(now & ~cell.vault_mask))
		again.eval_cost = r.eval_cost
		receipt_seal(&again, journal[i - 1].origin_root if i > 0 else planes_digest(cell.vault_mask))
		if again != r { return false }
		now = before
	}
	return true
}

// ---- SHA-256 (FIPS 180-4), here so that src needs no other package ----

@(private, rodata)
SHA_K := [64]u32 {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

@(private)
sha_block :: proc "contextless" (h: ^[8]u32, block: []u8) {
	w: [64]u32
	for i in 0 ..< 16 { w[i] = u32(block[4 * i]) << 24 | u32(block[4 * i + 1]) << 16 | u32(block[4 * i + 2]) << 8 | u32(block[4 * i + 3]) }
	for i in 16 ..< 64 {
		x, y := w[i - 15], w[i - 2]
		s0 := bits.rotate_left32(x, 25) ~ bits.rotate_left32(x, 14) ~ (x >> 3)
		s1 := bits.rotate_left32(y, 15) ~ bits.rotate_left32(y, 13) ~ (y >> 10)
		w[i] = w[i - 16] + s0 + w[i - 7] + s1
	}
	a, b, c, d, e, f, g, k := h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7]
	for i in 0 ..< 64 {
		s1 := bits.rotate_left32(e, 26) ~ bits.rotate_left32(e, 21) ~ bits.rotate_left32(e, 7)
		t1 := k + s1 + ((e & f) ~ (~e & g)) + SHA_K[i] + w[i]
		s0 := bits.rotate_left32(a, 30) ~ bits.rotate_left32(a, 19) ~ bits.rotate_left32(a, 10)
		t2 := s0 + ((a & b) ~ (a & c) ~ (b & c))
		k, g, f, e, d, c, b, a = g, f, e, d + t1, c, b, a, t1 + t2
	}
	h^ += {a, b, c, d, e, f, g, k}
}

sha256 :: proc "contextless" (data: []u8) -> (out: [32]u8) {
	h := [8]u32{0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19}
	rest := data
	for len(rest) >= 64 { sha_block(&h, rest[:64]); rest = rest[64:] }
	tail: [128]u8
	copy(tail[:], rest)
	tail[len(rest)] = 0x80
	end := 64 if len(rest) < 56 else 128
	for i in 0 ..< 8 { tail[end - 1 - i] = u8((u64(len(data)) << 3) >> uint(8 * i)) }
	sha_block(&h, tail[:64])
	if end == 128 { sha_block(&h, tail[64:]) }
	for i in 0 ..< 32 { out[i] = u8(h[i >> 2] >> uint(24 - 8 * (i & 3))) }
	return out
}
