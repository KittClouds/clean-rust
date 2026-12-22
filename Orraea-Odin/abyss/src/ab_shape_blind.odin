package abyss

// ── AB-04 · Shape-Blind Interventional Delta_e(p) Recovery (0 Shape Metadata!) ──
// Zero floats. Raw 1D u16 buffers: buf1 (128 words = hidden 16 x 8), buf2 (64 words = 4 x 16).
// Recovers (16x8, 4x16) and opposite-sign pairing strictly from 2 scaling probes!
// Also logs honest negative control: Passive 1D Autocorrelation fails cleanly.

AB4_Report :: struct {
	rec_w1:                int, // 8
	rec_h1:                int, // 16
	rec_w2:                int, // 16
	rec_h2:                int, // 4
	paired_ok_cnt:         int, // 16 / 16
	exact_ok:              bool,
	passive_best_lag:      int,
	passive_lag8_score:    i32,
	passive_max_score:     i32,
	passive_picked_8:      bool,
}

@(private)
ab_gcd :: #force_inline proc "contextless" (a_in, b_in: int) -> int {
	a := -a_in if a_in < 0 else a_in
	b := -b_in if b_in < 0 else b_in
	for b != 0 { t := a % b; a = b; b = t }
	return a
}

// Generic 1D raw buffer generator for (H x W) buf1 & (O x H) buf2, with optional zero-pruned sparsity!
ab4_gen_raw_1d :: proc "contextless" (
	seed: u64, h_dim, w_dim, o_dim: int, sparsity_pct: int, single_probe_collide: bool,
	b1_0, b1_a, b1_b: []u16, b2_0, b2_a, b2_b: []u16,
) {
	rng := ab_rng_init(seed)
	// 16 distinct 2-probe exponent-delta pairs (alpha_k, beta_k)
	al := [16]int{1, 2, 3, -1, -2, -3, 1, 2, 3, -1, -2, -3, 1, 2, -1, -2}
	bt := [16]int{1, 1, 1,  1,  1,  1, 2, 2, 2,  2,  2,  2, 3, 3,  3,  3}
	if single_probe_collide {
		// Force adjacent neurons 0 & 1 to collide on alpha (probe a)!
		al[1] = al[0]; al[5] = al[4]
	}
	for k in 0..<h_dim {
		for c in 0..<w_dim {
			idx := k * w_dim + c
			if sparsity_pct > 0 && ab_rng_range(&rng, 100) < sparsity_pct {
				b1_0[idx] = 0; b1_a[idx] = 0; b1_b[idx] = 0
			} else {
				w := bf16_encode(u8(ab_rng_range(&rng, 2)), 122 + ab_rng_range(&rng, 6), 128 + ab_rng_range(&rng, 128))
				b1_0[idx] = w
				b1_a[idx] = bf16_scale_pow2(w, al[k % 16])
				b1_b[idx] = bf16_scale_pow2(w, bt[k % 16])
			}
		}
	}
	for o in 0..<o_dim {
		for k in 0..<h_dim {
			idx := o * h_dim + k
			if sparsity_pct > 0 && ab_rng_range(&rng, 100) < sparsity_pct {
				b2_0[idx] = 0; b2_a[idx] = 0; b2_b[idx] = 0
			} else {
				w := bf16_encode(u8(ab_rng_range(&rng, 2)), 122 + ab_rng_range(&rng, 6), 128 + ab_rng_range(&rng, 128))
				b2_0[idx] = w
				b2_a[idx] = bf16_scale_pow2(w, -al[k % 16])
				b2_b[idx] = bf16_scale_pow2(w, -bt[k % 16])
			}
		}
	}
}

// Strict run-length GCD (AB-04 base, breaks if dead/zero entries split runs!)
ab4_recover_strict :: proc "contextless" (
	b1_0, b1_a, b1_b: []u16, b2_0, b2_a, b2_b: []u16,
) -> (w1, h1, w2, h2, paired_ok: int) {
	n1 := len(b1_0); n2 := len(b2_0)
	s1a: [256]i16; s1b: [256]i16
	for p in 0..<n1 {
		s1a[p] = i16(bf16_decode(b1_a[p]).exp) - i16(bf16_decode(b1_0[p]).exp)
		s1b[p] = i16(bf16_decode(b1_b[p]).exp) - i16(bf16_decode(b1_0[p]).exp)
	}
	// Run-length GCD on buf1
	g := 0; run := 1
	for p := 1; p < n1; p += 1 {
		if s1a[p] == s1a[p-1] && s1b[p] == s1b[p-1] { run += 1 }
		else { g = ab_gcd(g, run); run = 1 }
	}
	g = ab_gcd(g, run)
	w1 = g
	h1 = (n1 / w1) if w1 > 0 else 0

	// Smallest exact period dividing n2 on buf2
	s2a: [256]i16; s2b: [256]i16
	for p in 0..<n2 {
		s2a[p] = i16(bf16_decode(b2_a[p]).exp) - i16(bf16_decode(b2_0[p]).exp)
		s2b[p] = i16(bf16_decode(b2_b[p]).exp) - i16(bf16_decode(b2_0[p]).exp)
	}
	for per := 1; per <= n2; per += 1 {
		if n2 % per != 0 do continue
		ok := true
		for p in 0..<n2 {
			if s2a[p] != s2a[p % per] || s2b[p] != s2b[p % per] { ok = false; break }
		}
		if ok { w2 = per; break }
	}
	h2 = (n2 / w2) if w2 > 0 else 0

	if w1 > 0 && w2 == h1 {
		for k in 0..<h1 {
			if s1a[k * w1] == -s2a[k] && s1b[k * w1] == -s2b[k] { paired_ok += 1 }
		}
	}
	return
}

// Arena A hillclimb: zero-tolerant wildcard-masked transition-boundary GCD + masked period finder!
ab4_recover_zero_tolerant :: proc "contextless" (
	b1_0, b1_a, b1_b: []u16, b2_0, b2_a, b2_b: []u16, use_two_probes: bool,
) -> (w1, h1, w2, h2, paired_ok: int) {
	n1 := len(b1_0); n2 := len(b2_0)
	s1a: [256]i16; s1b: [256]i16; v1: [256]bool
	for p in 0..<n1 {
		d0 := bf16_decode(b1_0[p])
		if d0.exp != 0 {
			v1[p] = true
			s1a[p] = i16(bf16_decode(b1_a[p]).exp) - i16(d0.exp)
			s1b[p] = (i16(bf16_decode(b1_b[p]).exp) - i16(d0.exp)) if use_two_probes else 0
		}
	}
	// Find valid transition gaps: exact smallest w1 dividing n1 such that ALL valid entries inside
	// each block [k*w1 .. (k+1)*w1 - 1] share the same (s1a, s1b) signature!
	for cand := 1; cand <= n1; cand += 1 {
		if n1 % cand != 0 do continue
		ok := true
		for k := 0; k < n1 / cand && ok; k += 1 {
			have := false; ra: i16 = 0; rb: i16 = 0
			for c in 0..<cand {
				p := k * cand + c
				if !v1[p] do continue
				if !have { ra = s1a[p]; rb = s1b[p]; have = true }
				else if s1a[p] != ra || s1b[p] != rb { ok = false; break }
			}
		}
		if ok {
			// Pick LARGEST divisor consistent with all block homogeneity checks!
			w1 = cand
		}
	}
	// Wait: the largest divisor that preserves homogeneity is actually the TRUE block width (if all rows homogeneous,
	// divisors 1,2,4,8 are homogeneous, whereas 16 mixes two rows -> NOT homogeneous)!
	h1 = (n1 / w1) if w1 > 0 else 0

	// Masked period finder on buf2: smallest period dividing n2 where all valid entries in each residue class agree!
	s2a: [256]i16; s2b: [256]i16; v2: [256]bool
	for p in 0..<n2 {
		d0 := bf16_decode(b2_0[p])
		if d0.exp != 0 {
			v2[p] = true
			s2a[p] = i16(bf16_decode(b2_a[p]).exp) - i16(d0.exp)
			s2b[p] = (i16(bf16_decode(b2_b[p]).exp) - i16(d0.exp)) if use_two_probes else 0
		}
	}
	for per := 1; per <= n2; per += 1 {
		if n2 % per != 0 do continue
		ok := true
		for r := 0; r < per && ok; r += 1 {
			have := false; ra: i16 = 0; rb: i16 = 0
			for p := r; p < n2; p += per {
				if !v2[p] do continue
				if !have { ra = s2a[p]; rb = s2b[p]; have = true }
				else if s2a[p] != ra || s2b[p] != rb { ok = false; break }
			}
		}
		if ok { w2 = per; break }
	}
	h2 = (n2 / w2) if w2 > 0 else 0

	if w1 > 0 && w2 == h1 {
		for k in 0..<h1 {
			// Find any valid representative in row k of buf1 & col k of buf2
			f1 := false; a1: i16 = 0; b1: i16 = 0
			for c in 0..<w1 { p := k * w1 + c; if v1[p] { a1 = s1a[p]; b1 = s1b[p]; f1 = true; break } }
			f2 := false; a2: i16 = 0; b2: i16 = 0
			for o in 0..<h2 { p := o * w2 + k; if v2[p] { a2 = s2a[p]; b2 = s2b[p]; f2 = true; break } }
			if f1 && f2 && a1 == -a2 && b1 == -b2 { paired_ok += 1 }
		}
	}
	return
}

ab4_run_all :: proc "contextless" () -> (rep: AB4_Report) {
	b1_0, b1_a, b1_b: [128]u16
	b2_0, b2_a, b2_b: [64]u16
	ab4_gen_raw_1d(840001, 16, 8, 4, 0, false, b1_0[:], b1_a[:], b1_b[:], b2_0[:], b2_a[:], b2_b[:])
	rep.rec_w1, rep.rec_h1, rep.rec_w2, rep.rec_h2, rep.paired_ok_cnt =
		ab4_recover_strict(b1_0[:], b1_a[:], b1_b[:], b2_0[:], b2_a[:], b2_b[:])
	rep.exact_ok = (rep.rec_w1 == 8 && rep.rec_h1 == 16 && rep.rec_w2 == 16 && rep.rec_h2 == 4 && rep.paired_ok_cnt == 16)

	// Negative control: Passive 1D autocorrelation on raw buf1 exponents (lags 1..32)!
	ex: [128]i32
	for p in 0..<128 { ex[p] = i32(bf16_decode(b1_0[p]).exp) - 125 }
	best_lag := 1; best_sc: i32 = -1_000_000
	for lag := 1; lag <= 32; lag += 1 {
		sc: i32 = 0
		for p in 0..<(128 - lag) { sc += ex[p] * ex[p + lag] }
		if lag == 8 do rep.passive_lag8_score = sc
		if sc > best_sc { best_sc = sc; best_lag = lag }
	}
	rep.passive_best_lag = best_lag
	rep.passive_max_score = best_sc
	rep.passive_picked_8 = (best_lag == 8)
	return rep
}
