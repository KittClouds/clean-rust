package noesis

import "base:intrinsics"

NOESIS_ABI_VERSION  :: u32(1)
NOESIS_COLD_H_MAGIC :: u32(0x00020500)
NOESIS_FIELD_POLY   :: u32(0x211) // GF(2^9): t^9 + t^4 + 1 (matches boundary donor)
NOESIS_WORDS        :: 16
NOESIS_DIM          :: 1024
NOESIS_MAX_COSETS   :: 4
NOESIS_INF          :: i64(1 << 40)
NOESIS_NEG_INF      :: -i64(1 << 40)

// Flags
NOE_FLAG_QUALIFIED_HOLD :: u32(1 << 0)
NOE_FLAG_PROPOSED       :: u32(1 << 1)
NOE_FLAG_COLD_H_OK      :: u32(1 << 2)
NOE_FLAG_ATOMIC_OK      :: u32(1 << 3)

// Diagnostic outcomes / remedies (N08)
Noesis_Remedy :: enum u8 {
	CERTIFIED_COMMIT            = 0,
	INSUFFICIENT_INFORMATION    = 1, // -> FORAGE
	INSUFFICIENT_REPRESENTATION = 2, // -> DEVELOP
	INSUFFICIENT_COMPUTATION    = 3, // -> DELIBERATE
	MULTIPLE_OBSTRUCTIONS       = 4,
	UNRESOLVED                  = 5,
}

Noesis_Action_Route :: enum u8 {
	ROUTE_COMMIT     = 0,
	ROUTE_FORAGE     = 1,
	ROUTE_DEVELOP_D  = 2,
	ROUTE_DELIBERATE = 3,
	ROUTE_MULTI      = 4,
	ROUTE_HOLD       = 5,
}

// ============================================================================
// Versioned #align(64) Zero-Padding ABI Structs (all exactly 64 B)
// ============================================================================

Noesis_Mother_64 :: struct #align(64) {
	magic        : u32,
	abi_version  : u32,
	codebook_gen : u32,
	flags        : u32,
	seed_root    : u64,
	campaign_tag : u64,
	digest       : [32]u8,
}
#assert(size_of(Noesis_Mother_64) == 64)

Noesis_State_64 :: struct #align(64) {
	basis_gen        : u32,
	basis_dim        : u32,
	n_expansions     : u32,
	n_migrations     : u32,
	unresolved_count : u32,
	debt_mask        : u32,
	rng_state        : u64,
	tx_seq           : u64,
	state_digest     : [24]u8,
}
#assert(size_of(Noesis_State_64) == 64)

Noesis_Receipt_64 :: struct #align(64) {
	abi_version      : u32,
	campaign_id      : u32, // 1 = a001, 2 = omega_v2
	gates_passed     : u32,
	gates_total      : u32,
	m_viols          : u32,
	ced_viols        : u32,
	quot_mm          : u32,
	nl_mm            : u32,
	prosqa_ok        : u32,
	prosqa_total     : u32,
	diag_ok          : u32,
	unresolved_mig   : u32,
	result_hash_lo   : u64,
	result_hash_hi   : u64,
}
#assert(size_of(Noesis_Receipt_64) == 64)

Noesis_Pop_Meta_64 :: struct #align(64) {
	total_mass : i64,
	coset_mass : [4]i64,
	atom_count : u32,
	gen_id     : u32,
	cert_flags : u32,
	n_cosets   : u32,
	vec_hash   : u64,
}
#assert(size_of(Noesis_Pop_Meta_64) == 64)

Noesis_Kerdock_Gen :: struct {
	tr_mask: [8]u64, // 64 B
	h_mask:  [8]u64, // 64 B
}
#assert(size_of(Noesis_Kerdock_Gen) == 128)

Noesis_Vec1024 :: [NOESIS_WORDS]u64

Noesis_Diag_Witness :: struct {
	outcome             : Noesis_Remedy,
	route               : Noesis_Action_Route,
	has_info_witness    : bool,
	has_rep_witness     : bool,
	has_comp_witness    : bool,
	info_world_a_ans    : u32,
	info_world_b_ans    : u32,
	rep_ker_witness     : u64,
	rep_pullback_row    : u64,
	comp_L_best         : i64,
	comp_U_rival        : i64,
	comp_ced_upper      : i64,
}

// ============================================================================
// Pure Zero-Float, Zero-Div Integer Primitives
// ============================================================================

noe_clamp :: #force_inline proc "contextless" (v, lo, hi: i64) -> i64 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

noe_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}

noe_splitmix64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9e3779b97f4a7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// Lemire multiply-high unbiased range in [0, bound) — zero division/modulo!
noe_rng_range :: #force_inline proc "contextless" (s: ^u64, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	x := u32(noe_splitmix64(s))
	m := u64(x) * u64(bound)
	return u32(m >> 32)
}

noe_rng_i64_range :: #force_inline proc "contextless" (s: ^u64, lo, hi_excl: i64) -> i64 {
	span := u32(hi_excl - lo)
	return lo + i64(noe_rng_range(s, span))
}

// ============================================================================
// SHA-256 (self-contained, zero-float, zero-div)
// ============================================================================

@(private)
NOE_SHA_K := [64]u32{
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
noe_rotr32 :: #force_inline proc "contextless" (x: u32, n: uint) -> u32 {
	return (x >> n) | (x << (32 - n))
}

@(private)
noe_sha256_block :: proc "contextless" (h: ^[8]u32, blk: ^[64]u8) {
	w: [64]u32
	for i in 0 ..< 16 {
		b := i * 4
		w[i] = (u32(blk[b]) << 24) | (u32(blk[b + 1]) << 16) | (u32(blk[b + 2]) << 8) | u32(blk[b + 3])
	}
	for i in 16 ..< 64 {
		s0 := noe_rotr32(w[i - 15], 7) ~ noe_rotr32(w[i - 15], 18) ~ (w[i - 15] >> 3)
		s1 := noe_rotr32(w[i - 2], 17) ~ noe_rotr32(w[i - 2], 19) ~ (w[i - 2] >> 10)
		w[i] = w[i - 16] + s0 + w[i - 7] + s1
	}
	a, b, c, d, e, f, g, hh := h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7]
	for i in 0 ..< 64 {
		S1 := noe_rotr32(e, 6) ~ noe_rotr32(e, 11) ~ noe_rotr32(e, 25)
		ch := (e & f) ~ ((~e) & g)
		t1 := hh + S1 + ch + NOE_SHA_K[i] + w[i]
		S0 := noe_rotr32(a, 2) ~ noe_rotr32(a, 13) ~ noe_rotr32(a, 22)
		maj := (a & b) ~ (a & c) ~ (b & c)
		t2 := S0 + maj
		hh = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2
	}
	h[0] += a; h[1] += b; h[2] += c; h[3] += d
	h[4] += e; h[5] += f; h[6] += g; h[7] += hh
}

noe_sha256_bytes :: proc "contextless" (data: []u8) -> (out: [32]u8) {
	h := [8]u32{
		0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
		0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
	}
	blk: [64]u8
	idx := 0
	for b in data {
		blk[idx] = b
		idx += 1
		if idx == 64 {
			noe_sha256_block(&h, &blk)
			idx = 0
		}
	}
	blk[idx] = 0x80
	idx += 1
	if idx > 56 {
		for idx < 64 { blk[idx] = 0; idx += 1 }
		noe_sha256_block(&h, &blk)
		idx = 0
	}
	for idx < 56 { blk[idx] = 0; idx += 1 }
	bit_len := u64(len(data)) << 3
	for i in 0 ..< 8 {
		blk[56 + i] = u8(bit_len >> uint((7 - i) * 8))
	}
	noe_sha256_block(&h, &blk)
	for i in 0 ..< 8 {
		out[i * 4 + 0] = u8(h[i] >> 24)
		out[i * 4 + 1] = u8(h[i] >> 16)
		out[i * 4 + 2] = u8(h[i] >> 8)
		out[i * 4 + 3] = u8(h[i])
	}
	return out
}

noe_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := "0123456789abcdef"
	for i in 0 ..< 32 {
		out[i * 2 + 0] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0f]
	}
	return out
}

noe_fnv64_u64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x100000001b3
}

// ============================================================================
// Exact GF(2) Linear Algebra Engine (packed u64 rows, zero-float, zero-div)
// ============================================================================

noe_gf2_mv :: #force_inline proc "contextless" (rows: []u64, x: u64) -> u64 {
	out: u64 = 0
	for i in 0 ..< len(rows) {
		if (noe_pop64(rows[i] & x) & 1) != 0 {
			out |= u64(1) << uint(i)
		}
	}
	return out
}

noe_gf2_pullback_row :: #force_inline proc "contextless" (row_vec: u64, A_rows: []u64) -> u64 {
	out: u64 = 0
	for i in 0 ..< len(A_rows) {
		if ((row_vec >> uint(i)) & 1) != 0 {
			out ~= A_rows[i]
		}
	}
	return out
}

noe_gf2_mat_mul :: proc "contextless" (M1: []u64, M2: []u64, dst: []u64) {
	for i in 0 ..< len(M1) {
		dst[i] = noe_gf2_pullback_row(M1[i], M2)
	}
}

// Reduced Row Echelon Form in-place into basis/pivots; returns rank.
noe_gf2_rref :: proc "contextless" (src: []u64, n_cols: int, basis: []u64, pivots: []int) -> int {
	mat: [64]u64
	m := 0
	for r in src {
		if r != 0 && m < 64 {
			mat[m] = r
			m += 1
		}
	}
	row_i := 0
	for col in 0 ..< n_cols {
		piv := -1
		for ri in row_i ..< m {
			if ((mat[ri] >> uint(col)) & 1) != 0 {
				piv = ri
				break
			}
		}
		if piv == -1 { continue }
		if piv != row_i {
			tmp := mat[row_i]
			mat[row_i] = mat[piv]
			mat[piv] = tmp
		}
		for ri in 0 ..< m {
			if ri != row_i && ((mat[ri] >> uint(col)) & 1) != 0 {
				mat[ri] ~= mat[row_i]
			}
		}
		pivots[row_i] = col
		row_i += 1
	}
	for i in 0 ..< row_i {
		basis[i] = mat[i]
	}
	return row_i
}

noe_gf2_in_rowspan :: proc "contextless" (basis: []u64, pivots: []int, rank: int, vec: u64) -> (bool, u64) {
	rem := vec
	coeffs: u64 = 0
	for i in 0 ..< rank {
		col := pivots[i]
		if ((rem >> uint(col)) & 1) != 0 {
			rem ~= basis[i]
			coeffs |= u64(1) << uint(i)
		}
	}
	return (rem == 0), coeffs
}

// Finds explicit witness v in ker(Phi) such that <r_vec, v> == 1 over GF(2) (for Ω02 / Ω03 / N08!)
noe_gf2_find_ker_witness :: proc "contextless" (basis: []u64, pivots: []int, rank: int, n_cols: int, r_vec: u64) -> (bool, u64) {
	in_sp, _ := noe_gf2_in_rowspan(basis, pivots, rank, r_vec)
	if in_sp { return false, 0 }
	// Enumerate free variables f; set x_f = 1, solve pivot variables x_{piv_i} = basis[i]_f so Phi*x == 0
	piv_mask: u64 = 0
	for i in 0 ..< rank {
		piv_mask |= u64(1) << uint(pivots[i])
	}
	for f in 0 ..< n_cols {
		if ((piv_mask >> uint(f)) & 1) != 0 { continue }
		v := u64(1) << uint(f)
		for i in 0 ..< rank {
			if ((basis[i] >> uint(f)) & 1) != 0 {
				v |= u64(1) << uint(pivots[i])
			}
		}
		if (noe_pop64(r_vec & v) & 1) != 0 {
			return true, v
		}
	}
	return false, 0
}

// Exact GF(2) matrix inverse via augmented RREF (for n <= 32)
noe_gf2_invert :: proc "contextless" (M: []u64, n: int, M_inv: []u64) -> bool {
	aug: [32]u64
	for i in 0 ..< n {
		aug[i] = M[i] | (u64(1) << uint(n + i))
	}
	for col in 0 ..< n {
		piv := -1
		for ri in col ..< n {
			if ((aug[ri] >> uint(col)) & 1) != 0 { piv = ri; break }
		}
		if piv == -1 { return false }
		tmp := aug[col]; aug[col] = aug[piv]; aug[piv] = tmp
		for ri in 0 ..< n {
			if ri != col && ((aug[ri] >> uint(col)) & 1) != 0 {
				aug[ri] ~= aug[col]
			}
		}
	}
	for i in 0 ..< n {
		M_inv[i] = aug[i] >> uint(n)
	}
	return true
}

// ============================================================================
// Exact Kerdock Codebook Generator over GF(2^9) mod 0x211 (matches boundary!)
// ============================================================================

noe_gf512_mul :: #force_inline proc "contextless" (a, b: u32) -> u32 {
	aa := a
	bb := b
	res: u32 = 0
	for i in 0 ..< 9 {
		if ((bb >> uint(i)) & 1) != 0 { res ~= aa }
		aa <<= 1
		if (aa & 0x200) != 0 { aa ~= NOESIS_FIELD_POLY }
	}
	return res
}

noe_gf512_trace :: proc "contextless" (x: u32) -> u32 {
	t := x
	s := x
	for _ in 0 ..< 8 {
		t = noe_gf512_mul(t, t)
		s ~= t
	}
	return s & 1
}

noe_kerdock_build_gen :: proc "contextless" () -> (g: Noesis_Kerdock_Gen) {
	for u in u32(0) ..< 512 {
		tr := noe_gf512_trace(u)
		u2 := noe_gf512_mul(u, u)
		u3 := noe_gf512_mul(u2, u)
		u4 := noe_gf512_mul(u2, u2)
		u5 := noe_gf512_mul(u4, u)
		u8 := noe_gf512_mul(u4, u4)
		u9 := noe_gf512_mul(u8, u)
		u16 := noe_gf512_mul(u8, u8)
		u17 := noe_gf512_mul(u16, u)
		h := noe_gf512_trace(u3 ~ u5 ~ u9 ~ u17)
		if tr != 0 { g.tr_mask[u >> 6] |= u64(1) << (u & 63) }
		if h != 0  { g.h_mask[u >> 6]  |= u64(1) << (u & 63) }
	}
	return g
}

noe_bit512 :: #force_inline proc "contextless" (m: ^[8]u64, idx: u32) -> u64 {
	return (m[idx >> 6] >> (idx & 63)) & 1
}

noe_kerdock_codeword :: proc "contextless" (g: ^Noesis_Kerdock_Gen, c: u32, a: u32) -> (out: Noesis_Vec1024) {
	for u in u32(0) ..< 512 {
		cu := noe_gf512_mul(c, u)
		hv := noe_bit512(&g.h_mask, cu)
		tv := noe_bit512(&g.tr_mask, cu)
		w0 := u64(noe_pop64(u64(a & u)) & 1)
		w1 := u64(noe_pop64(u64(a & (512 | u))) & 1)
		w := u >> 6
		b := u & 63
		if (hv ~ w0) != 0      { out[w]     |= u64(1) << b }
		if (hv ~ tv ~ w1) != 0 { out[w + 8] |= u64(1) << b }
	}
	return out
}

// Bipolar dot product <cw_a, cw_b> in {-1024..+1024}, bit 0 -> +1, bit 1 -> -1
noe_cw_dot_cw :: #force_inline proc "contextless" (a, b: ^Noesis_Vec1024) -> i64 {
	diff := 0
	for i in 0 ..< NOESIS_WORDS {
		diff += noe_pop64(a[i] ~ b[i])
	}
	return i64(NOESIS_DIM - (diff << 1))
}

// Mutates 1,024-dim latent vector: h += weight * phi
noe_latent_add_cw :: #force_inline proc "contextless" (h: ^[NOESIS_DIM]i32, cw: ^Noesis_Vec1024, weight: i32) {
	for wi in 0 ..< NOESIS_WORDS {
		word := cw[wi]
		base := wi << 6
		for j in 0 ..< 64 {
			if ((word >> uint(j)) & 1) != 0 {
				h[base + j] -= weight
			} else {
				h[base + j] += weight
			}
		}
	}
}

// Exact multiply-free inner product <h, phi> directly on the 1,024-dim vector
noe_latent_dot_cw :: #force_inline proc "contextless" (h: ^[NOESIS_DIM]i32, cw: ^Noesis_Vec1024) -> i64 {
	acc: i64 = 0
	for wi in 0 ..< NOESIS_WORDS {
		word := cw[wi]
		base := wi << 6
		for j in 0 ..< 64 {
			if ((word >> uint(j)) & 1) != 0 {
				acc -= i64(h[base + j])
			} else {
				acc += i64(h[base + j])
			}
		}
	}
	return acc
}

// Exact sound Kerdock interval: |<h, phi_j> - 1024*w_j| <= 32*(W - W_{c_j})
noe_coset_interval_bounds :: #force_inline proc "contextless" (measured_dot, total_mass, own_coset_mass: i64) -> (i64, i64) {
	rad := (total_mass - own_coset_mass) << 5
	return measured_dot - rad, measured_dot + rad
}
