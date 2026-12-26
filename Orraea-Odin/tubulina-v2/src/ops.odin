package tb2

import tb "../../tubulina/src"

// Public operations with the receipts and the chain of a001.

SEED :: u64(0x5455_4255_5632_0001)

// result: fingerprint of the repaired lattice, aux: latest flip as tick << 16 | p << 8 | z, metric: flips over ticks.
// A lattice that cannot be repaired is refused as OVERFLOW and stays as it was.
op_repair :: proc "contextless" (ch: ^tb.Chain, g: ^Log, l: ^tb.Lattice) -> tb.Tubulin_Receipt_64 {
	r := log_repair(g, l)
	if !r.ok { return tb.emit(ch, {organ = .LATTICE_CA, status = .REFUSED_OVERFLOW}) }
	f := r.flip[0]
	return tb.emit(ch, {
		result_u64 = tb.fingerprint(l[:]), aux_u64 = u64(f.tick) << 16 | u64(f.p) << 8 | u64(f.z), metric_num_i64 = i64(r.count),
		metric_den_i64 = i64(g.ticks), organ = .LATTICE_CA, ops_u32 = u32(4 * g.ticks * tb.N_PROTO), status = .OK_RESCUED if r.count > 0 else .OK_EXACT,
	})
}

// result: delivered, stuck and sidesteps in 16-bit fields, aux: ticks spent waiting, metric: total ticks over motors.
op_traffic :: proc "contextless" (ch: ^tb.Chain, t: ^tb.Track, policy: Policy) -> tb.Tubulin_Receipt_64 {
	collisions, torn := tb.track_audit(t)
	if t.count < 1 || t.count > tb.MAX_MOTORS || collisions != 0 || torn || policy.kinesin_look < 1 || policy.dynein_look < 0 { return tb.emit(ch, {organ = .MOTORS_TASEP, status = .REFUSED_OVERFLOW}) }
	waiting, stuck := traffic_run(t, policy, 400)
	c := tb.track_tally(t)
	return tb.emit(ch, {
		result_u64 = u64(c.delivered) | u64(stuck) << 16 | u64(t.sidesteps) << 32, aux_u64 = u64(waiting), metric_num_i64 = i64(t.moves + waiting),
		metric_den_i64 = i64(t.count), tip_len_u8 = u8(t.tip_len), active_motors_u8 = u8(stuck), organ = .MOTORS_TASEP, ops_u32 = u32(t.moves),
		status = .OK_DELIVERED if stuck == 0 else .OK_EXACT,
	})
}

// As op_waveguide in a001. aux: steps done, metric: largest coefficient over the shared exponent.
op_long_walk :: proc "contextless" (ch: ^tb.Chain, r: ^tb.Ring, seam_r, ticks: int) -> tb.Tubulin_Receipt_64 {
	status, done := long_check(r), 0
	for !tb.refused(status) && done < ticks {
		status = long_step(r, seam_r)
		done += 0 if tb.refused(status) else 1
	}
	if !tb.refused(status) { status = long_check(r) }
	return tb.emit(ch, {
		result_u64 = tb.fingerprint((cast([^]u64)&r.amp)[:8 * tb.N_PROTO]), aux_u64 = u64(done), metric_num_i64 = tb.ring_max_coeff(r),
		metric_den_i64 = i64(r.sde), organ = .WAVEGUIDE_13, status = status, ops_u32 = u32(done * 2 * tb.N_PROTO),
	})
}

// result: route, aux: height of delivery, metric: first plain port in quarters.
op_route :: proc "contextless" (ch: ^tb.Chain, seam_r: int, recorded := false) -> tb.Tubulin_Receipt_64 {
	plain, turned := ports_after_lap(seam_r, 0, recorded), ports_after_lap(seam_r, 2, recorded)
	route := route_from_two(plain, turned)
	z, ok := deliver(route)
	return tb.emit(ch, {
		result_u64 = u64(route), aux_u64 = u64(z), metric_num_i64 = plain[0], metric_den_i64 = 4, tip_len_u8 = tb.ROUTE_TIP, organ = .WAVEGUIDE_13,
		ops_u32 = 2, status = .REFUSED_OVERFLOW if !ok else .OK_DECOHERED if route == .NONE_DECOHERED else .OK_DELIVERED,
	})
}

// result: values recalled from any of three copies, aux: from any of four, metric: result over trials.
op_recall :: proc "contextless" (ch: ^tb.Chain, trials: int, seed: u64) -> (receipt: tb.Tubulin_Receipt_64, raw, voted: int) {
	if trials < 1 || trials > 1 << 20 { return tb.emit(ch, {organ = .CAMKII_HEX, status = .REFUSED_OVERFLOW}), 0, 0 }
	rng := seed
	good: [4]int
	for _ in 0..<trials {
		rng += 0x9e37_79b9_7f4a_7c15
		value := u8(tb.mix(rng, 0) >> 58)
		a, b, c, d := recall_trial(value, &rng)
		for x, i in ([4]u8{a, b, c, d}) {
			good[i] += int(x == value)
		}
	}
	return tb.emit(ch, {
		result_u64 = u64(good[2]), aux_u64 = u64(good[3]), metric_num_i64 = i64(good[2]), metric_den_i64 = i64(trials), organ = .CAMKII_HEX, ops_u32 = u32(trials * 24),
	}), good[0], good[1]
}

// metric: energy of the lowest mode over the energy of all, in units of 1 over 2^20.
op_condensate :: proc "contextless" (ch: ^tb.Chain, pump: i64, ticks: int) -> tb.Tubulin_Receipt_64 {
	if pump < 0 || pump > 1024 || ticks < 0 || ticks > 1 << 16 { return tb.emit(ch, {organ = .SOLITON_FROHLICH, status = .REFUSED_OVERFLOW}) }
	e := condensate_fine(pump, ticks)
	sum := i64(0)
	for x in e {
		sum += x
	}
	return tb.emit(ch, {result_u64 = tb.fingerprint((cast([^]u64)&e)[:8]), aux_u64 = u64(pump), metric_num_i64 = e[0], metric_den_i64 = sum, organ = .SOLITON_FROHLICH, ops_u32 = u32(ticks * 7)})
}

// result: 0 exactly when ring times mode is 0 on every site, aux: size of the mode at the last site, metric: amplitude at
// the first site over the last. Bonds up to 256.
op_seam_mode :: proc "contextless" (ch: ^tb.Chain, b: ^[12]i64, s: i64) -> tb.Tubulin_Receipt_64 {
	for x in b {
		if x == 0 || abs(x) > 256 { return tb.emit(ch, {organ = .SSH_SEAM_ZERO, status = .REFUSED_OVERFLOW}) }
	}
	if s == 0 || abs(s) > 256 { return tb.emit(ch, {organ = .SSH_SEAM_ZERO, status = .REFUSED_OVERFLOW}) }
	psi := seam_mode(b, s)
	r := ring_with(b, {0, -s})
	left := u64(0)
	for v in tb.ssh_apply(&r, &psi) {
		left |= u64(abs(v[0])) | u64(abs(v[1]))
	}
	return tb.emit(ch, {result_u64 = left, aux_u64 = u64(abs(psi[12][0])), metric_num_i64 = psi[0][0], metric_den_i64 = psi[12][0], organ = .SSH_SEAM_ZERO, ops_u32 = 26})
}
