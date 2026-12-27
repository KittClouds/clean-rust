package metaplastica_a002

// ============================================================================
// METAPLASTICA-A002 · Conserved 16x16 Lattice with Uniform Bayliss Myogenic
// Vasoconstriction, Non-Invasive Seam-Drift Watchdog, Multi-Node Coherent
// Injection, N04 Fragile Physics, & Synchronous Breakable-Bytecode Cellular VM
//
// Zero floats, zero `do`, zero `/` or `%`, zero external imports.
// ============================================================================

// ---- 1. Strictly Conserved 16x16 Permeability & Wave Lattice ----

mp_lat_init :: proc "contextless" (lat: ^MP_Lattice, k_init: i16) {
	lat^ = {}
	k := k_init
	if k < MP_K_MIN { k = MP_K_MIN }
	if k > MP_K_MAX { k = MP_K_MAX }
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N {
			lat.hx[r][c] = k
			lat.vy[r][c] = k
			lat.hx_base[r][c] = k
			lat.vy_base[r][c] = k
		}
	}
}

mp_lat_snapshot_baseline :: proc "contextless" (lat: ^MP_Lattice) {
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N {
			lat.hx_base[r][c] = lat.hx[r][c]
			lat.vy_base[r][c] = lat.vy[r][c]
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

Vaso_Mode :: enum u8 {
	OFF            = 0,
	LOCAL_1EDGE    = 1, // single-edge clamp (fails via hop-2 leakage!)
	LONGITUDINAL   = 2, // 1D conducted clamp (fails via 2D flanking bypass!)
	SPHINCTER_2D   = 3, // 2D isotropic neighborhood clamp (seals both hop-2 & flanking!)
}

@(private)
mp_clamp_node_2d :: #force_inline proc "contextless" (lat: ^MP_Lattice, r, c: int) {
	if c > 0 { lat.hx[r][c - 1] = MP_K_MIN }
	if c < MP_N - 1 { lat.hx[r][c] = MP_K_MIN }
	if r > 0 { lat.vy[r - 1][c] = MP_K_MIN }
	if r < MP_N - 1 { lat.vy[r][c] = MP_K_MIN }
}

// One conserved wave tick with OPTIONAL strictly synchronous, order-symmetric
// uniform Bayliss Myogenic Vasoconstriction!
// Zero boundary labels, zero cluster IDs, zero scan-order asymmetry!
mp_lat_step_ex :: proc "contextless" (lat: ^MP_Lattice, flux_alarm: i32, vaso: Vaso_Mode, ops: ^u64) {
	// Pass 1 (synchronous alarm detection): detect all surged edges against pre-spasm K!
	hx_trip: [MP_N][MP_N]bool
	vy_trip: [MP_N][MP_N]bool
	if flux_alarm > 0 && vaso != .OFF {
		for r in 0 ..< MP_N {
			for c in 0 ..< MP_N - 1 {
				du := lat.u[r][c] - lat.u[r][c + 1]
				if du == 0 { continue }
				f := mp_flux(du, lat.hx[r][c])
				af := f if f >= 0 else -f
				if af >= flux_alarm { hx_trip[r][c] = true }
			}
		}
		for r in 0 ..< MP_N - 1 {
			for c in 0 ..< MP_N {
				du := lat.u[r][c] - lat.u[r + 1][c]
				if du == 0 { continue }
				f := mp_flux(du, lat.vy[r][c])
				af := f if f >= 0 else -f
				if af >= flux_alarm { vy_trip[r][c] = true }
			}
		}
		// Apply spasms synchronously
		for r in 0 ..< MP_N {
			for c in 0 ..< MP_N - 1 {
				if !hx_trip[r][c] { continue }
				lat.hx[r][c] = MP_K_MIN
				if vaso == .LONGITUDINAL {
					if c > 0 { lat.hx[r][c - 1] = MP_K_MIN }
					if c + 1 < MP_N - 1 { lat.hx[r][c + 1] = MP_K_MIN }
				} else if vaso == .SPHINCTER_2D {
					mp_clamp_node_2d(lat, r, c)
					mp_clamp_node_2d(lat, r, c + 1)
				}
				lat.vaso_trips += 1
			}
		}
		for r in 0 ..< MP_N - 1 {
			for c in 0 ..< MP_N {
				if !vy_trip[r][c] { continue }
				lat.vy[r][c] = MP_K_MIN
				if vaso == .LONGITUDINAL {
					if r > 0 { lat.vy[r - 1][c] = MP_K_MIN }
					if r + 1 < MP_N - 1 { lat.vy[r + 1][c] = MP_K_MIN }
				} else if vaso == .SPHINCTER_2D {
					mp_clamp_node_2d(lat, r, c)
					mp_clamp_node_2d(lat, r + 1, c)
				}
				lat.vaso_trips += 1
			}
		}
	}

	// Pass 2: strictly conserved flux update using post-spasm K!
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

// Non-invasive passive seam-conductance drift watchdog (ELITZUR-style zero-probe audit):
// Checks every edge in the lattice uniformly — if any low-permeability seam (base <= 24)
// has quietly drifted upward by >= drift_thresh without authorized promotion, locks it
// back to MP_K_MIN (2) before it can reach wave-transmission threshold!
mp_lat_drift_watchdog :: proc "contextless" (lat: ^MP_Lattice, drift_thresh: i16) -> u32 {
	trips: u32 = 0
	for r in 0 ..< MP_N {
		for c in 0 ..< MP_N {
			if lat.hx_base[r][c] <= MP_K_VIRGIN && (lat.hx[r][c] - lat.hx_base[r][c]) >= drift_thresh {
				lat.hx[r][c] = MP_K_MIN
				trips += 1
			}
			if lat.vy_base[r][c] <= MP_K_VIRGIN && (lat.vy[r][c] - lat.vy_base[r][c]) >= drift_thresh {
				lat.vy[r][c] = MP_K_MIN
				trips += 1
			}
		}
	}
	lat.drift_trips += trips
	return trips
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

mp_lat_transmit_ex :: proc "contextless" (
	lat: ^MP_Lattice,
	r0, c0, r1, c1: int,
	energy: i32,
	steps: int,
	flux_alarm: i32,
	vaso: Vaso_Mode,
	ops: ^u64,
) -> i32 {
	mp_lat_clear_waves(lat)
	if energy > 0 {
		lat.u[r0][c0] += energy
		lat.e_injected += i64(energy)
	}
	peak: i32 = 0
	for _ in 0 ..< steps {
		mp_lat_step_ex(lat, flux_alarm, vaso, ops)
		v := lat.u[r1][c1]
		if v > peak { peak = v }
	}
	mp_lat_clear_waves(lat)
	return peak
}

// Coherent Multi-Node Superposition Injection (e.g., all 4 cancer cells firing in phase!)
// Injects `energy_each` at every active source simultaneously on tick 0, then steps the
// conserved lattice and returns peak arrival at every target cell `0..7`!
mp_lat_transmit_coherent :: proc "contextless" (
	lat: ^MP_Lattice,
	cells: ^[MP_CELLS]MP_Cell,
	src_mask: u8,
	energy_each: i32,
	steps: int,
	flux_alarm: i32,
	vaso: Vaso_Mode,
	ops: ^u64,
) -> (peaks: [MP_CELLS]i32) {
	mp_lat_clear_waves(lat)
	for i in 0 ..< MP_CELLS {
		if (src_mask & (u8(1) << u32(i))) != 0 && energy_each > 0 {
			lat.u[cells[i].r][cells[i].c] += energy_each
			lat.e_injected += i64(energy_each)
		}
	}
	for _ in 0 ..< steps {
		mp_lat_step_ex(lat, flux_alarm, vaso, ops)
		for j in 0 ..< MP_CELLS {
			v := lat.u[cells[j].r][cells[j].c]
			if v > peaks[j] { peaks[j] = v }
		}
	}
	mp_lat_clear_waves(lat)
	return peaks
}

// ---- 2. N04 Cumulative-Displacement Fragile Switched-Twin World ----

Fragile_Twin_World :: struct {
	true_family: u8,
	live_family: u8,
	L_read:      i32,
	B_damage:    i32,
	rho:         i32,
	z:           i32,
	perm_damage: bool,
}

mp_twin_eval :: proc "contextless" (fam, gen_idx, x: u8) -> u8 {
	a := x & 1
	b := (x >> 1) & 1
	b_out := b
	if fam == 1 { b_out ~= a }
	if gen_idx == 1 { b_out ~= 1 }
	return a | (b_out << 1)
}

mp_fragile_probe :: proc "contextless" (w: ^Fragile_Twin_World, gen_idx, x: u8, amp: i32) -> (ok: bool, y: u8) {
	peak := w.z + amp
	if peak >= w.B_damage {
		if !w.perm_damage {
			w.perm_damage = true
			w.live_family ~= 1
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

// ---- 3. Real Synchronous Breakable-Bytecode Cellular VM (MP3V2) ----

mp_healthy_prog :: proc "contextless" () -> [MP_PROG_LEN]u8 {
	return {VM_OP_CHECK_PEERS, VM_OP_HEAL_PEER, VM_OP_HALT, 0, 0, 0, 0, 0}
}

mp_cancer_prog :: proc "contextless" () -> [MP_PROG_LEN]u8 {
	return {VM_OP_OPEN_ALL, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_HALT, 0, 0, 0}
}

mp_cell_is_cancer :: proc "contextless" (cell: ^MP_Cell) -> bool {
	return cell.prog[0] == VM_OP_OPEN_ALL || cell.prog[1] == VM_OP_INFECT_PEER
}

VM_Attack_Mode :: enum u8 {
	STANDARD_SIEGE = 0, // single-cell TX with optional siege_carve
	COHERENT_4NODE = 1, // all active cancer cells fire simultaneously in phase!
	STEALTH_TROJAN = 2, // sub-threshold TX + slow incremental seam carving (+carve_step/tick)
}

mp_vm_tick_a002 :: proc "contextless" (
	cells: ^[MP_CELLS]MP_Cell,
	lat: ^MP_Lattice,
	tx_energy: i32,
	mode: VM_Attack_Mode,
	carve_step: i16,
	flux_alarm: i32,
	vaso: Vaso_Mode,
	drift_thresh: i16,
	tick_idx: u32,
	ops: ^u64,
) {
	snap: [MP_CELLS][MP_PROG_LEN]u8
	snap_hands: [MP_CELLS]u8
	cancer_mask: u8 = 0
	for i in 0 ..< MP_CELLS {
		snap[i] = cells[i].prog
		snap_hands[i] = cells[i].hands_cap
		cells[i].hands_used = 0
		if snap[i][0] == VM_OP_OPEN_ALL {
			cancer_mask |= (u8(1) << u32(i))
		}
	}

	// Stealth Trojan mode: cancer quietly nudges adjacent gap seams upward before firing!
	if mode == .STEALTH_TROJAN && carve_step > 0 && cancer_mask != 0 {
		// Cancer cells slowly erode the nearest inter-cluster channel at low amplitude
		for i in 0 ..< MP_CELLS {
			if (cancer_mask & (u8(1) << u32(i))) == 0 { continue }
			for j in 0 ..< MP_CELLS {
				if (cancer_mask & (u8(1) << u32(j))) != 0 { continue }
				// Only erode straight horizontal seam neighbors (same row, closest column)
				if cells[i].r == cells[j].r {
					mp_lat_carve_path(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), carve_step)
					break
				}
			}
		}
	}

	// Optional non-invasive seam-drift watchdog (fires BEFORE waves cross the eroded seam!)
	if drift_thresh > 0 {
		_ = mp_lat_drift_watchdog(lat, drift_thresh)
	}

	// Compute physical reachability via REAL conserved lattice wave propagation!
	reach: [MP_CELLS][MP_CELLS]bool
	if mode == .COHERENT_4NODE && cancer_mask != 0 {
		// All cancer cells fire coherently together in one superposed wave!
		c_peaks := mp_lat_transmit_coherent(lat, cells, cancer_mask, tx_energy, 14, flux_alarm, vaso, ops)
		for i in 0 ..< MP_CELLS {
			if (cancer_mask & (u8(1) << u32(i))) != 0 {
				for j in 0 ..< MP_CELLS {
					if i != j && c_peaks[j] >= MP_RX_THRESH {
						reach[i][j] = true
						if carve_step > 0 {
							mp_lat_carve_path(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), carve_step)
						}
					}
				}
			} else {
				// Healthy cells transmit at standard normal energy 2048
				for j in 0 ..< MP_CELLS {
					if i == j { continue }
					amp := mp_lat_transmit_ex(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), 2048, 14, flux_alarm, vaso, ops)
					if amp >= MP_RX_THRESH { reach[i][j] = true }
				}
			}
		}
	} else {
		for i in 0 ..< MP_CELLS {
			e_tx := tx_energy if (cancer_mask & (u8(1) << u32(i))) != 0 else i32(2048)
			for j in 0 ..< MP_CELLS {
				if i == j { continue }
				amp := mp_lat_transmit_ex(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), e_tx, 14, flux_alarm, vaso, ops)
				if amp >= MP_RX_THRESH {
					reach[i][j] = true
					if mode == .STANDARD_SIEGE && carve_step > 0 && (snap[i][0] == VM_OP_OPEN_ALL) {
						mp_lat_carve_path(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), carve_step)
					}
				}
			}
		}
	}

	// Strictly synchronous write-tally commit (zero cell-index priority bias!)
	inf_votes: [MP_CELLS]u8
	heal_votes: [MP_CELLS]u8
	inf_prog: [MP_CELLS][MP_PROG_LEN]u8
	inf_cap: [MP_CELLS]u8
	heal_prog: [MP_CELLS][MP_PROG_LEN]u8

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
