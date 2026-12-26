package act

// ============================================================================
// A05 + A08 · Deterministic Bitstream Arithmetic, Exact Orthogonal Product Grids,
// Sobol 64-bit Streams (Original vs Pass II PDS Permutation), and Wire Framing.
// ============================================================================

// Exact orthogonal product grid: magnitude a, b in [0..m], L = m*m bits!
// Row-major grid A encodes bit (r*m + c) = (r < a); column-major grid B encodes (r*m + c) = (c < b).
// Therefore popcount(A & B) == a * b EXACTLY!
act_grid_encode_a :: proc "contextless" (mag, m: int, out_words: []u64) {
	for i in 0 ..< len(out_words) { out_words[i] = 0 }
	for r in 0 ..< mag {
		for c in 0 ..< m {
			idx := r * m + c
			out_words[idx >> 6] |= u64(1) << uint(idx & 63)
		}
	}
}

act_grid_encode_b :: proc "contextless" (mag, m: int, out_words: []u64) {
	for i in 0 ..< len(out_words) { out_words[i] = 0 }
	for r in 0 ..< m {
		for c in 0 ..< mag {
			idx := r * m + c
			out_words[idx >> 6] |= u64(1) << uint(idx & 63)
		}
	}
}

act_grid_mul_popcnt :: proc "contextless" (a_words, b_words: []u64) -> i64 {
	s: i64 = 0
	for i in 0 ..< len(a_words) {
		s += act_pop64(a_words[i] & b_words[i])
	}
	return s
}

// Signed dual-rail Sobol 64-bit threshold generator (exact 6-bit Van der Corput / Sobol-2D):
//   u[t] = t, v[t] = bit_reverse_6(t) (both are exact permutations of 0..63!)
act_build_sobol_64 :: proc "contextless" () -> (u, v: [64]u8) {
	for t in 0 ..< 64 {
		u[t] = u8(t)
		// Direction-number Sobol dim 2 (van der Corput base 2 -> exact permutation of 0..63!)
		x := u8(t)
		rv: u8 = 0
		for b in 0 ..< 6 {
			rv = (rv << 1) | ((x >> uint(b)) & 1)
		}
		v[t] = rv
	}
	return
}

// Inherited Pass II hillclimbed permutation (from ACT Mathematical Pass II!)
ACT_PDS_PASS2_PERM := [64]u8{
	0, 1, 2, 3, 22, 11, 6, 7,
	4, 31, 10, 18, 29, 13, 14, 15,
	16, 17, 5, 9, 20, 21, 8, 23,
	63, 25, 26, 27, 28, 12, 30, 19,
	32, 33, 34, 35, 36, 37, 38, 39,
	40, 41, 42, 43, 44, 45, 46, 47,
	48, 49, 50, 51, 52, 53, 54, 55,
	56, 57, 58, 59, 60, 61, 62, 24,
}

act_sobol_encode_64 :: #force_inline proc "contextless" (mag: u8, thresh: ^[64]u8, perm: ^[64]u8) -> u64 {
	w: u64 = 0
	for t in 0 ..< 64 {
		idx := perm[t] if perm != nil else u8(t)
		if thresh[idx] < mag {
			w |= u64(1) << uint(t)
		}
	}
	return w
}

// Signed dual-rail Sobol multiply for signed operands a, b in [-64..64]:
// returns approximate product in [-4096..4096]
act_sobol_signed_mul :: #force_inline proc "contextless" (a, b: i32, u, v: ^[64]u8, perm: ^[64]u8) -> i64 {
	sa: i64 = -1 if a < 0 else 1
	sb: i64 = -1 if b < 0 else 1
	ma := u8(-a if a < 0 else a)
	mb := u8(-b if b < 0 else b)
	ba := act_sobol_encode_64(ma, u, perm)
	bb := act_sobol_encode_64(mb, v, perm)
	return sa * sb * act_pop64(ba & bb)
}

// Correlated-stream negative control (uses SAME threshold `u` for both A and B -> min(a,b) * 64 error!)
act_correlated_mul_negctrl :: #force_inline proc "contextless" (a, b: u8, u: ^[64]u8) -> i64 {
	ba := act_sobol_encode_64(a, u, nil)
	bb := act_sobol_encode_64(b, u, nil)
	return act_pop64(ba & bb)
}

// ---- A08 · Deterministic Framed Serialization & Malformed Input Rejection ----
// Wire layout (48 B exact):
//   magic(4) | ver(2) | kind(1) | bs(1) | qs(1) | flags(1) | rsv(2) | crc32(4) | base[16] | slope[16]
ACT_ROM_WIRE_BYTES :: 48

Act_Wire_Err :: enum u8 {
	Ok = 0,
	Truncated,
	Bad_Magic,
	Bad_Version,
	Bad_CRC,
	Bad_Zero_Preserve,
	Bad_Kind,
}

@(private)
aw_put_u16 :: #force_inline proc "contextless" (d: []u8, o: int, v: u16) {
	d[o] = u8(v); d[o + 1] = u8(v >> 8)
}

@(private)
aw_put_u32 :: #force_inline proc "contextless" (d: []u8, o: int, v: u32) {
	d[o] = u8(v); d[o + 1] = u8(v >> 8); d[o + 2] = u8(v >> 16); d[o + 3] = u8(v >> 24)
}

@(private)
aw_get_u16 :: #force_inline proc "contextless" (s: []u8, o: int) -> u16 {
	return u16(s[o]) | (u16(s[o + 1]) << 8)
}

@(private)
aw_get_u32 :: #force_inline proc "contextless" (s: []u8, o: int) -> u32 {
	return u32(s[o]) | (u32(s[o + 1]) << 8) | (u32(s[o + 2]) << 16) | (u32(s[o + 3]) << 24)
}

act_encode_rom_wire :: proc "contextless" (kind: Act_Kind, bs, qs: u8, tbl: ^Act_PWL_Table_32) -> (buf: [ACT_ROM_WIRE_BYTES]u8) {
	aw_put_u32(buf[:], 0, ACT_MAGIC)
	aw_put_u16(buf[:], 4, ACT_FMT_VER)
	buf[6] = u8(kind)
	buf[7] = bs
	buf[8] = qs
	buf[9] = ACT_FLAG_ZERO_FLOAT | ACT_FLAG_ZERO_PRES
	aw_put_u16(buf[:], 10, 0)
	for i in 0 ..< 16 { buf[16 + i] = tbl.base[i] }
	for i in 0 ..< 16 { buf[32 + i] = u8(tbl.slope[i]) }
	crc := act_crc32_bytes(buf[16:48])
	aw_put_u32(buf[:], 12, crc)
	return buf
}

act_decode_rom_wire :: proc "contextless" (buf: []u8) -> (kind: Act_Kind, bs, qs: u8, tbl: Act_PWL_Table_32, err: Act_Wire_Err) {
	if len(buf) != ACT_ROM_WIRE_BYTES { return .RELU, 0, 0, {}, .Truncated }
	if aw_get_u32(buf, 0) != ACT_MAGIC { return .RELU, 0, 0, {}, .Bad_Magic }
	if aw_get_u16(buf, 4) != ACT_FMT_VER { return .RELU, 0, 0, {}, .Bad_Version }
	if buf[6] > 2 { return .RELU, 0, 0, {}, .Bad_Kind }
	if aw_get_u32(buf, 12) != act_crc32_bytes(buf[16:48]) { return .RELU, 0, 0, {}, .Bad_CRC }
	if buf[16] != 0 { return .RELU, 0, 0, {}, .Bad_Zero_Preserve } // base[0] MUST be 0 for f(0) == 0!
	kind = Act_Kind(buf[6])
	bs = buf[7]; qs = buf[8]
	for i in 0 ..< 16 { tbl.base[i] = buf[16 + i] }
	for i in 0 ..< 16 { tbl.slope[i] = i8(buf[32 + i]) }
	return kind, bs, qs, tbl, .Ok
}
