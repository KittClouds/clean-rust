package boundary

// ============================================================================
// IO1 · ALGEBRAIC KERDOCK VOCABULARY OVER GF(2^9) (B01–B03)
// Pinned primitive irreducible polynomial: p(t) = t^9 + t^4 + 1 (0x211)
// Note: Original BoundaryIOKernelsV2 source file was not present on disk;
// this exact primitive basis is declared explicitly and verified exhaustively
// across ALL 130,816 distinct coset pairs via exact integer FWHT.
// Generator payload: tr_mask (64 B) + h_mask (64 B) = 128 B total!
// ============================================================================

Bnd_Kerdock_Gen :: struct {
	// Exactly 128 bytes total generator-table payload!
	tr_mask: [8]u64, // 512-bit Tr(u) table
	h_mask:  [8]u64, // 512-bit H(u) = Tr(u^3 + u^5 + u^9 + u^17) table
}

// Carryless multiply in GF(2^9) mod (t^9 + t^4 + 1)
bnd_gf512_mul :: #force_inline proc "contextless" (a, b: u32) -> u32 {
	aa := a
	bb := b
	res: u32 = 0
	for i in 0 ..< 9 {
		if ((bb >> uint(i)) & 1) != 0 {
			res ~= aa
		}
		aa <<= 1
		if (aa & 0x200) != 0 {
			aa ~= BND_FIELD_POLY
		}
	}
	return res
}

bnd_gf512_pow :: proc "contextless" (base: u32, exp: u32) -> u32 {
	res: u32 = 1
	b := base
	e := exp
	for e > 0 {
		if (e & 1) != 0 { res = bnd_gf512_mul(res, b) }
		b = bnd_gf512_mul(b, b)
		e >>= 1
	}
	return res
}

bnd_gf512_trace :: proc "contextless" (x: u32) -> u32 {
	t := x
	s := x
	for _ in 0 ..< 8 {
		t = bnd_gf512_mul(t, t)
		s ~= t
	}
	return s & 1
}

bnd_gf512_is_primitive :: proc "contextless" () -> bool {
	// Check alpha = t (2) has multiplicative order exactly 511
	cur: u32 = 1
	for step in 1 ..= 511 {
		cur = bnd_gf512_mul(cur, 2)
		if cur == 1 { return step == 511 }
	}
	return false
}

bnd_kerdock_build_gen :: proc "contextless" () -> (g: Bnd_Kerdock_Gen) {
	for u in u32(0) ..< 512 {
		tr := bnd_gf512_trace(u)
		u2 := bnd_gf512_mul(u, u)
		u3 := bnd_gf512_mul(u2, u)
		u4 := bnd_gf512_mul(u2, u2)
		u5 := bnd_gf512_mul(u4, u)
		u8 := bnd_gf512_mul(u4, u4)
		u9 := bnd_gf512_mul(u8, u)
		u16 := bnd_gf512_mul(u8, u8)
		u17 := bnd_gf512_mul(u16, u)
		h := bnd_gf512_trace(u3 ~ u5 ~ u9 ~ u17)
		if tr != 0 { g.tr_mask[u >> 6] |= u64(1) << (u & 63) }
		if h != 0  { g.h_mask[u >> 6]  |= u64(1) << (u & 63) }
	}
	return g
}

bnd_bit512 :: #force_inline proc "contextless" (m: ^[8]u64, idx: u32) -> u64 {
	return (m[idx >> 6] >> (idx & 63)) & 1
}

// Generates 1024-bit coset mask Q_c(x, u) = H(c*u) ^ (x & Tr(c*u))
// Layout: bits [0..511] = (x=0, u=0..511); bits [512..1023] = (x=1, u=0..511).
bnd_kerdock_coset_mask :: proc "contextless" (g: ^Bnd_Kerdock_Gen, c: u32) -> (out: Bnd_Vec) {
	if c == 0 { return out } // Q_0(x, u) == 0 everywhere
	for u in u32(0) ..< 512 {
		cu := bnd_gf512_mul(c, u)
		hv := bnd_bit512(&g.h_mask, cu)
		tv := bnd_bit512(&g.tr_mask, cu)
		w := u >> 6
		b := u & 63
		if hv != 0 { out[w] |= u64(1) << b }
		if (hv ~ tv) != 0 { out[w + 8] |= u64(1) << b }
	}
	return out
}

// Generates 1024-bit Walsh row a in [0..1023]: bit j = popcount(a & j) & 1
bnd_walsh_mask :: proc "contextless" (a: u32) -> (out: Bnd_Vec) {
	for w in u32(0) ..< BND_WORDS {
		base := w << 6
		word: u64 = 0
		for b in u32(0) ..< 64 {
			if (bnd_pop64(u64(a & (base + b))) & 1) != 0 {
				word |= u64(1) << b
			}
		}
		out[w] = word
	}
	return out
}

// 19-bit algebraic address = (coset << 10) | walsh_idx
bnd_addr_pack :: #force_inline proc "contextless" (coset, walsh: u32) -> u32 {
	return ((coset & 0x1FF) << 10) | (walsh & 0x3FF)
}
bnd_addr_unpack :: #force_inline proc "contextless" (addr: u32) -> (coset, walsh: u32) {
	return (addr >> 10) & 0x1FF, addr & 0x3FF
}

bnd_kerdock_codeword :: proc "contextless" (g: ^Bnd_Kerdock_Gen, addr: u32) -> Bnd_Vec {
	c, a := bnd_addr_unpack(addr)
	qc := bnd_kerdock_coset_mask(g, c)
	wa := bnd_walsh_mask(a)
	return bnd_vec_xor(qc, wa)
}

// Exact in-place integer Walsh-Hadamard transform of length 1024
bnd_fwht_1024 :: proc "contextless" (buf: ^[BND_DIM]i32) {
	h := 1
	for h < BND_DIM {
		step := h << 1
		for i := 0; i < BND_DIM; i += step {
			for j in i ..< i + h {
				x := buf[j]
				y := buf[j + h]
				buf[j] = x + y
				buf[j + h] = x - y
			}
		}
		h = step
	}
}

// Verify ALL 130,816 distinct coset pairs (c < d): |FWHT(Q_c ^ Q_d)[a]| == 32 for all a!
bnd_kerdock_verify_all_pairs :: proc(g: ^Bnd_Kerdock_Gen) -> (pairs: u32, fails: u32, ortho_fails: u32) {
	masks := make([]Bnd_Vec, BND_COSETS)
	defer delete(masks)
	for c in u32(0) ..< BND_COSETS {
		masks[c] = bnd_kerdock_coset_mask(g, c)
	}
	spec: [BND_DIM]i32
	// Check within-basis orthogonality for coset 0, 1, 255, 511
	for c in ([4]u32{0, 1, 255, 511}) {
		for a in u32(0) ..< 16 {
			cw := bnd_vec_xor(masks[c], bnd_walsh_mask(a))
			// dot with self == 1024, dot with shifted walsh == 0
			if bnd_dot_binary(cw, cw) != BND_DIM { ortho_fails += 1 }
			other := bnd_vec_xor(masks[c], bnd_walsh_mask((a + 1) & 1023))
			if bnd_dot_binary(cw, other) != 0 { ortho_fails += 1 }
		}
	}
	// Exhaustive 512*511/2 = 130,816 distinct pairs
	for c in u32(0) ..< BND_COSETS - 1 {
		mc := masks[c]
		for d in c + 1 ..< BND_COSETS {
			diff := bnd_vec_xor(mc, masks[d])
			for w in 0 ..< BND_WORDS {
				word := diff[w]
				base := w << 6
				for b in 0 ..< 64 {
					spec[base + b] = -1 if ((word >> uint(b)) & 1) != 0 else 1
				}
			}
			bnd_fwht_1024(&spec)
			bad := false
			for v in spec {
				av := -v if v < 0 else v
				if av != 32 { bad = true; break }
			}
			if bad { fails += 1 }
			pairs += 1
		}
	}
	return pairs, fails, ortho_fails
}
