package chiralia_a001

// CHIRALIA-A001 Module 3: Zero-Float Fixed-Point Q28 Pythagorean Unitary Wave Engine.
// Runs genuine quantum-like 2D complex wave interference over Zi64 (Q28 fixed point, ZERO FLOATS!)
// using exact Pythagorean unitary bond rotations U(p, q, s) = (1/s)*[[p, i*q], [i*q, p]] (p^2+q^2=s^2)
// and optional random on-site Z_4 Anderson phase disorder {+1, +i, -1, -i}.
// Tracks exact total squared norm in parts-per-million so any integer rounding drift is audited explicitly!
// Zero floats, zero heap allocations, zero `do`.

@(private)
round_div_i128 :: #force_inline proc "contextless" (num, den: i128) -> i64 {
	if den == 1 { return i64(num) }
	half := den >> 1
	if num >= 0 {
		return i64((num + half) / den)
	}
	return i64(-(((-num) + half) / den))
}

@(private)
zi_apply_z4_phase :: #force_inline proc "contextless" (z: Zi64, ph4: u8) -> Zi64 {
	switch ph4 & 3 {
	case 0: return z
	case 1: return {-z.im, z.re}   // * (+i)
	case 2: return {-z.re, -z.im}  // * (-1)
	case:   return {z.im, -z.re}   // * (-i)
	}
}

@(private)
wave_substep :: proc "contextless" (w: ^Wave_Grid, dom: ^Domain_Map, mode: Schedule_Mode, bond: Pythag_Bond, ph: int) {
	p := i128(bond.p)
	q := i128(bond.q)
	s := i128(bond.s)
	for r in 0 ..< CHI_H {
		for c in 0 ..< CHI_W {
			if ((r + c) & 1) != 0 { continue }
			d := dom[r][c]
			if d == 0 { continue }
			dr, dc := phase_dir(mode, d, ph)
			r2, c2 := r + dr, c + dc
			if r2 >= 0 && r2 < CHI_H && c2 >= 0 && c2 < CHI_W && dom[r2][c2] == d {
				a := w[r][c]
				b := w[r2][c2]
				// a' = (p*a + i*q*b) / s = (p*a.re - q*b.im)/s + i*(p*a.im + q*b.re)/s
				// b' = (i*q*a + p*b) / s = (p*b.re - q*a.im)/s + i*(p*b.im + q*a.re)/s
				na_re := round_div_i128(p * i128(a.re) - q * i128(b.im), s)
				na_im := round_div_i128(p * i128(a.im) + q * i128(b.re), s)
				nb_re := round_div_i128(p * i128(b.re) - q * i128(a.im), s)
				nb_im := round_div_i128(p * i128(b.im) + q * i128(a.re), s)
				w[r][c] = {na_re, na_im}
				w[r2][c2] = {nb_re, nb_im}
			}
		}
	}
}

wave_step_floquet :: proc "contextless" (
	w:           ^Wave_Grid,
	dom:         ^Domain_Map,
	mode:        Schedule_Mode,
	bond:        Pythag_Bond,
	use_dis:     bool,
	dis:         ^Disorder_Map,
) {
	for ph in 0 ..< 4 {
		wave_substep(w, dom, mode, bond, ph)
	}
	if use_dis {
		for r in 0 ..< CHI_H {
			for c in 0 ..< CHI_W {
				if dom[r][c] != 0 {
					w[r][c] = zi_apply_z4_phase(w[r][c], dis[r][c])
				}
			}
		}
	}
}

// Compute squared norm of cell (r, c) in Q56 units, then scale to parts-per-million of WAVE_ONE^2!
wave_cell_prob_q56 :: #force_inline proc "contextless" (z: Zi64) -> i128 {
	re := i128(z.re)
	im := i128(z.im)
	return re * re + im * im
}

Wave_Region_Stats :: struct {
	total_norm_ppm:  u32, // should be ~1_000_000 (audits exact fixed-point unitarity drift!)
	past_crater_ppm: u32, // probability mass transmitted strictly past the crater (c < crater_c0)
	detour_ppm:      u32, // probability mass currently inside crater column band [crater_c0, crater_c1]
	behind_ppm:      u32, // probability mass behind / reflected on source side (c > crater_c1)
}

wave_measure_crater_transport :: proc "contextless" (
	w:         ^Wave_Grid,
	h, width:  int,
	crater_c0: int,
	crater_c1: int,
) -> (st: Wave_Region_Stats) {
	tot, past, det, beh: i128
	for r in 0 ..< h {
		for c in 0 ..< width {
			p := wave_cell_prob_q56(w[r][c])
			tot += p
			if c < crater_c0 {
				past += p
			} else if c <= crater_c1 {
				det += p
			} else {
				beh += p
			}
		}
	}
	// Divide by 2^(2 * WAVE_SHIFT) = 2^56 after multiplying by 1_000_000!
	sh := uint(2 * WAVE_SHIFT)
	st.total_norm_ppm  = u32((tot  * i128(1_000_000) + (i128(1) << (sh - 1))) >> sh)
	st.past_crater_ppm = u32((past * i128(1_000_000) + (i128(1) << (sh - 1))) >> sh)
	st.detour_ppm      = u32((det  * i128(1_000_000) + (i128(1) << (sh - 1))) >> sh)
	st.behind_ppm      = u32((beh  * i128(1_000_000) + (i128(1) << (sh - 1))) >> sh)
	return st
}
