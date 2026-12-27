package anyonica_a001

// ANYONICA-A001 Module 2: 6-Anyon Ising / Majorana Topological 2-Qubit Computer.
// Representation on the 4D even-parity fusion space of 6 sigma-anyons (dim = 2^(6/2 - 1) = 4):
//   Basis: |00>, |01>, |10>, |11> where q0 = fusion(sigma_1, sigma_2) in {1, psi},
//          q1 = fusion(sigma_3, sigma_4) in {1, psi}, fusion(sigma_5, sigma_6) = q0 XOR q1.
// Exact braid generators (global phase normalized by e^{i*pi/4} = (1+i)/sqrt(2)):
//   U_k     = ((1 + i) / 2) * (I + i * P_k)
//   U_k^-1  = ((1 - i) / 2) * (I - i * P_k)
// with signed Majorana parity operators:
//   P_1 = Z_1,  P_2 = X_1 X_2,  P_3 = Z_2,  P_4 = I_1 X_2,  P_5 = Z_1 Z_2.
// Properties:
//   - Satisfies ALL 10 Artin braid relations on B_6 (4 Yang-Baxter + 6 far-commutativity) BIT-EXACTLY.
//   - Preserves exact dyadic norm sum_m |amp[m]|^2 = 4^shift.
//   - Auto-normalizes common factors of 2 so shift stays <= 2 FOREVER (even after 100,000+ braids!).
//   - Generates maximal Bell entanglement via a single braid U_2 |00> = ((1+i)/2)(|00> + i|11>).
//   - Strictly Clifford (finite projective orbit) — non-universal ceiling measured explicitly.
// Zero floats, zero heap, zero division, zero `do`.

Ising_State :: struct {
	amp:   [4]Zi64,
	shift: u8, // true amplitude is amp[m] / 2^shift
}
#assert(size_of(Ising_State) == 72)

ising_basis :: proc "contextless" (idx: u8) -> (s: Ising_State) {
	s.amp[idx & 3] = {1, 0}
	s.shift = 0
	return s
}

ising_normalize :: proc "contextless" (s: Ising_State) -> Ising_State {
	out := s
	for out.shift > 0 {
		all_even := true
		for m in 0 ..< 4 {
			if (out.amp[m].re & 1) != 0 || (out.amp[m].im & 1) != 0 {
				all_even = false
				break
			}
		}
		if !all_even { break }
		for m in 0 ..< 4 {
			out.amp[m].re >>= 1
			out.amp[m].im >>= 1
		}
		out.shift -= 1
	}
	return out
}

// Apply Pauli P_k (k in 1..5) to 4-amplitude vector (pure sign flips & index permutations!).
@(private)
apply_majorana_pauli :: proc "contextless" (a: [4]Zi64, k: u8) -> (out: [4]Zi64) {
	switch k {
	case 1: // P_1 = Z_1: |00>,|01> -> +1; |10>,|11> -> -1
		out[0] = a[0]
		out[1] = a[1]
		out[2] = zi_neg(a[2])
		out[3] = zi_neg(a[3])
	case 2: // P_2 = X_1 X_2: swaps 0<->3 and 1<->2
		out[0] = a[3]
		out[1] = a[2]
		out[2] = a[1]
		out[3] = a[0]
	case 3: // P_3 = Z_2: |00>,|10> -> +1; |01>,|11> -> -1
		out[0] = a[0]
		out[1] = zi_neg(a[1])
		out[2] = a[2]
		out[3] = zi_neg(a[3])
	case 4: // P_4 = I_1 X_2: swaps 0<->1 and 2<->3
		out[0] = a[1]
		out[1] = a[0]
		out[2] = a[3]
		out[3] = a[2]
	case 5: // P_5 = Z_1 Z_2: |00>,|11> -> +1; |01>,|10> -> -1
		out[0] = a[0]
		out[1] = zi_neg(a[1])
		out[2] = zi_neg(a[2])
		out[3] = a[3]
	case:
		out = a
	}
	return out
}

// Apply signed braid generator gen in {-5..-1, +1..+5}:
//   +k => U_k     = ((1 + i) / 2) * (I + i * P_k)
//   -k => U_k^-1  = ((1 - i) / 2) * (I - i * P_k)
ising_braid :: proc "contextless" (s: Ising_State, gen: i8) -> Ising_State {
	if gen == 0 { return s }
	inv := gen < 0
	k := u8(-gen if inv else gen)
	if k < 1 || k > 5 { return s }

	pa := apply_majorana_pauli(s.amp, k)
	factor := Zi64{1, -1} if inv else Zi64{1, 1}
	out: Ising_State
	out.shift = s.shift + 1
	for m in 0 ..< 4 {
		ip := zi_mul_neg_i(pa[m]) if inv else zi_mul_i(pa[m])
		comb := zi_add(s.amp[m], ip)
		out.amp[m] = zi_mul(factor, comb)
	}
	return ising_normalize(out)
}

ising_apply_word :: proc "contextless" (s: Ising_State, word: []i8) -> Ising_State {
	cur := s
	for g in word {
		cur = ising_braid(cur, g)
	}
	return cur
}

// Exact unit-norm check: sum_m |amp[m]|^2 == 4^shift.
ising_norm_is_exact_unit :: proc "contextless" (s: Ising_State) -> bool {
	tot: i128 = 0
	for m in 0 ..< 4 {
		tot += zi_norm_sq(s.amp[m])
	}
	expected := i128(1) << uint(2 * s.shift)
	return tot == expected
}

// Exact projective state equality (up to any global unit phase):
// Two normalized unit states a, b are projectively equal iff |<a|b>|^2 == 4^(a.shift + b.shift).
ising_projective_equal :: proc "contextless" (a, b: Ising_State) -> bool {
	ip_re: i128 = 0
	ip_im: i128 = 0
	for m in 0 ..< 4 {
		ar, ai := i128(a.amp[m].re), i128(a.amp[m].im)
		br, bi := i128(b.amp[m].re), i128(b.amp[m].im)
		ip_re += ar * br + ai * bi
		ip_im += ar * bi - ai * br
	}
	overlap_sq := ip_re * ip_re + ip_im * ip_im
	target := i128(1) << uint(2 * (u32(a.shift) + u32(b.shift)))
	return overlap_sq == target
}

// Exact 2-qubit concurrence squared in ppm (0 = product state, 1_000_000 = maximally entangled Bell state!):
// C^2 = 4 * |a00*a11 - a01*a10|^2 / 16^s (exact right-shift, zero division!).
ising_concurrence_sq_ppm :: proc "contextless" (s: Ising_State) -> u32 {
	d := zi_sub(zi_mul(s.amp[0], s.amp[3]), zi_mul(s.amp[1], s.amp[2]))
	num := i128(4) * zi_norm_sq(d) * i128(1_000_000)
	return u32(num >> uint(4 * s.shift))
}

// Exact measurement probability of basis outcome idx in {0..3}, in parts per million (0..1_000_000).
ising_prob_ppm :: proc "contextless" (s: Ising_State, idx: u8) -> u32 {
	num := zi_norm_sq(s.amp[idx & 3]) * i128(1_000_000)
	return u32(num >> uint(2 * s.shift))
}

// Enumerate the exact finite projective orbit size of Ising braiding:
//   use_1q_only = true  -> generators {B1, B2} on 1-qubit subspace (strictly finite = 6 projective states!)
//   use_1q_only = false -> all 5 generators {B1..B5} on 2-qubit space (strictly finite = 60 stabilizer states!)
ising_count_projective_orbit :: proc "contextless" (use_1q_only: bool) -> (count: int, max_shift: u8) {
	MAX_STATES :: 128
	visited: [MAX_STATES]Ising_State
	visited[0] = ising_basis(0)
	count = 1
	head := 0
	max_gen: i8 = 2 if use_1q_only else 5

	for head < count {
		cur := visited[head]
		head += 1
		if cur.shift > max_shift { max_shift = cur.shift }
		for g in i8(1) ..= max_gen {
			for sgn in 0 ..< 2 {
				gen := g if sgn == 0 else -g
				nxt := ising_braid(cur, gen)
				found := false
				for i in 0 ..< count {
					if ising_projective_equal(visited[i], nxt) {
						found = true
						break
					}
				}
				if !found && count < MAX_STATES {
					visited[count] = nxt
					count += 1
				}
			}
		}
	}
	return count, max_shift
}
