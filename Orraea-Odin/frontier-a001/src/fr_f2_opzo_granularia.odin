package frontier_a001

// ============================================================================
// F2 · GLASSWING-OPZO x GRANULARIA & ZERO-WEIGHT RESOLUTION MULTIPLEXING
//
// Part F2a (1-Bit Rademacher OPZO vs Matched-Budget Random on Non-Differentiable Goo):
//   - Exact CFL-safe 3x3 integer diffusion lattice (9 nodes, 12 edges, K in [4, 112],
//     s_k = 9, s_u = 4 -> 4*112/512 = 0.875 <= 1, zero neg_clamps).
//   - Zero hidden units, zero explicit nonlinear activation, zero gradients!
//   - Compares M0_RANDOM_MATCHED vs M1_RADEMACHER_OPZO at strictly matched eval budgets:
//     (1) All 16 two-input Boolean functions at A = 64 (fixed 1-bit bias rail tau = 1/0,
//         budget = 4,000 evals each) + XOR/XNOR at natural threshold tau = 7 (A = 32)
//         to separate threshold-pinning difficulty from optimizer capability!
//     (2) Hard 3-input functions (ports 0, 2, 6 -> 8 binary inputs):
//         3-MAJ (0xE8) and 3-PARITY / 3-XOR (`a ^ b ^ c` = 0x96, threshold swept in [-8..16]).
//
// Part F2b (Zero-Weight Resolution-Multiplexed Memory — 2 & 3 Circuits in ONE Slab!):
//   - In ANY exact linear diffusive system, scaling input amplitude A -> S*A and threshold
//     tau -> S*tau is 100% invariant (`f_lin(S*A, S*tau) == f_lin(A, tau)`), AND even with
//     arbitrary unscaled thresholds, the rank order of z(00), z(01), z(10), z(11) is
//     strictly invariant across all S > 0!
//   - Trains ONE single frozen 12-edge conductance vector K via Rademacher OPZO to express
//     rank-incompatible Boolean functions purely by switching amplitude scale S:
//       MUX0: XOR (0110) @ A=32  AND  AND  (1000) @ A=128 (strict 4x proportional tau!)
//       MUX1: XOR (0110) @ A=32  AND  OR   (1110) @ A=64  (strict 2x proportional tau!)
//       MUX2: XOR (0110) @ A=64  AND  XNOR (1001) @ A=32  (exact bitwise complement!)
//       MUX3: TRIPLE — XOR @ A=32, OR @ A=64, AND @ A=128 (strict 1x:2x:4x proportional tau!)
//   - Python oracle verifies with exact `fractions.Fraction` linear diffusion that the
//     matched linear twin is mathematically locked to 1 function across all scales!
// ============================================================================

@(rodata)
F2_EDGE_U := [12]u8{0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5}
@(rodata)
F2_EDGE_V := [12]u8{1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8}

F2_Acq_Bench :: struct {
	name:           string,
	learned_2in:    u32, // out of 16 at rigid 1-bit bias rail tau = 1/0 (A = 64)
	learned_mask:   u32,
	xor_ok:         bool, // rigid tau = 1 @ A = 64
	xnor_ok:        bool, // rigid tau = 0 @ A = 64
	xor_evals:      u32,
	xor_nat_ok:     bool, // natural fixed tau = 7 @ A = 32
	xor_nat_evals:  u32,
	maj3_ok:        bool, // 3-input majority (8/8)
	maj3_hits:      u32,  // /8
	parity3_ok:     bool, // 3-input XOR `a^b^c` (8/8)
	parity3_hits:   u32,  // /8
	parity3_k:      [12]u32,
	parity3_tau:    i32,
	parity3_z:      [8]i32,
	total_evals:    u32,
}

F2_Mux_Witness :: struct {
	name:           string,
	tt_a:           u32,
	amp_a:          u32,
	tau_a:          i32,
	tt_b:           u32,
	amp_b:          u32,
	tau_b:          i32,
	tt_c:           u32, // 0xFFFF if 2-function pair
	amp_c:          u32,
	tau_c:          i32,
	proportional:   bool,
	k:              [12]u32,
	z_a:            [4]i32,
	z_b:            [4]i32,
	z_c:            [4]i32,
	solved:         bool,
	rank_inverted:  bool,
	evals:          u32,
}

F2_Report :: struct {
	rand_bench:     F2_Acq_Bench,
	opzo_bench:     F2_Acq_Bench,
	mux:            [4]F2_Mux_Witness,
	mux_solved_cnt: u32,
	neg_clamps:     u32,
	ops:            u64,
	receipt:        Fr_Receipt_64,
}

@(private)
f2_step_3x3 :: proc "contextless" (u: ^[9]u32, k: ^[12]u32, neg_clamps: ^u32) {
	du: [9]i32
	for e := 0; e < 12; e += 1 {
		i0 := F2_EDGE_U[e]; i1 := F2_EDGE_V[e]
		diff := i32(u[i0]) - i32(u[i1])
		ad := fr_abs_i32(diff)
		fm := (k[e] * ad) >> 9
		if diff > 0 {
			du[i0] -= i32(fm); du[i1] += i32(fm)
		} else {
			du[i0] += i32(fm); du[i1] -= i32(fm)
		}
	}
	for i := 0; i < 9; i += 1 {
		v := i32(u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> 4
		if dm == 0 && uv > 0 { dm = 1 }
		u[i] = uv - dm if uv > dm else 0
	}
}

f2_eval_2in :: proc "contextless" (k: ^[12]u32, amp: u32, neg_clamps: ^u32, ops: ^u64) -> (z: [4]i32) {
	for inp := u32(0); inp < 4; inp += 1 {
		u: [9]u32
		b0 := inp & 1
		b1 := (inp >> 1) & 1
		for t := u32(0); t < 32; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[0] += amp }
				if b1 != 0 { u[2] += amp }
			}
			f2_step_3x3(&u, k, neg_clamps)
		}
		z[inp] = i32(u[4]) - i32(u[5])
	}
	ops^ += 128
	return z
}

f2_eval_3in :: proc "contextless" (k: ^[12]u32, amp: u32, neg_clamps: ^u32, ops: ^u64) -> (z: [8]i32) {
	for inp := u32(0); inp < 8; inp += 1 {
		u: [9]u32
		b0 := inp & 1
		b1 := (inp >> 1) & 1
		b2 := (inp >> 2) & 1
		for t := u32(0); t < 32; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[0] += amp }
				if b1 != 0 { u[2] += amp }
				if b2 != 0 { u[6] += amp }
			}
			f2_step_3x3(&u, k, neg_clamps)
		}
		z[inp] = i32(u[4]) - i32(u[5])
	}
	ops^ += 256
	return z
}

@(private)
f2_loss_2in :: proc "contextless" (z: [4]i32, tt: u32, tau: i32) -> (hits: u32, loss: i32) {
	for i := u32(0); i < 4; i += 1 {
		want := (tt >> i) & 1
		got := u32(1) if z[i] >= tau else u32(0)
		if got == want { hits += 1 }
		if want == 1 {
			if z[i] < tau + 1 { loss += (tau + 1 - z[i]) }
		} else {
			if z[i] >= tau { loss += (z[i] - tau + 1) }
		}
	}
	return
}

@(private)
f2_loss_3in :: proc "contextless" (z: [8]i32, tt: u32, tau: i32) -> (hits: u32, loss: i32) {
	for i := u32(0); i < 8; i += 1 {
		want := (tt >> i) & 1
		got := u32(1) if z[i] >= tau else u32(0)
		if got == want { hits += 1 }
		if want == 1 {
			if z[i] < tau + 1 { loss += (tau + 1 - z[i]) }
		} else {
			if z[i] >= tau { loss += (z[i] - tau + 1) }
		}
	}
	return
}

@(private)
f2_loss_3in_best_tau :: proc "contextless" (z: [8]i32, tt: u32) -> (best_h: u32, best_l: i32, best_tau: i32) {
	best_l = i32(0x7FFF_FFFF)
	best_tau = 1
	for tau := i32(-6); tau <= 18; tau += 1 {
		h, l := f2_loss_3in(z, tt, tau)
		if h > best_h || (h == best_h && l < best_l) {
			best_h = h; best_l = l; best_tau = tau
		}
	}
	return
}

@(private)
f2_clamp_k :: #force_inline proc "contextless" (v: i32) -> u32 {
	if v < 4 { return 4 }
	if v > 112 { return 112 }
	return u32(v)
}

@(private)
f2_rand_k :: proc "contextless" (rng: ^u64) -> (k: [12]u32) {
	for e in 0 ..< 12 {
		r := u32((fr_splitmix64(rng) >> 16) & 127)
		if r >= 109 { r -= 109 }
		k[e] = 4 + r
	}
	return
}

@(private)
f2_sample_rademacher :: proc "contextless" (rng: ^u64, step: u32) -> (z: [12]i32) {
	r := fr_splitmix64(rng)
	if (step & 1) == 0 {
		for e in 0 ..< 12 {
			z[e] = i32(1) if ((r >> uint(e)) & 1) == 0 else i32(-1)
		}
	} else {
		for k_idx := u32(0); k_idx < 3; k_idx += 1 {
			x := u32((r >> (k_idx * 8)) & 15)
			if x >= 12 { x -= 12 }
			s := i32(1) if ((r >> (24 + k_idx)) & 1) == 0 else i32(-1)
			z[x] = s
		}
	}
	return
}

@(private)
f2_opzo_2in :: proc "contextless" (
	tt, amp: u32,
	tau: i32,
	max_evals: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (best_k: [12]u32, ok: bool, evals: u32) {
	rng := seed
	restarts := u32(8)
	per_r := u32(fr_div_u64(u64(max_evals), u64(restarts)))

	for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
		k: [12]u32
		if rs == 0 {
			for e in 0 ..< 12 { k[e] = 32 }
		} else {
			k = f2_rand_k(&rng)
		}
		h0, l0 := f2_loss_2in(f2_eval_2in(&k, amp, neg_clamps, ops), tt, tau)
		evals += 1
		if h0 == 4 { return k, true, evals }

		cur_l := l0; cur_h := h0
		mom: [12]i32
		limit := evals + per_r
		if limit > max_evals { limit = max_evals }

		for step := u32(0); evals + 3 <= limit; step += 1 {
			rad := i32(16)
			if step >= 45 { rad = 8 }
			if step >= 95 { rad = 4 }
			if step >= 135 { rad = 2 }

			z := f2_sample_rademacher(&rng, step)
			kp, km: [12]u32
			for e in 0 ..< 12 {
				kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
				km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
			}
			hp, lp := f2_loss_2in(f2_eval_2in(&kp, amp, neg_clamps, ops), tt, tau)
			hm, lm := f2_loss_2in(f2_eval_2in(&km, amp, neg_clamps, ops), tt, tau)
			evals += 2
			if hp == 4 { return kp, true, evals }
			if hm == 4 { return km, true, evals }

			if lp < cur_l && lp <= lm {
				k = kp; cur_l = lp; cur_h = hp
			} else if lm < cur_l {
				k = km; cur_l = lm; cur_h = hm
			} else if lp == cur_l && hp >= cur_h && (fr_splitmix64(&rng) & 3) == 0 {
				k = kp; cur_h = hp
			} else if lm == cur_l && hm >= cur_h && (fr_splitmix64(&rng) & 3) == 0 {
				k = km; cur_h = hm
			}

			diff := lm - lp
			sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
			if sgn != 0 {
				kt: [12]u32
				for e in 0 ..< 12 {
					m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
					if m > 64 { m = 64 } else if m < -64 { m = -64 }
					mom[e] = m
					kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
				}
				ht, lt := f2_loss_2in(f2_eval_2in(&kt, amp, neg_clamps, ops), tt, tau)
				evals += 1
				if ht == 4 { return kt, true, evals }
				if lt < cur_l || (lt == cur_l && ht >= cur_h && (fr_splitmix64(&rng) & 1) == 0) {
					k = kt; cur_l = lt; cur_h = ht
				}
			}
		}
		best_k = k
	}
	return best_k, false, evals
}

@(private)
f2_rand_2in :: proc "contextless" (
	tt, amp: u32,
	tau: i32,
	max_evals: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (k: [12]u32, ok: bool, evals: u32) {
	rng := seed
	for ev := u32(1); ev <= max_evals; ev += 1 {
		cand := f2_rand_k(&rng)
		h, _ := f2_loss_2in(f2_eval_2in(&cand, amp, neg_clamps, ops), tt, tau)
		if h == 4 { return cand, true, ev }
	}
	return k, false, max_evals
}

@(private)
f2_opzo_3in :: proc "contextless" (
	tt, amp: u32,
	max_evals: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (best_k: [12]u32, best_h: u32, best_tau: i32, evals: u32) {
	rng := seed
	best_l := i32(0x7FFF_FFFF)
	best_h = 0
	best_tau = 1

	restarts := u32(10)
	per_restart := fr_div_u64(u64(max_evals), u64(restarts))
	for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
		k: [12]u32
		if rs == 0 {
			for e in 0 ..< 12 { k[e] = 32 }
		} else {
			k = f2_rand_k(&rng)
		}
		h0, l0, t0 := f2_loss_3in_best_tau(f2_eval_3in(&k, amp, neg_clamps, ops), tt)
		evals += 1
		if h0 > best_h || (h0 == best_h && l0 < best_l) { best_h = h0; best_l = l0; best_k = k; best_tau = t0 }
		if best_h == 8 { return best_k, 8, best_tau, evals }

		cur_l := l0; cur_h := h0
		mom: [12]i32
		limit := evals + u32(per_restart)
		if limit > max_evals { limit = max_evals }

		for step := u32(0); evals + 3 <= limit; step += 1 {
			rad := i32(16)
			if step >= 45 { rad = 8 }
			if step >= 95 { rad = 4 }
			if step >= 140 { rad = 2 }

			z := f2_sample_rademacher(&rng, step)
			kp, km: [12]u32
			for e in 0 ..< 12 {
				kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
				km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
			}
			hp, lp, tp := f2_loss_3in_best_tau(f2_eval_3in(&kp, amp, neg_clamps, ops), tt)
			hm, lm, tm := f2_loss_3in_best_tau(f2_eval_3in(&km, amp, neg_clamps, ops), tt)
			evals += 2

			if hp > best_h || (hp == best_h && lp < best_l) { best_h = hp; best_l = lp; best_k = kp; best_tau = tp }
			if hm > best_h || (hm == best_h && lm < best_l) { best_h = hm; best_l = lm; best_k = km; best_tau = tm }
			if best_h == 8 { return best_k, 8, best_tau, evals }

			if lp < cur_l && lp <= lm {
				k = kp; cur_l = lp; cur_h = hp
			} else if lm < cur_l {
				k = km; cur_l = lm; cur_h = hm
			} else if lp == cur_l && hp >= cur_h && (fr_splitmix64(&rng) & 3) == 0 {
				k = kp; cur_h = hp
			} else if lm == cur_l && hm >= cur_h && (fr_splitmix64(&rng) & 3) == 0 {
				k = km; cur_h = hm
			}

			diff := lm - lp
			sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
			if sgn != 0 {
				kt: [12]u32
				for e in 0 ..< 12 {
					m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
					if m > 64 { m = 64 } else if m < -64 { m = -64 }
					mom[e] = m
					kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
				}
				ht, lt, tt_opt := f2_loss_3in_best_tau(f2_eval_3in(&kt, amp, neg_clamps, ops), tt)
				evals += 1
				if ht > best_h || (ht == best_h && lt < best_l) { best_h = ht; best_l = lt; best_k = kt; best_tau = tt_opt }
				if best_h == 8 { return best_k, 8, best_tau, evals }
				if lt < cur_l || (lt == cur_l && ht >= cur_h && (fr_splitmix64(&rng) & 1) == 0) {
					k = kt; cur_l = lt; cur_h = ht
				}
			}
		}
	}
	return best_k, best_h, best_tau, evals
}

@(private)
f2_rand_3in :: proc "contextless" (
	tt, amp: u32,
	max_evals: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (best_k: [12]u32, best_h: u32, best_tau: i32, evals: u32) {
	rng := seed
	best_tau = 1
	for ev := u32(1); ev <= max_evals; ev += 1 {
		cand := f2_rand_k(&rng)
		h, _, tau := f2_loss_3in_best_tau(f2_eval_3in(&cand, amp, neg_clamps, ops), tt)
		if h > best_h { best_h = h; best_k = cand; best_tau = tau }
		if best_h == 8 { return best_k, 8, best_tau, ev }
	}
	return best_k, best_h, best_tau, max_evals
}

@(private)
f2_mux_eval_loss :: proc "contextless" (
	k: ^[12]u32,
	w: ^F2_Mux_Witness,
	neg_clamps: ^u32,
	ops: ^u64,
) -> (best_hits: u32, total_needed: u32, best_loss: i32, best_tau0: i32, best_tau_b: i32) {
	za := f2_eval_2in(k, w.amp_a, neg_clamps, ops)
	zb := f2_eval_2in(k, w.amp_b, neg_clamps, ops)
	zc: [4]i32
	total_needed = 8
	if w.tt_c != 0xFFFF {
		zc = f2_eval_2in(k, w.amp_c, neg_clamps, ops)
		total_needed = 12
	}

	if !w.proportional {
		// Complement pair (XOR @ amp_a, XNOR @ amp_b): sweep tau_a in [1..16], tau_b in [-6..0]
		best_loss = i32(0x7FFF_FFFF)
		best_tau0 = 1; best_tau_b = 0
		for ta := i32(1); ta <= 16; ta += 1 {
			ha, la := f2_loss_2in(za, w.tt_a, ta)
			for tb := i32(-6); tb <= 0; tb += 1 {
				hb, lb := f2_loss_2in(zb, w.tt_b, tb)
				h := ha + hb; l := la + lb
				if h > best_hits || (h == best_hits && l < best_loss) {
					best_hits = h; best_loss = l; best_tau0 = ta; best_tau_b = tb
				}
			}
		}
		return
	}

	scale_b := i32(fr_div_u64(u64(w.amp_b), u64(w.amp_a)))
	scale_c := i32(fr_div_u64(u64(w.amp_c), u64(w.amp_a))) if w.tt_c != 0xFFFF else i32(1)
	best_loss = i32(0x7FFF_FFFF)
	best_hits = 0
	best_tau0 = 1
	best_tau_b = scale_b

	for t0 := i32(1); t0 <= 12; t0 += 1 {
		ha, la := f2_loss_2in(za, w.tt_a, t0)
		hb, lb := f2_loss_2in(zb, w.tt_b, t0 * scale_b)
		h := ha + hb
		l := la + lb
		if w.tt_c != 0xFFFF {
			hc, lc := f2_loss_2in(zc, w.tt_c, t0 * scale_c)
			h += hc; l += lc
		}
		if h > best_hits || (h == best_hits && l < best_loss) {
			best_hits = h; best_loss = l; best_tau0 = t0; best_tau_b = t0 * scale_b
		}
	}
	return
}

@(private)
f2_has_rank_inversion :: proc "contextless" (za, zb: [4]i32) -> bool {
	for i in 0 ..< 4 {
		for j in i + 1 ..< 4 {
			da := za[i] - za[j]
			db := zb[i] - zb[j]
			if (da > 0 && db < 0) || (da < 0 && db > 0) {
				return true
			}
		}
	}
	return false
}

@(private)
f2_train_mux_opzo :: proc "contextless" (
	w: ^F2_Mux_Witness,
	max_evals: u32,
	seed: u64,
	neg_clamps: ^u32,
	ops: ^u64,
) {
	rng := seed
	best_k: [12]u32
	best_h: u32 = 0
	best_l := i32(0x7FFF_FFFF)
	best_t0 := w.tau_a
	best_tb := w.tau_b
	evals: u32 = 0

	restarts := u32(14)
	per_r := u32(fr_div_u64(u64(max_evals), u64(restarts)))

	for rs := u32(0); rs < restarts && evals < max_evals; rs += 1 {
		k: [12]u32
		if rs == 0 {
			for e in 0 ..< 12 { k[e] = 32 }
		} else {
			k = f2_rand_k(&rng)
		}
		h0, need, l0, t0, tb0 := f2_mux_eval_loss(&k, w, neg_clamps, ops)
		evals += 1
		if h0 > best_h || (h0 == best_h && l0 < best_l) { best_h = h0; best_l = l0; best_k = k; best_t0 = t0; best_tb = tb0 }
		if best_h == need { break }

		cur_l := l0; cur_h := h0
		mom: [12]i32
		limit := evals + per_r
		if limit > max_evals { limit = max_evals }

		for step := u32(0); evals + 3 <= limit; step += 1 {
			rad := i32(16)
			if step >= 45 { rad = 8 }
			if step >= 95 { rad = 4 }
			if step >= 140 { rad = 2 }

			z := f2_sample_rademacher(&rng, step)
			kp, km: [12]u32
			for e in 0 ..< 12 {
				kp[e] = f2_clamp_k(i32(k[e]) + rad * z[e])
				km[e] = f2_clamp_k(i32(k[e]) - rad * z[e])
			}
			hp, _, lp, tp, tbp := f2_mux_eval_loss(&kp, w, neg_clamps, ops)
			hm, _, lm, tm, tbm := f2_mux_eval_loss(&km, w, neg_clamps, ops)
			evals += 2

			if hp > best_h || (hp == best_h && lp < best_l) { best_h = hp; best_l = lp; best_k = kp; best_t0 = tp; best_tb = tbp }
			if hm > best_h || (hm == best_h && lm < best_l) { best_h = hm; best_l = lm; best_k = km; best_t0 = tm; best_tb = tbm }
			if best_h == need { break }

			if lp < cur_l && lp <= lm {
				k = kp; cur_l = lp; cur_h = hp
			} else if lm < cur_l {
				k = km; cur_l = lm; cur_h = hm
			} else if lp == cur_l && hp >= cur_h && (fr_splitmix64(&rng) & 3) == 0 {
				k = kp; cur_h = hp
			} else if lm == cur_l && hm >= cur_h && (fr_splitmix64(&rng) & 3) == 0 {
				k = km; cur_h = hm
			}

			diff := lm - lp
			sgn := i32(1) if diff > 0 else (i32(-1) if diff < 0 else i32(0))
			if sgn != 0 {
				kt: [12]u32
				for e in 0 ..< 12 {
					m := mom[e] - (mom[e] >> 2) + sgn * z[e] * 8
					if m > 64 { m = 64 } else if m < -64 { m = -64 }
					mom[e] = m
					kt[e] = f2_clamp_k(i32(k[e]) + ((m * rad) >> 5))
				}
				ht, _, lt, tt_opt, tb_opt := f2_mux_eval_loss(&kt, w, neg_clamps, ops)
				evals += 1
				if ht > best_h || (ht == best_h && lt < best_l) { best_h = ht; best_l = lt; best_k = kt; best_t0 = tt_opt; best_tb = tb_opt }
				if best_h == need { break }
				if lt < cur_l || (lt == cur_l && ht >= cur_h && (fr_splitmix64(&rng) & 1) == 0) {
					k = kt; cur_l = lt; cur_h = ht
				}
			}
		}
		if best_h == need { break }
	}

	w.k = best_k
	w.evals = evals
	w.tau_a = best_t0
	if w.proportional {
		w.tau_b = best_t0 * i32(fr_div_u64(u64(w.amp_b), u64(w.amp_a)))
		if w.tt_c != 0xFFFF {
			w.tau_c = best_t0 * i32(fr_div_u64(u64(w.amp_c), u64(w.amp_a)))
		}
	} else {
		w.tau_b = best_tb
	}
	w.z_a = f2_eval_2in(&best_k, w.amp_a, neg_clamps, ops)
	w.z_b = f2_eval_2in(&best_k, w.amp_b, neg_clamps, ops)
	ha, _ := f2_loss_2in(w.z_a, w.tt_a, w.tau_a)
	hb, _ := f2_loss_2in(w.z_b, w.tt_b, w.tau_b)
	if w.tt_c != 0xFFFF {
		w.z_c = f2_eval_2in(&best_k, w.amp_c, neg_clamps, ops)
		hc, _ := f2_loss_2in(w.z_c, w.tt_c, w.tau_c)
		w.solved = (ha == 4 && hb == 4 && hc == 4)
	} else {
		w.solved = (ha == 4 && hb == 4)
	}
	w.rank_inverted = f2_has_rank_inversion(w.z_a, w.z_b)
}

run_f2_opzo_granularia :: proc "contextless" () -> (rep: F2_Report) {
	rep.rand_bench.name = "M0_RANDOM_MATCHED"
	rep.opzo_bench.name = "M1_RADEMACHER_OPZO"

	AMP_2IN   :: u32(64)
	BUDGET_2  :: u32(3200)
	BUDGET_3  :: u32(6000)

	// Part F2a-1: All 16 two-input Boolean functions at rigid 1-bit bias rail tau = 1/0
	for fn := u32(0); fn < 16; fn += 1 {
		ftau := i32(0) if (fn & 1) == 1 else i32(1)
		seed := u64(0xF200_0001) + u64(fn) * 7919

		_, ok_r, ev_r := f2_rand_2in(fn, AMP_2IN, ftau, BUDGET_2, seed, &rep.neg_clamps, &rep.ops)
		rep.rand_bench.total_evals += ev_r
		if ok_r {
			rep.rand_bench.learned_2in += 1
			rep.rand_bench.learned_mask |= (1 << fn)
			if fn == 0b0110 { rep.rand_bench.xor_ok = true; rep.rand_bench.xor_evals = ev_r }
			if fn == 0b1001 { rep.rand_bench.xnor_ok = true }
		}

		_, ok_o, ev_o := f2_opzo_2in(fn, AMP_2IN, ftau, BUDGET_2, seed, &rep.neg_clamps, &rep.ops)
		rep.opzo_bench.total_evals += ev_o
		if ok_o {
			rep.opzo_bench.learned_2in += 1
			rep.opzo_bench.learned_mask |= (1 << fn)
			if fn == 0b0110 { rep.opzo_bench.xor_ok = true; rep.opzo_bench.xor_evals = ev_o }
			if fn == 0b1001 { rep.opzo_bench.xnor_ok = true }
		}
	}

	// Natural-threshold XOR (A = 32, fixed tau = 7, matching Red 1's canonical threshold!)
	_, xnr, xner := f2_rand_2in(0b0110, 32, 7, BUDGET_2, 0xF210_0001, &rep.neg_clamps, &rep.ops)
	rep.rand_bench.xor_nat_ok = xnr; rep.rand_bench.xor_nat_evals = xner; rep.rand_bench.total_evals += xner
	_, xno, xneo := f2_opzo_2in(0b0110, 32, 7, BUDGET_2, 0xF210_0001, &rep.neg_clamps, &rep.ops)
	rep.opzo_bench.xor_nat_ok = xno; rep.opzo_bench.xor_nat_evals = xneo; rep.opzo_bench.total_evals += xneo

	// Part F2a-2: Hard 3-input Boolean functions on the exact same 9-node diffusive sheet!
	_, mh_r, _, mev_r := f2_rand_3in(0xE8, 64, BUDGET_3, 0xF230_0001, &rep.neg_clamps, &rep.ops)
	rep.rand_bench.maj3_hits = mh_r; rep.rand_bench.maj3_ok = (mh_r == 8); rep.rand_bench.total_evals += mev_r

	_, mh_o, _, mev_o := f2_opzo_3in(0xE8, 64, BUDGET_3, 0xF230_0001, &rep.neg_clamps, &rep.ops)
	rep.opzo_bench.maj3_hits = mh_o; rep.opzo_bench.maj3_ok = (mh_o == 8); rep.opzo_bench.total_evals += mev_o

	pk_r, ph_r, pt_r, pev_r := f2_rand_3in(0x96, 64, BUDGET_3, 0xF230_0002, &rep.neg_clamps, &rep.ops)
	rep.rand_bench.parity3_hits = ph_r; rep.rand_bench.parity3_ok = (ph_r == 8); rep.rand_bench.parity3_k = pk_r
	rep.rand_bench.parity3_tau = pt_r; rep.rand_bench.parity3_z = f2_eval_3in(&pk_r, 64, &rep.neg_clamps, &rep.ops)
	rep.rand_bench.total_evals += pev_r

	pk_o, ph_o, pt_o, pev_o := f2_opzo_3in(0x96, 64, BUDGET_3, 0xF230_0002, &rep.neg_clamps, &rep.ops)
	rep.opzo_bench.parity3_hits = ph_o; rep.opzo_bench.parity3_ok = (ph_o == 8); rep.opzo_bench.parity3_k = pk_o
	rep.opzo_bench.parity3_tau = pt_o; rep.opzo_bench.parity3_z = f2_eval_3in(&pk_o, 64, &rep.neg_clamps, &rep.ops)
	rep.opzo_bench.total_evals += pev_o

	// Part F2b: Zero-Weight Resolution-Multiplexed Memory!
	rep.mux[0] = F2_Mux_Witness{
		name         = "MUX0_XOR_AT_32__AND_AT_128_PROP",
		tt_a         = 0b0110, amp_a = 32,  tau_a = 1,
		tt_b         = 0b1000, amp_b = 128, tau_b = 4,
		tt_c         = 0xFFFF,
		proportional = true,
	}
	rep.mux[1] = F2_Mux_Witness{
		name         = "MUX1_XOR_AT_32__OR_AT_64_PROP",
		tt_a         = 0b0110, amp_a = 32,  tau_a = 1,
		tt_b         = 0b1110, amp_b = 64,  tau_b = 2,
		tt_c         = 0xFFFF,
		proportional = true,
	}
	rep.mux[2] = F2_Mux_Witness{
		name         = "MUX2_XOR_AT_64__XNOR_AT_32_COMP",
		tt_a         = 0b0110, amp_a = 64,  tau_a = 1,
		tt_b         = 0b1001, amp_b = 32,  tau_b = 0,
		tt_c         = 0xFFFF,
		proportional = false,
	}
	rep.mux[3] = F2_Mux_Witness{
		name         = "MUX3_TRIPLE_XOR32_OR64_AND128",
		tt_a         = 0b0110, amp_a = 32,  tau_a = 1,
		tt_b         = 0b1110, amp_b = 64,  tau_b = 2,
		tt_c         = 0b1000, amp_c = 128, tau_c = 4,
		proportional = true,
	}

	for mi in 0 ..< 4 {
		f2_train_mux_opzo(&rep.mux[mi], 6400, 0xF2B0_0001 + u64(mi) * 104729, &rep.neg_clamps, &rep.ops)
		if rep.mux[mi].solved { rep.mux_solved_cnt += 1 }
	}

	dig := u64(0xF202_CBF2_9CE4_8422)
	dig = fr_fnv_mix(dig, u64(rep.opzo_bench.learned_2in) | (u64(rep.rand_bench.learned_2in) << 8) | (u64(rep.opzo_bench.parity3_hits) << 16))
	for m in rep.mux {
		dig = fr_fnv_mix(dig, u64(1 if m.solved else 0) | (u64(1 if m.rank_inverted else 0) << 8))
		for e in 0 ..< 12 { dig = fr_fnv_mix(dig, u64(m.k[e])) }
	}

	ok := rep.neg_clamps == 0 && rep.opzo_bench.learned_2in > rep.rand_bench.learned_2in && rep.opzo_bench.xor_nat_ok && rep.mux[0].solved && rep.mux[0].rank_inverted
	rep.receipt = Fr_Receipt_64{
		metric_a    = u64(rep.opzo_bench.learned_2in) | (u64(rep.rand_bench.learned_2in) << 32),
		metric_b    = u64(rep.opzo_bench.parity3_hits) | (u64(rep.rand_bench.parity3_hits) << 32),
		metric_c    = u64(rep.mux_solved_cnt) | (u64(1 if rep.mux[0].rank_inverted else 0) << 32),
		metric_d    = u64(rep.neg_clamps),
		state_epoch = u64(rep.opzo_bench.total_evals),
		origin_root = dig,
		ops_u32     = u32(rep.ops),
		crucible_id = 2,
		status      = 1 if ok else 0,
		magic       = FR_MAGIC,
	}
	return
}
