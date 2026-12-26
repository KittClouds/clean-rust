package echomantia

// ---- wave kernels: a medium calls these with its own neighbour sums ----

// Rounds x to the nearest multiple of 2^shift and shifts it down. Works on the size, so +x and -x round alike.
rshift_sym :: proc "contextless" (x: i32, shift: u8) -> i32 {
	if shift == 0 {
		return x
	}
	bias := i32(1) << (shift - 1)
	return (x + bias) >> shift if x >= 0 else -((-x + bias) >> shift)
}

wave_split_step :: #force_inline proc "contextless" (sum: i32) -> i32 {
	return sum >> 1
}

wave_exact_step :: #force_inline proc "contextless" (sum, prev: i32) -> i32 {
	return sum - prev
}

// lap = (sum >> deg_shift) - cur when the degree is 2^deg_shift. For other degrees the missing neighbours are
// replaced by the port itself, which keeps lap = 0 on a flat interior.
wave_leapfrog_step :: proc "contextless" (sum, cur, prev, pad: i32, spec: Wave_Spec) -> (next: i32, sat: bool) {
	lap := ((sum + pad * cur) >> spec.deg_shift) - cur
	next = (cur << 1) - prev + (lap >> spec.c_shift)
	if spec.damp_shift != 0 {
		next -= rshift_sym(cur - prev, spec.damp_shift)
	}
	if next > 32767 {
		return 32767, true
	}
	if next < -32768 {
		return -32768, true
	}
	return next, false
}

// ---- 1D wall ranging ----

Range_Result :: struct {
	tick:      u16, // return tick, 0 when nothing came back
	amplitude: i32,
	wake:      u16, // nonzero samples between the launch and the return
}

// Launches a still pulse. It splits in half; the half that meets a wall comes back upside down at tick 2 * distance.
range_wall :: proc(port: Probe_Port, origin: u16, amplitude: i32, thread: ^Echo_Thread) -> (res: Range_Result, r: Echo_Receipt_64) {
	out: [64]i32
	r.stage_op = .ECHO
	r.aperture_kind = .WAVE_1D_OR_GRAPH
	spec := Wave_Spec{source = origin, receiver = origin, amplitude = amplitude, law = .EXACT_SPLIT}
	sat, ok := port.emit_wave(port.ctx, spec, out[:])
	r.probes_billed = 1
	r.echo_digest = digest_i32(0, out[:])
	r.l2_energy_lo = energy_i32(out[:])
	if sat != 0 {
		r.flags |= ECHO_FLAG_SAT_HIT
	}
	if !ok || amplitude < 2 {
		r.status = .REFUSED_INVALID_PORT
		receipt_seal(thread, &r)
		return
	}
	heard := false
	for t in 1 ..< len(out) {
		if out[t] == -(amplitude >> 1) {
			res.tick = u16(t)
			res.amplitude = out[t]
			break
		}
		if out[t] != 0 {
			res.wake += 1
			heard = true
		}
	}
	switch {
	case res.tick != 0 && res.wake == 0 && res.tick & 1 == 0:
		r.status = .OK_EXACT
		r.est_lag_or_rad = res.tick >> 1
	case heard || res.tick != 0:
		r.status = .REFUSED_NON_LINEAR_DRIFT // not a clean line: the wave scattered on the way
	case:
		r.status = .REFUSED_INSUFFICIENT_LEN
	}
	r.witness_a = u32(res.tick)
	r.witness_b = u32(-res.amplitude)
	receipt_seal(thread, &r)
	return
}

// ---- MLS-31 ----

// The +-1 chips of the 5-bit shift register x^5 + x^2 + 1.
mls31 :: proc "contextless" () -> (chips: [31]i8) {
	state := u32(1)
	for &c in chips {
		c = 1 if state & 1 == 1 else -1
		feed := (state ~ (state >> 2)) & 1
		state = (state >> 1) | (feed << 4)
	}
	return
}

// Circular correlation of the 31 received samples with the chips. Adds and subtracts only.
mls31_match :: proc "contextless" (rx: ^[31]i32, chips: ^[31]i8, score: ^[31]i32) -> (lag: int, peak: i32) {
	twice: [62]i32 // the samples written out twice, so no index has to wrap
	minus: [31]i32 // -1 where the chip is -1; (x ~ -1) + 1 = -x
	for c, i in chips {
		twice[i], twice[i + 31] = rx[i], rx[i]
		minus[i] = i32(c) >> 1
	}
	peak = min(i32)
	for k in 0 ..< 31 {
		sum := i32(0)
		window := cast(^[31]i32)&twice[k]
		for m, i in minus {
			sum += (window[i] ~ m) - m
		}
		score[k] = sum
		if sum > peak {
			lag, peak = k, sum
		}
	}
	return
}

chirp_locate :: proc(rx: ^[31]i32, thread: ^Echo_Thread) -> (r: Echo_Receipt_64) {
	chips := mls31()
	score: [31]i32
	lag, peak := mls31_match(rx, &chips, &score)
	r.stage_op = .ECHO
	r.aperture_kind = .MLS31_CHIRP
	r.status = .OK_ESTIMATED
	r.est_lag_or_rad = u16(lag)
	r.witness_b = u32(peak)
	r.probes_billed = 1
	r.echo_digest = digest_i32(0, rx[:])
	r.aux_digest = digest_i32(0, score[:])
	r.l2_energy_lo = energy_i32(rx[:])
	receipt_seal(thread, &r)
	return
}

// ---- energy and the Walsh-Hadamard transform ----

energy_i32 :: proc "contextless" (xs: []i32) -> (e: u64) {
	for x in xs {
		e += u64(i64(x) * i64(x))
	}
	return
}

// A compact feature transform. Its bins are sign patterns, not resonance frequencies.
wht64 :: proc "contextless" (x: ^[64]i64) {
	for half := 1; half < 64; half <<= 1 {
		for base := 0; base < 64; base += half << 1 {
			low, high := x[base:][:half], x[base + half:][:half]
			for &a, i in low {
				a, high[i] = a + high[i], a - high[i]
			}
		}
	}
}

// True when sum(w^2) = 64 * sum(x^2), exactly.
wht64_parseval :: proc "contextless" (x, w: ^[64]i64) -> bool {
	ex, ew: i64
	for i in 0 ..< 64 {
		ex += x[i] * x[i]
		ew += w[i] * w[i]
	}
	return ew == ex << 6
}

// Records one wave echo and its WHT64 feature digest (over the first 64 samples).
listen_wave :: proc(port: Probe_Port, spec: Wave_Spec, out: []i32, thread: ^Echo_Thread) -> (r: Echo_Receipt_64) {
	r.stage_op = .ECHO
	r.aperture_kind = .WAVE_1D_OR_GRAPH
	r.probes_billed = 1
	sat, ok := port.emit_wave(port.ctx, spec, out)
	if !ok {
		r.status = .REFUSED_INVALID_PORT
		receipt_seal(thread, &r)
		return
	}
	r.status = .OK_EXACT if spec.law == .EXACT_SPLIT && sat == 0 else .OK_ESTIMATED
	if sat != 0 {
		r.flags |= ECHO_FLAG_SAT_HIT
	}
	r.witness_a = sat
	r.echo_digest = digest_i32(0, out)
	r.l2_energy_lo = energy_i32(out)
	x, w: [64]i64
	for i in 0 ..< min(64, len(out)) {
		x[i] = i64(out[i])
	}
	w = x
	wht64(&w)
	if wht64_parseval(&x, &w) {
		r.flags |= ECHO_FLAG_PARSEVAL_OK
	}
	h := u64(0)
	peak := i64(0)
	for v in w {
		h = absorb(h, u64(v))
		peak = max(peak, abs(v))
	}
	r.aux_digest = h
	r.witness_b = u32(peak)
	receipt_seal(thread, &r)
	return
}
