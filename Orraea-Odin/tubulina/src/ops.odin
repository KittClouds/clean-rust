package tb

// Public operations: each runs one organ and returns a receipt chained to the one before.

// Runs the lattice forward (ticks > 0) or back. result: fingerprint of the new state, metric: dimers that changed of 832.
op_lattice :: proc "contextless" (ch: ^Chain, l: ^Lattice, ticks: int) -> Tubulin_Receipt_64 {
	if abs(ticks) > 1 << 20 { return emit(ch, {organ = .LATTICE_CA, status = .REFUSED_OVERFLOW}) }
	before := l^
	if ticks > 0 { ca_run(l, ticks) } else { ca_unrun(l, -ticks) }
	return emit(ch, {
		result_u64 = fingerprint(l[:]), aux_u64 = fingerprint(before[:]), metric_num_i64 = i64(lattice_distance(&before, l)),
		metric_den_i64 = CELLS, organ = .LATTICE_CA, ops_u32 = u32(abs(ticks) * 2 * N_PROTO),
	})
}

// Flips one dimer and counts how many differ after `ticks`. The state itself stays as it is.
op_defect :: proc "contextless" (ch: ^Chain, l: ^Lattice, p, z, ticks: int) -> Tubulin_Receipt_64 {
	if p < 0 || p >= N_PROTO || z < 0 || z > 63 || ticks < 0 || ticks > 1 << 20 { return emit(ch, {organ = .LATTICE_CA, status = .REFUSED_OVERFLOW}) }
	return emit(ch, {
		result_u64 = u64(p) << 8 | u64(z), aux_u64 = fingerprint(l[:]), metric_num_i64 = i64(defect_spread(l, p, z, ticks)),
		metric_den_i64 = CELLS, organ = .LATTICE_CA, ops_u32 = u32(ticks * 4 * N_PROTO),
	})
}

// result: islands left, aux: mode, metric: tip length of 63.
op_instability :: proc "contextless" (ch: ^Chain, t: ^Tip, c: Command) -> Tubulin_Receipt_64 {
	if t.tip_len < TIP_MIN || t.tip_len > TIP_MAX || t.gtp_cap > CAP_MAX { return emit(ch, {organ = .INSTABILITY, status = .REFUSED_OVERFLOW}) }
	dynamic_instability_step(t, c)
	return emit(ch, {
		result_u64 = t.gtp_islands, aux_u64 = u64(t.mode), metric_num_i64 = i64(t.tip_len), metric_den_i64 = TIP_MAX,
		tip_len_u8 = t.tip_len, gtp_cap_u8 = t.gtp_cap, organ = .INSTABILITY, ops_u32 = 1,
		status = .OK_RESCUED if t.rescued else .OK_CATASTROPHE if t.mode == .CATASTROPHE else .OK_EXACT,
	})
}

// Runs up to `ticks`. result: delivered, detached and sidesteps in 16-bit fields; aux: fingerprint of the occupancy.
op_motors :: proc "contextless" (ch: ^Chain, t: ^Track, ticks: int) -> Tubulin_Receipt_64 {
	collisions, torn := track_audit(t)
	if ticks < 0 || ticks > 1 << 16 || t.count < 1 || t.count > MAX_MOTORS || collisions != 0 || torn { return emit(ch, {organ = .MOTORS_TASEP, status = .REFUSED_OVERFLOW}) }
	track_run(t, ticks)
	c := track_tally(t)
	return emit(ch, {
		result_u64 = u64(c.delivered) | u64(c.detached) << 16 | u64(t.sidesteps) << 32, aux_u64 = fingerprint(t.occupied[:]),
		metric_num_i64 = i64(c.delivered), metric_den_i64 = i64(t.count), tip_len_u8 = u8(t.tip_len), active_motors_u8 = u8(c.active),
		organ = .MOTORS_TASEP, ops_u32 = u32(t.moves),
		status = .OK_DETACHED if c.detached > 0 else .OK_EXACT if c.active > 0 else .OK_DELIVERED,
	})
}

// Walks `ticks` steps. A walk that would leave the safe range is refused as a whole; the state then keeps its last safe
// step. metric: largest coefficient over the shared exponent.
op_waveguide :: proc "contextless" (ch: ^Chain, r: ^Ring, seam_r, ticks: int, reflectors: u16 = 0) -> Tubulin_Receipt_64 {
	status, done := ring_check(r), 0
	for !refused(status) && done < ticks {
		status = ring13_walk_step_checked(r, seam_r, reflectors)
		done += 0 if refused(status) else 1
	}
	if !refused(status) { status = ring_check(r) }
	return emit(ch, {
		result_u64 = fingerprint((cast([^]u64)&r.amp)[:8 * N_PROTO]), aux_u64 = u64(done), metric_num_i64 = ring_max_coeff(r),
		metric_den_i64 = i64(r.sde), organ = .WAVEGUIDE_13, status = status, ops_u32 = u32(done * 2 * N_PROTO),
	})
}

// From the seam phase to the cargo. result: route, aux: height of delivery, metric: chance of port 0 in quarters.
op_route :: proc "contextless" (ch: ^Chain, seam_r: int, decohered := false) -> Tubulin_Receipt_64 {
	ports := seam_switch_decohered(seam_r) if decohered else seam_switch(seam_r)
	route := route_from_ports(ports)
	z, ok := route_deliver(route)
	return emit(ch, {
		result_u64 = u64(route), aux_u64 = u64(z), metric_num_i64 = ports[0], metric_den_i64 = 4, tip_len_u8 = ROUTE_TIP,
		organ = .WAVEGUIDE_13, ops_u32 = 4 * N_PROTO,
		status = .REFUSED_OVERFLOW if !ok else .OK_DECOHERED if route == .NONE_DECOHERED else .OK_DELIVERED,
	})
}

// result: values recalled by the vote, aux: by the first copy alone, metric: vote over trials.
op_camkii :: proc "contextless" (ch: ^Chain, trials: int, seed: u64) -> Tubulin_Receipt_64 {
	if trials < 1 || trials > 1 << 20 { return emit(ch, {organ = .CAMKII_HEX, status = .REFUSED_OVERFLOW}) }
	rng := seed
	raw_good, vote_good := 0, 0
	for _ in 0..<trials {
		rng += 0x9e37_79b9_7f4a_7c15
		value := u8(mix(rng, 0) >> 58)
		raw, voted := camkii_trial(value, &rng)
		raw_good += 1 if raw == value else 0
		vote_good += 1 if voted == value else 0
	}
	return emit(ch, {
		result_u64 = u64(vote_good), aux_u64 = u64(raw_good), metric_num_i64 = i64(vote_good), metric_den_i64 = i64(trials),
		organ = .CAMKII_HEX, ops_u32 = u32(trials * 18),
	})
}

// metric: energy of the lowest mode over the energy of all.
op_frohlich :: proc "contextless" (ch: ^Chain, pump: i64, ticks: int) -> Tubulin_Receipt_64 {
	if pump < 0 || pump > 1 << 20 || ticks < 0 || ticks > 1 << 16 { return emit(ch, {organ = .SOLITON_FROHLICH, status = .REFUSED_OVERFLOW}) }
	e := frohlich_run(pump, ticks)
	sum := i64(0)
	for x in e {
		sum += x
	}
	return emit(ch, {
		result_u64 = fingerprint((cast([^]u64)&e)[:8]), aux_u64 = u64(pump), metric_num_i64 = e[0], metric_den_i64 = sum,
		organ = .SOLITON_FROHLICH, ops_u32 = u32(ticks * 7),
	})
}

// Runs one protofilament. result: the dimers, aux: the borders, metric: number of borders before and after.
op_kink :: proc "contextless" (ch: ^Chain, w: u64, ticks: int) -> Tubulin_Receipt_64 {
	if ticks < 0 || ticks > 64 { return emit(ch, {organ = .SOLITON_FROHLICH, status = .REFUSED_OVERFLOW}) }
	x := w
	for _ in 0..<ticks {
		x = kink_step(x)
	}
	return emit(ch, {
		result_u64 = x, aux_u64 = kink_walls(x), metric_num_i64 = i64(card(transmute(bit_set[0..<64; u64])kink_walls(x))),
		metric_den_i64 = i64(card(transmute(bit_set[0..<64; u64])kink_walls(w))), organ = .SOLITON_FROHLICH, ops_u32 = u32(ticks),
	})
}

// Sixteen sites. metric: overlap of the shared excitation over 256; result: coherence left in a GHZ state; aux: its overlap in halves.
op_trp :: proc "contextless" (ch: ^Chain, hits: int) -> Tubulin_Receipt_64 {
	if hits < 0 || hits > 16 { return emit(ch, {organ = .TRP_SUPERRADIANCE, status = .REFUSED_OVERFLOW}) }
	coherence, overlap := ghz_survival(hits)
	return emit(ch, {
		result_u64 = u64(coherence), aux_u64 = u64(overlap), metric_num_i64 = shared_survival(16, hits), metric_den_i64 = 256,
		organ = .TRP_SUPERRADIANCE, ops_u32 = 256,
	})
}

// Applies the ring to the seam state. result: squared length of the outcome (0 for a zero mode), aux: size of the
// determinant, metric: weight on the last site over the whole.
op_ssh :: proc "contextless" (ch: ^Chain, n: int, seam: Gauss) -> Tubulin_Receipt_64 {
	if n < 3 || n > N_PROTO || max(abs(seam[0]), abs(seam[1])) > 1 << 16 { return emit(ch, {organ = .SSH_SEAM_ZERO, status = .REFUSED_OVERFLOW}) }
	b := ssh_bonds(n, seam)
	psi := PSI_SEAM
	for &g in psi[n:] {
		g = {}
	}
	out := ssh_apply(&b, &psi)
	det := ssh_det(&b)
	return emit(ch, {
		result_u64 = u64(gauss_weight(&out, 0x1FFF)), aux_u64 = u64(abs(det[0]) + abs(det[1])), metric_num_i64 = gauss_weight(&psi, 1 << uint(n - 1)),
		metric_den_i64 = gauss_weight(&psi, 0x1FFF), organ = .SSH_SEAM_ZERO, ops_u32 = u32(2 * n),
	})
}
