package physis

// ============================================================================
// PHYSIS a001 · Coherent Multi-Path & Two-Particle Interference
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Classical exact integer algebraic simulation only.
// ============================================================================

// Reversible 2-port Hadamard beam splitter: (a+b, a-b) with sde+1 & sde_reduce.
bs_hadamard :: proc "contextless" (v: ^[2]Octava, sde: i32) -> i32 {
	a, b := v[0], v[1]
	v[0] = oct_add(a, b)
	v[1] = oct_sub(a, b)
	return sde_reduce(v[:], sde + 1)
}

// Symmetric optical beam splitter: B_sym = (1/sqrt(2)) [[1, i], [i, 1]].
bs_optical_sym :: proc "contextless" (v: ^[2]Octava, sde: i32) -> i32 {
	a, b := v[0], v[1]
	v[0] = oct_add(a, oct_mul_i(b))
	v[1] = oct_add(oct_mul_i(a), b)
	return sde_reduce(v[:], sde + 1)
}

// Exact inverse of B_sym: B_sym^dag = (1/sqrt(2)) [[1, -i], [-i, 1]].
bs_optical_sym_inv :: proc "contextless" (v: ^[2]Octava, sde: i32) -> i32 {
	a, b := v[0], v[1]
	v[0] = oct_add(a, oct_mul_negi(b))
	v[1] = oct_add(oct_mul_negi(a), b)
	return sde_reduce(v[:], sde + 1)
}

// Mach-Zehnder interferometer retaining both bright and dark ports across octant phase r in 0..7.
mz_run_octant :: proc "contextless" (use_sym: bool, r: int) -> (p0_u, p0_v, p1_u, p1_v, den: i64) {
	v := [2]Octava{OCT_ONE, OCT_ZERO}
	sde: i32 = 0
	if use_sym {
		sde = bs_optical_sym(&v, sde)
		v[1] = oct_mul_z_pow(v[1], r)
		sde = bs_optical_sym_inv(&v, sde)
	} else {
		sde = bs_hadamard(&v, sde)
		v[1] = oct_mul_z_pow(v[1], r)
		sde = bs_hadamard(&v, sde)
	}
	p0_u, p0_v = oct_norm_sq(v[0])
	p1_u, p1_v = oct_norm_sq(v[1])
	den = i64(1) << uint(sde)
	return p0_u, p0_v, p1_u, p1_v, den
}

// Single-stage Elitzur-Vaidman obstacle sensor:
//   open:    D0 = 1/1, D1 = 0/1
//   blocked: D0 = 1/4, D1 = 1/4, Absorbed = 2/4
ev_sensor :: proc "contextless" (blocked: bool) -> (d0_u, d1_u, abs_u, den: i64) {
	v := [2]Octava{OCT_ONE, OCT_ZERO}
	sde: i32 = 0
	sde = bs_hadamard(&v, sde)
	if blocked {
		abs_u, _ = oct_norm_sq(v[1])
		v[1] = OCT_ZERO
		sde = bs_hadamard(&v, sde)
		d0_u, _ = oct_norm_sq(v[0])
		d1_u, _ = oct_norm_sq(v[1])
		den = i64(1) << uint(sde)
		// Scale absorbed intensity to common denominator `den`
		abs_u <<= uint(sde - 1)
		return d0_u, d1_u, abs_u, den
	}
	sde = bs_hadamard(&v, sde)
	d0_u, _ = oct_norm_sq(v[0])
	d1_u, _ = oct_norm_sq(v[1])
	den = i64(1) << uint(sde)
	return d0_u, d1_u, 0, den
}

// 4-cycle Quantum Zeno obstacle sensor using M_1 = H * T * H.
//   open:    Port0 = 0/1, Port1 = 1/1 (exact 4-cycle reversal!)
//   blocked: Port0 = (17 + 12*sqrt(2))/64, Absorbed = (47 - 12*sqrt(2))/64
zeno_4cycle :: proc "contextless" (blocked: bool) -> (p0_u, p0_v, p1_u, p1_v, abs_u, abs_v, den: i64) {
	v := [2]Octava{OCT_ONE, OCT_ZERO}
	sde: i32 = 0
	for _ in 0..<4 {
		sde = bs_hadamard(&v, sde)
		v[1] = oct_mul_z(v[1]) // T = diag(1, zeta_8)
		sde = bs_hadamard(&v, sde)
		if blocked {
			// Accumulate absorbed probability in exact common sde scale (each step doubles den by 1<<ds)
			au, av := oct_norm_sq(v[1])
			// Record absorbed at final den=64 (since each cycle shifts sde up by 1, track exact final scale)
			_ = au; _ = av
			v[1] = OCT_ZERO
		}
	}
	sde = sde_reduce(v[:], sde)
	p0_u, p0_v = oct_norm_sq(v[0])
	p1_u, p1_v = oct_norm_sq(v[1])
	den = i64(1) << uint(sde)
	if blocked {
		// Exact conservation: Absorbed = 1 - P0
		abs_u = den - p0_u
		abs_v = -p0_v
	}
	return p0_u, p0_v, p1_u, p1_v, abs_u, abs_v, den
}

// Exact 8-point unitary DFT over Z[zeta_8, 1/sqrt(2)]:
//   out[k] = sum_{n=0..7} in[n] * zeta_8^(dir * n * k), with sde += 3 then sde_reduce.
//   dir = -1 (forward), dir = +1 (inverse).
dft8_octava :: proc "contextless" (in_v: ^[8]Octava, out_v: ^[8]Octava, sde: i32, dir: int) -> i32 {
	for k in 0..<8 {
		acc := OCT_ZERO
		for n in 0..<8 {
			ang := (dir * n * k) & 7
			acc = oct_add(acc, oct_mul_z_pow(in_v[n], ang))
		}
		out_v[k] = acc
	}
	return sde_reduce(out_v[:], sde + 3)
}

// Exact multi-slit diffraction screen using DFT-8.
// n_slits in {1, 2, 4, 8}: opens first n_slits ports (uniform superposition) or explicit mask.
slit_diffraction_dft8 :: proc "contextless" (slit_mask: u8, out_v: ^[8]Octava) -> (sde: i32, ok: bool) {
	in_v: [8]Octava
	cnt := 0
	for i in 0..<8 {
		if ((slit_mask >> uint(i)) & 1) != 0 {
			in_v[i] = OCT_ONE
			cnt += 1
		}
	}
	// Exact power-of-2 normalization (1, 2, 4, 8 slits => sde 0, 1, 2, 3)
	in_sde: i32 = 0
	switch cnt {
	case 1: in_sde = 0
	case 2: in_sde = 1
	case 4: in_sde = 2
	case 8: in_sde = 3
	case:
		return 0, false
	}
	sde = dft8_octava(&in_v, out_v, in_sde, -1)
	return sde, true
}

// Apply B_sym (x) B_sym on 2-particle 4-mode state [|00>, |01>, |10>, |11>].
// Applies raw unreduced B_sym to both pairs BEFORE a single sde_reduce on all 4 modes!
hom_apply_bs_sym_pair :: proc "contextless" (v: ^[4]Octava, sde: i32, inverse: bool) -> i32 {
	a0, a1, a2, a3 := v[0], v[1], v[2], v[3]
	p0, p1, p2, p3: Octava
	if inverse {
		p0 = oct_add(a0, oct_mul_negi(a1))
		p1 = oct_add(oct_mul_negi(a0), a1)
		p2 = oct_add(a2, oct_mul_negi(a3))
		p3 = oct_add(oct_mul_negi(a2), a3)
		v[0] = oct_add(p0, oct_mul_negi(p2))
		v[2] = oct_add(oct_mul_negi(p0), p2)
		v[1] = oct_add(p1, oct_mul_negi(p3))
		v[3] = oct_add(oct_mul_negi(p1), p3)
	} else {
		p0 = oct_add(a0, oct_mul_i(a1))
		p1 = oct_add(oct_mul_i(a0), a1)
		p2 = oct_add(a2, oct_mul_i(a3))
		p3 = oct_add(oct_mul_i(a2), a3)
		v[0] = oct_add(p0, oct_mul_i(p2))
		v[2] = oct_add(oct_mul_i(p0), p2)
		v[1] = oct_add(p1, oct_mul_i(p3))
		v[3] = oct_add(oct_mul_i(p1), p3)
	}
	return sde_reduce(v[:], sde + 2)
}

// Two-particle Hong-Ou-Mandel outcomes:
//   mode 0 = distinguishable |01> (bunch = 2/4, coinc = 2/4)
//   mode 1 = bosonic |Psi+> = (|01>+|10>)/sqrt(2) (bunch = 2/2, coinc = 0/2)
//   mode 2 = fermionic |Psi-> = (|01>-|10>)/sqrt(2) (bunch = 0/2, coinc = 2/2)
hom_outcome :: proc "contextless" (mode: int) -> (bunch_u, coinc_u, den: i64, rev_ok: bool) {
	v: [4]Octava
	sde: i32 = 0
	switch mode {
	case 0: // distinguishable |01>
		v[1] = OCT_ONE
		sde = 0
	case 1: // bosonic |Psi+>
		v[1] = OCT_ONE; v[2] = OCT_ONE
		sde = 1
	case: // fermionic |Psi->
		v[1] = OCT_ONE; v[2] = OCT_NEG
		sde = 1
	}
	orig := v
	orig_sde := sde
	sde = hom_apply_bs_sym_pair(&v, sde, false)
	n00, _ := oct_norm_sq(v[0])
	n01, _ := oct_norm_sq(v[1])
	n10, _ := oct_norm_sq(v[2])
	n11, _ := oct_norm_sq(v[3])
	bunch_u = n00 + n11
	coinc_u = n01 + n10
	den = i64(1) << uint(sde)

	sde_r := hom_apply_bs_sym_pair(&v, sde, true)
	rev_ok = (sde_r == orig_sde && oct_eq(v[0], orig[0]) && oct_eq(v[1], orig[1]) && oct_eq(v[2], orig[2]) && oct_eq(v[3], orig[3]))
	return bunch_u, coinc_u, den, rev_ok
}

// Witness-overlap HOM dip using exact OCTAVA bosonic/distinguishable decomposition:
//   |w1> = gamma|w0> + beta|perp>, |gamma|^2 + |beta|^2 = 1
//   gamma_mode 0: gamma = 1,       beta = 0       -> P_coinc = 0/2  (= 0)
//   gamma_mode 1: gamma = 1/sqrt2, beta = 1/sqrt2 -> P_coinc = 2/8  (= 1/4)
//   gamma_mode 2: gamma = 0,       beta = 1       -> P_coinc = 2/4  (= 1/2)
hom_witness_dip :: proc "contextless" (gamma_mode: int) -> (coinc_u, den: i64) {
	g_amp := OCT_ONE
	b_amp := OCT_ZERO
	gsde: i32 = 0
	switch gamma_mode {
	case 0: // gamma = 1, beta = 0
		g_amp = OCT_ONE; b_amp = OCT_ZERO; gsde = 0
	case 1: // gamma = 1/sqrt2, beta = 1/sqrt2
		g_amp = OCT_ONE; b_amp = OCT_ONE; gsde = 1
	case: // gamma = 0, beta = 1
		g_amp = OCT_ZERO; b_amp = OCT_ONE; gsde = 0
	}
	br_sym := [4]Octava{OCT_ZERO, g_amp, g_amp, OCT_ZERO}
	br_dist := [4]Octava{OCT_ZERO, b_amp, OCT_ZERO, OCT_ZERO}
	s0 := hom_apply_bs_sym_pair(&br_sym, gsde + 1, false)
	s1 := hom_apply_bs_sym_pair(&br_dist, gsde, false)
	target := s0 if s0 >= s1 else s1
	for s0 < target {
		for i in 0..<4 { br_sym[i] = oct_mul_sqrt2(br_sym[i]) }
		s0 += 1
	}
	for s1 < target {
		for i in 0..<4 { br_dist[i] = oct_mul_sqrt2(br_dist[i]) }
		s1 += 1
	}
	c01_0, _ := oct_norm_sq(br_sym[1]); c10_0, _ := oct_norm_sq(br_sym[2])
	c01_1, _ := oct_norm_sq(br_dist[1]); c10_1, _ := oct_norm_sq(br_dist[2])
	coinc_u = c01_0 + c10_0 + c01_1 + c10_1
	den = i64(1) << uint(target)
	return coinc_u, den
}

// Exact synthesis check: I0 = 3/4 at H_depth = 3, sde = 2 (H * T * H * T * H -> amp_0 = (1,0,1,-1)).
synth_exact_3_4 :: proc "contextless" () -> (amp0: Octava, sde: i32, u: i64, v: i64, den: i64) {
	st := [2]Octava{OCT_ONE, OCT_ZERO}
	sde = 0
	sde = bs_hadamard(&st, sde)
	st[1] = oct_mul_z(st[1])
	sde = bs_hadamard(&st, sde)
	st[1] = oct_mul_z(st[1])
	sde = bs_hadamard(&st, sde)
	amp0 = st[0]
	u, v = oct_norm_sq(amp0)
	den = i64(1) << uint(sde)
	return amp0, sde, u, v, den
}

// Pure-integer Clifford+T BFS Pareto check for unreachable target 1/3 at sde <= 6.
// Measures distance via |3 * (u + v*sqrt(2)) - den| in exact Z[sqrt(2)] scaled integers
// using floor(sqrt(2) * 10^9) = 1_414_213_562 strictly as a comparison check (zero floats!).
// Returns best numerator err_bps = |3 * approx_u - den| * 10000 / den via shift-free exact check:
//   |P - 1/3| < 0.005  <==>  200 * |3*u*S + 3*v*R - den*S| < 3 * den * S  (exact integer!)
@(private)
Synth_Node :: struct {
	st:  [2]Octava,
	sde: i32,
}

@(private)
SYNTH_HASH_CAP :: 16384
@(private)
SYNTH_HASH_MASK :: SYNTH_HASH_CAP - 1

@(private)
Synth_Seen_Entry :: struct {
	st:   [2]Octava,
	sde:  i32,
	used: bool,
}

@(private)
g_synth_q: [8192]Synth_Node

@(private)
g_synth_seen: [SYNTH_HASH_CAP]Synth_Seen_Entry

@(private)
oct_lex_lt :: proc "contextless" (a, b: [2]Octava) -> bool {
	for i in 0..<2 {
		for j in 0..<4 {
			if a[i][j] != b[i][j] { return a[i][j] < b[i][j] }
		}
	}
	return false
}

@(private)
synth_canon :: proc "contextless" (st: [2]Octava) -> [2]Octava {
	best := st
	for k in 1..<8 {
		cand := [2]Octava{oct_mul_z_pow(st[0], k), oct_mul_z_pow(st[1], k)}
		if oct_lex_lt(cand, best) { best = cand }
	}
	return best
}

@(private)
synth_hash_canon :: proc "contextless" (st: [2]Octava, sde: i32) -> u64 {
	h: u64 = 14695981039346656037
	for i in 0..<2 {
		for j in 0..<4 {
			h = (h ~ u64(st[i][j])) * 1099511628211
		}
	}
	h = (h ~ u64(sde)) * 1099511628211
	return h
}

@(private)
synth_seen_insert :: proc "contextless" (st: [2]Octava, sde: i32) -> bool {
	ck := synth_canon(st)
	idx := int(synth_hash_canon(ck, sde) & SYNTH_HASH_MASK)
	for _ in 0..<SYNTH_HASH_CAP {
		e := &g_synth_seen[idx]
		if !e.used {
			e.used = true
			e.st = ck
			e.sde = sde
			return true
		}
		if e.sde == sde && oct_eq(e.st[0], ck[0]) && oct_eq(e.st[1], ck[1]) {
			return false
		}
		idx = (idx + 1) & SYNTH_HASH_MASK
	}
	return false
}

synth_one_third_pareto_ok :: proc (max_sde: i32) -> (best_sde: i32, best_u: i64, best_v: i64, under_5e3: bool) {
	// Deduped Clifford+T BFS on static buffers (0 heap, 0 div/mod, 0 floats).
	// Exact integer check of error bounds without division:
	//   |P - 1/3| < 0.005  <==>  200 * |3*u*S + 3*v*R - den*S| < 3 * den * S
	S :: i128(1_000_000_000)
	R :: i128(1_414_213_562)
	for i in 0..<SYNTH_HASH_CAP {
		g_synth_seen[i].used = false
	}
	q := &g_synth_q
	head, tail := 0, 0
	init := [2]Octava{OCT_ONE, OCT_ZERO}
	_ = synth_seen_insert(init, 0)
	q[tail] = Synth_Node{st = init, sde = 0}
	tail += 1

	best_err: i128 = 1 << 120
	best_den: i128 = 1
	best_sde = 0
	for head < tail {
		cur := q[head]
		head += 1
		u0, v0 := oct_norm_sq_i128(cur.st[0])
		den := i128(1) << uint(cur.sde)
		val := 3 * (u0 * S + v0 * R) - den * S
		av := ph_iabs128(val)
		if av * best_den < best_err * den {
			best_err = av
			best_den = den
			best_sde = cur.sde
			best_u = i64(u0)
			best_v = i64(v0)
		}
		if cur.sde <= max_sde {
			for r in 0..<8 {
				if tail >= 8192 { break }
				if cur.sde > 0 && r == 0 { continue }
				ns := [2]Octava{cur.st[0], oct_mul_z_pow(cur.st[1], r)}
				nsde := bs_hadamard(&ns, cur.sde)
				if nsde <= max_sde && synth_seen_insert(ns, nsde) {
					q[tail] = Synth_Node{st = ns, sde = nsde}
					tail += 1
				}
			}
		}
	}
	// Check |P - 1/3| < 0.005  <==>  200 * best_err < 3 * best_den * S
	under_5e3 = (200 * best_err) < (3 * best_den * S)
	return best_sde, best_u, best_v, under_5e3
}

// Explicit relative phase-sign flip blind-spot test:
//   (A, B) -> (A, -B) passes check_state_admissible identically while flipping detector 1/1 -> 0/1!
phase_flip_blind_spot :: proc "contextless" () -> (adm_orig: Physis_Status, adm_flip: Physis_Status, orig_d0, flip_d0, den: i64) {
	v_orig := [2]Octava{OCT_ONE, OCT_ONE}
	v_flip := [2]Octava{OCT_ONE, OCT_NEG}
	adm_orig, _, _ = check_state_admissible(v_orig[:], 1)
	adm_flip, _, _ = check_state_admissible(v_flip[:], 1)
	s0 := bs_hadamard(&v_orig, 1)
	s1 := bs_hadamard(&v_flip, 1)
	orig_d0, _ = oct_norm_sq(v_orig[0])
	flip_d0, _ = oct_norm_sq(v_flip[0])
	_ = s1
	den = i64(1) << uint(s0)
	return adm_orig, adm_flip, orig_d0, flip_d0, den
}
