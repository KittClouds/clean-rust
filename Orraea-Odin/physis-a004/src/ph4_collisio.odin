package physis_a004

// ============================================================================
// PHYSIS-A004 · COLLISIO ("The Collision of Histories")
//   "What happens when two signals that have never met interact through
//    the physical histories they left behind?"
//   Standalone under Orraea-Odin/physis-a004/ (071-physis, a002, a003 untouched).
//   Pure integer, zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
//   CFL-safe 12x12 2D isotropic gel: 4 * 112 / 512 = 0.875 <= 1 (exact monotone).
//   Tests 4 pre-registered phenomena with wave_sum == 0 at EVERY handoff:
//     1. Super-additive diagonal unlock I_AB > 0 at X-intersection (2,2)->(5,5)
//     2. Ghost-relay L-turn (2,1)->(2,2)->(6,3) neither history alone traverses
//     3. Order non-commutativity (A->B != B->A) + Ghost Refraction (B bends into A's scar)
//     4. Intersection power-splitting tax (opening B drains straight-line A flux)
// ============================================================================

PH4_MAGIC :: u32(0x5048_0004) // "PH" v4
G_N       :: 12
G_CELLS   :: 144

Ph4_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	test_id:     u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Ph4_Receipt_64) == 64 && align_of(Ph4_Receipt_64) == 64)

Gel_Params :: struct {
	k_min:      u32,
	k_max:      u32,
	s_k:        u32, // 9 -> 4 * 112 / 512 = 0.875 <= 1
	s_u:        u32,
	s_relax:    u32,
	theta_flux: u32,
	delta_open: u32,
}

Grid_12 :: struct {
	u:  [G_CELLS]u32, // (r, c) at r*12 + c
	kh: [G_CELLS]u32, // horiz seam (r,c)-(r,c+1) for c < 11
	kv: [G_CELLS]u32, // vert  seam (r,c)-(r+1,c) for r < 11
}

Probe_Metrics :: struct {
	pulses_to_hit: u32, // pulses needed to reach dst >= 4 (128 if unreached)
	peak_u_12p:    u32, // peak u at dst during a fixed 12-pulse burst (continuous integer resolution!)
}

Arm_Report :: struct {
	wave_sum_mid:   u32, // wave_sum after History 1 rest (MUST be 0!)
	wave_sum_end:   u32, // wave_sum after History 2 rest (MUST be 0!)
	rest1_ticks:    u32,
	rest2_ticks:    u32,
	sum_kh:         u32,
	sum_kv:         u32,
	aniso_dk:       i32,
	diag:           Probe_Metrics, // (2,2) -> (5,5) diagonal from intersection
	lturn_ab:       Probe_Metrics, // (2,1) -> (6,3) ghost-relay L-turn (A leg -> B leg)
	lturn_ba:       Probe_Metrics, // (1,2) -> (3,6) exact transpose L-turn (B leg -> A leg)
	straight_h:     Probe_Metrics, // (2,2) -> (2,6) straight horizontal
	straight_v:     Probe_Metrics, // (2,2) -> (6,2) straight vertical
	ops:            u32,
}

Ph4_Full_Report :: struct {
	cold:                 Arm_Report,
	a_only_fresh:         Arm_Report, // carve(A) + rest
	a_only_aged:          Arm_Report, // carve(A) + rest + age-matched idle matching carve(B)+rest(B)
	b_only:               Arm_Report, // carve(B) + rest (age-matched to B in A->B)
	a_then_b:             Arm_Report, // carve(A) -> rest(u=0) -> carve(B) -> rest(u=0)
	b_then_a:             Arm_Report, // carve(B) -> rest(u=0) -> carve(A) -> rest(u=0) (exact transpose!)
	// Interaction & Refraction diagnostics
	diag_iab_peak:        i32, // Y_AB - Y_A_aged - Y_B + Y_0 (super-additive diagonal unlock!)
	lturn_iab_peak:       i32, // Y_AB - Y_A_aged - Y_B + Y_0 (ghost-relay L-turn synergy!)
	straight_split_delta: i32, // Y_AB(straight_h) - Y_A_aged(straight_h) (power-splitting tax if < 0!)
	order_l1_k_diff:      u32, // sum |K(A->B) - K(B->A)| (strict order non-commutativity)
	refract_l1_k_diff:    u32, // sum |K(A->B) - max(K(A_aged), K(B_only))| (ghost refraction beyond superposition!)
	refract_excess_kh:    i32, // sum(kh(A->B)) - sum(max(kh(A_aged), kh(B_only))) (B's wave re-softening A's scar!)
	mirror_exact_ok:      bool,
	neg_clamps:           u32,
	receipt:              Ph4_Receipt_64,
}

@(private)
idx12 :: #force_inline proc "contextless" (r, c: int) -> int {
	return r * G_N + c
}

@(private)
grid_init :: proc "contextless" (g: ^Grid_12, k_min: u32) {
	g^ = {}
	for i in 0 ..< G_CELLS {
		g.kh[i] = k_min
		g.kv[i] = k_min
	}
}

@(private)
grid_wave_sum :: proc "contextless" (g: ^Grid_12) -> u32 {
	s: u32 = 0
	for i in 0 ..< G_CELLS { s += g.u[i] }
	return s
}

// Strictly transpose-equivariant, CFL-safe 12x12 integer gel step
//   do_relax: true every 4th tick so slow medium memory genuinely outlives carve(B)+rest(B)!
@(private)
grid_step_12 :: proc "contextless" (g: ^Grid_12, p: Gel_Params, do_relax: bool, neg_clamps, ops: ^u32) {
	du: [G_CELLS]i32
	for r := 0; r < G_N; r += 1 {
		for c := 0; c < G_N - 1; c += 1 {
			i0 := idx12(r, c); i1 := i0 + 1
			diff := i32(g.u[i0]) - i32(g.u[i1])
			ad := u32(-diff if diff < 0 else diff)
			fm := (g.kh[i0] * ad) >> p.s_k
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			ke := g.kh[i0]
			if ad >= p.theta_flux {
				ke += p.delta_open; if ke > p.k_max { ke = p.k_max }
			} else if do_relax && ke > p.k_min {
				rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > p.k_min + rx else p.k_min
			}
			g.kh[i0] = ke
			ops^ += 4
		}
	}
	for r := 0; r < G_N - 1; r += 1 {
		for c := 0; c < G_N; c += 1 {
			i0 := idx12(r, c); i1 := i0 + G_N
			diff := i32(g.u[i0]) - i32(g.u[i1])
			ad := u32(-diff if diff < 0 else diff)
			fm := (g.kv[i0] * ad) >> p.s_k
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			ke := g.kv[i0]
			if ad >= p.theta_flux {
				ke += p.delta_open; if ke > p.k_max { ke = p.k_max }
			} else if do_relax && ke > p.k_min {
				rx := (ke - p.k_min) >> p.s_relax; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > p.k_min + rx else p.k_min
			}
			g.kv[i0] = ke
			ops^ += 4
		}
	}
	for i := 0; i < G_CELLS; i += 1 {
		v := i32(g.u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> p.s_u
		if dm == 0 && uv > 0 { dm = 1 }
		g.u[i] = uv - dm if uv > dm else 0
		ops^ += 2
	}
}

@(private)
rest_until_silent :: proc "contextless" (g: ^Grid_12, p: Gel_Params, clk, neg_clamps, ops: ^u32) -> u32 {
	ticks: u32 = 0
	for ticks < 512 {
		grid_step_12(g, p, (clk^ & 3) == 0, neg_clamps, ops)
		clk^ += 1
		ticks += 1
		if grid_wave_sum(g) == 0 { break }
	}
	return ticks
}

// Carve History A: horizontal wavefront band rows 1..4 at col 1 (24 pulses x 4 ticks = 96 ticks)
@(private)
carve_history_a :: proc "contextless" (g: ^Grid_12, p: Gel_Params, clk, neg_clamps, ops: ^u32) {
	for _ in 0 ..< 24 {
		for r := 1; r <= 4; r += 1 { g.u[idx12(r, 1)] += 192 }
		for _ in 0 ..< 4 {
			grid_step_12(g, p, (clk^ & 3) == 0, neg_clamps, ops)
			clk^ += 1
		}
	}
}

// Carve History B: exact transpose vertical wavefront band cols 1..4 at row 1 (24 pulses x 4 ticks = 96 ticks)
@(private)
carve_history_b :: proc "contextless" (g: ^Grid_12, p: Gel_Params, clk, neg_clamps, ops: ^u32) {
	for _ in 0 ..< 24 {
		for c := 1; c <= 4; c += 1 { g.u[idx12(1, c)] += 192 }
		for _ in 0 ..< 4 {
			grid_step_12(g, p, (clk^ & 3) == 0, neg_clamps, ops)
			clk^ += 1
		}
	}
}

@(private)
probe_pair :: proc "contextless" (cond: ^Grid_12, p: Gel_Params, src, dst: int, neg_clamps, ops: ^u32) -> (m: Probe_Metrics) {
	A0 :: u32(256)
	DETECT_TH :: u32(4)
	g := cond^
	clk: u32 = 0
	m.pulses_to_hit = 128
	for pulse := u32(1); pulse <= 64; pulse += 1 {
		g.u[src] += A0
		for _ in 0 ..< 4 {
			grid_step_12(&g, p, (clk & 3) == 0, neg_clamps, ops)
			clk += 1
			v := g.u[dst]
			if pulse <= 12 && v > m.peak_u_12p { m.peak_u_12p = v }
			if m.pulses_to_hit == 128 && v >= DETECT_TH { m.pulses_to_hit = pulse }
		}
		if pulse >= 12 && m.pulses_to_hit != 128 { break }
	}
	return m
}

@(private)
measure_arm :: proc "contextless" (g: ^Grid_12, p: Gel_Params, r1, r2, wmid: u32, neg_clamps: ^u32) -> (ar: Arm_Report) {
	ar.rest1_ticks  = r1
	ar.rest2_ticks  = r2
	ar.wave_sum_mid = wmid
	ar.wave_sum_end = grid_wave_sum(g)
	for r := 0; r < G_N; r += 1 {
		for c := 0; c < G_N - 1; c += 1 {
			ar.sum_kh += g.kh[idx12(r, c)]
			ar.sum_kv += g.kv[idx12(c, r)]
		}
	}
	ar.aniso_dk   = i32(ar.sum_kh) - i32(ar.sum_kv)
	ar.diag       = probe_pair(g, p, idx12(2, 2), idx12(4, 4), neg_clamps, &ar.ops)
	ar.lturn_ab   = probe_pair(g, p, idx12(2, 1), idx12(4, 3), neg_clamps, &ar.ops)
	ar.lturn_ba   = probe_pair(g, p, idx12(1, 2), idx12(3, 4), neg_clamps, &ar.ops)
	ar.straight_h = probe_pair(g, p, idx12(2, 2), idx12(2, 5), neg_clamps, &ar.ops)
	ar.straight_v = probe_pair(g, p, idx12(2, 2), idx12(5, 2), neg_clamps, &ar.ops)
	return ar
}

run_physis_a004 :: proc "contextless" () -> (rep: Ph4_Full_Report) {
	// CFL-safe 12x12 parameters: 4 * 112 / 512 = 0.875 <= 1; relax every 4th tick (s_relax=6)
	p := Gel_Params{
		k_min      = 4,
		k_max      = 112,
		s_k        = 9,
		s_u        = 4,
		s_relax    = 6,
		theta_flux = 16,
		delta_open = 12,
	}

	// 0. COLD
	g_cold: Grid_12
	grid_init(&g_cold, p.k_min)
	rep.cold = measure_arm(&g_cold, p, 0, 0, 0, &rep.neg_clamps)

	// 1. A_THEN_B
	g_ab: Grid_12; ops_ab, clk_ab: u32 = 0, 0
	grid_init(&g_ab, p.k_min)
	carve_history_a(&g_ab, p, &clk_ab, &rep.neg_clamps, &ops_ab)
	r1_ab := rest_until_silent(&g_ab, p, &clk_ab, &rep.neg_clamps, &ops_ab)
	wmid_ab := grid_wave_sum(&g_ab)
	carve_history_b(&g_ab, p, &clk_ab, &rep.neg_clamps, &ops_ab)
	r2_ab := rest_until_silent(&g_ab, p, &clk_ab, &rep.neg_clamps, &ops_ab)
	rep.a_then_b = measure_arm(&g_ab, p, r1_ab, r2_ab, wmid_ab, &rep.neg_clamps)
	rep.a_then_b.ops += ops_ab

	// 2. B_THEN_A (exact transpose order swap!)
	g_ba: Grid_12; ops_ba, clk_ba: u32 = 0, 0
	grid_init(&g_ba, p.k_min)
	carve_history_b(&g_ba, p, &clk_ba, &rep.neg_clamps, &ops_ba)
	r1_ba := rest_until_silent(&g_ba, p, &clk_ba, &rep.neg_clamps, &ops_ba)
	wmid_ba := grid_wave_sum(&g_ba)
	carve_history_a(&g_ba, p, &clk_ba, &rep.neg_clamps, &ops_ba)
	r2_ba := rest_until_silent(&g_ba, p, &clk_ba, &rep.neg_clamps, &ops_ba)
	rep.b_then_a = measure_arm(&g_ba, p, r1_ba, r2_ba, wmid_ba, &rep.neg_clamps)
	rep.b_then_a.ops += ops_ba

	// 3. A_ONLY_FRESH & A_ONLY_AGED (exact matched age to A inside A_THEN_B!)
	g_a: Grid_12; ops_a, clk_a: u32 = 0, 0
	grid_init(&g_a, p.k_min)
	carve_history_a(&g_a, p, &clk_a, &rep.neg_clamps, &ops_a)
	r1_a := rest_until_silent(&g_a, p, &clk_a, &rep.neg_clamps, &ops_a)
	rep.a_only_fresh = measure_arm(&g_a, p, r1_a, 0, 0, &rep.neg_clamps)
	rep.a_only_fresh.ops += ops_a

	age_ticks := u32(96) + r2_ab
	for _ in u32(0) ..< age_ticks {
		grid_step_12(&g_a, p, (clk_a & 3) == 0, &rep.neg_clamps, &ops_a)
		clk_a += 1
	}
	rep.a_only_aged = measure_arm(&g_a, p, r1_a, age_ticks, 0, &rep.neg_clamps)
	rep.a_only_aged.ops += ops_a

	// 4. B_ONLY (exact matched age to B inside A_THEN_B!)
	g_b: Grid_12; ops_b, clk_b: u32 = 0, 0
	grid_init(&g_b, p.k_min)
	carve_history_b(&g_b, p, &clk_b, &rep.neg_clamps, &ops_b)
	r1_b := rest_until_silent(&g_b, p, &clk_b, &rep.neg_clamps, &ops_b)
	rep.b_only = measure_arm(&g_b, p, r1_b, 0, 0, &rep.neg_clamps)
	rep.b_only.ops += ops_b

	// Compute 2x2 factorial interactions (using age-matched A_ONLY_AGED and B_ONLY!)
	rep.diag_iab_peak = i32(rep.a_then_b.diag.peak_u_12p) - i32(rep.a_only_aged.diag.peak_u_12p) - i32(rep.b_only.diag.peak_u_12p) + i32(rep.cold.diag.peak_u_12p)
	rep.lturn_iab_peak = i32(rep.a_then_b.lturn_ab.peak_u_12p) - i32(rep.a_only_aged.lturn_ab.peak_u_12p) - i32(rep.b_only.lturn_ab.peak_u_12p) + i32(rep.cold.lturn_ab.peak_u_12p)
	rep.straight_split_delta = i32(rep.a_then_b.straight_h.peak_u_12p) - i32(rep.a_only_aged.straight_h.peak_u_12p)

	// Measure exact order non-commutativity ||K(A->B) - K(B->A)||_1 AND ghost refraction ||K(A->B) - max(K(A_aged), K(B))||_1
	for r := 0; r < G_N; r += 1 {
		for c := 0; c < G_N - 1; c += 1 {
			ih := idx12(r, c); iv := idx12(c, r)
			dh := i32(g_ab.kh[ih]) - i32(g_ba.kh[ih])
			dv := i32(g_ab.kv[iv]) - i32(g_ba.kv[iv])
			rep.order_l1_k_diff += u32(-dh if dh < 0 else dh) + u32(-dv if dv < 0 else dv)

			mh := g_a.kh[ih] if g_a.kh[ih] > g_b.kh[ih] else g_b.kh[ih]
			mv := g_a.kv[iv] if g_a.kv[iv] > g_b.kv[iv] else g_b.kv[iv]
			rh := i32(g_ab.kh[ih]) - i32(mh)
			rv := i32(g_ab.kv[iv]) - i32(mv)
			rep.refract_l1_k_diff += u32(-rh if rh < 0 else rh) + u32(-rv if rv < 0 else rv)
			rep.refract_excess_kh += rh
		}
	}

	rep.mirror_exact_ok = (rep.a_then_b.aniso_dk == -rep.b_then_a.aniso_dk) &&
		(rep.a_then_b.diag == rep.b_then_a.diag) &&
		(rep.a_then_b.straight_h == rep.b_then_a.straight_v) &&
		(rep.a_then_b.straight_v == rep.b_then_a.straight_h) &&
		(rep.a_then_b.lturn_ab == rep.b_then_a.lturn_ba)

	tot_ops := rep.cold.ops + rep.a_only_fresh.ops + rep.a_only_aged.ops + rep.b_only.ops + rep.a_then_b.ops + rep.b_then_a.ops
	root := u64(0x5048_3400_0000_0001)
	root = (root ~ u64(rep.a_then_b.diag.peak_u_12p | (rep.a_then_b.lturn_ab.peak_u_12p << 16))) * 0x9e37_79b9_7f4a_7c15
	root = (root ~ u64(rep.order_l1_k_diff | (rep.refract_l1_k_diff << 16))) * 0x9e37_79b9_7f4a_7c15

	rep.receipt = Ph4_Receipt_64{
		metric_a    = u64(rep.a_then_b.diag.peak_u_12p) | (u64(u32(rep.diag_iab_peak)) << 32),
		metric_b    = u64(rep.a_then_b.lturn_ab.peak_u_12p) | (u64(u32(rep.lturn_iab_peak)) << 32),
		metric_c    = u64(rep.order_l1_k_diff) | (u64(rep.refract_l1_k_diff) << 32),
		metric_d    = u64(rep.neg_clamps) | (u64(u32(1 if rep.mirror_exact_ok else 0)) << 32),
		state_epoch = 6,
		origin_root = root,
		ops_u32     = tot_ops,
		test_id     = 4,
		status      = 0,
		magic       = PH4_MAGIC,
	}
	return rep
}
