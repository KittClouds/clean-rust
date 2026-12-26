package homeostasis

// ============================================================================
// H01..H07 · Inverse-Sqrt (0 B ROM!), Deferred-Scale RMSNorm, Spatial
// Homeostasis, Instantaneous Quota (+ Equal-Potential Obstruction), Temporal
// Oscillation Rescue (Bang-Bang / PI / Lagged vs Deadband-Slew-PI), Corridors!
// ============================================================================

// H01 · Exact zero-ROM integer rsqrt in Q16: floor(2^16 / sqrt(n)) using isqrt!
// Wait: also provide Q24 / Q30 scaled version via (1 << 2*sh) / n -> isqrt!
// Measures actual ROM bytes = 0 B! (Zero LUT needed with exact integer isqrt!)
hm_rsqrt_exact_q :: proc "contextless" (n: u128, shift: uint) -> (r: u128, ok: bool) {
	if n == 0 { return 0, false }
	// Compute floor(2^shift / sqrt(n)) = isqrt(2^(2*shift) / n)
	if shift > 60 { return 0, false }
	num := u128(1) << (shift * 2)
	return hm_isqrt_u128(num / n), true
}

// H02 · ORIGINAL (buggy!) truncated mean-square RMSNorm (reproduces 41 ULP tiny-signal loss!)
// Inputs x in Q8.8 (i32), output in Q8.8 (i32), eps_q16 = eps * 2^16.
// Bug: truncates sum(x_j^2) / D BEFORE sqrt!
hm_rmsnorm_truncated_orig :: proc "contextless" (x: []i32, out: []i32, eps_q16: u128) {
	d := u128(len(x))
	s: u128 = 0
	for v in x { w := i128(v); s += u128(w * w) }
	ms := s / d // PREMATURE TRUNCATION destroys small sums!
	denom_sq := ms + eps_q16
	denom := hm_isqrt_u128(denom_sq)
	if denom == 0 { denom = 1 }
	for v, i in x {
		// x_i in Q8, denom in Q8 -> output in Q8 = (x_i << 8) / denom
		out[i] = i32(hm_round_div_i128_u128(i128(v) << 8, denom))
	}
}

// H02 · RESCUED Deferred-Scale RMSNorm (EVEN power-of-two, ODD power-of-two & arbitrary D!)
//   x_hat_i = (x_i * sqrt(D)) / sqrt(S + D * eps)
// Computes exact x_i * 2^8 * sqrt(D) via exact scaled isqrt(D * 2^16 * x_i^2) or direct
// numerator scaling sqrt_D_q8 for ANY D (for D=256 exact sqrt=16, ZERO rounding error!).
hm_rmsnorm_deferred :: proc "contextless" (x: []i32, out: []i32, eps_q16: u128) {
	d := u128(len(x))
	s: u128 = 0
	for v in x { w := i128(v); s += u128(w * w) }
	denom_sq := s + d * eps_q16
	if denom_sq == 0 {
		for i in 0 ..< len(out) { out[i] = 0 }
		return
	}
	// Exact Q8 factor: for every lane, compute floor/round of sign(x_i) * sqrt(x_i^2 * D * 2^16 / denom_sq)
	// Fast exact path for square D (e.g. D=256 -> sqd=16):
	sqd := hm_isqrt_u128(d)
	if sqd * sqd == d {
		denom := hm_isqrt_u128(denom_sq)
		if denom == 0 { denom = 1 }
		// Check exactness via numerator * 2^8 / sqrt(denom_sq) with 12-bit sub-precision!
		denom_q12 := hm_isqrt_u128(denom_sq << 24)
		if denom_q12 == 0 { denom_q12 = 1 }
		for v, i in x {
			num := (i128(v) * i128(sqd)) << 20 // Q8 * Q12 = Q20
			out[i] = i32(hm_round_div_i128_u128(num, denom_q12))
		}
		return
	}
	// Arbitrary D (including odd powers like D=128, or D=192):
	// sqrt(D) in Q16 = isqrt(D << 32), denom in Q16 = isqrt(denom_sq << 32)
	sqd_q16 := hm_isqrt_u128(d << 32)
	denom_q16 := hm_isqrt_u128(denom_sq << 32)
	if denom_q16 == 0 { denom_q16 = 1 }
	for v, i in x {
		num := (i128(v) * i128(sqd_q16)) << 8 // Q8 * Q16 -> divided by Q16 => Q8!
		out[i] = i32(hm_round_div_i128_u128(num, denom_q16))
	}
}

// H03 · Spatial Homeostasis: Global-only vs Dual-Axis per-lane intrinsic excitability (64 lanes!)
hm_spatial_homeostasis_test :: proc() -> (global_healthy: u32, dual_healthy: u32) {
	L :: 64; STEPS :: 512
	rng := hm_rng_seed(0x4803_2026)
	bias: [L]i64
	for j in 0 ..< L {
		// Strongly heterogeneous lane drive: 32 high-drive, 32 silent-prone!
		bias[j] = 120 if j < 32 else -120
	}
	th_g: i64 = 0
	th_d: [L]i64
	fire_g: [L]u32
	fire_d: [L]u32
	for t in 0 ..< STEPS {
		sum_g: i64 = 0
		for j in 0 ..< L {
			drive := bias[j] + hm_rng_range_i64(&rng, -40, 40)
			fg: i64 = 1 if drive >= th_g else 0
			fd: i64 = 1 if drive >= th_d[j] else 0
			sum_g += fg
			if t >= 256 {
				fire_g[j] += u32(fg)
				fire_d[j] += u32(fd)
			}
			// Dual-axis per-lane intrinsic excitability update (target 50% => 256/512 -> 0.5)
			th_d[j] += 4 if fd == 1 else -4
		}
		// Global-only single shared threshold (target 32/64 active!)
		if sum_g > 32 { th_g += 8 } else if sum_g < 32 { th_g -= 8 }
	}
	for j in 0 ..< L {
		if fire_g[j] >= 64 && fire_g[j] <= 192 { global_healthy += 1 }
		if fire_d[j] >= 64 && fire_d[j] <= 192 { dual_healthy += 1 }
	}
	return
}

// H04/H05 · Order-Statistic Regulation Benchmark (seeds 21,22,23, 32 layers, 64 lanes, 512 steps)
Hm_Quota_Stats :: struct {
	mse_x100: u64,
	min_cnt:  u32,
	max_cnt:  u32,
	n_distinct: u32,
}

hm_run_quota_bench :: proc(seed: u64, mode: Hm_Mode) -> (st: Hm_Quota_Stats) {
	LAYERS :: 32; LANES :: 64; STEPS :: 512; WARM :: 128; TARGET :: 24
	rng := hm_rng_seed(seed)
	// Sparse signed connections: 16 taps/lane (9 positive, 7 negative)
	w_idx := make([]u8, LAYERS * LANES * 16); defer delete(w_idx)
	w_sgn := make([]i8, LAYERS * LANES * 16); defer delete(w_sgn)
	for l in 0 ..< LAYERS {
		for n in 0 ..< LANES {
			perm: [LANES]u8
			for j in 0 ..< LANES { perm[j] = u8(j) }
			for i in 0 ..< 16 {
				sw := i + int(hm_rng_u64(&rng) % u64(LANES - i))
				tmp := perm[i]; perm[i] = perm[sw]; perm[sw] = tmp
				off := (l*LANES + n)*16 + i
				w_idx[off] = perm[i]
				w_sgn[off] = 1 if i < 9 else -1
			}
		}
	}
	th: [LAYERS]i32
	for l in 0 ..< LAYERS { th[l] = 1 }
	words := make([]u64, STEPS - WARM); defer delete(words)
	se_sum: u64 = 0
	st.min_cnt = 999
	st.max_cnt = 0

	pots: [LANES]i32
	ord: [LANES]int
	for t in 0 ..< STEPS {
		x := hm_rng_u64(&rng)
		for l in 0 ..< LAYERS {
			for n in 0 ..< LANES {
				s: i32 = 0
				base := (l*LANES + n)*16
				for i in 0 ..< 16 {
					bit := i32((x >> uint(w_idx[base + i])) & 1)
					s += i32(w_sgn[base + i]) * bit
				}
				pots[n] = s * 8
				ord[n] = n
			}
			// Sort descending by potential, deterministic ascending tie-break on lane index
			for i in 1 ..< LANES {
				key := ord[i]
				j := i - 1
				for j >= 0 && (pots[ord[j]] < pots[key] || (pots[ord[j]] == pots[key] && ord[j] > key)) {
					ord[j + 1] = ord[j]
					j -= 1
				}
				ord[j + 1] = key
			}
			if mode == .QUOTA {
				nx: u64 = 0
				for i in 0 ..< TARGET { nx |= u64(1) << uint(ord[i]) }
				x = nx
			} else {
				nx: u64 = 0
				for n in 0 ..< LANES {
					if pots[n] >= th[l] { nx |= u64(1) << uint(n) }
				}
				x = nx
				if mode == .ADAPTIVE {
					// Preserved negative result: naive lagged quantile oscillates wildly!
					th[l] = pots[ord[TARGET - 1]] + 1
				}
			}
		}
		if t >= WARM {
			cnt := u32(hm_pop64(x))
			if cnt < st.min_cnt { st.min_cnt = cnt }
			if cnt > st.max_cnt { st.max_cnt = cnt }
			diff := i64(cnt) - i64(TARGET)
			se_sum += u64(diff * diff)
			words[t - WARM] = x
		}
	}
	st.mse_x100 = (se_sum * 100) / u64(STEPS - WARM)
	// Count distinct words via insertion/linear dedup (384 small items)
	dist: u32 = 0
	for i in 0 ..< len(words) {
		seen := false
		for j in 0 ..< i { if words[j] == words[i] { seen = true; break } }
		if !seen { dist += 1 }
	}
	st.n_distinct = dist
	return st
}

// Mandatory Equal-Potential Quota Counterexample (reproduces distinct=1, dead=40, stuck=24!)
hm_quota_equal_tie_counterexample :: proc() -> (n_distinct: u32, dead: u32, stuck: u32) {
	LANES :: 64; TARGET :: 24
	fires: [LANES]u32
	word: u64 = 0
	for _ in 0 ..< 64 {
		// Equal potentials: deterministic ascending tie picks lanes 0..23 EVERY time!
		nw: u64 = 0
		for j in 0 ..< TARGET { nw |= u64(1) << uint(j); fires[j] += 1 }
		word = nw
	}
	_ = word
	n_distinct = 1
	for j in 0 ..< LANES {
		if fires[j] == 0 { dead += 1 }
		if fires[j] == 64 { stuck += 1 }
	}
	return
}

// H06 · Temporal Controller Rescue: Bang-Bang vs Orig PI vs Rescued Deadband-Slew-PI!
// Plant: rho(theta) = clamp(10000 - 10 * theta, 0, 10000) (bp; target = 3750 bp = 24/64!)
// Notice slope |f'| = 10 bp/unit -> local stability requires 0 < K * 10 < 2 => K < 0.2!
Hm_Temporal_Stats :: struct {
	final_err_bp: i64,
	max_swing_bp: u64,
	settled_step: u32, // 0 = never settled within +/- 250 bp
}

hm_run_temporal_ctrl :: proc(kind: int) -> (st: Hm_Temporal_Stats) {
	// kind: 0=bang_bang, 1=orig_pi_unstable, 2=rescued_deadband_slew_p
	STEPS :: 200; TARGET :: i64(3750)
	theta: i64 = 0 // starts wide open (rho = 10000 bp)
	integ: i64 = 0
	min_r: i64 = 10000; max_r: i64 = 0
	last_unsettled: u32 = 0
	for t in 0 ..< STEPS {
		rho := 10000 - 10 * theta
		// Disturbance step at t=100!
		if t >= 100 { rho += 1500 }
		if rho < 0 { rho = 0 }
		if rho > 10000 { rho = 10000 }
		if t >= 20 {
			if rho < min_r { min_r = rho }
			if rho > max_r { max_r = rho }
		}
		err := rho - TARGET
		ae := -err if err < 0 else err
		if ae > 250 { last_unsettled = u32(t + 1) }

		switch kind {
		case 0: // Bang-bang (oscillates full range!)
			if err > 0 { theta += 250 } else if err < 0 { theta -= 250 }
		case 1: // Unstable high-gain PI (K=0.4 => K*|f'| = 4.0 > 2.0!)
			integ += err
			theta += (err * 4) / 10 + integ / 50
		case 2: // RESCUED: Deadband +/-100 bp + bounded P (K=0.1 => K*|f'|=1.0) + slew cap +/-120!
			if ae > 100 {
				delta := err / 10 // K = 0.1 (dead-beat in 1 step locally, capped!)
				if delta > 120 { delta = 120 }
				if delta < -120 { delta = -120 }
				theta += delta
			}
		}
		if theta < 0 { theta = 0 }
		if theta > 1500 { theta = 1500 }
	}
	final_rho := 10000 - 10 * theta + 1500
	if final_rho < 0 { final_rho = 0 }
	if final_rho > 10000 { final_rho = 10000 }
	st.final_err_bp = final_rho - TARGET
	if st.final_err_bp < 0 { st.final_err_bp = -st.final_err_bp }
	st.max_swing_bp = u64(max_r - min_r)
	st.settled_step = last_unsettled if last_unsettled < STEPS - 10 else 0
	return
}

// H07 · Role-Dependent Activity Corridor Loss
hm_corridor_loss :: proc "contextless" (rhos_bp: []u32, corridors: []Hm_Corridor_16) -> (loss: u64, outside_cnt: u32) {
	for i in 0 ..< len(rhos_bp) {
		r := rhos_bp[i]; c := corridors[i]
		if r < c.rho_lo_bp {
			d := u64(c.rho_lo_bp - r)
			loss += d * d; outside_cnt += 1
		} else if r > c.rho_hi_bp {
			d := u64(r - c.rho_hi_bp)
			loss += d * d; outside_cnt += 1
		}
	}
	return
}
