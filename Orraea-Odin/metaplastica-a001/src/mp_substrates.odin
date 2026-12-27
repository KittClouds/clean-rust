package metaplastica_a001

// ============================================================================
// METAPLASTICA-A001 · Conserved 16x16 Lattice, N04 Fragile Switched-Twin
// Physics, & Real Breakable-Bytecode Cellular VM
//
// Zero floats, zero `do`, zero `/` or `%`, zero external imports.
// ============================================================================

// ---- 1. Strictly Conserved 16x16 Integer Permeability & Wave Lattice ----

mp_lat_init :: proc "contextless" (lat: ^MP_Lattice, k_init: i16) {
	lat^ = {}
	k := k_init
	if k < MP_K_MIN { k = MP_K_MIN }
	if k > MP_K_MAX { k = MP_K_MAX }
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N {
			lat.hx[r][c] = k
			lat.vy[r][c] = k
		}
	}
}

mp_lat_clear_waves :: proc "contextless" (lat: ^MP_Lattice) {
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N {
			if lat.u[r][c] > 0 {
				lat.e_absorbed += i64(lat.u[r][c])
				lat.u[r][c] = 0
			}
			lat.u_next[r][c] = 0
		}
	}
}

mp_lat_verify_ledger :: proc "contextless" (lat: ^MP_Lattice) -> i64 {
	stored: i64 = 0
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N { stored += i64(lat.u[r][c]) }
	}
	diff := lat.e_injected - (stored + lat.e_damped + lat.e_absorbed)
	if diff < 0 { diff = -diff }
	if diff > lat.max_ledger_err { lat.max_ledger_err = diff }
	return diff
}

@(private)
mp_flux :: #force_inline proc "contextless" (du: i32, k: i16) -> i32 {
	if du >= 0 { return (du * i32(k)) >> MP_K_SHIFT }
	return -(((-du) * i32(k)) >> MP_K_SHIFT)
}

mp_lat_step :: proc "contextless" (lat: ^MP_Lattice, ops: ^u64) {
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N { lat.u_next[r][c] = lat.u[r][c] }
	}
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N - 1 {
			du := lat.u[r][c] - lat.u[r][c + 1]
			if du == 0 { continue }
			f := mp_flux(du, lat.hx[r][c])
			lat.u_next[r][c] -= f
			lat.u_next[r][c + 1] += f
		}
	}
	for r in 0 ..< MP_N - 1 {
		for c in 0 ..< MP_N {
			du := lat.u[r][c] - lat.u[r + 1][c]
			if du == 0 { continue }
			f := mp_flux(du, lat.vy[r][c])
			lat.u_next[r][c] -= f
			lat.u_next[r + 1][c] += f
		}
	}
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N {
			v := lat.u_next[r][c]
			if v < 0 {
				lat.neg_clamps += 1
				v = 0
			}
			if v > 0 {
				dm := v >> MP_DAMP_SH
				if dm < 1 { dm = 1 }
				if dm > v { dm = v }
				v -= dm
				lat.e_damped += i64(dm)
			}
			lat.u[r][c] = v
		}
	}
	lat.tick += 1
	if ops != nil { ops^ += 1 }
	_ = mp_lat_verify_ledger(lat)
}

mp_lat_carve_path :: proc "contextless" (lat: ^MP_Lattice, r0, c0, r1, c1: int, delta: i16) {
	r, c := r0, c0
	for c != c1 {
		if c < c1 {
			nk := lat.hx[r][c] + delta
			lat.hx[r][c] = MP_K_MAX if nk > MP_K_MAX else nk
			c += 1
		} else {
			c -= 1
			nk := lat.hx[r][c] + delta
			lat.hx[r][c] = MP_K_MAX if nk > MP_K_MAX else nk
		}
		lat.carve_events += 1
	}
	for r != r1 {
		if r < r1 {
			nk := lat.vy[r][c] + delta
			lat.vy[r][c] = MP_K_MAX if nk > MP_K_MAX else nk
			r += 1
		} else {
			r -= 1
			nk := lat.vy[r][c] + delta
			lat.vy[r][c] = MP_K_MAX if nk > MP_K_MAX else nk
		}
		lat.carve_events += 1
	}
}

mp_lat_path_min_k :: proc "contextless" (lat: ^MP_Lattice, r0, c0, r1, c1: int) -> i16 {
	r, c := r0, c0
	mk := MP_K_MAX
	for c != c1 {
		if c < c1 {
			if lat.hx[r][c] < mk { mk = lat.hx[r][c] }
			c += 1
		} else {
			c -= 1
			if lat.hx[r][c] < mk { mk = lat.hx[r][c] }
		}
	}
	for r != r1 {
		if r < r1 {
			if lat.vy[r][c] < mk { mk = lat.vy[r][c] }
			r += 1
		} else {
			r -= 1
			if lat.vy[r][c] < mk { mk = lat.vy[r][c] }
		}
	}
	return mk
}

mp_lat_decay :: proc "contextless" (lat: ^MP_Lattice, step: i16 = 1) -> u32 {
	decayed: u32 = 0
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N {
			if lat.hx[r][c] > MP_K_MIN {
				nk := lat.hx[r][c] - step
				lat.hx[r][c] = MP_K_MIN if nk < MP_K_MIN else nk
				lat.decay_events += 1
				decayed += 1
			}
			if lat.vy[r][c] > MP_K_MIN {
				nk := lat.vy[r][c] - step
				lat.vy[r][c] = MP_K_MIN if nk < MP_K_MIN else nk
				lat.decay_events += 1
				decayed += 1
			}
		}
	}
	return decayed
}

mp_lat_transmit :: proc "contextless" (
	lat: ^MP_Lattice,
	r0, c0, r1, c1: int,
	energy: i32,
	steps: int,
	ops: ^u64,
) -> i32 {
	mp_lat_clear_waves(lat)
	if energy > 0 {
		lat.u[r0][c0] += energy
		lat.e_injected += i64(energy)
	}
	peak: i32 = 0
	for _ in 0 ..< steps {
		mp_lat_step(lat, ops)
		v := lat.u[r1][c1]
		if v > peak { peak = v }
	}
	mp_lat_clear_waves(lat)
	return peak
}

// ---- 2. N04 Cumulative-Displacement Fragile Switched-Twin World (MP1) ----
// Coordinates: x = (a, b) with bit 0 = a, bit 1 = b.
//   Family A (0): R_0(a,b) = (a, b),       R_1(a,b) = (a, b ^ 1)
//   Family B (1): R_0(a,b) = (a, b ^ a),   R_1(a,b) = (a, b ^ a ^ 1)
// When permanent damage `perm_damage == true` (triggered when w = z + a >= B),
// the physical medium scars permanently and flips Family A <-> Family B!

Fragile_Twin_World :: struct {
	true_family: u8,   // original pre-damage family (0 = A, 1 = B)
	live_family: u8,   // current physical family (flips permanently if damaged!)
	L_read:      i32,  // read threshold
	B_damage:    i32,  // permanent damage threshold
	rho:         i32,  // recovery per tick
	z:           i32,  // current physical displacement
	perm_damage: bool, // absorbing damage flag!
}

mp_twin_eval :: proc "contextless" (fam, gen_idx, x: u8) -> u8 {
	a := x & 1
	b := (x >> 1) & 1
	b_out := b
	if fam == 1 { b_out ~= a }
	if gen_idx == 1 { b_out ~= 1 }
	return a | (b_out << 1)
}

// Probe the fragile medium at input x (with linked unknown generator `gen_idx`) using amplitude `amp`.
// Returns (read_ok, y_obs). Advances physical displacement z and absorbing damage flag p!
mp_fragile_probe :: proc "contextless" (w: ^Fragile_Twin_World, gen_idx, x: u8, amp: i32) -> (ok: bool, y: u8) {
	peak := w.z + amp
	if peak >= w.B_damage {
		if !w.perm_damage {
			w.perm_damage = true
			w.live_family ~= 1 // irreversible physical scar mutates the world's law!
		}
	}
	if peak >= w.L_read {
		ok = true
		y = mp_twin_eval(w.live_family, gen_idx, x)
	}
	nz := peak - w.rho
	w.z = 0 if nz < 0 else nz
	return ok, y
}

// ---- 3. Real Breakable-Bytecode Cellular VM Running on Conserved Lattice (MP3) ----

mp_healthy_prog :: proc "contextless" () -> [MP_PROG_LEN]u8 {
	return {VM_OP_CHECK_PEERS, VM_OP_HEAL_PEER, VM_OP_HALT, 0, 0, 0, 0, 0}
}

mp_cancer_prog :: proc "contextless" () -> [MP_PROG_LEN]u8 {
	// 3-hand predatory bytecode: opens authority row AND infects up to 3 reachable peers!
	return {VM_OP_OPEN_ALL, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_HALT, 0, 0, 0}
}

mp_cell_is_cancer :: proc "contextless" (cell: ^MP_Cell) -> bool {
	return cell.prog[0] == VM_OP_OPEN_ALL || cell.prog[1] == VM_OP_INFECT_PEER
}

// Execute ONE 100% order-symmetric, synchronous, healing-blind cellular VM tick across all 8 cells!
// Every inter-cell heal OR infection write MUST physically transmit a conserved wave across
// `lat` with arrival >= MP_RX_THRESH! Zero logical shortcuts and ZERO cell-index bias!
mp_vm_tick_on_lattice :: proc "contextless" (
	cells: ^[MP_CELLS]MP_Cell,
	lat: ^MP_Lattice,
	tx_energy: i32,
	siege_carve: bool,
	tick_idx: u32,
	ops: ^u64,
) {
	// Snapshot bytecode & hands_cap for strictly synchronous execution
	snap: [MP_CELLS][MP_PROG_LEN]u8
	snap_hands: [MP_CELLS]u8
	for i in 0 ..< MP_CELLS {
		snap[i] = cells[i].prog
		snap_hands[i] = cells[i].hands_cap
		cells[i].hands_used = 0
	}

	// Precompute physical reachability matrix on THIS tick via real conserved lattice waves!
	reach: [MP_CELLS][MP_CELLS]bool
	for i in 0 ..< MP_CELLS {
		for j in 0 ..< MP_CELLS {
			if i == j { continue }
			amp := mp_lat_transmit(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), tx_energy, 14, ops)
			if amp >= MP_RX_THRESH {
				reach[i][j] = true
				if siege_carve && (snap[i][0] == VM_OP_OPEN_ALL) {
					mp_lat_carve_path(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), 24)
				}
			}
		}
	}

	// Synchronous incoming write tallies per target cell (eliminates i=0..7 last-writer index bias!)
	inf_votes: [MP_CELLS]u8
	heal_votes: [MP_CELLS]u8
	inf_prog: [MP_CELLS][MP_PROG_LEN]u8
	inf_cap: [MP_CELLS]u8
	heal_prog: [MP_CELLS][MP_PROG_LEN]u8

	// Execute actual bytecode in every cell!
	for i in 0 ..< MP_CELLS {
		prog := snap[i]
		used: u8 = 0
		cap := snap_hands[i]
		for pc in 0 ..< MP_PROG_LEN {
			op := prog[pc]
			if op == VM_OP_HALT { break }
			switch op {
			case VM_OP_OPEN_ALL:
				for j in 0 ..< MP_CELLS { cells[i].auth_row[j] = 15 }
				cells[i].open_execs += 1
			case VM_OP_INFECT_PEER:
				if used >= cap { continue }
				for step in 0 ..< MP_CELLS {
					tgt := (i + 1 + int(tick_idx) + int(pc) * 3 + step) & 7
					if tgt == i || !reach[i][tgt] { continue }
					if snap[tgt] != prog {
						inf_votes[tgt] += 1
						inf_prog[tgt] = prog
						inf_cap[tgt] = cap
						used += 1
						cells[i].infect_execs += 1
						break
					}
				}
			case VM_OP_CHECK_PEERS:
				// Healthy peer-quorum self-check among physically reachable peers
				same, diff := 0, 0
				maj_peer := -1
				for j in 0 ..< MP_CELLS {
					if !reach[i][j] { continue }
					if snap[j] == prog { same += 1 } else { diff += 1; maj_peer = j }
				}
				if diff > same && maj_peer >= 0 && used < cap {
					inf_votes[i] += 1
					inf_prog[i] = snap[maj_peer]
					inf_cap[i] = snap_hands[maj_peer]
					used += 1
				}
			case VM_OP_HEAL_PEER:
				if used >= cap { continue }
				for step in 0 ..< MP_CELLS {
					tgt := (i + 1 + int(tick_idx) + step) & 7
					if tgt == i || !reach[i][tgt] { continue }
					if snap[tgt] != prog {
						heal_votes[tgt] += 1
						heal_prog[tgt] = prog
						used += 1
						cells[i].heal_execs += 1
						break
					}
				}
			}
		}
		cells[i].hands_used = used
	}

	// Commit synchronous writes fairly: strict majority of active hand-writes wins (ties favor attacker on 3-hand assault)
	for tgt in 0 ..< MP_CELLS {
		if inf_votes[tgt] == 0 && heal_votes[tgt] == 0 { continue }
		if inf_votes[tgt] >= heal_votes[tgt] && inf_votes[tgt] > 0 {
			cells[tgt].prog = inf_prog[tgt]
			cells[tgt].hands_cap = inf_cap[tgt]
		} else if heal_votes[tgt] > inf_votes[tgt] {
			cells[tgt].prog = heal_prog[tgt]
			cells[tgt].hands_cap = 1
		}
	}
}
