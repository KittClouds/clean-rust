package anyonica_a001

// ANYONICA-A001 Module 3: Exact Universal Fibonacci Anyon Computer over Z[zeta_10].
// Implements BOTH:
//   - 3-anyon Fibonacci Qubit  (tau^3 -> tau, dim = 2, basis {|1>, |tau>}, metric G2 = diag(1, phi))
//   - 4-anyon Fibonacci Qutrit (tau^4 -> tau, dim = 3, basis {|1,tau>, |tau,1>, |tau,tau>}, metric G3 = diag(1, 1, phi))
// Similarity rescaling D = diag(1, phi^{-1/2}) eliminates ALL square roots from the F-matrix:
//   F_tilde = [[inv_phi, 1], [inv_phi, -inv_phi]]  (satisfies F_tilde^2 = I EXACTLY!)
//   R       = diag(-z, z^3)                        (exact inverse R^-1 = diag(conj(-z), conj(z^3)))
//   B1      = R,   B2 = F_tilde * R * F_tilde
// Every braid matrix entry, every state amplitude, every Yang-Baxter relation, every G-unitarity check,
// and every measurement probability lives 100% EXACTLY inside Z[zeta_10] with ZERO FLOATS and ZERO DIVISION!

Fib2_State :: [2]Zeta10 // 128 B
Fib3_State :: [3]Zeta10 // 192 B
#assert(size_of(Fib2_State) == 128)
#assert(size_of(Fib3_State) == 192)

Fib2_Mat :: [2][2]Zeta10
Fib3_Mat :: [3][3]Zeta10

@(private)
fib2_mat_mul :: proc "contextless" (A, B: Fib2_Mat) -> (C: Fib2_Mat) {
	for i in 0 ..< 2 {
		for j in 0 ..< 2 {
			s := Z10_ZERO
			for k in 0 ..< 2 {
				s = z10_add(s, z10_mul(A[i][k], B[k][j]))
			}
			C[i][j] = s
		}
	}
	return C
}

@(private)
fib2_apply :: proc "contextless" (M: Fib2_Mat, v: Fib2_State) -> (out: Fib2_State) {
	for i in 0 ..< 2 {
		out[i] = z10_add(z10_mul(M[i][0], v[0]), z10_mul(M[i][1], v[1]))
	}
	return out
}

fib2_F_tilde :: proc "contextless" () -> Fib2_Mat {
	return {
		{Z10_INV_PHI, Z10_ONE},
		{Z10_INV_PHI, z10_neg(Z10_INV_PHI)},
	}
}

fib2_gen_mat :: proc "contextless" (gen: i8) -> Fib2_Mat {
	r1 := z10_conj(Z10_R1) if gen < 0 else Z10_R1
	rt := z10_conj(Z10_RT) if gen < 0 else Z10_RT
	R := Fib2_Mat{{r1, Z10_ZERO}, {Z10_ZERO, rt}}
	k := -gen if gen < 0 else gen
	if k == 1 { return R }
	if k == 2 {
		F := fib2_F_tilde()
		return fib2_mat_mul(fib2_mat_mul(F, R), F)
	}
	return {{Z10_ONE, Z10_ZERO}, {Z10_ZERO, Z10_ONE}}
}

fib2_basis :: proc "contextless" (idx: u8) -> (s: Fib2_State) {
	// Basis |0> = |1> has G2[0] = 1 -> norm 1 -> amp = 1.
	// Basis |1> = |tau> has G2[1] = phi -> physical unit state has |amp[1]|^2 * phi = 1 -> not in Z[phi] without scaling,
	// so canonical |1> computational basis is index 0 (exact unit norm 1 in G2!).
	if (idx & 1) == 0 {
		s[0] = Z10_ONE
	} else {
		s[1] = Z10_ONE // metric-norm = phi (unrescaled basis vector)
	}
	return s
}

fib2_braid :: proc "contextless" (s: Fib2_State, gen: i8) -> Fib2_State {
	if gen == 0 { return s }
	return fib2_apply(fib2_gen_mat(gen), s)
}

fib2_apply_word :: proc "contextless" (s: Fib2_State, word: []i8) -> Fib2_State {
	cur := s
	for g in word {
		cur = fib2_braid(cur, g)
	}
	return cur
}

// Exact G2-metric inner norm: |s[0]|^2 + phi * |s[1]|^2 (equals Z10_ONE identically for every braid from |0>!).
fib2_norm_z10 :: proc "contextless" (s: Fib2_State) -> Zeta10 {
	p0 := z10_norm_sq(s[0])
	p1 := z10_mul(Z10_PHI, z10_norm_sq(s[1]))
	return z10_add(p0, p1)
}

// Exact probabilities P(|1>) and P(|tau>) in Z[phi] (for unit-norm state from |0>).
fib2_probs_zphi :: proc "contextless" (s: Fib2_State) -> (p0, p1: ZPhi, ok: bool) {
	z0 := z10_norm_sq(s[0])
	z1 := z10_mul(Z10_PHI, z10_norm_sq(s[1]))
	r0, ok0 := z10_to_zphi(z0)
	r1, ok1 := z10_to_zphi(z1)
	return r0, r1, ok0 && ok1
}

fib2_max_bits :: proc "contextless" (s: Fib2_State) -> u32 {
	b0 := z10_abs_max_bits(s[0])
	b1 := z10_abs_max_bits(s[1])
	return b0 if b0 >= b1 else b1
}

// ---- 4-Anyon Fibonacci Qutrit (tau^4 -> tau, dim = 3, G3 = diag(1, 1, phi)) ----

fib3_gen_mat :: proc "contextless" (gen: i8) -> (M: Fib3_Mat) {
	r1 := z10_conj(Z10_R1) if gen < 0 else Z10_R1
	rt := z10_conj(Z10_RT) if gen < 0 else Z10_RT
	k := -gen if gen < 0 else gen
	switch k {
	case 1:
		M[0][0] = r1; M[1][1] = rt; M[2][2] = rt
	case 2:
		b2 := fib2_gen_mat(2 if gen > 0 else -2)
		M[0][0] = b2[0][0]; M[0][2] = b2[0][1]
		M[1][1] = rt
		M[2][0] = b2[1][0]; M[2][2] = b2[1][1]
	case 3:
		b2 := fib2_gen_mat(2 if gen > 0 else -2)
		M[0][0] = rt
		M[1][1] = b2[0][0]; M[1][2] = b2[0][1]
		M[2][1] = b2[1][0]; M[2][2] = b2[1][1]
	case:
		M[0][0] = Z10_ONE; M[1][1] = Z10_ONE; M[2][2] = Z10_ONE
	}
	return M
}

fib3_mat_mul :: proc "contextless" (A, B: Fib3_Mat) -> (C: Fib3_Mat) {
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			s := Z10_ZERO
			for k in 0 ..< 3 {
				s = z10_add(s, z10_mul(A[i][k], B[k][j]))
			}
			C[i][j] = s
		}
	}
	return C
}

fib3_apply :: proc "contextless" (M: Fib3_Mat, v: Fib3_State) -> (out: Fib3_State) {
	for i in 0 ..< 3 {
		s := Z10_ZERO
		for j in 0 ..< 3 {
			s = z10_add(s, z10_mul(M[i][j], v[j]))
		}
		out[i] = s
	}
	return out
}

fib3_basis :: proc "contextless" (idx: u8) -> (s: Fib3_State) {
	// Basis |0> = |1,tau> (G3=1), |1> = |tau,1> (G3=1, leakage!), |2> = |tau,tau> (G3=phi)
	if idx < 3 { s[idx] = Z10_ONE }
	return s
}

fib3_braid :: proc "contextless" (s: Fib3_State, gen: i8) -> Fib3_State {
	if gen == 0 { return s }
	return fib3_apply(fib3_gen_mat(gen), s)
}

fib3_apply_word :: proc "contextless" (s: Fib3_State, word: []i8) -> Fib3_State {
	cur := s
	for g in word {
		cur = fib3_braid(cur, g)
	}
	return cur
}

// Exact G3-metric norm: |s[0]|^2 + |s[1]|^2 + phi * |s[2]|^2 (equals Z10_ONE for any braid from |0> or |1>).
fib3_norm_z10 :: proc "contextless" (s: Fib3_State) -> Zeta10 {
	p0 := z10_norm_sq(s[0])
	p1 := z10_norm_sq(s[1])
	p2 := z10_mul(Z10_PHI, z10_norm_sq(s[2]))
	return z10_add(z10_add(p0, p1), p2)
}

// Exact probabilities (p0=|1,tau>, p1=|tau,1> leakage, p2=|tau,tau>) in ppm (0..1_000_000).
fib3_probs_ppm :: proc "contextless" (s: Fib3_State) -> (ppm: [3]u32, exact_unit: bool) {
	exact_unit = (fib3_norm_z10(s) == Z10_ONE)
	r0, _ := z10_to_zphi(z10_norm_sq(s[0]))
	r1, _ := z10_to_zphi(z10_norm_sq(s[1]))
	r2, _ := z10_to_zphi(z10_mul(Z10_PHI, z10_norm_sq(s[2])))
	ppm[0] = zphi_to_ppm(r0)
	ppm[1] = zphi_to_ppm(r1)
	ppm[2] = zphi_to_ppm(r2)
	return ppm, exact_unit
}

// ---- Exact Zero-Float Short-Braid Gate Synthesis over Fib2 ----
// Exhaustively searches reduced braid words of length <= max_len (alphabet {+1, -1, +2, -2} with no immediate
// inverse cancellation and no redundant powers > 5 since B1^10 = I) to find:
//   - Best topological NOT gate (maximizing P(|0> -> |tau>))
//   - Best topological Hadamard-like 50/50 split (minimizing |P(|0>) - 500_000 ppm|)
//   - Number of distinct P(|0>) ppm buckets reached (showing dense non-Clifford coverage vs Ising's 3 buckets {0, 500k, 1M}!)

Fib_Synth_Result :: struct {
	not_word:         [12]i8,
	not_len:          u8,
	not_p_tau_ppm:    u32,
	had_word:         [12]i8,
	had_len:          u8,
	had_p0_ppm:       u32,
	had_err_ppm:      u32,
	words_evaluated:  u64,
	distinct_ppm_bins: u32, // distinct 1000-ppm (0.1%) bins hit in [0, 1000]
}

@(private)
fib2_synth_dfs :: proc "contextless" (
	cur:        Fib2_State,
	gens:       [4]Fib2_Mat,
	depth:      u8,
	max_depth:  u8,
	last_g:     i8,
	word:       ^[12]i8,
	bins:       ^[1001]bool,
	res:        ^Fib_Synth_Result,
) {
	if depth > 0 {
		res.words_evaluated += 1
		p0, p1, ok := fib2_probs_zphi(cur)
		if ok {
			p0_ppm := zphi_to_ppm(p0)
			p1_ppm := zphi_to_ppm(p1)
			bin := p0_ppm / 1000
			if bin <= 1000 && !bins[bin] {
				bins[bin] = true
				res.distinct_ppm_bins += 1
			}
			if p1_ppm > res.not_p_tau_ppm {
				res.not_p_tau_ppm = p1_ppm
				res.not_len = depth
				res.not_word = word^
			}
			err := p0_ppm - 500_000 if p0_ppm >= 500_000 else 500_000 - p0_ppm
			if err < res.had_err_ppm {
				res.had_err_ppm = err
				res.had_p0_ppm = p0_ppm
				res.had_len = depth
				res.had_word = word^
			}
		}
	}
	if depth == max_depth { return }

	alph := [4]i8{1, -1, 2, -2}
	for idx in 0 ..< 4 {
		g := alph[idx]
		// Skip trivial free-group inverse cancellation AND B1 at depth 0 (global phase on |0>!)
		if depth == 0 && (g == 1 || g == -1) { continue }
		if last_g != 0 && g == -last_g { continue }
		word[depth] = g
		nxt := fib2_apply(gens[idx], cur)
		fib2_synth_dfs(nxt, gens, depth + 1, max_depth, g, word, bins, res)
	}
}

fib2_synthesize_gates :: proc "contextless" (max_depth: u8) -> (res: Fib_Synth_Result) {
	md := max_depth
	if md > 12 { md = 12 }
	res.had_err_ppm = 1_000_000
	gens := [4]Fib2_Mat{
		fib2_gen_mat(1),
		fib2_gen_mat(-1),
		fib2_gen_mat(2),
		fib2_gen_mat(-2),
	}
	word: [12]i8
	bins: [1001]bool
	fib2_synth_dfs(fib2_basis(0), gens, 0, md, 0, &word, &bins, &res)
	return res
}
