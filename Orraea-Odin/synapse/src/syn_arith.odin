package synapse

// ============================================================================
// S01 + S03 · Exact Integer Arithmetic Core, Naive XNOR Neg Control,
// Safe Chunked Accumulation (i32->i64->i128), and T-MAC Grouped LUT (g=2, g=4).
// ============================================================================

// Dense dual-bitplane matrix row layout: for each row i, `words = (cols + 63) / 64`
// wp[i*words + wd] has bit j=1 iff w[i, wd*64+j] == +1
// wn[i*words + wd] has bit j=1 iff w[i, wd*64+j] == -1
// Invariant: (wp & wn) == 0 everywhere.
Syn_Dual_Mat :: struct {
	rows:  int,
	cols:  int,
	words: int,
	wp:    []u64,
	wn:    []u64,
}

syn_dual_encode_row :: proc "contextless" (w_row: []i8, wp_out, wn_out: []u64) {
	for i in 0 ..< len(wp_out) { wp_out[i] = 0; wn_out[i] = 0 }
	for j in 0 ..< len(w_row) {
		wd := j >> 6
		bt := u64(1) << uint(j & 63)
		v := w_row[j]
		if v > 0 { wp_out[wd] |= bt }
		else if v < 0 { wn_out[wd] |= bt }
	}
}

syn_dual_decode_row :: proc "contextless" (wp_in, wn_in: []u64, w_out: []i8) -> bool {
	for i in 0 ..< len(wp_in) {
		if (wp_in[i] & wn_in[i]) != 0 { return false }
	}
	for j in 0 ..< len(w_out) {
		wd := j >> 6
		bt := u64(1) << uint(j & 63)
		if (wp_in[wd] & bt) != 0 { w_out[j] = 1 }
		else if (wn_in[wd] & bt) != 0 { w_out[j] = -1 }
		else { w_out[j] = 0 }
	}
	return true
}

// Signed B-bit two's-complement bitplane encoder.
// Plane p = 0..B-1 stores bit p of x[j]; plane B-1 carries signed weight -2^(B-1).
// Works identically for binary spikes (B=1 unsigned handled via syn_encode_ternary_spike),
// INT4 (B=4, [-8,7]), and INT8 (B=8, [-128,127]).
syn_encode_twos_comp_planes :: proc "contextless" (x: []i8, bit_w: int, words: int, planes: []u64) {
	for p in 0 ..< bit_w {
		base := p * words
		for wd in 0 ..< words { planes[base + wd] = 0 }
	}
	for j in 0 ..< len(x) {
		wd := j >> 6
		bt := u64(1) << uint(j & 63)
		ux := u8(x[j])
		for p in 0 ..< bit_w {
			if ((ux >> uint(p)) & 1) != 0 {
				planes[p * words + wd] |= bt
			}
		}
	}
}

// Build input-active mask: bit j = 1 iff x[j] != 0
syn_build_active_mask :: proc "contextless" (planes: []u64, bit_w, words: int, mask_out: []u64) {
	for wd in 0 ..< words {
		m: u64 = 0
		for p in 0 ..< bit_w {
			m |= planes[p * words + wd]
		}
		mask_out[wd] = m
	}
}

// Exact ternary spike {-1,0,+1} dual-plane dot product (1-step exact!)
syn_mac_ternary_spike_bp :: proc "contextless" (wp, wn, xp, xn: []u64) -> i64 {
	acc: i64 = 0
	for wd in 0 ..< len(wp) {
		pp := wp[wd]
		nn := wn[wd]
		xxp := xp[wd]
		xxn := xn[wd]
		acc += syn_pop64(pp & xxp) + syn_pop64(nn & xxn) - syn_pop64(pp & xxn) - syn_pop64(nn & xxp)
	}
	return acc
}

// Exact scalar reference MAC (no bitplanes, ground truth!)
syn_mac_scalar_i64 :: proc "contextless" (w: []i8, x: []i8) -> i64 {
	acc: i64 = 0
	for j in 0 ..< len(w) {
		acc += i64(w[j]) * i64(x[j])
	}
	return acc
}

syn_mac_scalar_i128 :: proc "contextless" (w: []i8, x: []i8) -> i128 {
	acc: i128 = 0
	for j in 0 ..< len(w) {
		acc += i128(w[j]) * i128(x[j])
	}
	return acc
}

// Chunked safe accumulation (flushes i32 chunk before overflow!) -> exact i128
syn_mac_chunked_safe_i128 :: proc "contextless" (w: []i8, x: []i8, bit_w: u8) -> i128 {
	chunk := syn_safe_i32_chunk(bit_w)
	total: i128 = 0
	n := len(w)
	i := 0
	for i < n {
		end := i + chunk
		if end > n { end = n }
		acc32: i32 = 0
		for j in i ..< end {
			acc32 += i32(w[j]) * i32(x[j])
		}
		total += i128(acc32)
		i = end
	}
	return total
}

// Exact native dual-bitplane POPCNT MAC for signed two's-complement INT4 / INT8
syn_mac_dual_bp_i64 :: proc "contextless" (wp, wn: []u64, x_planes: []u64, bit_w, words: int) -> i64 {
	acc: i64 = 0
	// Sign plane first: weight = -2^(B-1)
	top := bit_w - 1
	top_base := top * words
	top_delta: i64 = 0
	for wd in 0 ..< words {
		xb := x_planes[top_base + wd]
		top_delta += syn_pop64(wp[wd] & xb) - syn_pop64(wn[wd] & xb)
	}
	acc -= top_delta << uint(top)
	for p := top - 1; p >= 0; p -= 1 {
		base := p * words
		d: i64 = 0
		for wd in 0 ..< words {
			xb := x_planes[base + wd]
			d += syn_pop64(wp[wd] & xb) - syn_pop64(wn[wd] & xb)
		}
		acc += d << uint(p)
	}
	return acc
}

// Naive XNOR negative control (WRONG for ternary weights with zeros or signed INT4!)
syn_mac_naive_xnor_negctrl :: proc "contextless" (wp: []u64, x_planes: []u64, words, cols: int) -> i64 {
	// Deliberately discards wn zero/negative distinction & treats plane 0 as binary XNOR
	matches: i64 = 0
	for wd in 0 ..< words {
		matches += syn_pop64(~(wp[wd] ~ x_planes[wd]))
	}
	// Strip padding bits in last word
	rem := words * 64 - cols
	matches -= i64(rem)
	return 2 * matches - i64(cols)
}

// T-MAC-style grouped lookup (g=2 ternary pairs -> 2b wp + 2b wn = 16-entry LUT per pair!)
// Precomputes exact partial sums for each pair (2*j, 2*j+1) into caller-provided `lut`
// of length `pairs * 16` where index = (wp2 << 2) | wn2 (0..15).
syn_tmac_build_lut_g2 :: proc "contextless" (x: []i8, lut: []i32) {
	pairs := len(x) >> 1
	for g in 0 ..< pairs {
		x0 := i32(x[g * 2])
		x1 := i32(x[g * 2 + 1])
		base := g << 4
		for code in u32(0) ..< 16 {
			wp2 := code >> 2
			wn2 := code & 3
			s: i32 = 0
			if (wp2 & 1) != 0 { s += x0 } else if (wn2 & 1) != 0 { s -= x0 }
			if (wp2 & 2) != 0 { s += x1 } else if (wn2 & 2) != 0 { s -= x1 }
			lut[base + int(code)] = s
		}
	}
}

syn_tmac_dot_g2 :: proc "contextless" (wp, wn: []u64, lut: []i32, cols: int) -> i64 {
	pairs := cols >> 1
	acc: i64 = 0
	for g in 0 ..< pairs {
		j := g << 1
		wd := j >> 6
		sh := uint(j & 63)
		wp2 := (wp[wd] >> sh) & 3
		wn2 := (wn[wd] >> sh) & 3
		code := int((wp2 << 2) | wn2)
		acc += i64(lut[(g << 4) + code])
	}
	return acc
}

// T-MAC-style grouped lookup g=4 (4 ternary weights -> two 4-bit nibbles, split hi/lo or direct 256-entry)
// Uses 2-nibble split of 4 weights: actually g=4 exact nibble over wp4 (16 entries) - wn4 (16 entries) = 32 B/group!
syn_tmac_build_lut_g4_split :: proc "contextless" (x: []i8, lut: []i32) {
	groups := len(x) >> 2
	for g in 0 ..< groups {
		x0 := i32(x[g * 4 + 0])
		x1 := i32(x[g * 4 + 1])
		x2 := i32(x[g * 4 + 2])
		x3 := i32(x[g * 4 + 3])
		base := g << 4
		for nib in u32(0) ..< 16 {
			s: i32 = 0
			if (nib & 1) != 0 { s += x0 }
			if (nib & 2) != 0 { s += x1 }
			if (nib & 4) != 0 { s += x2 }
			if (nib & 8) != 0 { s += x3 }
			lut[base + int(nib)] = s
		}
	}
}

syn_tmac_dot_g4_split :: proc "contextless" (wp, wn: []u64, lut: []i32, cols: int) -> i64 {
	groups := cols >> 2
	acc: i64 = 0
	for g in 0 ..< groups {
		j := g << 2
		wd := j >> 6
		sh := uint(j & 63)
		pn := int((wp[wd] >> sh) & 15)
		nn := int((wn[wd] >> sh) & 15)
		base := g << 4
		acc += i64(lut[base + pn] - lut[base + nn])
	}
	return acc
}

// Fast plane-sum helper used by certified engines (exact single-plane dot over dual bitplanes)
syn_plane_dot :: #force_inline proc "contextless" (wp_row, wn_row, xp: []u64) -> i64 {
	d: i64 = 0
	for wd in 0 ..< len(wp_row) {
		xb := xp[wd]
		d += syn_pop64(wp_row[wd] & xb) - syn_pop64(wn_row[wd] & xb)
	}
	return d
}
