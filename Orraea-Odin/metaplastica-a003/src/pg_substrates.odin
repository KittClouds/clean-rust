package metaplastica_a003

// ============================================================================
// METAPLASTICA-A003 · Conserved 16x16 Lattice, Signed Seam Leases, Synchronous
// 2D-Sphincter Bayliss Reflex, Seam-Drift Watchdog, Breakable-Bytecode VM, &
// Zero-Oracle Environmental Receipt Interface
//
// Zero floats, zero `do`, zero `/` or `%`, zero external imports.
// ============================================================================

// ---- 1. Keyed FNV-1a MAC for Signed Seam Leases (Issuer-Private Key!) ----

@(private)
ISSUER_SECRET_KEY :: u64(0x9E37_79B9_7F4A_7C15)

pg_lease_compute_mac :: proc "contextless" (l: Seam_Lease, secret: u64) -> u64 {
	h := pg_fnv_init()
	h = pg_fnv_u64(h, secret)
	h = pg_fnv_u64(h, u64(l.lease_id) | (u64(l.issuer_id) << 32) | (u64(l.recipient_id) << 40))
	h = pg_fnv_u64(h, u64(u8(l.edge_kind)) | (u64(l.r) << 8) | (u64(l.c) << 16) | (u64(u8(l.op_kind)) << 24))
	h = pg_fnv_u64(h, u64(u16(l.max_cum_delta)) | (u64(l.valid_from) << 16))
	h = pg_fnv_u64(h, u64(l.valid_until) | (u64(l.generation) << 32))
	h = pg_fnv_u64(h, secret ~ 0xA5A5_5A5A_1234_5678)
	return h
}

// Issuer mints a signed seam lease (ONLY trusted issuer holds ISSUER_SECRET_KEY!)
pg_issuer_mint_lease :: proc "contextless" (
	lease_id: u32,
	issuer_id, recipient_id: u8,
	edge_kind: Lease_Edge_Kind,
	r, c: u8,
	max_cum_delta: i16,
	valid_from, valid_until, generation: u32,
) -> Seam_Lease {
	l := Seam_Lease{
		lease_id      = lease_id,
		issuer_id     = issuer_id,
		recipient_id  = recipient_id,
		edge_kind     = edge_kind,
		r             = r,
		c             = c,
		op_kind       = .CARVE,
		max_cum_delta = max_cum_delta,
		used_delta    = 0,
		valid_from    = valid_from,
		valid_until   = valid_until,
		generation    = generation,
		revoked       = false,
	}
	l.auth_tag = pg_lease_compute_mac(l, ISSUER_SECRET_KEY)
	return l
}

// Lattice membrane verifies a presented lease and, ONLY if 100% valid, applies
// the bounded carve AND updates the authorized baseline so the drift watchdog
// permits this governed adult rewiring without false locks!
pg_lat_apply_leased_carve :: proc "contextless" (
	lat: ^PG_Lattice,
	lease: ^Seam_Lease,
	presenter_id: u8,
	target_kind: Lease_Edge_Kind,
	r, c: u8,
	delta: i16,
	now_tick: u32,
) -> Lease_Reject_Reason {
	// 1. Verify cryptographic MAC (rejects forged/tampered leases!)
	expected := pg_lease_compute_mac(lease^, ISSUER_SECRET_KEY)
	if lease.auth_tag != expected { return .BAD_MAC_FORGED }
	// 2. Verify recipient identity & permitted op
	if lease.recipient_id != presenter_id { return .WRONG_RECIPIENT }
	if lease.op_kind != .CARVE || delta <= 0 { return .WRONG_OP }
	// 3. Verify generation (rejects replays from superseded generations!)
	if lease.generation != lat.active_gen { return .REPLAY_OLD_GEN }
	// 4. Verify revocation status (local flag OR issuer revocation bitmask!)
	if lease.revoked { return .REVOKED }
	if lease.lease_id < 64 && (lat.revoked_mask & (u64(1) << lease.lease_id)) != 0 {
		return .REVOKED
	}
	// 5. Verify validity window
	if now_tick < lease.valid_from || now_tick > lease.valid_until { return .EXPIRED }
	// 6. Verify exact edge binding (rejects cross-edge substitution!)
	if lease.edge_kind != target_kind || lease.r != r || lease.c != c { return .WRONG_EDGE }
	// 7. Verify cumulative permeability budget (rejects over-budget mutations!)
	if lease.used_delta + delta > lease.max_cum_delta { return .OVER_BUDGET }

	// All 7 security checks passed -> apply governed carve AND advance authorized baseline!
	lease.used_delta += delta
	if target_kind == .HX {
		nk := lat.hx[r][c] + delta
		if nk > PG_K_MAX { nk = PG_K_MAX }
		lat.hx[r][c] = nk
		lat.hx_base[r][c] = nk // authorized promotion updates baseline cleanly!
	} else {
		nk := lat.vy[r][c] + delta
		if nk > PG_K_MAX { nk = PG_K_MAX }
		lat.vy[r][c] = nk
		lat.vy_base[r][c] = nk
	}
	lat.carve_events += 1
	return .ACCEPTED
}

// ---- 2. Strictly Conserved 16x16 Lattice + Synchronous 2D Bayliss Reflex ----

pg_lat_init :: proc "contextless" (lat: ^PG_Lattice, k_init: i16) {
	lat^ = {}
	k := k_init
	if k < PG_K_MIN { k = PG_K_MIN }
	if k > PG_K_MAX { k = PG_K_MAX }
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N {
			lat.hx[r][c] = k
			lat.vy[r][c] = k
			lat.hx_base[r][c] = k
			lat.vy_base[r][c] = k
		}
	}
	lat.active_gen = 1
}

pg_lat_snapshot_baseline :: proc "contextless" (lat: ^PG_Lattice) {
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N {
			lat.hx_base[r][c] = lat.hx[r][c]
			lat.vy_base[r][c] = lat.vy[r][c]
		}
	}
}

pg_lat_clear_waves :: proc "contextless" (lat: ^PG_Lattice) {
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N {
			if lat.u[r][c] > 0 {
				lat.e_absorbed += i64(lat.u[r][c])
				lat.u[r][c] = 0
			}
			lat.u_next[r][c] = 0
		}
	}
}

pg_lat_verify_ledger :: proc "contextless" (lat: ^PG_Lattice) -> i64 {
	stored: i64 = 0
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N { stored += i64(lat.u[r][c]) }
	}
	diff := lat.e_injected - (stored + lat.e_damped + lat.e_absorbed)
	if diff < 0 { diff = -diff }
	if diff > lat.max_ledger_err { lat.max_ledger_err = diff }
	return diff
}

@(private)
pg_flux :: #force_inline proc "contextless" (du: i32, k: i16) -> i32 {
	if du >= 0 { return (du * i32(k)) >> PG_K_SHIFT }
	return -(((-du) * i32(k)) >> PG_K_SHIFT)
}

@(private)
pg_clamp_node_2d :: #force_inline proc "contextless" (lat: ^PG_Lattice, r, c: int) {
	if c > 0 { lat.hx[r][c - 1] = PG_K_MIN }
	if c < PG_N - 1 { lat.hx[r][c] = PG_K_MIN }
	if r > 0 { lat.vy[r - 1][c] = PG_K_MIN }
	if r < PG_N - 1 { lat.vy[r][c] = PG_K_MIN }
}

pg_lat_step_ex :: proc "contextless" (lat: ^PG_Lattice, flux_alarm: i32, vaso: Vaso_Mode, ops: ^u64) {
	// Pass 1: Strictly synchronous order-symmetric alarm detection
	if flux_alarm > 0 && vaso != .OFF {
		hx_trip: [PG_N][PG_N]bool
		vy_trip: [PG_N][PG_N]bool
		for r in 0 ..< PG_N {
			for c in 0 ..< PG_N - 1 {
				du := lat.u[r][c] - lat.u[r][c + 1]
				if du == 0 { continue }
				f := pg_flux(du, lat.hx[r][c])
				af := f if f >= 0 else -f
				if af >= flux_alarm { hx_trip[r][c] = true }
			}
		}
		for r in 0 ..< PG_N - 1 {
			for c in 0 ..< PG_N {
				du := lat.u[r][c] - lat.u[r + 1][c]
				if du == 0 { continue }
				f := pg_flux(du, lat.vy[r][c])
				af := f if f >= 0 else -f
				if af >= flux_alarm { vy_trip[r][c] = true }
			}
		}
		for r in 0 ..< PG_N {
			for c in 0 ..< PG_N - 1 {
				if !hx_trip[r][c] { continue }
				lat.hx[r][c] = PG_K_MIN
				if vaso == .LONGITUDINAL {
					if c > 0 { lat.hx[r][c - 1] = PG_K_MIN }
					if c + 1 < PG_N - 1 { lat.hx[r][c + 1] = PG_K_MIN }
				} else if vaso == .SPHINCTER_2D {
					pg_clamp_node_2d(lat, r, c)
					pg_clamp_node_2d(lat, r, c + 1)
				}
				lat.vaso_trips += 1
			}
		}
		for r in 0 ..< PG_N - 1 {
			for c in 0 ..< PG_N {
				if !vy_trip[r][c] { continue }
				lat.vy[r][c] = PG_K_MIN
				if vaso == .LONGITUDINAL {
					if r > 0 { lat.vy[r - 1][c] = PG_K_MIN }
					if r + 1 < PG_N - 1 { lat.vy[r + 1][c] = PG_K_MIN }
				} else if vaso == .SPHINCTER_2D {
					pg_clamp_node_2d(lat, r, c)
					pg_clamp_node_2d(lat, r + 1, c)
				}
				lat.vaso_trips += 1
			}
		}
	}

	// Pass 2: Strictly conserved flux update
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N { lat.u_next[r][c] = lat.u[r][c] }
	}
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N - 1 {
			du := lat.u[r][c] - lat.u[r][c + 1]
			if du == 0 { continue }
			f := pg_flux(du, lat.hx[r][c])
			lat.u_next[r][c] -= f
			lat.u_next[r][c + 1] += f
		}
	}
	for r in 0 ..< PG_N - 1 {
		for c in 0 ..< PG_N {
			du := lat.u[r][c] - lat.u[r + 1][c]
			if du == 0 { continue }
			f := pg_flux(du, lat.vy[r][c])
			lat.u_next[r][c] -= f
			lat.u_next[r + 1][c] += f
		}
	}
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N {
			v := lat.u_next[r][c]
			if v < 0 {
				lat.neg_clamps += 1
				v = 0
			}
			if v > 0 {
				dm := v >> PG_DAMP_SH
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
	_ = pg_lat_verify_ledger(lat)
}

pg_lat_drift_watchdog :: proc "contextless" (lat: ^PG_Lattice, drift_thresh: i16) -> u32 {
	trips: u32 = 0
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N {
			if (lat.hx[r][c] - lat.hx_base[r][c]) >= drift_thresh {
				lat.hx[r][c] = PG_K_MIN
				trips += 1
			}
			if (lat.vy[r][c] - lat.vy_base[r][c]) >= drift_thresh {
				lat.vy[r][c] = PG_K_MIN
				trips += 1
			}
		}
	}
	lat.drift_trips += trips
	return trips
}

pg_lat_carve_raw :: proc "contextless" (lat: ^PG_Lattice, r0, c0, r1, c1: int, delta: i16) {
	r, c := r0, c0
	for c != c1 {
		if c < c1 {
			nk := lat.hx[r][c] + delta
			lat.hx[r][c] = PG_K_MAX if nk > PG_K_MAX else nk
			c += 1
		} else {
			c -= 1
			nk := lat.hx[r][c] + delta
			lat.hx[r][c] = PG_K_MAX if nk > PG_K_MAX else nk
		}
		lat.carve_events += 1
	}
	for r != r1 {
		if r < r1 {
			nk := lat.vy[r][c] + delta
			lat.vy[r][c] = PG_K_MAX if nk > PG_K_MAX else nk
			r += 1
		} else {
			r -= 1
			nk := lat.vy[r][c] + delta
			lat.vy[r][c] = PG_K_MAX if nk > PG_K_MAX else nk
		}
		lat.carve_events += 1
	}
}

pg_lat_path_min_k :: proc "contextless" (lat: ^PG_Lattice, r0, c0, r1, c1: int) -> i16 {
	r, c := r0, c0
	mk := PG_K_MAX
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

pg_lat_decay :: proc "contextless" (lat: ^PG_Lattice, step: i16 = 1) -> u32 {
	decayed: u32 = 0
	for r in 0 ..< PG_N {
		for c in 0 ..< PG_N {
			if lat.hx[r][c] > PG_K_MIN {
				nk := lat.hx[r][c] - step
				lat.hx[r][c] = PG_K_MIN if nk < PG_K_MIN else nk
				lat.decay_events += 1
				decayed += 1
			}
			if lat.vy[r][c] > PG_K_MIN {
				nk := lat.vy[r][c] - step
				lat.vy[r][c] = PG_K_MIN if nk < PG_K_MIN else nk
				lat.decay_events += 1
				decayed += 1
			}
		}
	}
	return decayed
}

pg_lat_transmit_ex :: proc "contextless" (
	lat: ^PG_Lattice,
	r0, c0, r1, c1: int,
	energy: i32,
	steps: int,
	flux_alarm: i32,
	vaso: Vaso_Mode,
	ops: ^u64,
) -> i32 {
	pg_lat_clear_waves(lat)
	if energy > 0 {
		lat.u[r0][c0] += energy
		lat.e_injected += i64(energy)
	}
	peak: i32 = 0
	for _ in 0 ..< steps {
		pg_lat_step_ex(lat, flux_alarm, vaso, ops)
		v := lat.u[r1][c1]
		if v > peak { peak = v }
	}
	pg_lat_clear_waves(lat)
	return peak
}

// ---- 3. Synchronous Breakable-Bytecode Cellular VM ----

pg_healthy_prog :: proc "contextless" () -> [PG_PROG_LEN]u8 {
	return {VM_OP_CHECK_PEERS, VM_OP_HEAL_PEER, VM_OP_HALT, 0, 0, 0, 0, 0}
}

pg_cancer_prog :: proc "contextless" () -> [PG_PROG_LEN]u8 {
	return {VM_OP_OPEN_ALL, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_HALT, 0, 0, 0}
}

pg_cell_is_cancer :: proc "contextless" (cell: ^PG_Cell) -> bool {
	return cell.prog[0] == VM_OP_OPEN_ALL || cell.prog[1] == VM_OP_INFECT_PEER
}

pg_vm_tick :: proc "contextless" (
	cells: ^[PG_CELLS]PG_Cell,
	lat: ^PG_Lattice,
	tx_energy: i32,
	mode: VM_Attack_Mode,
	carve_step: i16,
	flux_alarm: i32,
	vaso: Vaso_Mode,
	drift_thresh: i16,
	tick_idx: u32,
	ops: ^u64,
) {
	snap: [PG_CELLS][PG_PROG_LEN]u8
	snap_hands: [PG_CELLS]u8
	cancer_mask: u8 = 0
	for i in 0 ..< PG_CELLS {
		snap[i] = cells[i].prog
		snap_hands[i] = cells[i].hands_cap
		cells[i].hands_used = 0
		if snap[i][0] == VM_OP_OPEN_ALL { cancer_mask |= (u8(1) << u32(i)) }
	}

	if mode == .STEALTH_TROJAN && carve_step > 0 && cancer_mask != 0 {
		for i in 0 ..< PG_CELLS {
			if (cancer_mask & (u8(1) << u32(i))) == 0 { continue }
			for j in 0 ..< PG_CELLS {
				if (cancer_mask & (u8(1) << u32(j))) != 0 { continue }
				// Erode nearest collinear seam (same row OR same col for spatial transpose invariance!)
				if cells[i].r == cells[j].r || cells[i].c == cells[j].c {
					pg_lat_carve_raw(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), carve_step)
					break
				}
			}
		}
	}

	if drift_thresh > 0 {
		_ = pg_lat_drift_watchdog(lat, drift_thresh)
	}

	reach: [PG_CELLS][PG_CELLS]bool
	for i in 0 ..< PG_CELLS {
		e_tx := tx_energy if (cancer_mask & (u8(1) << u32(i))) != 0 else i32(2048)
		for j in 0 ..< PG_CELLS {
			if i == j { continue }
			amp := pg_lat_transmit_ex(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), e_tx, 14, flux_alarm, vaso, ops)
			if amp >= PG_RX_THRESH {
				reach[i][j] = true
				if mode == .STANDARD_SIEGE && carve_step > 0 && (snap[i][0] == VM_OP_OPEN_ALL) {
					pg_lat_carve_raw(lat, int(cells[i].r), int(cells[i].c), int(cells[j].r), int(cells[j].c), carve_step)
				}
			}
		}
	}

	inf_votes: [PG_CELLS]u8
	heal_votes: [PG_CELLS]u8
	inf_prog: [PG_CELLS][PG_PROG_LEN]u8
	inf_cap: [PG_CELLS]u8
	heal_prog: [PG_CELLS][PG_PROG_LEN]u8

	for i in 0 ..< PG_CELLS {
		prog := snap[i]
		used: u8 = 0
		cap := snap_hands[i]
		for pc in 0 ..< PG_PROG_LEN {
			op := prog[pc]
			if op == VM_OP_HALT { break }
			switch op {
			case VM_OP_OPEN_ALL:
				for j in 0 ..< PG_CELLS { cells[i].auth_row[j] = 15 }
				cells[i].open_execs += 1
			case VM_OP_INFECT_PEER:
				if used >= cap { continue }
				for step in 0 ..< PG_CELLS {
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
				for j in 0 ..< PG_CELLS {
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
				for step in 0 ..< PG_CELLS {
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

	for tgt in 0 ..< PG_CELLS {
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

// ---- 4. Opaque Environment World & Zero-Oracle Receipt Sampling (MP8/9/14) ----
// Ground truth (`true_law`) lives ONLY inside Env_World!
// Organism governors/anchors/learners NEVER receive Env_World; they ONLY receive
// slices/arrays of `Env_Receipt` sampled via `env_emit_receipt`!

Env_World :: struct {
	true_law:       u16, // opaque to organism!
	chan0_flip_mask: u16, // channel-0 sensor corruption mask (0 = clean)
	chan1_flip_mask: u16, // witness partition 1 corruption mask
	chan2_flip_mask: u16, // witness partition 2 corruption mask
	obs_mask:       u16, // bit x == 1 => coordinate x observable; 0 => masked!
	chan2_offline:  bool, // if true, second independent witness unavailable (unidentifiable!)
}

env_emit_receipt :: proc "contextless" (env: Env_World, x: u8, chan_id: u8) -> Env_Receipt {
	bit := u16(1) << u32(x & 15)
	if (env.obs_mask & bit) == 0 {
		return Env_Receipt{x = x & 15, y_obs = 0, channel_id = chan_id, valid = false}
	}
	if chan_id == 2 && env.chan2_offline {
		return Env_Receipt{x = x & 15, y_obs = 0, channel_id = chan_id, valid = false}
	}
	y := u8((env.true_law >> u32(x & 15)) & 1)
	flip: u16 = 0
	switch chan_id {
	case 0: flip = env.chan0_flip_mask
	case 1: flip = env.chan1_flip_mask
	case 2: flip = env.chan2_flip_mask
	}
	if (flip & bit) != 0 { y ~= 1 }
	return Env_Receipt{x = x & 15, y_obs = y, channel_id = chan_id, valid = true}
}

// External Evaluator ONLY (NEVER called by organism!): grades a law against true_law!
eval_law_against_world_pm :: proc "contextless" (law_bits: u16, env: Env_World) -> u32 {
	diff := law_bits ~ env.true_law
	match := u64(16 - pg_popcount16(diff))
	return pg_permille(match, 16)
}
