package autophonia_a001

// ============================================================================
// AUTOPHONIA-A001 · Conserved 16x16 Integer Permeability & Wave Lattice
//   - Strict monotonicity stability: max degree 4, K_e <= 112, shift 9
//     => max_i sum_{e ni i} K_e / 512 <= 448 / 512 = 7/8 <= 1.0 (0 neg clamps!)
//   - Exact integer energy conservation verified on EVERY tick:
//       E_injected == sum(u) + E_damped + E_absorbed  (max_ledger_err == 0!)
//   - Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

auto_lat_init :: proc "contextless" (lat: ^Auto_Lattice, k_init: i16 = AUTO_K_MIN) {
	lat^ = {}
	k := k_init
	if k < AUTO_K_MIN { k = AUTO_K_MIN }
	if k > AUTO_K_MAX { k = AUTO_K_MAX }
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N {
			lat.hx[r][c] = k
			lat.vy[r][c] = k
			lat.tag[r][c] = 0xFF
			lat.tag_next[r][c] = 0xFF
		}
	}
}

auto_lat_clear_waves :: proc "contextless" (lat: ^Auto_Lattice) {
	// Absorbs any remaining transient wave energy cleanly into ledger (preserving E_in == E_stored + E_damp + E_abs)
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N {
			if lat.u[r][c] > 0 {
				lat.e_absorbed += i64(lat.u[r][c])
				lat.u[r][c] = 0
			}
			lat.u_next[r][c] = 0
			lat.tag[r][c] = 0xFF
			lat.tag_next[r][c] = 0xFF
		}
	}
}

auto_lat_inject :: proc "contextless" (lat: ^Auto_Lattice, r, c: int, energy: i32, src_tag: u8) {
	if r < 0 || r >= AUTO_N || c < 0 || c >= AUTO_N || energy <= 0 { return }
	lat.u[r][c] += energy
	lat.tag[r][c] = src_tag
	lat.e_injected += i64(energy)
}

auto_lat_verify_ledger :: proc "contextless" (lat: ^Auto_Lattice) -> i64 {
	stored: i64 = 0
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N {
			stored += i64(lat.u[r][c])
		}
	}
	diff := lat.e_injected - (stored + lat.e_damped + lat.e_absorbed)
	if diff < 0 { diff = -diff }
	if diff > lat.max_ledger_err { lat.max_ledger_err = diff }
	return diff
}

@(private)
auto_flux_trunc :: #force_inline proc "contextless" (du: i32, k: i16) -> i32 {
	if du >= 0 {
		return (du * i32(k)) >> AUTO_K_SHIFT
	}
	return -(((-du) * i32(k)) >> AUTO_K_SHIFT)
}

// Single strictly-conserved integer wave propagation + local damping tick.
auto_lat_step :: proc "contextless" (lat: ^Auto_Lattice, ops: ^u64) {
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N {
			lat.u_next[r][c] = lat.u[r][c]
			lat.tag_next[r][c] = lat.tag[r][c]
		}
	}

	// Horizontal interior edges (r, c) <-> (r, c+1)
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N - 1 {
			du := lat.u[r][c] - lat.u[r][c + 1]
			if du == 0 { continue }
			f := auto_flux_trunc(du, lat.hx[r][c])
			if f == 0 { continue }
			lat.u_next[r][c] -= f
			lat.u_next[r][c + 1] += f
			if f > 0 && lat.tag[r][c] != 0xFF && lat.u[r][c] > lat.u[r][c + 1] {
				lat.tag_next[r][c + 1] = lat.tag[r][c]
			} else if f < 0 && lat.tag[r][c + 1] != 0xFF && lat.u[r][c + 1] > lat.u[r][c] {
				lat.tag_next[r][c] = lat.tag[r][c + 1]
			}
		}
	}

	// Vertical interior edges (r, c) <-> (r+1, c)
	for r in 0 ..< AUTO_N - 1 {
		for c in 0 ..< AUTO_N {
			du := lat.u[r][c] - lat.u[r + 1][c]
			if du == 0 { continue }
			f := auto_flux_trunc(du, lat.vy[r][c])
			if f == 0 { continue }
			lat.u_next[r][c] -= f
			lat.u_next[r + 1][c] += f
			if f > 0 && lat.tag[r][c] != 0xFF && lat.u[r][c] > lat.u[r + 1][c] {
				lat.tag_next[r + 1][c] = lat.tag[r][c]
			} else if f < 0 && lat.tag[r + 1][c] != 0xFF && lat.u[r + 1][c] > lat.u[r][c] {
				lat.tag_next[r][c] = lat.tag[r + 1][c]
			}
		}
	}

	// Local integer damping (minimum 1 unit when u > 0) + exact energy accounting
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N {
			v := lat.u_next[r][c]
			if v < 0 {
				lat.neg_clamps += 1
				v = 0
			}
			if v > 0 {
				dm := v >> AUTO_DAMP_SH
				if dm < 1 { dm = 1 }
				if dm > v { dm = v }
				v -= dm
				lat.e_damped += i64(dm)
			}
			lat.u[r][c] = v
			lat.tag[r][c] = lat.tag_next[r][c] if v > 0 else 0xFF
		}
	}

	lat.tick += 1
	if ops != nil { ops^ += 1 }
	_ = auto_lat_verify_ledger(lat)
}

// Carve / reinforce permeability along an L-shaped Manhattan conduit between (r0,c0) and (r1,c1)
// (horizontal first, then vertical; strictly bounded by AUTO_K_MAX = 112).
auto_lat_carve_path :: proc "contextless" (lat: ^Auto_Lattice, r0, c0, r1, c1: int, delta: i16) {
	r, c := r0, c0
	for c != c1 {
		if c < c1 {
			nk := lat.hx[r][c] + delta
			if nk > AUTO_K_MAX { nk = AUTO_K_MAX }
			lat.hx[r][c] = nk
			c += 1
		} else {
			c -= 1
			nk := lat.hx[r][c] + delta
			if nk > AUTO_K_MAX { nk = AUTO_K_MAX }
			lat.hx[r][c] = nk
		}
		lat.carve_events += 1
	}
	for r != r1 {
		if r < r1 {
			nk := lat.vy[r][c] + delta
			if nk > AUTO_K_MAX { nk = AUTO_K_MAX }
			lat.vy[r][c] = nk
			r += 1
		} else {
			r -= 1
			nk := lat.vy[r][c] + delta
			if nk > AUTO_K_MAX { nk = AUTO_K_MAX }
			lat.vy[r][c] = nk
		}
		lat.carve_events += 1
	}
}

// Query bottleneck (minimum) permeability along the Manhattan conduit (r0,c0) -> (r1,c1).
auto_lat_path_min_k :: proc "contextless" (lat: ^Auto_Lattice, r0, c0, r1, c1: int) -> i16 {
	r, c := r0, c0
	min_k := AUTO_K_MAX
	for c != c1 {
		if c < c1 {
			if lat.hx[r][c] < min_k { min_k = lat.hx[r][c] }
			c += 1
		} else {
			c -= 1
			if lat.hx[r][c] < min_k { min_k = lat.hx[r][c] }
		}
	}
	for r != r1 {
		if r < r1 {
			if lat.vy[r][c] < min_k { min_k = lat.vy[r][c] }
			r += 1
		} else {
			r -= 1
			if lat.vy[r][c] < min_k { min_k = lat.vy[r][c] }
		}
	}
	return min_k
}

// Metabolic energy rent: every edge above cladding floor K_MIN decays by `step` (never below K_MIN).
auto_lat_decay :: proc "contextless" (lat: ^Auto_Lattice, step: i16 = 1) {
	for r in 0 ..< AUTO_N {
		for c in 0 ..< AUTO_N {
			if lat.hx[r][c] > AUTO_K_MIN {
				nk := lat.hx[r][c] - step
				lat.hx[r][c] = AUTO_K_MIN if nk < AUTO_K_MIN else nk
				lat.decay_events += 1
			}
			if lat.vy[r][c] > AUTO_K_MIN {
				nk := lat.vy[r][c] - step
				lat.vy[r][c] = AUTO_K_MIN if nk < AUTO_K_MIN else nk
				lat.decay_events += 1
			}
		}
	}
}

// Physically transmit a conserved wave pulse from region u -> test arrival amplitude at region v!
// Absorbs arrival energy cleanly into ledger. Returns peak arrived energy at (rv, cv).
auto_lat_transmit_probe :: proc "contextless" (
	lat: ^Auto_Lattice,
	ru, cu, rv, cv: int,
	tx_energy: i32,
	steps: int,
	src_tag: u8,
	ops: ^u64,
) -> i32 {
	auto_lat_clear_waves(lat)
	auto_lat_inject(lat, ru, cu, tx_energy, src_tag)
	peak: i32 = 0
	for _ in 0 ..< steps {
		auto_lat_step(lat, ops)
		v := lat.u[rv][cv]
		if v > peak { peak = v }
	}
	auto_lat_clear_waves(lat)
	return peak
}
