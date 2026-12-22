package chronospindle

// ============================================================================
// Wing I · Echo (Sparse Lag Bank K^(tau), tau in 1..8, Anti-Sticky rho < 0)
// Pure integer, zero floats, zero raw sample buffer beyond 8-slot history ring.
// Power-of-two integer right-shift renormalization prevents i16 saturation.
// ============================================================================

cs_echo_reset :: proc "contextless" (e: ^CS_Echo) {
	e^ = {}
}

cs_echo_renorm_lag :: proc "contextless" (e: ^CS_Echo, lag_idx: int) {
	max_abs: i32 = 0
	for i in 0..<CS_D {
		for j in 0..<CS_D {
			av := cs_iabs32(i32(e.lag_k[lag_idx][i][j]))
			if av > max_abs { max_abs = av }
		}
	}
	if max_abs >= 24000 {
		for i in 0..<CS_D {
			for j in 0..<CS_D {
				e.lag_k[lag_idx][i][j] >>= 1
			}
		}
	}
}

// Stream one observation (x_t, y_t in {-1, +1}) into the linear lag bank K^(tau) = sum x_{t,i} x_{t-tau,j} y_t.
// No raw dataset retained: only the fixed 8-step hardware shift register prev_x[8].
cs_echo_push :: proc "contextless" (e: ^CS_Echo, x: u16, y_pm1: i8) {
	cur_x: [CS_D]i16
	for i in 0..<CS_D {
		cur_x[i] = 1 if ((x >> uint(i)) & 1) != 0 else -1
	}
	yi := i16(y_pm1)
	avail := int(e.filled)
	for tau in 1..=CS_MAX_LAG {
		if tau <= avail {
			slot := (int(e.head) + CS_MAX_LAG - tau) & (CS_MAX_LAG - 1)
			px := e.prev_x[slot]
			li := tau - 1
			need_renorm := false
			for i in 0..<CS_D {
				xyi := cur_x[i] * yi
				for j in 0..<CS_D {
					pj: i16 = 1 if ((px >> uint(j)) & 1) != 0 else -1
					nv := i32(e.lag_k[li][i][j]) + i32(xyi * pj)
					e.lag_k[li][i][j] = i16(nv)
					if cs_iabs32(nv) >= 24000 {
						need_renorm = true
					}
				}
			}
			if need_renorm {
				cs_echo_renorm_lag(e, li)
			}
		}
	}
	e.prev_x[e.head] = x
	e.prev_y[e.head] = y_pm1
	e.head = (e.head + 1) & (CS_MAX_LAG - 1)
	if e.filled < CS_MAX_LAG {
		e.filled += 1
	}
}

// Top-25 |K^(tau)| energy score (robust against background noise floor).
cs_echo_lag_top25_energy :: proc "contextless" (e: ^CS_Echo, lag_idx: int) -> i64 {
	top: [25]i32
	for i in 0..<CS_D {
		for j in 0..<CS_D {
			av := cs_iabs32(i32(e.lag_k[lag_idx][i][j]))
			if av > top[24] {
				top[24] = av
				p := 24
				for p > 0 && top[p] > top[p - 1] {
					top[p], top[p - 1] = top[p - 1], top[p]
					p -= 1
				}
			}
		}
	}
	sum: i64 = 0
	for p in 0..<25 { sum += i64(top[p]) }
	return sum
}

// Select optimal lag tau* in 1..8 maximizing top-25 |K^(tau)| energy.
cs_echo_select_lag :: proc "contextless" (e: ^CS_Echo) -> (best_tau: int, best_energy: i64, all_energies: [CS_MAX_LAG]i64) {
	best_tau = 1
	best_energy = -1
	for tau in 1..=CS_MAX_LAG {
		en := cs_echo_lag_top25_energy(e, tau - 1)
		all_energies[tau - 1] = en
		if en > best_energy {
			best_energy = en
			best_tau = tau
		}
	}
	e.best_tau = u8(best_tau)
	return best_tau, best_energy, all_energies
}

// Compute anti-sticky autocorrelation sign: u^T K^(1) v < 0 flags rho < 0.
cs_echo_check_anti_sticky :: proc "contextless" (e: ^CS_Echo, u, v: ^[CS_D]i8) -> (quad: i64, anti_sticky: bool) {
	quad = 0
	for i in 0..<CS_D {
		if u[i] == 0 { continue }
		for j in 0..<CS_D {
			if v[j] == 0 { continue }
			quad += i64(u[i]) * i64(e.lag_k[0][i][j]) * i64(v[j])
		}
	}
	anti_sticky = quad < 0
	e.anti_sticky = 1 if anti_sticky else 0
	return quad, anti_sticky
}

// Extract copy of K^(tau) as [16][16]i64 for Wing II Veil factorization.
cs_echo_export_k64 :: proc "contextless" (e: ^CS_Echo, tau: int, out_k: ^[CS_D][CS_D]i64) {
	li := tau - 1
	for i in 0..<CS_D {
		for j in 0..<CS_D {
			out_k[i][j] = i64(e.lag_k[li][i][j])
		}
	}
}
