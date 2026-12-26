package pantheon_copywheel_a002

// ============================================================================
// PANTHEON-COPYWHEEL-a002: Types, Verdicts, Billing, Executable Model & SerDe
// Zero floats, zero do, pure integer-native arithmetic.
// ============================================================================

P_257   :: u64(257)
G_257   :: u64(3)
P_65537 :: u64(65537)
G_65537 :: u64(3)

MAX_POLY_DEG :: 64
MAX_TERMS    :: 32
MAX_EXP_DEG  :: 8

Cw2_Verdict :: enum u8 {
	Exact_Recovered,
	Provisional,
	Ambiguous,
	Collision_Detected,
	Refused_Budget,
	Refused_Out_Of_Family,
	Corrupted_Detected,
	Recovered_After_Shift,
}

Cw2_Bill :: struct {
	teacher_calls    : u64,
	distinct_queries : u64,
	coord_writes     : u64,
	arith_ops        : u64,
	split_ops        : u64,
	vander_inv_ops   : u64,
	vander_apply_ops : u64,
	audit_calls      : u64,
	retries          : u64,
	elapsed_ns       : u64,
}

Cw2_Rng :: struct {
	state : u64,
}

cw2_rng_init :: #force_inline proc "contextless" (seed: u64) -> Cw2_Rng {
	return Cw2_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

cw2_rng_u64 :: #force_inline proc "contextless" (r: ^Cw2_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

cw2_rng_range :: #force_inline proc "contextless" (r: ^Cw2_Rng, limit: u64) -> u64 {
	if limit <= 1 {
		return 0
	}
	return cw2_rng_u64(r) % limit
}

// Sparse monomial term: sorted variable indices (vars[0..deg-1]) and coeff in [1, p-1].
Cw2_Term :: struct {
	vars  : [MAX_EXP_DEG]u16,
	deg   : u8,
	coeff : u64,
}

// Teacher-free executable acquired polynomial model.
Cw2_Poly_Model :: struct {
	p       : u64,
	n_dim   : int,
	terms   : [MAX_TERMS]Cw2_Term,
	len     : int,
	verdict : Cw2_Verdict,
}

cw2_model_eval :: proc "contextless" (m: ^Cw2_Poly_Model, x: []u64) -> u64 {
	acc: u64 = 0
	for i in 0 ..< m.len {
		tm := &m.terms[i]
		prod := tm.coeff % m.p
		for j in 0 ..< int(tm.deg) {
			idx := int(tm.vars[j])
			if idx < len(x) {
				prod = fp_mul(prod, x[idx] % m.p, m.p)
			}
		}
		acc = fp_add(acc, prod, m.p)
	}
	return acc
}

cw2_term_less :: proc "contextless" (a, b: Cw2_Term) -> bool {
	if a.deg != b.deg {
		return a.deg < b.deg
	}
	for i in 0 ..< int(a.deg) {
		if a.vars[i] != b.vars[i] {
			return a.vars[i] < b.vars[i]
		}
	}
	return a.coeff < b.coeff
}

cw2_term_key_eq :: proc "contextless" (a, b: Cw2_Term) -> bool {
	if a.deg != b.deg {
		return false
	}
	for i in 0 ..< int(a.deg) {
		if a.vars[i] != b.vars[i] {
			return false
		}
	}
	return true
}

cw2_terms_normalize :: proc "contextless" (terms: []Cw2_Term, p: u64) -> int {
	n := len(terms)
	for i in 0 ..< n {
		d := int(terms[i].deg)
		for a in 0 ..< d {
			for b := a + 1; b < d; b += 1 {
				if terms[i].vars[b] < terms[i].vars[a] {
					tmp := terms[i].vars[a]
					terms[i].vars[a] = terms[i].vars[b]
					terms[i].vars[b] = tmp
				}
			}
		}
	}
	for i := 1; i < n; i += 1 {
		key := terms[i]
		j := i - 1
		for j >= 0 && cw2_term_less(key, terms[j]) {
			terms[j + 1] = terms[j]
			j -= 1
		}
		terms[j + 1] = key
	}
	out := 0
	for i in 0 ..< n {
		c := terms[i].coeff % p
		if c == 0 {
			continue
		}
		if out > 0 && cw2_term_key_eq(terms[out - 1], terms[i]) {
			terms[out - 1].coeff = fp_add(terms[out - 1].coeff, c, p)
			if terms[out - 1].coeff == 0 {
				out -= 1
			}
		} else {
			terms[out] = terms[i]
			terms[out].coeff = c
			out += 1
		}
	}
	return out
}

cw2_terms_equal :: proc "contextless" (a: []Cw2_Term, b: []Cw2_Term) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		if a[i].deg != b[i].deg || a[i].coeff != b[i].coeff {
			return false
		}
		for j in 0 ..< int(a[i].deg) {
			if a[i].vars[j] != b[i].vars[j] {
				return false
			}
		}
	}
	return true
}

// Deterministic binary serialization of acquired Cw2_Poly_Model for Cold-H sealing
cw2_model_serialize :: proc "contextless" (m: ^Cw2_Poly_Model, buf: []u8) -> (written: int, ok: bool) {
	need := 16 + m.len * (1 + 8 + MAX_EXP_DEG * 2)
	if len(buf) < need {
		return 0, false
	}
	pos := 0
	put_u64 :: #force_inline proc "contextless" (dst: []u8, off: ^int, v: u64) {
		for b in 0 ..< 8 {
			dst[off^ + b] = u8((v >> uint(b * 8)) & 0xFF)
		}
		off^ += 8
	}
	put_u16 :: #force_inline proc "contextless" (dst: []u8, off: ^int, v: u16) {
		dst[off^] = u8(v & 0xFF)
		dst[off^ + 1] = u8((v >> 8) & 0xFF)
		off^ += 2
	}
	put_u64(buf, &pos, m.p)
	put_u16(buf, &pos, u16(m.n_dim))
	put_u16(buf, &pos, u16(m.len))
	buf[pos] = u8(m.verdict)
	pos += 1
	buf[pos] = 0
	buf[pos + 1] = 0
	buf[pos + 2] = 0
	pos += 3
	for i in 0 ..< m.len {
		buf[pos] = m.terms[i].deg
		pos += 1
		put_u64(buf, &pos, m.terms[i].coeff)
		for j in 0 ..< MAX_EXP_DEG {
			put_u16(buf, &pos, m.terms[i].vars[j])
		}
	}
	return pos, true
}

cw2_model_deserialize :: proc "contextless" (buf: []u8) -> (m: Cw2_Poly_Model, ok: bool) {
	if len(buf) < 16 {
		return m, false
	}
	get_u64 :: #force_inline proc "contextless" (src: []u8, off: ^int) -> u64 {
		v: u64 = 0
		for b in 0 ..< 8 {
			v |= u64(src[off^ + b]) << uint(b * 8)
		}
		off^ += 8
		return v
	}
	get_u16 :: #force_inline proc "contextless" (src: []u8, off: ^int) -> u16 {
		v := u16(src[off^]) | (u16(src[off^ + 1]) << 8)
		off^ += 2
		return v
	}
	pos := 0
	m.p = get_u64(buf, &pos)
	m.n_dim = int(get_u16(buf, &pos))
	m.len = int(get_u16(buf, &pos))
	m.verdict = Cw2_Verdict(buf[pos])
	pos += 4
	if m.len < 0 || m.len > MAX_TERMS || m.p < 2 {
		return m, false
	}
	need := 16 + m.len * (1 + 8 + MAX_EXP_DEG * 2)
	if len(buf) < need {
		return m, false
	}
	for i in 0 ..< m.len {
		m.terms[i].deg = buf[pos]
		pos += 1
		if m.terms[i].deg > MAX_EXP_DEG {
			return m, false
		}
		m.terms[i].coeff = get_u64(buf, &pos)
		for j in 0 ..< MAX_EXP_DEG {
			m.terms[i].vars[j] = get_u16(buf, &pos)
		}
	}
	return m, true
}

cw2_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}
