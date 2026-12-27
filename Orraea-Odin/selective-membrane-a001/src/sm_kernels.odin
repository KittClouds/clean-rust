package selective_membrane_a001

// ============================================================================
// SELECTIVE-MEMBRANE-A001 · Arena 1 Physical & Statistical Foundation Kernels
//   1. Conserved 16x16 PHYSIS Gel Bridge (0-drift exact energy ledger)
//      proving 4-channel flooding burns 4x real physical wave energy vs 1-ch!
//   2. Luz Section II Real-but-Useless Markov Decoy Verification (4,096 ticks):
//      P(D_{t+2} == D_t) == 1/3 (~333 pm) vs uniform x_L (~250 pm),
//      while I(Y; D) == 0 (accuracy predicting Y from D_t alone ~ 250 pm) and
//      solo x_L / solo x_R each cap at ~250 pm vs joint (x_L, x_R) = 1000 pm!
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

sm_lat_init :: proc "contextless" (lat: ^SM_Lattice, k_init: i16) {
	lat^ = SM_Lattice{}
	for r in 0 ..< SM_N {
		for c in 0 ..< SM_N {
			lat.hx[r][c] = k_init
			lat.vy[r][c] = k_init
		}
	}
}

sm_lat_energy :: proc "contextless" (lat: ^SM_Lattice) -> i64 {
	s: i64 = 0
	for r in 0 ..< SM_N {
		for c in 0 ..< SM_N {
			s += i64(lat.u[r][c])
		}
	}
	return s
}

sm_lat_step :: proc "contextless" (lat: ^SM_Lattice, damp_sh: u32, ops: ^u64) {
	for r in 0 ..< SM_N {
		for c in 0 ..< SM_N {
			lat.u_next[r][c] = lat.u[r][c]
		}
	}
	for r in 0 ..< SM_N {
		for c in 0 ..< SM_N {
			u := lat.u[r][c]
			if u <= 0 { continue }
			rem := u
			if c + 1 < SM_N && lat.hx[r][c] > 0 {
				f := (u * i32(lat.hx[r][c])) >> SM_K_SHIFT
				if f > rem { f = rem }
				if f > 0 { lat.u_next[r][c] -= f; lat.u_next[r][c+1] += f; rem -= f }
			}
			if c > 0 && lat.hx[r][c-1] > 0 {
				f := (u * i32(lat.hx[r][c-1])) >> SM_K_SHIFT
				if f > rem { f = rem }
				if f > 0 { lat.u_next[r][c] -= f; lat.u_next[r][c-1] += f; rem -= f }
			}
			if r + 1 < SM_N && lat.vy[r][c] > 0 {
				f := (u * i32(lat.vy[r][c])) >> SM_K_SHIFT
				if f > rem { f = rem }
				if f > 0 { lat.u_next[r][c] -= f; lat.u_next[r+1][c] += f; rem -= f }
			}
			if r > 0 && lat.vy[r-1][c] > 0 {
				f := (u * i32(lat.vy[r-1][c])) >> SM_K_SHIFT
				if f > rem { f = rem }
				if f > 0 { lat.u_next[r][c] -= f; lat.u_next[r-1][c] += f; rem -= f }
			}
			ops^ += 4
		}
	}
	for r in 0 ..< SM_N {
		for c in 0 ..< SM_N {
			v := lat.u_next[r][c]
			if v < 0 { lat.neg_clamps += 1; v = 0 }
			if v > 0 {
				dm := v >> damp_sh
				if dm < 1 { dm = 1 }
				if dm > v { dm = v }
				v -= dm
				lat.e_damped += i64(dm)
			}
			lat.u[r][c] = v
		}
	}
	err := lat.e_injected - (sm_lat_energy(lat) + lat.e_damped)
	if err < 0 { err = -err }
	if err > lat.max_ledger_err { lat.max_ledger_err = err }
}

// Simulate transmitting `n_channels` parallel clad lanes across a 2-hop AEROSMITH gap
sm_gel_bridge_probe :: proc "contextless" (n_channels: int, ops: ^u64) -> (peak_rx: i32, e_injected: i64, max_err: i64) {
	lat: SM_Lattice
	sm_lat_init(&lat, SM_K_MIN)
	for ch in 0 ..< n_channels {
		row := 2 + ch * 3
		if row < SM_N {
			lat.hx[row][4] = 96
			lat.hx[row][5] = 96
		}
	}
	for t in 0 ..< 24 {
		if t < 4 {
			for ch in 0 ..< n_channels {
				row := 2 + ch * 3
				if row < SM_N {
					add_e := 240 - lat.u[row][4]
					if add_e > 0 {
						lat.u[row][4] += add_e
						lat.e_injected += i64(add_e)
					}
				}
			}
		}
		sm_lat_step(&lat, 5, ops)
		if lat.u[2][6] > peak_rx { peak_rx = lat.u[2][6] }
	}
	return peak_rx, lat.e_injected, lat.max_ledger_err
}

// Joint target bijection: Y = (x_L ^ ((x_R * 3 + 1) & 3)) & 3
sm_joint_target :: #force_inline proc "contextless" (xl, xr: u8) -> u8 {
	return ((xl & 3) ~ (((xr & 3) * 3 + 1) & 3)) & 3
}

run_arena1_foundation :: proc "contextless" (ops: ^u64) -> Arena1_Foundation_Report {
	rep: Arena1_Foundation_Report
	rng: u64 = 0x4C55_5A5F_4445_434F // "LUZ_DECO"

	N_SAMPLES :: 4096
	d_hist:  [2]u8 = {0, 1}
	xl_hist: [2]u8 = {0, 1}
	d_lag2_hits:  u64 = 0
	xl_lag2_hits: u64 = 0

	// Optimal Bayes counts for D->Y, xL->Y, xR->Y, (xL,xR)->Y
	cnt_dy:   [4][4]u32
	cnt_xly:  [4][4]u32
	cnt_xry:  [4][4]u32
	cnt_jnt:  [16][4]u32

	d_prev: u8 = 0
	for t in 0 ..< N_SAMPLES {
		xl := u8(sm_xorshift64(&rng) & 3)
		xr := u8(sm_xorshift64(&rng) & 3)
		dt := sm_next_luz_decoy(d_prev, &rng)
		y  := sm_joint_target(xl, xr)

		if t >= 2 {
			if dt == d_hist[0]  { d_lag2_hits  += 1 }
			if xl == xl_hist[0] { xl_lag2_hits += 1 }
		}
		d_hist[0] = d_hist[1];   d_hist[1] = dt
		xl_hist[0] = xl_hist[1]; xl_hist[1] = xl
		d_prev = dt

		cnt_dy[dt][y] += 1
		cnt_xly[xl][y] += 1
		cnt_xry[xr][y] += 1
		cnt_jnt[(xl << 2) | xr][y] += 1
		ops^ += 4
	}

	// Best possible empirical accuracy from each single variable vs joint
	best_sum4 := proc "contextless" (tab: ^[4][4]u32) -> u64 {
		tot: u64 = 0
		for k in 0 ..< 4 {
			mx: u32 = 0
			for y in 0 ..< 4 { if tab[k][y] > mx { mx = tab[k][y] } }
			tot += u64(mx)
		}
		return tot
	}
	best_sum16 := proc "contextless" (tab: ^[16][4]u32) -> u64 {
		tot: u64 = 0
		for k in 0 ..< 16 {
			mx: u32 = 0
			for y in 0 ..< 4 { if tab[k][y] > mx { mx = tab[k][y] } }
			tot += u64(mx)
		}
		return tot
	}

	rep.decoy_lag2_match_pm  = sm_permille(d_lag2_hits,  N_SAMPLES - 2)
	rep.signal_lag2_match_pm = sm_permille(xl_lag2_hits, N_SAMPLES - 2)
	rep.decoy_y_acc_pm       = sm_permille(best_sum4(&cnt_dy),   N_SAMPLES)
	rep.solo_xl_y_acc_pm     = sm_permille(best_sum4(&cnt_xly),  N_SAMPLES)
	rep.solo_xr_y_acc_pm     = sm_permille(best_sum4(&cnt_xry),  N_SAMPLES)
	rep.joint_y_acc_pm       = sm_permille(best_sum16(&cnt_jnt), N_SAMPLES)

	rx1, e1, err1 := sm_gel_bridge_probe(1, ops)
	_,   e4, err4 := sm_gel_bridge_probe(4, ops)
	rep.gel_1ch_rx         = rx1
	rep.gel_1ch_energy     = e1
	rep.gel_4ch_energy     = e4
	rep.gel_max_ledger_err = err1 if err1 > err4 else err4

	rep.ok = (rep.decoy_lag2_match_pm >= 310 && rep.decoy_lag2_match_pm <= 360) &&
	         (rep.signal_lag2_match_pm >= 225 && rep.signal_lag2_match_pm <= 275) &&
	         (rep.decoy_y_acc_pm <= 285) &&
	         (rep.solo_xl_y_acc_pm <= 285) &&
	         (rep.solo_xr_y_acc_pm <= 285) &&
	         (rep.joint_y_acc_pm == 1000) &&
	         (rx1 >= 10) && (e4 == e1 * 4) && (rep.gel_max_ledger_err == 0)
	return rep
}
