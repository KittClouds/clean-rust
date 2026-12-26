package quantsugi

// Exact GF(16) arithmetic (primitive polynomial x^4 + x + 1 = 0x13) and
// systematic Cauchy [7, 3, 5] MDS code over GF(16).
//
// Why Cauchy a = {0, 1, 2}, b = {4, 5, 6, 7}:
//   1. Every a_i ^ b_j is in {4, 5, 6, 7} (never 0 and never 1).
//   2. Every square submatrix of P[i][j] = inv(a_i ^ b_j) is invertible, so
//      G = [I_3 | P] has minimum Hamming distance d = 5 (Singleton bound).
//   3. All 35 3-of-7 member subsets invert uniquely (0 collinear failures).
//   4. Every row of H = [P^T | I_4] has 4 strictly distinct nonzero entries, so
//      identical-delta corruption (v[a]^d, v[b]^d) NEVER cancels in any parity check.

MEMBERS :: 7
COLOURS :: 3
PARITIES :: 4
TRIADS  :: 35 // C(7, 3)

Gf16_Code :: struct {
	mul:      [16][16]u8,
	inv:      [16]u8,
	gen:      [MEMBERS][COLOURS]u8, // G^T rows: v[m] = sum_c gen[m][c] * data[c]
	parity:   [PARITIES][MEMBERS]u8, // H rows: sum_m parity[r][m] * v[m] == 0
	triad:    [TRIADS][3]u8, // sorted member indices (a, b, c)
	triad_ok: [TRIADS]bool,
	// pred[t][m][k]: weight on member triad[t][k] to reconstruct member m from triad t.
	pred:     [TRIADS][MEMBERS][3]u8,
}

gf16_mul_raw :: #force_inline proc "contextless" (a, b: u8) -> u8 {
	x := a & 0x0F
	y := b & 0x0F
	res: u8 = 0
	for _ in 0 ..< 4 {
		if y & 1 != 0 {
			res ~= x
		}
		hi := x & 0x08
		x = (x << 1) & 0x0F
		if hi != 0 {
			x ~= 0x03 // x^4 = x + 1
		}
		y >>= 1
	}
	return res
}

// x^-1 = x^14 in GF(16) (0 -> 0). Zero division or modulo.
gf16_inv_raw :: #force_inline proc "contextless" (x: u8) -> u8 {
	a := x & 0x0F
	if a == 0 {
		return 0
	}
	a2 := gf16_mul_raw(a, a)
	a4 := gf16_mul_raw(a2, a2)
	a8 := gf16_mul_raw(a4, a4)
	return gf16_mul_raw(gf16_mul_raw(a2, a4), a8)
}

gf16_code_init :: proc "contextless" (c: ^Gf16_Code) {
	c^ = {}
	for a in u8(0) ..< 16 {
		c.inv[a] = gf16_inv_raw(a)
		for b in u8(0) ..< 16 {
			c.mul[a][b] = gf16_mul_raw(a, b)
		}
	}

	// Systematic identity part for the 3 colour nibbles.
	c.gen[0] = {1, 0, 0}
	c.gen[1] = {0, 1, 0}
	c.gen[2] = {0, 0, 1}

	// Cauchy parity rows: a = {0, 1, 2}, b = {4, 5, 6, 7}.
	A := [COLOURS]u8{0, 1, 2}
	B := [PARITIES]u8{4, 5, 6, 7}
	for r in 0 ..< PARITIES {
		for col in 0 ..< COLOURS {
			p := c.inv[A[col] ~ B[r]]
			c.gen[COLOURS + r][col] = p
			c.parity[r][col] = p
		}
		c.parity[r][COLOURS + r] = 1
	}

	// Precompute all 35 triad 3x3 inverses and reconstruction weights.
	t := 0
	for i in 0 ..< MEMBERS {
		for j in i + 1 ..< MEMBERS {
			for k in j + 1 ..< MEMBERS {
				c.triad[t] = {u8(i), u8(j), u8(k)}
				m0 := c.gen[i]
				m1 := c.gen[j]
				m2 := c.gen[k]

				// Cofactors of 3x3 matrix M = [m0; m1; m2] over GF(16) (characteristic 2: -1 == +1).
				c00 := c.mul[m1[1]][m2[2]] ~ c.mul[m1[2]][m2[1]]
				c01 := c.mul[m1[0]][m2[2]] ~ c.mul[m1[2]][m2[0]]
				c02 := c.mul[m1[0]][m2[1]] ~ c.mul[m1[1]][m2[0]]

				c10 := c.mul[m0[1]][m2[2]] ~ c.mul[m0[2]][m2[1]]
				c11 := c.mul[m0[0]][m2[2]] ~ c.mul[m0[2]][m2[0]]
				c12 := c.mul[m0[0]][m2[1]] ~ c.mul[m0[1]][m2[0]]

				c20 := c.mul[m0[1]][m1[2]] ~ c.mul[m0[2]][m1[1]]
				c21 := c.mul[m0[0]][m1[2]] ~ c.mul[m0[2]][m1[0]]
				c22 := c.mul[m0[0]][m1[1]] ~ c.mul[m0[1]][m1[0]]

				det := c.mul[m0[0]][c00] ~ c.mul[m0[1]][c01] ~ c.mul[m0[2]][c02]
				if det != 0 {
					c.triad_ok[t] = true
					id := c.inv[det]
					// M^-1 = id * adj(M), where adj(M)[row][col] = C[col][row].
					inv_m := [3][3]u8{
						{c.mul[id][c00], c.mul[id][c10], c.mul[id][c20]},
						{c.mul[id][c01], c.mul[id][c11], c.mul[id][c21]},
						{c.mul[id][c02], c.mul[id][c12], c.mul[id][c22]},
					}
					for target in 0 ..< MEMBERS {
						g := c.gen[target]
						for col in 0 ..< 3 {
							c.pred[t][target][col] =
								c.mul[g[0]][inv_m[0][col]] ~
								c.mul[g[1]][inv_m[1][col]] ~
								c.mul[g[2]][inv_m[2][col]]
						}
					}
				}
				t += 1
			}
		}
	}
}

gf16_encode_nibbles :: #force_inline proc "contextless" (c: ^Gf16_Code, r, g, b: u8) -> (out: [MEMBERS]u8) {
	rn, gn, bn := r & 0x0F, g & 0x0F, b & 0x0F
	out[0], out[1], out[2] = rn, gn, bn
	for m in COLOURS ..< MEMBERS {
		out[m] = c.mul[c.gen[m][0]][rn] ~ c.mul[c.gen[m][1]][gn] ~ c.mul[c.gen[m][2]][bn]
	}
	return
}

gf16_encode_bytes :: #force_inline proc "contextless" (c: ^Gf16_Code, r, g, b: u8) -> (out: [MEMBERS]u8) {
	lo := gf16_encode_nibbles(c, r & 0x0F, g & 0x0F, b & 0x0F)
	hi := gf16_encode_nibbles(c, r >> 4, g >> 4, b >> 4)
	for m in 0 ..< MEMBERS {
		out[m] = lo[m] | (hi[m] << 4)
	}
	return
}

// Computes the 4 exact GF(16) parity syndromes on a 7-nibble word. All zero iff valid codeword.
gf16_syndromes_nibbles :: #force_inline proc "contextless" (c: ^Gf16_Code, v: [MEMBERS]u8) -> (syn: [PARITIES]u8, nonzero_mask: u8) {
	for r in 0 ..< PARITIES {
		acc: u8 = 0
		for m in 0 ..< MEMBERS {
			acc ~= c.mul[c.parity[r][m]][v[m] & 0x0F]
		}
		syn[r] = acc
		if acc != 0 {
			nonzero_mask |= u8(1) << uint(r)
		}
	}
	return
}

// Reconstructs all 7 nibbles from triad t given the 7-nibble family vector v.
gf16_triad_codeword :: #force_inline proc "contextless" (c: ^Gf16_Code, t: int, v: [MEMBERS]u8) -> (cw: [MEMBERS]u8) {
	tr := c.triad[t]
	va := v[tr[0]] & 0x0F
	vb := v[tr[1]] & 0x0F
	vc := v[tr[2]] & 0x0F
	for m in 0 ..< MEMBERS {
		w := c.pred[t][m]
		cw[m] = c.mul[w[0]][va] ~ c.mul[w[1]][vb] ~ c.mul[w[2]][vc]
	}
	return
}

// Exhaustive exact minimum-distance check across all 16^3 = 4096 codewords (zero shortcuts).
gf16_verify_min_distance :: proc "contextless" (c: ^Gf16_Code) -> (min_d: int, triads_valid: int) {
	min_d = MEMBERS + 1
	for r in u8(0) ..< 16 {
		for g in u8(0) ..< 16 {
			for b in u8(0) ..< 16 {
				if r == 0 && g == 0 && b == 0 {
					continue
				}
				cw := gf16_encode_nibbles(c, r, g, b)
				w := 0
				for m in 0 ..< MEMBERS {
					if cw[m] != 0 {
						w += 1
					}
				}
				if w < min_d {
					min_d = w
				}
			}
		}
	}
	for t in 0 ..< TRIADS {
		if c.triad_ok[t] {
			triads_valid += 1
		}
	}
	return
}
