package qst

EPISODES :: 100
TICKS :: 200
REGIMES :: 4
REGIME_TICKS :: 50

Score :: struct {
	hits, false_freezes, freezes, whts, refused: u32,
}

One_Hot_Result :: struct {
	f1, f2, unitary, lst: Score,
}

Parity_Result :: struct {
	qst, lst, always: Score, // always: decodes every tick and never freezes
}

// Four regimes of 50 ticks, no two neighbours alike.
draw_targets :: proc "contextless" (m: ^Mt, low, count: u32) -> (t: [REGIMES]u8) {
	t[0] = u8(low + mt_below(m, count))
	for i := 1; i < REGIMES; {
		c := u8(low + mt_below(m, count))
		if c != t[i - 1] {
			t[i] = c
			i += 1
		}
	}
	return
}

regime :: #force_inline proc "contextless" (tick: int) -> int {
	return int(tick >= 50) + int(tick >= 100) + int(tick >= 150)
}

// The observed lane: the target, or with noise_pct in 100 one of the 15 others.
draw_kick :: proc "contextless" (m: ^Mt, target: u8, noise_pct: u32) -> u8 {
	if mt_below(m, 100) < noise_pct { return (target + 1 + u8(mt_below(m, 15))) & 15 }
	return target
}

draw_parity :: proc "contextless" (m: ^Mt, key: u8, noise_pct: u32) -> (mask: u16) {
	mask = parity_code(key)
	for x in 0 ..< uint(N) {
		if mt_below(m, 100) < noise_pct { mask ~= 1 << x }
	}
	return
}

tally :: proc "contextless" (s: ^Score, r: ^Qst_Receipt_64, want: u8) {
	s.whts += r.wht_ops_u32
	s.hits += u32(r.emitted_sym_u8 == want)
	s.refused += u32(r.status >= .REFUSED_OVERFLOW)
	if .FROZE_NOW in r.flags_u16 {
		s.freezes += 1
		s.false_freezes += u32(r.emitted_sym_u8 != want)
	}
}

one_hot_tournament :: proc "contextless" (seed, noise_pct: u32, chain: ^Qst_Chain) -> (out: One_Hot_Result) {
	m: Mt
	mt_seed(&m, seed)
	for _ in 0 ..< EPISODES {
		targets := draw_targets(&m, 0, 16)
		s1, s2, lst := state_uniform(), state_uniform(), lst_start()
		u: Unitary
		unitary_start(&u)
		for t in 0 ..< TICKS {
			want := targets[regime(t)]
			seen := draw_kick(&m, want, noise_pct)
			mask := u16(1) << seen
			r := qst_grover_cryo_step(&s1, chain, {1, 3, 4, false}, mask)
			tally(&out.f1, &r, want)
			r = qst_grover_cryo_step(&s2, chain, GROVER_DEFAULT, mask)
			tally(&out.f2, &r, want)
			r = lst_cryo_step(&lst, chain, LST_DEFAULT, seen)
			tally(&out.lst, &r, want)
			out.unitary.hits += u32(unitary_step(&u, mask) == want)
			out.unitary.whts += 2
		}
	}
	return
}

parity_tournament :: proc "contextless" (seed, noise_pct: u32, chain: ^Qst_Chain) -> (out: Parity_Result) {
	m: Mt
	mt_seed(&m, seed)
	for _ in 0 ..< EPISODES {
		keys := draw_targets(&m, 1, 15)
		s := state_uniform()
		pool := Lanes{0 ..< N = 1}
		for t in 0 ..< TICKS {
			want := keys[regime(t)]
			mask := draw_parity(&m, want, noise_pct)
			r := qst_parity_cryo_step(&s, chain, PARITY_DEFAULT, mask)
			tally(&out.qst, &r, want)
			// Every sign has magnitude one, so an unsigned pool stays level and its first lane, never a key, wins.
			best := 0
			for &p, i in pool {
				p += 16 - (p >> 2)
				if p > pool[best] { best = i }
			}
			out.lst.hits += u32(best == int(want))
			fresh := state_uniform()
			r = qst_parity_cryo_step(&fresh, chain, PARITY_DEFAULT, mask)
			tally(&out.always, &r, want)
		}
	}
	return
}

RABI_TICKS :: 40

Rabi_Result :: struct {
	share:         [RABI_TICKS]u16, // hundredths of a percent on the current target
	unitary, cryo: Score,
	refused_at:    int, // first tick at which the 64-bit unitary run stops
}

rabi_target :: proc "contextless" (t: int) -> u8 { return 5 if t < 20 else 13 }

rabi_versus_cryostasis :: proc "contextless" (chain: ^Qst_Chain) -> (out: Rabi_Result) {
	u: Unitary
	unitary_start(&u)
	s, bare := state_uniform(), state_uniform()
	out.refused_at = -1
	for t in 0 ..< RABI_TICKS {
		want := rabi_target(t)
		out.unitary.hits += u32(unitary_step(&u, 1 << want) == want)
		out.unitary.whts += 2
		out.share[t] = u16(unitary_share(&u, want))
		r := qst_grover_cryo_step(&s, chain, {1, 2, 4, false}, 1 << want)
		tally(&out.cryo, &r, want)
		r = qst_grover_cryo_step(&bare, chain, {255, 3, 0, false}, 1 << want)
		if r.status == .REFUSED_OVERFLOW && out.refused_at < 0 { out.refused_at = t }
	}
	return
}

AMBIGUOUS_TICKS :: 32

Ambiguity_Result :: struct {
	premature, ambiguous, top_share: u32, // while tied; top_share in hundredths of a percent, rounded up
	freeze_tick, crystal:            int, // after the tie breaks, or -1
}

ambiguity_mask :: proc "contextless" (t: int, tied, survivor: u16) -> u16 { return tied if t < 16 else survivor }

ambiguity_with_reset :: proc "contextless" (chain: ^Qst_Chain, tied, survivor: u16) -> (out: Ambiguity_Result) {
	s := state_uniform()
	out.freeze_tick, out.crystal = -1, -1
	for t in 0 ..< AMBIGUOUS_TICKS {
		r := qst_grover_cryo_step(&s, chain, GROVER_DEFAULT, ambiguity_mask(t, tied, survivor))
		if t < 16 {
			out.premature += u32(s.frozen)
			out.ambiguous += u32(r.status == .AMBIGUOUS_COHERENT)
			for u64(out.top_share) * r.norm_sq_u64 < 10000 * r.peak_mag_u64 { out.top_share += 1 }
		} else if s.frozen && out.freeze_tick < 0 {
			out.freeze_tick, out.crystal = t, int(s.crystal_sym)
		}
	}
	return
}

// The same controller without a fresh start, in wide numbers, because 64-bit amplitudes would refuse first.
ambiguity_without_reset :: proc "contextless" (tied, survivor: u16) -> (out: Ambiguity_Result) {
	u: Unitary
	unitary_start(&u)
	out.freeze_tick, out.crystal = -1, -1
	streak, before := 0, u8(255)
	for t in 0 ..< AMBIGUOUS_TICKS {
		best := unitary_step(&u, ambiguity_mask(t, tied, survivor))
		one, all := unitary_weight(&u, best)
		dominant := !wide_less(wide_shl(one, 2), wide_mul(all, wide_from(3)))
		if t < 16 { out.top_share = max(out.top_share, u32(unitary_share(&u, best))) }
		streak = streak + 1 if dominant && (streak == 0 || best == before) else 0
		before = best
		if streak < 2 { continue }
		if t < 16 { out.premature += 1 }
		out.freeze_tick, out.crystal = t, int(best)
		return
	}
	return
}

FEISTEL_TICKS :: 12

Feistel_Result :: struct {
	bijection:      u32, // lanes that come back
	order_matters:  bool,
	growth:         [FEISTEL_TICKS]i64,
	reversal_wrong: u32, // of 32 numbers
	odd_growth:     [FEISTEL_TICKS]i64,
	horizon:        u32, // steps from one lane until the guard refuses
}

feistel_suite :: proc "contextless" (chain: ^Qst_Chain) -> (out: Feistel_Result) {
	for to, i in FEISTEL16_FWD { out.bijection += u32(FEISTEL16_INV[to & 15] == u8(i)) }

	A, B :: u16(0x0016), u16(0x5800)
	ab, ba := state_uniform(), state_uniform()
	feistel_qst_step(&ab.re, &ab.im, chain, A, 1)
	feistel_qst_step(&ab.re, &ab.im, chain, B, 2)
	feistel_qst_step(&ba.re, &ba.im, chain, B, 2)
	feistel_qst_step(&ba.re, &ba.im, chain, A, 1)
	out.order_matters = ab.re != ba.re || ab.im != ba.im

	m: Mt
	mt_seed(&m, 999)
	mask: [FEISTEL_TICKS]u16
	turns: [FEISTEL_TICKS]u32
	for i in 0 ..< FEISTEL_TICKS {
		mask[i] = u16(mt_below(&m, 1 << 16))
		turns[i] = 1 + mt_below(&m, 3)
	}
	s := state_uniform()
	prepare_eigenstate(&s, 0)
	for i in 0 ..< FEISTEL_TICKS {
		feistel_qst_step(&s.re, &s.im, chain, mask[i], turns[i])
		out.growth[i] = max_abs_amp_zi(&s.re, &s.im)
	}
	#reverse for k, i in mask { feistel_qst_unstep(&s.re, &s.im, chain, k, turns[i]) }
	for i in 0 ..< N { out.reversal_wrong += u32(s.re[i] != i64(i == 0)) + u32(s.im[i] != 0) }

	for {
		k := u16(mt_below(&m, 1 << 16))
		r := feistel_qst_step(&s.re, &s.im, chain, k, 1 + mt_below(&m, 3))
		if r.status == .REFUSED_OVERFLOW { break }
		out.horizon += 1
	}

	// Keeping an odd number of lanes after each transform breaks the evenness that the shrink lives on.
	odd := state_uniform()
	prepare_eigenstate(&odd, 0)
	for i in 0 ..< FEISTEL_TICKS {
		wht_inplace_zi(&odd.re, &odd.im)
		for j in 3 ..< N { odd.re[j], odd.im[j] = 0, 0 }
		gcd2_shrink_zi(&odd.re, &odd.im)
		out.odd_growth[i] = max_abs_amp_zi(&odd.re, &odd.im)
	}
	return
}

BORN_SHOTS :: 65536

// How often lane `want` is drawn from fresh copies; every projection must leave that lane alone, shrunk to a unit.
born_frequency :: proc "contextless" (start: Lanes, want: u8, seed: u64) -> (hits, bad_projections: u32) {
	rng := seed
	for _ in 0 ..< BORN_SHOTS {
		re, im := start, Lanes{}
		sym, _, _, _ := born_sample_and_project_subspace(&re, &im, 0, sm64(&rng))
		hits += u32(sym == want)
		alone := max_abs_amp_zi(&re, &im) == abs(re[sym & 15])
		for v, i in re { alone &&= (v != 0) == (i == int(sym)) }
		bad_projections += u32(!alone || re[sym & 15] & 1 == 0)
	}
	return
}
