package walshveil

// ---- transforms along the probe axis ----
// Responses are stored probe-major: row z holds the dim numbers of probe z. After the transform row delta holds the
// numerators of channel delta. All forms give identical results; they differ in how they walk memory.

FWHT_TILE :: MAX_DIM // columns handled together; the tournament found narrower tiles slower or equal

// Safe when the inputs need at most MAX_BITS - m bits.
fwht_fits :: proc "contextless" (rows: []i64, m: uint) -> bool {
	return bits_of_all(rows) + m <= MAX_BITS
}

// One column.
fwht_column :: proc "contextless" (a: []$T) {
	for half := 1; half < len(a); half <<= 1 {
		for base := 0; base < len(a); base += half << 1 {
			low, high := a[base:][:half], a[base + half:][:half]
			for &u, i in low { u, high[i] = u + high[i], u - high[i] }
		}
	}
}

// Whole rows at a time, tile columns wide.
fwht_rows :: proc "contextless" (a: []$T, dim: int, m: uint, tile: int) {
	rows := 1 << m
	for left := 0; left < dim; left += tile {
		width := min(tile, dim - left)
		for half := 1; half < rows; half <<= 1 {
			for base := 0; base < rows; base += half << 1 {
				for z in base ..< base + half {
					low, high := a[z * dim + left:][:width], a[(z + half) * dim + left:][:width]
					for &u, i in low { u, high[i] = u + high[i], u - high[i] }
				}
			}
		}
	}
}

// The same with two stages per pass, so each number is loaded half as often.
fwht_rows4 :: proc "contextless" (a: []$T, dim: int, m: uint, tile: int) {
	rows := 1 << m
	for left := 0; left < dim; left += tile {
		width := min(tile, dim - left)
		half := 1
		if m & 1 == 1 {
			for z := 0; z < rows; z += 2 {
				low, high := a[z * dim + left:][:width], a[(z + 1) * dim + left:][:width]
				for &u, i in low { u, high[i] = u + high[i], u - high[i] }
			}
			half = 2
		}
		for ; half < rows; half <<= 2 {
			for base := 0; base < rows; base += half << 2 {
				for z in base ..< base + half {
					r0, r1 := a[z * dim + left:][:width], a[(z + half) * dim + left:][:width]
					r2, r3 := a[(z + 2 * half) * dim + left:][:width], a[(z + 3 * half) * dim + left:][:width]
					for i in 0 ..< width {
						p, q := r0[i] + r1[i], r0[i] - r1[i]
						r, s := r2[i] + r3[i], r2[i] - r3[i]
						r0[i], r1[i], r2[i], r3[i] = p + r, q + s, p - r, q - s
					}
				}
			}
		}
	}
}

// Coordinate-major copy: column z of row r.
transpose :: proc "contextless" (from, to: []i64, rows, cols: int) {
	for r in 0 ..< rows {
		for c in 0 ..< cols { to[c * rows + r] = from[r * cols + c] }
	}
}

// Forward transform with the overflow check. The work figure counts additions and subtractions.
spectral_forward :: proc "contextless" (rows: []i64, dim: int, m: uint) -> (view: Wv_Spectral_View, work: u64, status: Wv_Status) {
	if dim < 1 || m > MAX_LOG || len(rows) != dim << m { return {}, 0, .REFUSED_CAPACITY }
	if !fwht_fits(rows, m) { return {}, 0, .REFUSED_OVERFLOW }
	fwht_rows4(rows, dim, m, FWHT_TILE)
	return {numerators = rows, channels = 1 << m, dim = dim, shift = m, first_log = m}, u64(len(rows)) * u64(m), .CERTIFIED_EXACT
}

// Undoes spectral_forward in place: the transform again, then an exact division by 2^m.
spectral_inverse :: proc "contextless" (view: ^Wv_Spectral_View) -> Wv_Status {
	if view.first_log != view.shift { return .REFUSED_UNSUPPORTED } // some channels are missing
	if !fwht_fits(view.numerators, view.shift) { return .REFUSED_OVERFLOW }
	fwht_rows4(view.numerators, view.dim, view.shift, FWHT_TILE)
	if normalize(view.numerators, view.shift) != 0 { return .REFUSED_CORRUPTION } // not the transform of whole numbers
	return .CERTIFIED_EXACT
}

channel :: proc "contextless" (v: ^Wv_Spectral_View, delta: int) -> []i64 {
	return v.numerators[delta * v.dim:][:v.dim]
}

// out = sum over channels of weight[delta] * numerator[delta], over 2^(shift + weight_shift). Channels past the end
// of weights count as zero. The result is reduced; left is its remaining denominator shift.
spectral_filter :: proc "contextless" (v: ^Wv_Spectral_View, weights: []i64, weight_shift: uint, out: []i64) -> (left: uint, status: Wv_Status) {
	if len(weights) > v.channels || len(out) != v.dim { return 0, .REFUSED_CAPACITY }
	if v.shift + weight_shift > MAX_BITS || bits_of_all(v.numerators) + bits_of_all(weights) + next_log(len(weights)) > MAX_BITS { return 0, .REFUSED_OVERFLOW }
	for &o in out { o = 0 }
	for w, delta in weights {
		if w == 0 { continue }
		for c, j in channel(v, delta) { out[j] += w * c }
	}
	left = normalize(out, v.shift + weight_shift)
	return left, .CERTIFIED_EXACT if left == 0 else .EXACT_DYADIC
}
