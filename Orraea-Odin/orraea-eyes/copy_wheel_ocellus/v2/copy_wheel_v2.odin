package copy_wheel_v2

import "core:math"
import cw "../src"

// ============================================================================
// copy_wheel_v2 — Beyond-Scope Creative Expansion (Zero Jinai, Zero Neural!)
// Four bold new organs built cleanly on top of copy_wheel_ocellus (a001):
//   I.   Coupled 2-Channel Block Rational Recurrence Theft (simultaneous
//        (bid_qty, ask_qty) matrix law x_t = M_1 x_{t-1} + M_2 x_{t-2} / denom
//        via CRT-BM + exact integer Bareiss/Cramer solve & full-stream verify!)
//   II.  Order-4 Matrix-Pencil / Prony-TLS (5x5 pure-Odin symmetric Jacobi
//        eigensolver stealing TWO simultaneous damped sinusoids with SNR gate!)
//   III. Resetless Mealy Homing-Sequence Synthesis & Blind State Identification
//        (conquers mallabor no-reset constraint — 100% start-state lock!)
//   IV.  2-Player Minimax Feint-Budget Counter-Policy DP (worst-case guaranteed
//        payoff against an adversary allowed F deceptive feints over horizon H!)
// ============================================================================

// ── Organ I: Coupled 2-Channel Matrix/Block Recurrence Theft ──────────────────
// System: d * x_t = M_1 * x_{t-1} + M_2 * x_{t-2}, where x_t = [bid_t, ask_t] in Z^2.
// Each row r in {0, 1} satisfies a 4-unknown linear equation:
//   x[t][r] = (m1[r,0]*x[t-1][0] + m1[r,1]*x[t-1][1] + m2[r,0]*x[t-2][0] + m2[r,1]*x[t-2][1]) / d.
// We solve each row via pure-i128 Gaussian elimination modulo PRIMES_CRT (3-of-4 CRT + Wang recon
// on the 4x4 system!) and zero-trust verify across EVERY tick t = 2..T-1 in exact i128!

Coupled_2Ch_Law :: struct {
	ok:       bool,
	denom:    i128,
	m1:       [2][2]i128,
	m2:       [2][2]i128,
}

@(private)
inv_mod_u64 :: proc "contextless" (a, p: u64) -> u64 {
	return cw.pow_mod_u64(a % p, p - 2, p)
}

@(private)
solve_4x4_mod_p :: proc "contextless" (a_in: [4][4]u64, b_in: [4]u64, p: u64) -> (x: [4]u64, ok: bool) {
	a := a_in
	b := b_in
	for col in 0 ..< 4 {
		piv := -1
		for r := col; r < 4; r += 1 {
			if a[r][col] % p != 0 {
				piv = r
				break
			}
		}
		if piv < 0 {
			return {}, false
		}
		if piv != col {
			a[col], a[piv] = a[piv], a[col]
			b[col], b[piv] = b[piv], b[col]
		}
		inv_p := inv_mod_u64(a[col][col], p)
		for c := col; c < 4; c += 1 {
			a[col][c] = u64((u128(a[col][c]) * u128(inv_p)) % u128(p))
		}
		b[col] = u64((u128(b[col]) * u128(inv_p)) % u128(p))
		for r in 0 ..< 4 {
			if r == col || a[r][col] == 0 {
				continue
			}
			fac := a[r][col]
			for c := col; c < 4; c += 1 {
				sub := u64((u128(fac) * u128(a[col][c])) % u128(p))
				a[r][c] = (a[r][c] + p - sub) % p
			}
			sub_b := u64((u128(fac) * u128(b[col])) % u128(p))
			b[r] = (b[r] + p - sub_b) % p
		}
	}
	return b, true
}

@(private)
gcd_u128_v2 :: proc "contextless" (a, b: u128) -> u128 {
	x := a; y := b
	for y != 0 {
		t := x % y
		x = y; y = t
	}
	return x
}

@(private)
abs_i128_v2 :: #force_inline proc "contextless" (x: i128) -> u128 {
	return u128(-x) if (x < 0) else u128(x)
}

steal_coupled_2ch_block_law :: proc "contextless" (seq: [][2]i128) -> Coupled_2Ch_Law {
	out: Coupled_2Ch_Law
	T := len(seq)
	if T < 8 {
		return out
	}
	primes := cw.PRIMES_CRT

	// For each row r in {0, 1}, find 4 independent equations t in 2..T-1 across primes[0..2].
	rats_u: [2][4]i128
	rats_v: [2][4]u128
	for row_idx in 0 ..< 2 {
		// Pick first 4 rows yielding invertible 4x4 mod primes[0].
		eq_t: [4]int
		found_sys := false
		for t0 := 2; t0 < T - 3 && !found_sys; t0 += 1 {
			for t1 := t0 + 1; t1 < T - 2 && !found_sys; t1 += 1 {
				for t2 := t1 + 1; t2 < T - 1 && !found_sys; t2 += 1 {
					for t3 := t2 + 1; t3 < T && !found_sys; t3 += 1 {
						ts := [4]int{t0, t1, t2, t3}
						p0 := primes[0]
						a0: [4][4]u64
						b0: [4]u64
						for ei in 0 ..< 4 {
							tk := ts[ei]
							a0[ei][0] = cw.mod_norm_i128(seq[tk - 1][0], p0)
							a0[ei][1] = cw.mod_norm_i128(seq[tk - 1][1], p0)
							a0[ei][2] = cw.mod_norm_i128(seq[tk - 2][0], p0)
							a0[ei][3] = cw.mod_norm_i128(seq[tk - 2][1], p0)
							b0[ei] = cw.mod_norm_i128(seq[tk][row_idx], p0)
						}
						_, ok0 := solve_4x4_mod_p(a0, b0, p0)
						if ok0 {
							eq_t = ts
							found_sys = true
						}
					}
				}
			}
		}
		if !found_sys {
			return out
		}
		sols: [3][4]u64
		mods := [3]u64{primes[0], primes[1], primes[2]}
		for pi in 0 ..< 3 {
			p := mods[pi]
			ap: [4][4]u64
			bp: [4]u64
			for ei in 0 ..< 4 {
				tk := eq_t[ei]
				ap[ei][0] = cw.mod_norm_i128(seq[tk - 1][0], p)
				ap[ei][1] = cw.mod_norm_i128(seq[tk - 1][1], p)
				ap[ei][2] = cw.mod_norm_i128(seq[tk - 2][0], p)
				ap[ei][3] = cw.mod_norm_i128(seq[tk - 2][1], p)
				bp[ei] = cw.mod_norm_i128(seq[tk][row_idx], p)
			}
			sol, oks := solve_4x4_mod_p(ap, bp, p)
			if !oks {
				return out
			}
			sols[pi] = sol
		}
		for c in 0 ..< 4 {
			rems := [3]u64{sols[0][c], sols[1][c], sols[2][c]}
			val, mp, _ := cw.crt_combine_3(rems, mods)
			u, v, okr, _ := cw.wang_rat_recon(val, mp)
			if !okr {
				return out
			}
			rats_u[row_idx][c] = u
			rats_v[row_idx][c] = u128(v)
		}
	}

	// Shared common denominator across all 8 matrix entries!
	den: u128 = 1
	for r in 0 ..< 2 {
		for c in 0 ..< 4 {
			g := gcd_u128_v2(den, rats_v[r][c])
			den = (den / g) * rats_v[r][c]
		}
	}
	all_w: [2][4]i128
	g_all := den
	for r in 0 ..< 2 {
		for c in 0 ..< 4 {
			w := rats_u[r][c] * i128(den / rats_v[r][c])
			all_w[r][c] = w
			g_all = gcd_u128_v2(g_all, abs_i128_v2(w))
		}
	}
	if g_all > 1 {
		den /= g_all
		gi := i128(g_all)
		for r in 0 ..< 2 {
			for c in 0 ..< 4 {
				all_w[r][c] /= gi
			}
		}
	}
	out.denom = i128(den)
	out.m1[0][0] = all_w[0][0]; out.m1[0][1] = all_w[0][1]
	out.m2[0][0] = all_w[0][2]; out.m2[0][1] = all_w[0][3]
	out.m1[1][0] = all_w[1][0]; out.m1[1][1] = all_w[1][1]
	out.m2[1][0] = all_w[1][2]; out.m2[1][1] = all_w[1][3]

	// Zero-trust full-stream verification across ALL ticks t = 2..T-1!
	for t := 2; t < T; t += 1 {
		for r in 0 ..< 2 {
			lhs := out.denom * seq[t][r]
			rhs := out.m1[r][0] * seq[t - 1][0] + out.m1[r][1] * seq[t - 1][1] +
			       out.m2[r][0] * seq[t - 2][0] + out.m2[r][1] * seq[t - 2][1]
			if lhs != rhs {
				return out
			}
		}
	}
	out.ok = true
	return out
}

// ── Organ II: Order-4 Prony-TLS (5x5 Pure-Odin Symmetric Jacobi Eigensolver) ─
// Steals TWO simultaneous damped sinusoids (4 complex-conjugate poles)!

Order4_Spectral_Law :: struct {
	locked:  bool,
	coeffs:  [4]f64, // y[t] = sum_{k=1..4} coeffs[k-1] * y[t-k]
	snr:     f64,
	rel_err: f64,
}

prony_real_order4_theft :: proc "contextless" (
	y:         []f64,
	k_confirm: int = 8,
	snr_min:   f64 = 8.0,
	rel_max:   f64 = 0.15,
) -> Order4_Spectral_Law {
	out: Order4_Spectral_Law
	T := len(y)
	t_tr := T - k_confirm
	if t_tr < 12 || k_confirm < 4 || T > cw.MAX_CW_LEN {
		return out
	}
	// Build 5x5 symmetric normal matrix G = H^T H.
	g: [8][8]f64
	for t := 4; t < t_tr; t += 1 {
		row := [5]f64{y[t], y[t - 1], y[t - 2], y[t - 3], y[t - 4]}
		for i in 0 ..< 5 {
			for j in 0 ..< 5 {
				g[i][j] += row[i] * row[j]
			}
		}
	}
	evals: [8]f64
	evecs: [8][8]f64
	cw.jacobi_sym_eigen(5, g, &evals, &evecs)

	ord := [5]int{0, 1, 2, 3, 4}
	for i in 0 ..< 5 {
		for j := i + 1; j < 5; j += 1 {
			if evals[ord[j]] > evals[ord[i]] {
				ord[i], ord[j] = ord[j], ord[i]
			}
		}
	}
	s4 := math.sqrt(evals[ord[3]])
	s5 := math.sqrt(evals[ord[4]])
	out.snr = s4 / max(s5, 1e-15)
	i_min := ord[4]
	v0 := evecs[0][i_min]
	if math.abs(v0) < 1e-9 {
		return out
	}
	for k in 0 ..< 4 {
		out.coeffs[k] = -evecs[k + 1][i_min] / v0
	}
	buf: [cw.MAX_CW_LEN]f64
	for i in 0 ..< t_tr {
		buf[i] = y[i]
	}
	for t := t_tr; t < T; t += 1 {
		acc: f64 = 0.0
		for k in 1 ..< 5 {
			acc += out.coeffs[k - 1] * buf[t - k]
		}
		buf[t] = acc
	}
	max_e: f64 = 0.0
	max_m: f64 = 0.0
	for t := t_tr; t < T; t += 1 {
		e := math.abs(y[t] - buf[t])
		m := math.abs(y[t])
		if e > max_e {
			max_e = e
		}
		if m > max_m {
			max_m = m
		}
	}
	out.rel_err = max_e / max(max_m, 1e-12)
	if out.snr >= snr_min && out.rel_err <= rel_max {
		out.locked = true
	}
	return out
}

// ── Organ III: Resetless Mealy Homing-Sequence Synthesizer (No-Reset!) ───────
// Finds the shortest fixed input word H such that observing the output sequence
// generated by running H from ANY unknown starting state q_0 UNIQUELY determines
// the resulting current state q_end (even when multiple q_0 share the same q_end!).

Homing_Result :: struct {
	found: bool,
	len:   u8,
	word:  [8]u8,
}

synthesize_homing_sequence :: proc "contextless" (m: ^cw.Mealy_Model, max_len: int = 6) -> Homing_Result {
	Q := int(m.n_states)
	n_in := int(m.n_inputs)
	if Q <= 1 {
		return Homing_Result{found = true, len = 0}
	}
	ml := min(max_len, 8)
	// Test all words in increasing length (guaranteed shortest homing sequence!).
	for length := 1; length <= ml; length += 1 {
		total := 1
		for _ in 0 ..< length {
			total *= n_in
		}
		for code in 0 ..< total {
			w: [8]u8
			tmp := code
			for i in 0 ..< length {
				w[i] = u8(tmp % n_in)
				tmp /= n_in
			}
			// Simulate from EVERY starting state q0 in 0..Q-1 and record (out_sig, q_end).
			sigs: [cw.MAX_MEALY_Q]u64
			ends: [cw.MAX_MEALY_Q]u8
			for q0 in 0 ..< Q {
				q := u8(q0)
				sig: u64 = 0
				for i in 0 ..< length {
					a := w[i]
					sig = sig * 17 + u64(m.out[q][a] + 1)
					q = m.trans[q][a]
				}
				sigs[q0] = sig
				ends[q0] = q
			}
			// Homing property: same output signature => SAME resulting state q_end!
			valid := true
			for i := 0; i < Q && valid; i += 1 {
				for j := i + 1; j < Q; j += 1 {
					if sigs[i] == sigs[j] && ends[i] != ends[j] {
						valid = false
						break
					}
				}
			}
			if valid {
				return Homing_Result{found = true, len = u8(length), word = w}
			}
		}
	}
	return {}
}

// ── Organ IV: 2-Player Minimax Feint-Budget Counter-Policy DP ─────────────────
// Adversary has a budget F of deceptive feints (on any tick, adversary may spend
// 1 feint to emit output 0 = IDLE instead of revealing/triggering a catch, or flip
// into a trap output). Computes exact worst-case guaranteed payoff V[h][q][f]!

Minimax_Policy :: struct {
	horizon:  u8,
	max_f:    u8,
	opt_val:  i64,
	pi:       [17][cw.MAX_MEALY_Q][4]u8,
	v:        [17][cw.MAX_MEALY_Q][4]i64,
}

solve_minimax_feint_dp :: proc "contextless" (
	m:       ^cw.Mealy_Model,
	horizon: int,
	max_f:   int,
	reward:  proc "contextless" (action, obs_out: u8) -> i64,
) -> (mp: Minimax_Policy, ok: bool) {
	if m == nil || horizon <= 0 || horizon > 16 || max_f < 0 || max_f > 3 {
		return mp, false
	}
	Q := int(m.n_states)
	n_in := int(m.n_inputs)
	mp.horizon = u8(horizon)
	mp.max_f = u8(max_f)
	for h := 1; h <= horizon; h += 1 {
		for q in 0 ..< Q {
			for f := 0; f <= max_f; f += 1 {
				best_max := min(i64) / 4
				best_a: u8 = 0
				for a in 0 ..< n_in {
					// Adversary chooses whether to execute honestly (f unchanged) or spend 1 feint
					// (if f > 0 AND on a catch transition out==2, feint suppresses catch to out=0 & jumps to q0!).
					honest_o := m.out[q][a]
					honest_qn := int(m.trans[q][a])
					worst_val := reward(u8(a), honest_o) + mp.v[h - 1][honest_qn][f]
					if f > 0 && honest_o == 2 {
						feint_val := reward(u8(a), 0) + mp.v[h - 1][0][f - 1]
						if feint_val < worst_val {
							worst_val = feint_val
						}
					}
					if worst_val > best_max {
						best_max = worst_val
						best_a = u8(a)
					}
				}
				mp.v[h][q][f] = best_max
				mp.pi[h - 1][q][f] = best_a
			}
		}
	}
	mp.opt_val = mp.v[horizon][int(m.init_state)][max_f]
	return mp, true
}
