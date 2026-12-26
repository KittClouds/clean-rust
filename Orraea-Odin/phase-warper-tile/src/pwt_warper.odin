package phase_warper_tile

// Standalone Temporal Cadence Engine (inherited semantics from Seeker's phase-warper/src/pw_warper.odin
// WITHOUT touching Seeker's files!). Zero floats, zero `do`, zero div in Sturmian fiber step!

Sturmian_Model :: struct {
	p_rem: u8,
	q:     u8,
	r:     u8,
	pad:   u8,
}

Clock_Fiber_32 :: struct {
	fiber_lo: u128,
	fiber_hi: u128,
}
#assert(size_of(Clock_Fiber_32) == 32)

Consequence_Footer :: struct {
	mode:       Clock_Norm_Mode,
	p_scale:    u64,
	q_scale:    u64,
	delta_t:    u64,
	last_gap:   u64,
	max_jitter: u64,
	t_min:      u64,
	t_max:      u64,
	b_lo:       u64,
	b_hi:       u64,
	fiber:      Clock_Fiber_32,
	norm_gaps:  [PWT_MAX_TRACE_LEN]u64,
	raw_gaps:   [PWT_MAX_TRACE_LEN]u64,
	gap_count:  int,
}

pwt_build_sturmian_models :: proc "contextless" () -> (models: [PWT_STURMIAN_CNT]Sturmian_Model) {
	idx := 0
	models[idx] = {p_rem = 0, q = 1, r = 0}
	idx += 1
	for q in u8(2) ..= 8 {
		for pr in u8(1) ..< q {
			if pwt_gcd_u64(u64(pr), u64(q)) != 1 { continue }
			for r in u8(0) ..< q {
				models[idx] = {p_rem = pr, q = q, r = r}
				idx += 1
			}
		}
	}
	return models
}

// S_256 order-of-first-appearance label neutralization (zero heap!)
pwt_canonicalize_ofa :: proc "contextless" (src: []u16, dst: []u16) -> int {
	n := len(src)
	if n == 0 { return 0 }
	map_src: [PWT_MAX_TRACE_LEN]u16
	mc := 0
	for i in 0 ..< n {
		tok := src[i]
		code := -1
		for j in 0 ..< mc {
			if map_src[j] == tok { code = j; break }
		}
		if code == -1 {
			code = mc
			map_src[mc] = tok
			mc += 1
		}
		dst[i] = u16(code)
	}
	return n
}

// Exact division-free Bresenham carry test
pwt_sturmian_matches :: #force_inline proc "contextless" (m: Sturmian_Model, b: u64, gaps: []u64) -> (ok: bool, next_gap: u64) {
	rem := u64(m.r)
	q := u64(m.q)
	pr := u64(m.p_rem)
	for g in gaps {
		rem += pr
		carry: u64 = 0
		if rem >= q { rem -= q; carry = 1 }
		if g != b + carry { return false, 0 }
	}
	rem += pr
	carry: u64 = 0
	if rem >= q { carry = 1 }
	return true, b + carry
}

pwt_sturmian_fiber_fit :: proc "contextless" (
	models: ^[PWT_STURMIAN_CNT]Sturmian_Model,
	times: []u64,
	require_p_pos := true,
) -> (ok: bool, fiber: Clock_Fiber_32, b_lo: u64, b_hi: u64, t_min: u64, t_max: u64, survivors: u32) {
	n := len(times)
	if n <= 1 {
		return true, {fiber_lo = 0, fiber_hi = (u128(1) << PWT_STURMIAN_CNT) - 1}, 0, 0, 0, 0, PWT_STURMIAN_CNT
	}
	gaps: [PWT_MAX_TRACE_LEN]u64
	min_g: u64 = max(u64)
	max_g: u64 = 0
	for i in 0 ..< n - 1 {
		if times[i + 1] < times[i] { return false, {}, 0, 0, 0, 0, 0 }
		g := times[i + 1] - times[i]
		gaps[i] = g
		if g < min_g { min_g = g }
		if g > max_g { max_g = g }
	}
	if max_g - min_g > 1 { return false, {}, 0, 0, 0, 0, 0 }
	gs := gaps[:n - 1]
	last_t := times[n - 1]
	have := false
	upd :: #force_inline proc "contextless" (ct: u64, have: ^bool, lo, hi: ^u64, sv: ^u32) {
		if !have^ { lo^ = ct; hi^ = ct; have^ = true }
		else { if ct < lo^ { lo^ = ct }; if ct > hi^ { hi^ = ct } }
		sv^ += 1
	}
	if max_g == min_g {
		b_hi = min_g
		if !require_p_pos || b_hi >= 1 {
			fiber.fiber_hi |= 1
			upd(last_t + b_hi, &have, &t_min, &t_max, &survivors)
		}
		for idx in 1 ..< PWT_STURMIAN_CNT {
			if okm, ng := pwt_sturmian_matches(models[idx], b_hi, gs); okm {
				fiber.fiber_hi |= u128(1) << u32(idx)
				upd(last_t + ng, &have, &t_min, &t_max, &survivors)
			}
		}
		if min_g >= 1 {
			b_lo = min_g - 1
			for idx in 1 ..< PWT_STURMIAN_CNT {
				if okm, ng := pwt_sturmian_matches(models[idx], b_lo, gs); okm {
					fiber.fiber_lo |= u128(1) << u32(idx)
					upd(last_t + ng, &have, &t_min, &t_max, &survivors)
				}
			}
		}
	} else {
		b_hi = min_g
		for idx in 1 ..< PWT_STURMIAN_CNT {
			if okm, ng := pwt_sturmian_matches(models[idx], b_hi, gs); okm {
				fiber.fiber_hi |= u128(1) << u32(idx)
				upd(last_t + ng, &have, &t_min, &t_max, &survivors)
			}
		}
	}
	if (fiber.fiber_lo | fiber.fiber_hi) == 0 { return false, {}, 0, 0, 0, 0, 0 }
	return true, fiber, b_lo, b_hi, t_min, t_max, survivors
}

pwt_deadline_verdict :: #force_inline proc "contextless" (deadline, t_min, t_max: u64) -> Deadline_Verdict {
	if deadline < t_min { return .Refuse }
	if deadline < t_max { return .Unresolved }
	return .Admit
}

pwt_normalize :: proc "contextless" (
	models: ^[PWT_STURMIAN_CNT]Sturmian_Model,
	t_arrivals: []u64,
	t_sources: []i64,
	jitter_tol: u64 = 1,
) -> (ft: Consequence_Footer) {
	n := len(t_arrivals)
	if n <= 1 {
		ft.mode = .Raw_Monotone; ft.p_scale = 1; ft.q_scale = 1
		return ft
	}
	for i in 1 ..< len(t_sources) {
		if t_sources[i] <= t_sources[i - 1] {
			ft.mode = .Clock_Fault; break
		}
	}
	ft.delta_t = t_arrivals[n - 1] - t_arrivals[0]
	ft.gap_count = n - 1
	min_g: u64 = max(u64)
	g_all: u64 = 0
	for i in 0 ..< n - 1 {
		g := t_arrivals[i + 1] - t_arrivals[i]
		ft.raw_gaps[i] = g
		ft.norm_gaps[i] = g
		if g < min_g { min_g = g }
		g_all = pwt_gcd_u64(g_all, g)
	}
	ft.last_gap = ft.raw_gaps[n - 2]
	if ft.mode == .Clock_Fault {
		ft.p_scale = 1; ft.q_scale = 1
		ft.t_min = t_arrivals[n - 1] + min_g; ft.t_max = ft.t_min
		return ft
	}
	if g_all >= 2 {
		ft.mode = .Exact_GCD; ft.p_scale = g_all; ft.q_scale = 1
		for i in 0 ..< n - 1 { ft.norm_gaps[i] = ft.raw_gaps[i] / g_all }
		ft.t_min = t_arrivals[n - 1] + ft.last_gap; ft.t_max = ft.t_min
		return ft
	}
	if ok_s, fib, blo, bhi, tmin, tmax, _ := pwt_sturmian_fiber_fit(models, t_arrivals, true); ok_s {
		ft.mode = .Sturmian_Exact; ft.fiber = fib; ft.b_lo = blo; ft.b_hi = bhi
		ft.t_min = tmin; ft.t_max = tmax; ft.p_scale = bhi if bhi >= 1 else 1; ft.q_scale = 1
		return ft
	}
	if min_g >= 2 * jitter_tol + 2 {
		best_ok := false; best_l1: u64 = max(u64); best_m: u64 = max(u64); best_ge: u64 = 0; best_g0: u64 = 0
		for g0 := min_g - jitter_tol; g0 <= min_g + jitter_tol; g0 += 1 {
			if g0 < 2 { continue }
			l1: u64 = 0; mr: u64 = 0; ok_c := true; kg: u64 = 0
			for i in 0 ..< n - 1 {
				g := ft.raw_gaps[i]
				k := (g + g0 / 2) / g0
				if k == 0 { k = 1 }
				pr := k * g0
				res := g - pr if g >= pr else pr - g
				if res > jitter_tol { ok_c = false; break }
				l1 += res
				if res > mr { mr = res }
				kg = pwt_gcd_u64(kg, k)
			}
			if !ok_c { continue }
			ge := g0 * (kg if kg >= 1 else 1)
			if !best_ok || l1 < best_l1 || (l1 == best_l1 && mr < best_m) || (l1 == best_l1 && mr == best_m && ge > best_ge) {
				best_ok = true; best_l1 = l1; best_m = mr; best_ge = ge; best_g0 = g0
			}
		}
		if best_ok {
			ft.mode = .Jitter_Snap; ft.p_scale = best_g0; ft.q_scale = 1; ft.max_jitter = best_m
			for i in 0 ..< n - 1 {
				k := (ft.raw_gaps[i] + best_g0 / 2) / best_g0
				if k == 0 { k = 1 }
				ft.norm_gaps[i] = k
			}
			ctr := best_g0 * ft.norm_gaps[n - 2]
			ft.t_min = t_arrivals[n - 1] + (ctr - best_m if ctr > best_m else 0)
			ft.t_max = t_arrivals[n - 1] + ctr + best_m
			return ft
		}
	}
	ft.mode = .Raw_Monotone; ft.p_scale = 1; ft.q_scale = 1
	ft.t_min = t_arrivals[n - 1] + min_g; ft.t_max = ft.t_min
	return ft
}
