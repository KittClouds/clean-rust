package elitzur_a001

// ELITZUR-A001 Module 2: Classic 1993 Elitzur-Vaidman Mach-Zehnder, Kwiat 1995 N-Cycle Quantum Zeno
// Bomb Tester, Semi-Transparent Bomb Attenuation, Phase Decoherence Wall & Minefield Sweep.
// Zero floats, zero heap allocations, zero `do`.

Zeno_Outcome :: struct {
	p_port_a_ppm: u32, // Interaction-Free Detection port (Bomb -> high, Empty -> ~0)
	p_port_b_ppm: u32, // Empty / Inconclusive port (Empty -> ~1_000_000, Bomb -> ~0 for opaque Zeno)
	p_boom_ppm:   u32, // Absorbed / Detonated probability (0 for Empty; ~pi^2/(4N) for opaque Bomb)
	total_ppm:    u32, // Exact probability conservation audit (should equal 1_000_000!)
}

// Classic 1993 single-shot Elitzur-Vaidman Mach-Zehnder (50:50 splitter -> bomb on arm B -> 50:50 splitter).
// Empty: 100% Port B, 0% Port A, 0% Boom.
// Opaque Bomb: 50% Boom, 25% Port A (IFM!), 25% Port B (inconclusive).
elz_classic_ev1993 :: proc "contextless" (has_bomb: bool) -> (res: Zeno_Outcome) {
	a: i64 = ELZ_ONE
	b: i64 = 0
	a, b = apply_splitter_real(a, b, SP_N2)
	boom_q60: i128 = 0
	if has_bomb {
		boom_q60 = real_prob_q60(b)
		b = 0
	}
	a, b = apply_splitter_real(a, b, SP_N2)
	pa := real_prob_q60(a)
	pb := real_prob_q60(b)
	res.p_port_a_ppm = q60_to_ppm(pa)
	res.p_port_b_ppm = q60_to_ppm(pb)
	res.p_boom_ppm   = q60_to_ppm(boom_q60)
	res.total_ppm    = q60_to_ppm(pa + pb + boom_q60)
	return res
}

// Kwiat 1995 N-Cycle Quantum Zeno Bomb Tester with arbitrary bomb opacity_ppm in [0, 1_000_000]:
//   opacity_ppm = 0         -> EMPTY cavity
//   opacity_ppm = 1_000_000 -> Opaque hair-trigger BOMB
//   0 < opacity < 1_000_000 -> Semi-transparent imperfect bomb (amplitude transmission t = sqrt(1 - opacity))
elz_zeno_eval :: proc "contextless" (sp: Pythag_Splitter, opacity_ppm: u32) -> (res: Zeno_Outcome) {
	a: i64 = ELZ_ONE
	b: i64 = 0
	boom_q60: i128 = 0
	t_q30 := transmission_q30_from_opacity_ppm(opacity_ppm)

	for _ in u32(0) ..< sp.n {
		a, b = apply_splitter_real(a, b, sp)
		if opacity_ppm > 0 {
			b_prob := real_prob_q60(b)
			// Absorbed fraction = opacity_ppm / 1_000_000; surviving coherent amplitude = b * t_q30 / 2^30
			if opacity_ppm >= 1_000_000 {
				boom_q60 += b_prob
				b = 0
			} else {
				b_next := i64((i128(b) * i128(t_q30) + (i128(1) << (ELZ_SHIFT - 1))) >> ELZ_SHIFT)
				b_surv := real_prob_q60(b_next)
				if b_prob > b_surv { boom_q60 += (b_prob - b_surv) }
				b = b_next
			}
		}
	}
	pa := real_prob_q60(a)
	pb := real_prob_q60(b)
	res.p_port_a_ppm = q60_to_ppm(pa)
	res.p_port_b_ppm = q60_to_ppm(pb)
	res.p_boom_ppm   = q60_to_ppm(boom_q60)
	res.total_ppm    = q60_to_ppm(pa + pb + boom_q60)
	return res
}

// Evaluate Zeno interferometer under per-cycle arm phase decoherence (random +-phase_step on Cavity B).
// Exposes the honest finite-N Goldilocks ceiling: phase jitter destroys Empty-cavity coherence at large N!
elz_zeno_under_phase_jitter :: proc "contextless" (
	sp:       Pythag_Splitter,
	has_bomb: bool,
	ps:       Phase_Step,
	seed:     u64,
) -> (res: Zeno_Outcome) {
	a := Zi64{ELZ_ONE, 0}
	b := Zi64{0, 0}
	boom_q60: i128 = 0
	rng := seed

	for _ in u32(0) ..< sp.n {
		a, b = apply_splitter_complex(a, b, sp)
		if has_bomb {
			boom_q60 += complex_prob_q60(b)
			b = {0, 0}
		} else if ps.sq != 0 {
			sgn := i64(1) if (elz_rng_next(&rng) & 1) == 0 else i64(-1)
			b = apply_phase_step(b, ps, sgn)
		}
	}
	pa := complex_prob_q60(a)
	pb := complex_prob_q60(b)
	res.p_port_a_ppm = q60_to_ppm(pa)
	res.p_port_b_ppm = q60_to_ppm(pb)
	res.p_boom_ppm   = q60_to_ppm(boom_q60)
	res.total_ppm    = q60_to_ppm(pa + pb + boom_q60)
	return res
}

// Monte Carlo Minefield Sweep over `n_bombs` live hair-trigger mines + `n_empty` empty cells.
// Single-shot policy: Port A -> declare BOMB (interaction-free!), Port B -> declare EMPTY, Boom -> DETONATED.
Minefield_Stats :: struct {
	bombs_total:     int,
	empty_total:     int,
	bombs_ifm:       int, // detected WITHOUT detonation!
	bombs_detonated: int, // blown up!
	bombs_missed:    int, // falsely declared empty
	empty_correct:   int,
	empty_false_pos: int,
}

elz_sweep_minefield :: proc "contextless" (
	mode:      int, // 0 = Classical direct probe, 1 = Classic EV 1993, 2 = Kwiat Zeno(sp)
	sp:        Pythag_Splitter,
	n_bombs:   int,
	n_empty:   int,
	seed:      u64,
) -> (st: Minefield_Stats) {
	st.bombs_total = n_bombs
	st.empty_total = n_empty
	rng := seed

	bomb_out, empty_out: Zeno_Outcome
	switch mode {
	case 0: // Classical direct probe: 100% accurate on empty, 100% detonation on every live bomb!
		bomb_out  = {p_port_a_ppm = 0, p_port_b_ppm = 0, p_boom_ppm = 1_000_000, total_ppm = 1_000_000}
		empty_out = {p_port_a_ppm = 0, p_port_b_ppm = 1_000_000, p_boom_ppm = 0, total_ppm = 1_000_000}
	case 1:
		bomb_out  = elz_classic_ev1993(true)
		empty_out = elz_classic_ev1993(false)
	case:
		bomb_out  = elz_zeno_eval(sp, 1_000_000)
		empty_out = elz_zeno_eval(sp, 0)
	}

	for _ in 0 ..< n_bombs {
		u := u32(elz_rng_next(&rng) % 1_000_000)
		if u < bomb_out.p_port_a_ppm {
			st.bombs_ifm += 1
		} else if u < bomb_out.p_port_a_ppm + bomb_out.p_boom_ppm {
			st.bombs_detonated += 1
		} else {
			st.bombs_missed += 1
		}
	}
	for _ in 0 ..< n_empty {
		u := u32(elz_rng_next(&rng) % 1_000_000)
		if u < empty_out.p_port_b_ppm {
			st.empty_correct += 1
		} else {
			st.empty_false_pos += 1
		}
	}
	return st
}
