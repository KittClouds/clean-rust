package copy_wheel_ocellus

import "core:math/bits"

// ============================================================================
// Blade 2: 3-of-4 Prime CRT Berlekamp-Massey + u128-Safe Wang Euclidean
// Rational Reconstruction + Zero-Trust Full-Stream Checked i128 Verifier.
// Zero floats, zero heap allocations.
// ============================================================================

@(private)
u128_bit_len :: proc "contextless" (x: u128) -> u16 {
	if x == 0 {
		return 0
	}
	hi := u64(x >> 64)
	if hi != 0 {
		return u16(128 - bits.count_leading_zeros(hi))
	}
	return u16(64 - bits.count_leading_zeros(u64(x)))
}

@(private)
isqrt_u128 :: proc "contextless" (n: u128) -> u128 {
	if n == 0 {
		return 0
	}
	// Exact integer sqrt via Newton's method (starting cleanly from 1 << ((bits+1)/2)).
	bl := u128_bit_len(n)
	x := u128(1) << uint((bl + 1) / 2)
	for {
		y := (x + n / x) >> 1
		if y >= x {
			return x
		}
		x = y
	}
}

@(private)
gcd_u128 :: proc "contextless" (a, b: u128) -> u128 {
	x := a
	y := b
	for y != 0 {
		t := x % y
		x = y
		y = t
	}
	return x
}

@(private)
lcm_u128 :: proc "contextless" (a, b: u128) -> (u128, bool) {
	if a == 0 || b == 0 {
		return 0, true
	}
	g := gcd_u128(a, b)
	q := a / g
	if q > max(u128) / b {
		return 0, false
	}
	return q * b, true
}

@(private)
abs_i128 :: #force_inline proc "contextless" (x: i128) -> (u128, bool) {
	if x == min(i128) {
		return 0, false
	}
	return u128(-x) if (x < 0) else u128(x), true
}

@(private)
mul_checked_i128 :: proc "contextless" (a, b: i128) -> (i128, bool) {
	if a == 0 || b == 0 {
		return 0, true
	}
	ua, oka := abs_i128(a)
	ub, okb := abs_i128(b)
	if !oka || !okb {
		return 0, false
	}
	if ua > u128(max(i128)) / ub {
		return 0, false
	}
	prod := i128(ua * ub)
	if (a < 0) != (b < 0) {
		return -prod, true
	}
	return prod, true
}

@(private)
add_checked_i128 :: proc "contextless" (a, b: i128) -> (i128, bool) {
	if b > 0 && a > max(i128) - b {
		return 0, false
	}
	if b < 0 && a < min(i128) - b {
		return 0, false
	}
	return a + b, true
}

// u128-safe 3-prime CRT combiner. Tracks peak intermediate bit-width (<= 93 bits).
crt_combine_3 :: proc "contextless" (rems: [3]u64, mods: [3]u64) -> (x: u128, m_prod: u128, max_bits: u16) {
	x = 0
	m_prod = 1
	for i in 0 ..< 3 {
		p := u128(mods[i])
		r := u128(rems[i]) % p
		x_mod := x % p
		diff := (r + p - x_mod) % p
		m_inv := u128(pow_mod_u64(u64(m_prod % p), mods[i] - 2, mods[i]))
		k := (diff * m_inv) % p
		term := m_prod * k
		if b := u128_bit_len(term); b > max_bits {
			max_bits = b
		}
		if b := u128_bit_len(x + term); b > max_bits {
			max_bits = b
		}
		if b := u128_bit_len(m_prod * p); b > max_bits {
			max_bits = b
		}
		x += term
		m_prod *= p
	}
	return x, m_prod, max_bits
}

// Wang's exact Euclidean rational reconstruction: find u / v == a (mod m_prod)
// with |u|, v <= floor(sqrt(m_prod / 2)), gcd(|u|, v) == 1, v > 0.
wang_rat_recon :: proc "contextless" (a_in: u128, m_prod: u128) -> (u: i128, v: i128, ok: bool, max_bits: u16) {
	a := a_in % m_prod
	if a == 0 {
		return 0, 1, true, 1
	}
	bound := i128(isqrt_u128(m_prod / 2))
	r0 := i128(m_prod)
	r1 := i128(a)
	t0: i128 = 0
	t1: i128 = 1
	max_bits = u128_bit_len(m_prod)
	for r1 > bound {
		q := r0 / r1
		qt, ok1 := mul_checked_i128(q, t1)
		qr, ok2 := mul_checked_i128(q, r1)
		if !ok1 || !ok2 {
			return 0, 0, false, 128
		}
		if ub, oka := abs_i128(qt); oka {
			if bl := u128_bit_len(ub); bl > max_bits {
				max_bits = bl
			}
		}
		if ub, oka := abs_i128(qr); oka {
			if bl := u128_bit_len(ub); bl > max_bits {
				max_bits = bl
			}
		}
		r_next := r0 - qr
		t_next := t0 - qt
		r0 = r1
		r1 = r_next
		t0 = t1
		t1 = t_next
	}
	if t1 < 0 {
		r1 = -r1
		t1 = -t1
	}
	if t1 <= 0 || t1 > bound {
		return 0, 0, false, max_bits
	}
	ur, okr := abs_i128(r1)
	if !okr || gcd_u128(ur, u128(t1)) != 1 {
		return 0, 0, false, max_bits
	}
	return r1, t1, true, max_bits
}

// 3-of-4 Prime CRT Berlekamp-Massey + Wang Recon + Zero-Trust Full-Stream i128 Verifier.
steal_rational_crt_bm :: proc "contextless" (
	seq:       []i128,
	max_l:     int = 8,
	k_confirm: int = 3,
) -> Crt_Rational_Result {
	out := Crt_Rational_Result{verdict = .Playbook_Acquiring}
	T := len(seq)
	if T < 2 + k_confirm || T > MAX_CW_LEN {
		if T > MAX_CW_LEN {
			out.verdict = .Stochastic_Or_High_Rank
		}
		return out
	}

	// Run BM on first 3 primes.
	runs: [4]Fp_Playbook
	primes := PRIMES_CRT
	mod_buf: [MAX_CW_LEN]u64
	for pi in 0 ..< 3 {
		p := primes[pi]
		for t in 0 ..< T {
			mod_buf[t] = mod_norm_i128(seq[t], p)
		}
		runs[pi] = bm_fp_solve(mod_buf[:T], p, 1, 1)
	}
	out.primes_used = 3

	chosen_l := int(runs[0].degree)
	good_idx: [3]int = {0, 1, 2}
	if runs[0].degree != runs[1].degree || runs[1].degree != runs[2].degree {
		// Single bad prime dividing denominator -> invoke 4th prime for 3-of-4 consensus!
		out.bad_prime_triggered = true
		out.primes_used = 4
		p4 := primes[3]
		for t in 0 ..< T {
			mod_buf[t] = mod_norm_i128(seq[t], p4)
		}
		runs[3] = bm_fp_solve(mod_buf[:T], p4, 1, 1)

		found := false
		for i in 0 ..< 4 {
			d_i := int(runs[i].degree)
			cnt := 0
			idxs: [3]int
			for j in 0 ..< 4 {
				if int(runs[j].degree) == d_i {
					if cnt < 3 {
						idxs[cnt] = j
					}
					cnt += 1
				}
			}
			if cnt >= 3 {
				chosen_l = d_i
				good_idx = idxs
				found = true
				break
			}
		}
		if !found {
			out.verdict = .Stochastic_Or_High_Rank
			out.degree = max(runs[0].degree, max(runs[1].degree, max(runs[2].degree, runs[3].degree)))
			return out
		}
	}

	out.degree = u8(chosen_l)
	if chosen_l > max_l || chosen_l > MAX_CW_DEG || (2 * chosen_l + k_confirm) > T {
		out.verdict = .Stochastic_Or_High_Rank
		return out
	}
	if chosen_l == 0 {
		for t in 0 ..< T {
			if seq[t] != 0 {
				out.verdict = .Stochastic_Or_High_Rank
				return out
			}
		}
		out.denom = 1
		out.verdict = .Playbook_Locked_Rational
		return out
	}

	mods := [3]u64{primes[good_idx[0]], primes[good_idx[1]], primes[good_idx[2]]}
	rats_u: [MAX_CW_DEG]i128
	rats_v: [MAX_CW_DEG]u128
	for k := 1; k <= chosen_l; k += 1 {
		rems: [3]u64
		for gi in 0 ..< 3 {
			p := mods[gi]
			ck := runs[good_idx[gi]].coeffs[k] % p
			rems[gi] = 0 if (ck == 0) else (p - ck)
		}
		val, m_prod, b1 := crt_combine_3(rems, mods)
		if b1 > out.max_crt_bits {
			out.max_crt_bits = b1
		}
		u, v, ok, b2 := wang_rat_recon(val, m_prod)
		if b2 > out.max_crt_bits {
			out.max_crt_bits = b2
		}
		if !ok {
			out.verdict = .Stochastic_Or_High_Rank
			return out
		}
		rats_u[k - 1] = u
		rats_v[k - 1] = u128(v)
	}

	// Clear denominators via exact lcm/gcd.
	denom_u: u128 = 1
	for k in 0 ..< chosen_l {
		nl, ok := lcm_u128(denom_u, rats_v[k])
		if !ok || nl > u128(max(i128)) {
			out.verdict = .Stochastic_Or_High_Rank
			out.overflow_refused = true
			return out
		}
		denom_u = nl
	}
	coeffs: [MAX_CW_DEG]i128
	for k in 0 ..< chosen_l {
		mult := i128(denom_u / rats_v[k])
		prod, ok := mul_checked_i128(rats_u[k], mult)
		if !ok {
			out.verdict = .Stochastic_Or_High_Rank
			out.overflow_refused = true
			return out
		}
		coeffs[k] = prod
	}
	g := denom_u
	for k in 0 ..< chosen_l {
		ak, ok := abs_i128(coeffs[k])
		if !ok {
			out.verdict = .Stochastic_Or_High_Rank
			out.overflow_refused = true
			return out
		}
		g = gcd_u128(g, ak)
	}
	if g > 1 {
		denom_u /= g
		gi := i128(g)
		for k in 0 ..< chosen_l {
			coeffs[k] /= gi
		}
	}
	denom := i128(denom_u)

	// Zero-trust full-stream exact checked i128 verification!
	for t := chosen_l; t < T; t += 1 {
		lhs, ok_l := mul_checked_i128(denom, seq[t])
		if !ok_l {
			out.verdict = .Stochastic_Or_High_Rank
			out.overflow_refused = true
			return out
		}
		rhs: i128 = 0
		for k := 1; k <= chosen_l; k += 1 {
			term, ok_m := mul_checked_i128(coeffs[k - 1], seq[t - k])
			if !ok_m {
				out.verdict = .Stochastic_Or_High_Rank
				out.overflow_refused = true
				return out
			}
			nr, ok_a := add_checked_i128(rhs, term)
			if !ok_a {
				out.verdict = .Stochastic_Or_High_Rank
				out.overflow_refused = true
				return out
			}
			rhs = nr
		}
		if lhs != rhs {
			out.verdict = .Playbook_Feint_Detected
			return out
		}
	}

	out.denom = denom
	out.coeffs = coeffs
	out.verdict = .Playbook_Locked_Rational
	return out
}

eval_rational_one_step :: proc "contextless" (hist: []i128, denom: i128, coeffs: []i128) -> (val: i128, ok: bool) {
	L := len(coeffs)
	if denom <= 0 || L < 0 || len(hist) < L {
		return 0, false
	}
	if L == 0 {
		return 0, true
	}
	num: i128 = 0
	for k := 1; k <= L; k += 1 {
		term, ok_m := mul_checked_i128(coeffs[k - 1], hist[len(hist) - k])
		if !ok_m {
			return 0, false
		}
		ns, ok_a := add_checked_i128(num, term)
		if !ok_a {
			return 0, false
		}
		num = ns
	}
	if num % denom != 0 {
		return 0, false
	}
	return num / denom, true
}

pack_rational_playbook_128 :: proc "contextless" (res: ^Crt_Rational_Result, lock_tick, origin_tag: u64) -> (pb: Rational_Playbook_128, ok: bool) {
	if res == nil || res.verdict != .Playbook_Locked_Rational || res.degree > 8 {
		return pb, false
	}
	pb.denom = res.denom
	for k in 0 ..< int(res.degree) {
		pb.coeffs[k] = res.coeffs[k]
	}
	pb.degree = res.degree
	pb.verdict = res.verdict
	pb.lock_tick = lock_tick
	pb.origin_tag = origin_tag
	return pb, true
}
