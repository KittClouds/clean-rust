package pantheon_copywheel_a001

// ============================================================================
// PANTHEON-COPYWHEEL-a001: Types, Constants, Verdicts, Billing & PRNG
// Zero floats, zero do, pure integer-native arithmetic.
// ============================================================================

P_257   :: u64(257)
G_257   :: u64(3)
P_65537 :: u64(65537)
G_65537 :: u64(3)

MAX_POLY_DEG :: 40
MAX_TERMS    :: 32
MAX_DEG      :: 4
MAX_DIM_FAST :: 16
MAX_DIM_BIG  :: 1024

Cw_Verdict :: enum u8 {
	Exact_Recovered,
	Provisional,
	Ambiguous,
	Refused_Budget,
	Refused_Out_Of_Family,
	Corrupted_Detected,
	Recovered_After_Shift,
}

Cw_Bill :: struct {
	teacher_calls    : u64,
	distinct_queries : u64,
	arith_ops        : u64,
	split_ops        : u64,
	state_bytes      : u64,
	elapsed_ns       : u64,
}

Cw_Rng :: struct {
	state : u64,
}

cw_rng_init :: #force_inline proc "contextless" (seed: u64) -> Cw_Rng {
	return Cw_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

cw_rng_u64 :: #force_inline proc "contextless" (r: ^Cw_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

cw_rng_range :: #force_inline proc "contextless" (r: ^Cw_Rng, limit: u64) -> u64 {
	if limit <= 1 {
		return 0
	}
	return cw_rng_u64(r) % limit
}

// Sparse monomial term: sorted variable indices (vars[0..deg-1]) and coeff in [1, p-1].
Cw_Term :: struct {
	vars  : [MAX_DEG]u16,
	deg   : u8,
	coeff : u64,
}

cw_term_less :: proc "contextless" (a, b: Cw_Term) -> bool {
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

cw_term_key_eq :: proc "contextless" (a, b: Cw_Term) -> bool {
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

cw_terms_sort_and_merge :: proc "contextless" (terms: []Cw_Term, p: u64) -> int {
	n := len(terms)
	if n <= 1 {
		if n == 1 && (terms[0].coeff % p) == 0 {
			return 0
		}
		return n
	}
	// Sort term variable indices inside each term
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
	// Insertion sort terms
	for i := 1; i < n; i += 1 {
		key := terms[i]
		j := i - 1
		for j >= 0 && cw_term_less(key, terms[j]) {
			terms[j + 1] = terms[j]
			j -= 1
		}
		terms[j + 1] = key
	}
	// Merge duplicates & drop zeros
	out := 0
	for i in 0 ..< n {
		c := terms[i].coeff % p
		if c == 0 {
			continue
		}
		if out > 0 && cw_term_key_eq(terms[out - 1], terms[i]) {
			terms[out - 1].coeff = (terms[out - 1].coeff + c) % p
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

cw_terms_equal :: proc "contextless" (a: []Cw_Term, b: []Cw_Term) -> bool {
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

cw_fnv1a_mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}
