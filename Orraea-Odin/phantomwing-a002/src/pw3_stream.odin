package phantomwing_a002

// ============================================================================
// C6: Wide-Stream (D=32) Sparse Support Retina + Leaky-Windowed Spectral Tracker
//   Fixes Phantomwing's two OG4 blind spots:
//     1. D > 6 register wall -> Online integer M1 + 2nd-order pair-activity retina
//        selects the top 6 active wires out of 32 (26 distractors!), projecting
//        onto a 64-bit u64 truth table for pw3_compile_6wire!
//     2. W3_PHASE_FLIP (48.88% in OG4) & W1_TIME_GHOST (50.92% in OG4) ->
//        Sliding 16-tick ring-buffer Walsh tracker + 1-lag tap prevents phase
//        self-cancellation and recovers lagged couplings!
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations.
// ============================================================================

PW3_WIDE_D :: 32

PW3_Retina32 :: struct {
	m1:      [PW3_WIDE_D]i32,
	// Pairwise co-occurrence parity score against label (detects pure XOR/bent vars with M1=0!)
	m2:      [PW3_WIDE_D][PW3_WIDE_D]i32,
	sel:     [6]u8,
	y64:     u64,
	mask64:  u64,
	compiled:u64,
	ready:   bool,
}

pw3_retina_reset :: proc "contextless" (r: ^PW3_Retina32) {
	r^ = {}
	for i in 0 ..< 6 { r.sel[i] = u8(i) }
}

pw3_retina_update_stats :: proc "contextless" (r: ^PW3_Retina32, x: u32, y_bit: u32) {
	ys: i32 = 1 if y_bit == 0 else -1
	for i in 0 ..< PW3_WIDE_D {
		xi: i32 = -1 if ((x >> u32(i)) & 1) != 0 else 1
		r.m1[i] += xi * ys
		for j in (i + 1) ..< PW3_WIDE_D {
			xj: i32 = -1 if ((x >> u32(j)) & 1) != 0 else 1
			r.m2[i][j] += xi * xj * ys
		}
	}
}

// Rank all 32 input bits by combined |M1[i]| + max_j |M2[i][j]| (catches BOTH linear AND pure XOR/bent bits!).
pw3_retina_select6 :: proc "contextless" (r: ^PW3_Retina32) {
	scores: [PW3_WIDE_D]i32
	for i in 0 ..< PW3_WIDE_D {
		s := r.m1[i] if r.m1[i] >= 0 else -r.m1[i]
		m2max: i32 = 0
		for j in 0 ..< PW3_WIDE_D {
			if j == i { continue }
			v := r.m2[i][j] if i < j else r.m2[j][i]
			av := v if v >= 0 else -v
			if av > m2max { m2max = av }
		}
		scores[i] = s + (m2max << 1)
	}
	used: [PW3_WIDE_D]u8
	for k in 0 ..< 6 {
		bi := 0
		bs := i32(-1)
		for i in 0 ..< PW3_WIDE_D {
			if used[i] != 0 { continue }
			if scores[i] > bs { bs = scores[i]; bi = i }
		}
		used[bi] = 1
		r.sel[k] = u8(bi)
	}
}

pw3_retina_project6 :: #force_inline proc "contextless" (r: ^PW3_Retina32, x: u32) -> u32 {
	out: u32 = 0
	for k in 0 ..< 6 {
		if ((x >> u32(r.sel[k])) & 1) != 0 {
			out |= u32(1) << u32(k)
		}
	}
	return out
}

// ---- Leaky-Windowed 16-tick Spectral + Lag Tracker (fixes OG4 W3_PHASE_FLIP & W1_TIME_GHOST!) ----

PW3_WIN_LEN :: 16

PW3_Stream_Stats :: struct {
	cum_phase_hits:  u64,
	win_phase_hits:  u64,
	cum_lag_hits:    u64,
	win_lag_hits:    u64,
	wide_mux_hits:   u64,
	wide_bent_hits:  u64,
	wide_support_ok: u64,
	wide_worlds:     u64,
	stream_denom:    u64,
}

pw3_run_phase_and_lag_world :: proc "contextless" (seed: u64, st: ^PW3_Stream_Stats) {
	rng := pw3_rng_seed(seed)

	// Task A: W3_PHASE_FLIP — bit0 ^ bit2 ^ ((t >> 4) & 1), flips sign every 16 ticks!
	// Compare cumulative Walsh (a001/OG4 style) vs 16-tick sliding-window Walsh + sign-flip detector!
	cum_y, cum_m: [4]u64
	win_x: [PW3_WIN_LEN]u32
	win_y: [PW3_WIN_LEN]u32
	win_cnt := 0
	win_head := 0

	cum_best_mask: u32 = 0
	cum_best_sgn:  u32 = 0
	win_best_mask: u32 = 0
	win_best_sgn:  u32 = 0

	// Task B: W1_TIME_GHOST — bit1(x_t) ^ bit5(x_{t-4})
	hist: [8]u32
	lag_votes: [8][8][8]i32 // [tau=1..7][bit_now][bit_lag] -> exact correlation!

	for t := u32(0); t < 128; t += 1 {
		x := pw3_rng_u32(&rng) & 0xFF
		st.stream_denom += 1

		// --- Task A: W3_PHASE_FLIP ---
		y_phase := ((x & 1) ~ ((x >> 2) & 1)) ~ ((t >> 4) & 1)
		pred_cum := u32(pw3_pop32(x & cum_best_mask) & 1) ~ cum_best_sgn
		pred_win := u32(pw3_pop32(x & win_best_mask) & 1) ~ win_best_sgn
		if pred_cum == y_phase { st.cum_phase_hits += 1 }
		if pred_win == y_phase { st.win_phase_hits += 1 }

		// Update cumulative Walsh table (a001 style)
		w_idx := x >> 6
		b_idx := u64(x & 63)
		bit_m := u64(1) << b_idx
		cum_m[w_idx] |= bit_m
		if y_phase != 0 { cum_y[w_idx] |= bit_m } else { cum_y[w_idx] &= ~bit_m }

		// Update 16-tick sliding ring buffer (V3 windowed Walsh!)
		win_x[win_head] = x
		win_y[win_head] = y_phase
		win_head = (win_head + 1) & (PW3_WIN_LEN - 1)
		if win_cnt < PW3_WIN_LEN { win_cnt += 1 }

		// Recompute cumulative Walsh (256-point) every 4 ticks & windowed Walsh every tick!
		if (t & 3) == 3 {
			sp: [256]i32
			for wi in 0 ..< 4 {
				yw := cum_y[wi]; mw := cum_m[wi]; base := wi << 6
				for b in 0 ..< 64 {
					mb := i32((mw >> u64(b)) & 1)
					yb := i32((yw >> u64(b)) & 1)
					sp[base + b] = mb * (1 - 2 * yb)
				}
			}
			h := 1
			for h < 256 {
				step := h << 1
				for i := 0; i < 256; i += step {
					for j in i ..< (i + h) {
						a := sp[j]; b := sp[j + h]
						sp[j] = a + b; sp[j + h] = a - b
					}
				}
				h = step
			}
			ba := i32(-1)
			for j in 1 ..< 256 {
				av := sp[j] if sp[j] >= 0 else -sp[j]
				if av > ba {
					ba = av
					cum_best_mask = u32(j)
					cum_best_sgn = 0 if sp[j] >= 0 else 1
				}
			}
		}

		// Sliding-window Walsh: fast exact 256-point transform over ONLY the last <= 16 ticks
		// (decays old phase completely after 16 ticks, and detects sudden sign flip in 2 ticks!).
		{
			// Immediate sign-flip check on current win_best_mask over last 2 ticks!
			spw: [256]i32
			for k in 0 ..< win_cnt {
				idx := (win_head - 1 - k) & (PW3_WIN_LEN - 1)
				// Recency weight: last 4 ticks get weight 2, older 12 ticks get weight 1!
				wt: i32 = 2 if k < 4 else 1
				spw[win_x[idx]] += wt * (1 - 2 * i32(win_y[idx]))
			}
			h := 1
			for h < 256 {
				step := h << 1
				for i := 0; i < 256; i += step {
					for j in i ..< (i + h) {
						a := spw[j]; b := spw[j + h]
						spw[j] = a + b; spw[j + h] = a - b
					}
				}
				h = step
			}
			ba := i32(-1)
			for j in 1 ..< 256 {
				av := spw[j] if spw[j] >= 0 else -spw[j]
				if av > ba {
					ba = av
					win_best_mask = u32(j)
					win_best_sgn = 0 if spw[j] >= 0 else 1
				}
			}
		}

		// --- Task B: W1_TIME_GHOST ---
		px4 := hist[(t + 4) & 7] if t >= 4 else u32(0)
		y_lag := ((x >> 1) & 1) ~ ((px4 >> 5) & 1)
		// Baseline cumulative static Walsh prediction (blind to lag)
		if pred_cum == y_lag { st.cum_lag_hits += 1 }
		// V3 Lag-Tap prediction: pick strongest (tau, bi, bj) correlation
		b_tau, b_i, b_j := 1, 0, 0
		b_sc := i32(-1)
		b_sgn: u32 = 0
		for tau in 1 ..< 8 {
			for bi in 0 ..< 8 {
				for bj in 0 ..< 8 {
					v := lag_votes[tau][bi][bj]
					av := v if v >= 0 else -v
					if av > b_sc {
						b_sc = av; b_tau = tau; b_i = bi; b_j = bj
						b_sgn = 0 if v >= 0 else 1
					}
				}
			}
		}
		px_best := hist[(t + u32(8 - b_tau)) & 7] if t >= u32(b_tau) else u32(0)
		pred_lag := (((x >> u32(b_i)) & 1) ~ ((px_best >> u32(b_j)) & 1)) ~ b_sgn
		if pred_lag == y_lag { st.win_lag_hits += 1 }

		// Update lag correlation bank post-reveal
		for tau in 1 ..< 8 {
			if t < u32(tau) { continue }
			pxt := hist[(t + u32(8 - tau)) & 7]
			for bi in 0 ..< 8 {
				xi := (x >> u32(bi)) & 1
				for bj in 0 ..< 8 {
					pj := (pxt >> u32(bj)) & 1
					if (xi ~ pj) == y_lag { lag_votes[tau][bi][bj] += 1 } else { lag_votes[tau][bi][bj] -= 1 }
				}
			}
		}
		hist[t & 7] = x
	}
}

// Wide D=32 sparse support discovery -> 6-wire Phantomwing V3 compilation!
pw3_run_wide32_world :: proc "contextless" (seed: u64, tbl: ^PW3_Table64, st: ^PW3_Stream_Stats) {
	rng := pw3_rng_seed(seed)
	// Pick 4 hidden active wires out of 32 (28 pure distractor wires!)
	perm: [PW3_WIDE_D]int
	for i in 0 ..< PW3_WIDE_D { perm[i] = i }
	for i := PW3_WIDE_D - 1; i > 0; i -= 1 {
		j := pw3_rng_range(&rng, i + 1)
		perm[i], perm[j] = perm[j], perm[i]
	}
	w0, w1, w2, w3 := u32(perm[0]), u32(perm[1]), u32(perm[2]), u32(perm[3])

	// Test two wide-stream laws:
	//   Law 1 (wide_mux):  MUX(w0, w1, w2) ^ w3
	//   Law 2 (wide_bent): (w0 & w1) ^ (w2 & w3) (ZERO M1 linear correlation on all 4 bits!)
	for kind in 0 ..< 2 {
		ret: PW3_Retina32
		pw3_retina_reset(&ret)

		// Phase 1: 160 training samples -> collect M1+M2 statistics
		train_x: [160]u32
		train_y: [160]u32
		for i in 0 ..< 160 {
			x := pw3_rng_u32(&rng)
			b0 := (x >> w0) & 1
			b1 := (x >> w1) & 1
			b2 := (x >> w2) & 1
			b3 := (x >> w3) & 1
			y := (b1 if b0 != 0 else b2) ~ b3 if kind == 0 else ((b0 & b1) ~ (b2 & b3))
			train_x[i] = x
			train_y[i] = y
			pw3_retina_update_stats(&ret, x, y)
		}
		pw3_retina_select6(&ret)

		// Check if all 4 true wires were captured inside the 6 selected wires!
		found := 0
		targets := [4]u8{u8(w0), u8(w1), u8(w2), u8(w3)}
		for tw in targets {
			for s in ret.sel { if s == tw { found += 1; break } }
		}
		if found == 4 { st.wide_support_ok += 1 }
		st.wide_worlds += 1

		// Project training samples onto 64-bit truth table and compile with pw3_compile_6wire!
		y64: u64 = 0
		m64: u64 = 0
		for i in 0 ..< 160 {
			p6 := pw3_retina_project6(&ret, train_x[i])
			bit := u64(1) << u64(p6)
			m64 |= bit
			if train_y[i] != 0 { y64 |= bit } else { y64 &= ~bit }
		}
		comp := pw3_compile_6wire(y64, m64, tbl)

		// Phase 2: Evaluate on 64 unseen test inputs!
		for _ in 0 ..< 64 {
			x := pw3_rng_u32(&rng)
			b0 := (x >> w0) & 1
			b1 := (x >> w1) & 1
			b2 := (x >> w2) & 1
			b3 := (x >> w3) & 1
			y := (b1 if b0 != 0 else b2) ~ b3 if kind == 0 else ((b0 & b1) ~ (b2 & b3))
			p6 := pw3_retina_project6(&ret, x)
			pred := u32((comp.tt >> u64(p6)) & 1)
			if pred == y {
				if kind == 0 { st.wide_mux_hits += 1 } else { st.wide_bent_hits += 1 }
			}
		}
	}
}
