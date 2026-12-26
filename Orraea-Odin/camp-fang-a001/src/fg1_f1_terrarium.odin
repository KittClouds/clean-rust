package camp_fang_a001

// ============================================================================
// Block F1 · The Optimizer Terrarium & 2-Stage Distillation (43,008 eps).
// Part 1A (12,288): Blind Q16 trace identification from foreign_traces_q16.bin
//                   + Matched-Substrate (V1->V2->V3) & 0-State (V1->V2) cascades.
// Part 1B (30,720): Standalone Q12 integer rule execution across 5 target worlds
//                   incl. mandatory negative control Noisy_Nonconvex_Trap.
// STRICTLY ZERO FLOATS. Reads NO optimizer labels from disk.
// ============================================================================

import "core:os"
import bus "../../victy/victy_bus"
import ml  "../../mallabor/src"

FG1_Trace_Step :: struct {
	theta  : [4]i32,
	grad   : [4]i32,
	dtheta : [4]i32,
	loss   : i32,
}

FG1_Fixture :: struct {
	n_traces : int,
	steps    : int,
	dim      : int,
	q_shift  : int,
	raw_i32  : []i32, // n_traces * steps * 13
	sha_hex  : [64]u8,
}

fg1_fixture_load :: proc(path: string) -> (fx: FG1_Fixture, ok: bool) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil || len(data) < 32 { return fx, false }
	defer delete(data)
	magic := string(data[0:8])
	if magic != "FGTQ0001" { return fx, false }
	ver := bus.victy_get_u32(data, 8)
	ntr := int(bus.victy_get_u32(data, 12))
	stp := int(bus.victy_get_u32(data, 16))
	dim := int(bus.victy_get_u32(data, 20))
	qs  := int(bus.victy_get_u32(data, 24))
	if ver != 1 || dim != 4 || ntr != FG1_F1A_COUNT || stp != 24 || qs != 16 { return fx, false }
	expected := 32 + ntr * stp * 13 * 4
	if len(data) != expected { return fx, false }
	fx.n_traces = ntr; fx.steps = stp; fx.dim = dim; fx.q_shift = qs
	fx.sha_hex = bus.victy_hex32(fg1_sha256_bytes(data))
	total_i32 := ntr * stp * 13
	fx.raw_i32 = make([]i32, total_i32)
	for i in 0 ..< total_i32 {
		fx.raw_i32[i] = i32(bus.victy_get_u32(data, 32 + i * 4))
	}
	return fx, true
}

fg1_fixture_free :: proc(fx: ^FG1_Fixture) {
	if len(fx.raw_i32) > 0 { delete(fx.raw_i32); fx.raw_i32 = nil }
}

fg1_fixture_step :: #force_inline proc "contextless" (fx: ^FG1_Fixture, trace_idx, t: int) -> FG1_Trace_Step {
	base := (trace_idx * fx.steps + t) * 13
	r := fx.raw_i32[base : base + 13]
	return FG1_Trace_Step{
		theta  = {r[0], r[1], r[2], r[3]},
		grad   = {r[4], r[5], r[6], r[7]},
		dtheta = {r[8], r[9], r[10], r[11]},
		loss   = r[12],
	}
}

fg1_isign :: #force_inline proc "contextless" (x: i64) -> i64 {
	if x > 0 { return 1 }
	if x < 0 { return -1 }
	return 0
}

// Compute best-fit step size via exact integer ratio sum(|d|)/sum(|phi|) (capped Q16)
// and evaluate integer L1 imitation residual over steps 2..23 (for fair momentum warm-up).
fg1_fit_rule_l1 :: proc(
	get_g: proc(ctx: rawptr, t: int) -> [4]i64,
	get_d: proc(ctx: rawptr, t: int) -> [4]i64,
	ctx: rawptr,
	n_steps: int,
	rule: FG1_Rule_Id,
	zero_state_only: bool,
) -> (best_l1: i64, best_alpha_q12: i64) {
	if zero_state_only && (rule == .R1_IntMom || rule == .R3_SignMom_s1 || rule == .R3_SignMom_s2 || rule == .R3_SignMom_s3 || rule == .R4_DyadicRayMom) {
		return 1 << 60, 0
	}
	phi: [24][4]i64
	m: [4]i64
	v: [4]i64
	g_prev: [4]i64
	for t in 0 ..< n_steps {
		g := get_g(ctx, t)
		switch rule {
		case .R0_IntSGD:
			for j in 0 ..< 4 { phi[t][j] = -g[j] }
		case .R1_IntMom:
			for j in 0 ..< 4 {
				m[j] = (m[j] * 17) / 20 + g[j] // beta = 0.85 exact rational 17/20
				phi[t][j] = -m[j]
			}
		case .R2_SignGD:
			for j in 0 ..< 4 { phi[t][j] = -fg1_isign(g[j]) * 65536 }
		case .R3_SignMom_s1:
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 1) + g[j]
				v[j] = v[j] - (v[j] >> 2) + fg1_iabs64(g[j])
				phi[t][j] = -fg1_isign(m[j]) * 65536
			}
		case .R3_SignMom_s2:
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 2) + g[j]
				phi[t][j] = -fg1_isign(m[j]) * 65536
			}
		case .R3_SignMom_s3:
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 3) + g[j]
				phi[t][j] = -fg1_isign(m[j]) * 65536
			}
		case .R4_DyadicRayMom:
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 3) + (g[j] >> 3)
				g2 := u128(i128(g[j]) * i128(g[j]))
				vj := u128(v[j])
				vj = vj - (vj >> 5) + (g2 >> 16)
				if vj > u128(1 << 46) { vj = u128(1 << 46) }
				v[j] = i64(vj)
				den := i64(fg1_isqrt_u128(u128(v[j]) << 16)) + 1024
				phi[t][j] = -(m[j] * 65536) / den
			}
		case .R5_SecondDiffDirect:
			for j in 0 ..< 4 {
				if t == 0 {
					phi[t][j] = -g[j]
				} else {
					dg := fg1_iabs64(g[j] - g_prev[j])
					if dg < 4096 { dg = 4096 }
					phi[t][j] = fg1_clamp_i64(-(g[j] * 65536) / dg, -1 << 22, 1 << 22)
				}
				g_prev[j] = g[j]
			}
		}
	}
	num: i128 = 0
	den: i128 = 0
	for t in 2 ..< n_steps {
		d := get_d(ctx, t)
		for j in 0 ..< 4 {
			num += i128(d[j]) * i128(phi[t][j])
			den += i128(phi[t][j]) * i128(phi[t][j])
		}
	}
	alpha_q12: i64 = 1
	if den > 0 && num > 0 {
		a := (num * 4096) / den
		alpha_q12 = fg1_clamp_i64(i64(a), 1, 1 << 18)
	}
	// Refine around alpha_q12 with 1 coarse pass to keep fit tight
	best_l1 = 1 << 60
	best_alpha_q12 = alpha_q12
	for mul in ([5]i64{8, 9, 10, 11, 12}) {
		cand := fg1_clamp_i64((alpha_q12 * mul) / 10, 1, 1 << 18)
		err: i64 = 0
		for t in 2 ..< n_steps {
			d := get_d(ctx, t)
			for j in 0 ..< 4 {
				pred := (phi[t][j] * cand) / 4096
				err += fg1_iabs64(d[j] - pred)
			}
		}
		if err < best_l1 { best_l1 = err; best_alpha_q12 = cand }
	}
	return best_l1, best_alpha_q12
}

FG1_Traj_View :: struct {
	g : [24][4]i64,
	d : [24][4]i64,
}
fg1_tv_get_g :: proc(p: rawptr, t: int) -> [4]i64 { return (^FG1_Traj_View)(p).g[t] }
fg1_tv_get_d :: proc(p: rawptr, t: int) -> [4]i64 { return (^FG1_Traj_View)(p).d[t] }

fg1_harvest_rule :: proc(tv: ^FG1_Traj_View, n_steps: int, zero_state_only: bool) -> (best_r: FG1_Rule_Id, best_a: i64, best_l1: i64) {
	best_l1 = 1 << 60
	best_r = .R0_IntSGD
	best_a = 1
	for ri in 0 ..< 8 {
		r := FG1_Rule_Id(ri)
		l1, a := fg1_fit_rule_l1(fg1_tv_get_g, fg1_tv_get_d, tv, n_steps, r, zero_state_only)
		if l1 < best_l1 { best_l1 = l1; best_r = r; best_a = a }
	}
	return
}

// Synthesize trajectory emitted by a harvested rule (for Stage-2 cascade Victy1 -> Victy2 -> Victy3!)
fg1_rollout_synth :: proc(src: ^FG1_Traj_View, n_steps: int, rule: FG1_Rule_Id, alpha_q12: i64) -> (dst: FG1_Traj_View) {
	m: [4]i64; v: [4]i64; gp: [4]i64
	for t in 0 ..< n_steps {
		g := src.g[t]
		dst.g[t] = g
		phi: [4]i64
		switch rule {
		case .R0_IntSGD: for j in 0 ..< 4 { phi[j] = -g[j] }
		case .R1_IntMom:
			for j in 0 ..< 4 { m[j] = (m[j] * 17) / 20 + g[j]; phi[j] = -m[j] }
		case .R2_SignGD:
			for j in 0 ..< 4 { phi[j] = -fg1_isign(g[j]) * 65536 }
		case .R3_SignMom_s1:
			for j in 0 ..< 4 { m[j] = m[j] - (m[j] >> 1) + g[j]; phi[j] = -fg1_isign(m[j]) * 65536 }
		case .R3_SignMom_s2:
			for j in 0 ..< 4 { m[j] = m[j] - (m[j] >> 2) + g[j]; phi[j] = -fg1_isign(m[j]) * 65536 }
		case .R3_SignMom_s3:
			for j in 0 ..< 4 { m[j] = m[j] - (m[j] >> 3) + g[j]; phi[j] = -fg1_isign(m[j]) * 65536 }
		case .R4_DyadicRayMom:
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 3) + (g[j] >> 3)
				g2 := u128(i128(g[j]) * i128(g[j]))
				vj := u128(v[j]); vj = vj - (vj >> 5) + (g2 >> 16)
				if vj > u128(1 << 46) { vj = u128(1 << 46) }
				v[j] = i64(vj)
				den := i64(fg1_isqrt_u128(u128(v[j]) << 16)) + 1024
				phi[j] = -(m[j] * 65536) / den
			}
		case .R5_SecondDiffDirect:
			for j in 0 ..< 4 {
				if t == 0 { phi[j] = -g[j] }
				else {
					dg := fg1_iabs64(g[j] - gp[j]); if dg < 4096 { dg = 4096 }
					phi[j] = fg1_clamp_i64(-(g[j] * 65536) / dg, -1 << 22, 1 << 22)
				}
				gp[j] = g[j]
			}
		}
		for j in 0 ..< 4 { dst.d[t][j] = (phi[j] * alpha_q12) / 4096 }
	}
	return dst
}

// Compute trajectory invariants (Q10): cos(d,-g), cos(d_t,d_{t-1}), CV(|d|)/CV(|g|)
fg1_traj_invariants :: proc(tv: ^FG1_Traj_View, n_steps: int) -> (cos_dg: i32, cos_dd: i32, cv_ratio_q10: i32) {
	sum_dg: i64 = 0; cnt_dg: i64 = 0
	sum_dd: i64 = 0; cnt_dd: i64 = 0
	mean_d: i64 = 0; mean_g: i64 = 0
	for t in 1 ..< n_steps {
		ng: [4]i64
		for j in 0 ..< 4 { ng[j] = -tv.g[t][j] }
		sum_dg += i64(fg1_cos_q10(tv.d[t], ng)); cnt_dg += 1
		if t >= 2 { sum_dd += i64(fg1_cos_q10(tv.d[t], tv.d[t - 1])); cnt_dd += 1 }
		for j in 0 ..< 4 {
			mean_d += fg1_iabs64(tv.d[t][j])
			mean_g += fg1_iabs64(tv.g[t][j])
		}
	}
	if cnt_dg > 0 { cos_dg = i32(sum_dg / cnt_dg) }
	if cnt_dd > 0 { cos_dd = i32(sum_dd / cnt_dd) }
	n_ent := cnt_dg * 4
	if n_ent > 0 && mean_d > 0 && mean_g > 0 {
		md := mean_d / n_ent
		mg := mean_g / n_ent
		mad_d: i64 = 0; mad_g: i64 = 0
		for t in 1 ..< n_steps {
			for j in 0 ..< 4 {
				mad_d += fg1_iabs64(fg1_iabs64(tv.d[t][j]) - md)
				mad_g += fg1_iabs64(fg1_iabs64(tv.g[t][j]) - mg)
			}
		}
		if mad_g > 0 && md > 0 {
			num := i128(mad_d) * i128(mg) * 1024
			den := i128(mad_g) * i128(md)
			cv_ratio_q10 = fg1_clamp_i32(i64(num / den))
		}
	}
	return
}

// ── Part 1B: Standalone pure-integer (Q12) target worlds ────────────────────
// Rules tested: [R0_IntSGD, R1_IntMom, R2_SignGD, R3_SignMom_s2, R4_DyadicRayMom, R5_SecondDiffDirect]
FG1_STANDALONE_RULES := [6]FG1_Rule_Id{
	.R0_IntSGD, .R1_IntMom, .R2_SignGD, .R3_SignMom_s2, .R4_DyadicRayMom, .R5_SecondDiffDirect,
}

// Piecewise integer wave in Q12 (period 4096 = 1.0, amplitude 4096) for Noisy_Nonconvex_Trap
fg1_tri_wave_q12 :: #force_inline proc "contextless" (x: i64) -> (val: i64, deriv: i64) {
	// Period 4096: triangle wave in [-4096, +4096] with non-zero local curvature traps
	m := x % 4096
	if m < 0 { m += 4096 }
	if m < 1024 { return m * 4, 4 }
	if m < 3072 { return 4096 - (m - 1024) * 4, -4 }
	return -4096 + (m - 3072) * 4, 4
}

fg1_target_eval :: proc "contextless" (world: u8, theta: [4]i64, tgt: [4]i64, noise: [4]i64) -> (loss_q10: i64, grad: [4]i64) {
	// theta and tgt in Q12 (4096 == 1.0)
	switch world {
	case 0: // TP_Binding_Q12 bilinear U V^T
		u0 := theta[0]; v0 := theta[1]; u1 := theta[2]; v1 := theta[3]
		e0 := ((u0 * v0) >> 12) - tgt[0]
		e1 := ((u1 * v1) >> 12) - tgt[1]
		loss_q10 = i64((i128(e0) * i128(e0) + i128(e1) * i128(e1)) >> 15)
		grad[0] = (e0 * v0) >> 12
		grad[1] = (e0 * u0) >> 12
		grad[2] = (e1 * v1) >> 12
		grad[3] = (e1 * u1) >> 12
		return
	case 1: // RGCN_4Rel_Q12 (40:12:4:1 imbalance)
		w := [4]i64{40, 12, 4, 1}
		l128: i128 = 0
		for j in 0 ..< 4 {
			e := theta[j] - tgt[j]
			l128 += i128(w[j]) * i128(e) * i128(e)
			grad[j] = w[j] * e
		}
		loss_q10 = i64(l128 >> 15)
		return
	case 2: // QK_Attn_Q12 saturated logit matching (piecewise exponential saturation)
		l128: i128 = 0
		for j in 0 ..< 4 {
			e := theta[j] - tgt[j]
			ae := fg1_iabs64(e)
			// Saturated plateau gradient outside |e| > 4096 mimics softmax vanishing/sharp spike
			if ae > 6144 {
				l128 += i128(ae) * 6144
				grad[j] = fg1_isign(e) * 512
			} else {
				l128 += (i128(e) * i128(e)) >> 1
				grad[j] = e * 2
			}
		}
		loss_q10 = i64(l128 >> 14)
		return
	case 3: // Ravine_Diag_Z2 (16x valley, finite-diff derivative-free caller bills extra evals!)
		c := [4]i64{16, 4, 1, 1}
		l128: i128 = 0
		for j in 0 ..< 4 {
			e := theta[j] - tgt[j]
			l128 += i128(c[j]) * i128(e) * i128(e)
			grad[j] = c[j] * e
		}
		loss_q10 = i64(l128 >> 15)
		return
	}
	// world == 4: Noisy_Nonconvex_Trap (MANDATORY NEGATIVE CONTROL for R5_SecondDiffDirect!)
	// Multiple local ridges + bounded stochastic sign/gradient noise trap direct secant inversion!
	l128: i128 = 0
	for j in 0 ..< 4 {
		e := theta[j] - tgt[j]
		wv, wd := fg1_tri_wave_q12(e * 3)
		// Base basin + big oscillatory ripple (ripple gradient +/-12*1024 swamps small secant diffs!)
		l128 += ((i128(e) * i128(e)) >> 13) + i128(fg1_iabs64(wv + 4096)) * 2
		grad[j] = (e >> 1) + wd * 3072 + noise[j]
	}
	loss_q10 = i64(l128 >> 4)
	return
}

fg1_f1b_run_standalone :: proc(world: u8, rule_slot: u8, seed_id: u32) -> (final_loss: i32, aux_metric: i32, evals: u32, status: u8, blowup: bool, dig: u64, fsh: u64) {
	rule := FG1_STANDALONE_RULES[rule_slot]
	rng := fg1_rng_init(FG1_SALT_F1 ~ 0xB000_0000 ~ (u64(world) << 32) ~ u64(seed_id))
	theta: [4]i64
	tgt: [4]i64
	if world == 0 {
		theta = {i64(7000 + fg1_rng_range(&rng, 4000)), i64(800 + fg1_rng_range(&rng, 1000)),
		         i64(-7000 - fg1_rng_range(&rng, 4000)), i64(800 + fg1_rng_range(&rng, 1000))}
		tgt = {i64(3600 + fg1_rng_range(&rng, 2400)), i64(-3600 - fg1_rng_range(&rng, 2400)), 0, 0}
	} else {
		for j in 0 ..< 4 {
			theta[j] = i64(fg1_rng_range(&rng, 12000) - 6000)
			tgt[j]   = i64(fg1_rng_range(&rng, 6000) - 3000)
		}
		if world == 2 {
			// Saturated start far outside plateau
			theta[0] = i64(14000 + fg1_rng_range(&rng, 4000))
			theta[1] = i64(-14000 - fg1_rng_range(&rng, 4000))
		}
	}
	m: [4]i64; v: [4]i64; gp: [4]i64
	noise: [4]i64
	dig = 0xCBF2_9CE4_8422_2325
	steps := 32
	loss: i64 = 0
	g: [4]i64
	// Fixed Q12 step sizes tuned once per rule family (NO per-world oracle tuning!)
	for t in 0 ..< steps {
		if world == 4 {
			nr := fg1_rng_init(FG1_SALT_F1 ~ u64(seed_id * 97 + u32(t) * 13) ~ 0x9999)
			for j in 0 ..< 4 { noise[j] = i64(fg1_rng_range(&nr, 2400) - 1200) }
		}
		loss, g = fg1_target_eval(world, theta, tgt, noise)
		// Ravine_Diag_Z2 is derivative-free: bill 8 extra loss evals per finite-diff step
		evals += 9 if world == 3 else 1
		step: [4]i64
		switch rule {
		case .R0_IntSGD:
			for j in 0 ..< 4 { step[j] = -fg1_clamp_i64((g[j] * 140) >> 12, -2500, 2500) }
		case .R1_IntMom:
			for j in 0 ..< 4 {
				m[j] = (m[j] * 17) / 20 + g[j]
				step[j] = -fg1_clamp_i64((m[j] * 90) >> 12, -2500, 2500)
			}
		case .R2_SignGD:
			for j in 0 ..< 4 { step[j] = -fg1_isign(g[j]) * 420 }
		case .R3_SignMom_s1, .R3_SignMom_s2, .R3_SignMom_s3:
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 2) + g[j]
				step[j] = -fg1_isign(m[j]) * 380
			}
		case .R4_DyadicRayMom:
			for j in 0 ..< 4 {
				m[j] = m[j] - (m[j] >> 3) + (g[j] >> 3)
				g2 := u128(i128(g[j]) * i128(g[j]))
				vj := u128(v[j]); vj = vj - (vj >> 5) + (g2 >> 8)
				if vj > u128(1 << 44) { vj = u128(1 << 44) }
				v[j] = i64(vj)
				den := i64(fg1_isqrt_u128(u128(v[j]) << 8)) + 256
				step[j] = fg1_clamp_i64(-(m[j] * 520) / den, -2500, 2500)
			}
		case .R5_SecondDiffDirect:
			for j in 0 ..< 4 {
				if t == 0 {
					step[j] = -fg1_clamp_i64((g[j] * 140) >> 12, -2500, 2500)
				} else {
					// Direct secant step (unstable on noisy/oscillatory nonconvex ridges!)
					dg := g[j] - gp[j]
					if fg1_iabs64(dg) < 32 { dg = 32 if dg >= 0 else -32 }
					raw := -(g[j] * 2048) / dg
					if fg1_iabs64(raw) > 12000 { blowup = true }
					step[j] = fg1_clamp_i64(raw, -16000, 16000)
				}
				gp[j] = g[j]
			}
		}
		for j in 0 ..< 4 {
			theta[j] = fg1_clamp_i64(theta[j] + step[j], -1 << 24, 1 << 24)
		}
		dig = fg1_mix64(dig, u64(u32(t)) | (u64(u32(loss)) << 32))
	}
	loss, _ = fg1_target_eval(world, theta, tgt, noise)
	final_loss = fg1_clamp_i32(loss)
	// Secondary diagnostic metric (Q10):
	if world == 0 {
		// Bilinear gauge drift: | (u0^2 - v0^2) | / 4096
		gd := fg1_iabs64(((theta[0] * theta[0]) >> 12) - ((theta[1] * theta[1]) >> 12))
		aux_metric = fg1_clamp_i32(gd >> 2)
	} else if world == 1 {
		// Rare Rel3 squared error (Q10)
		e3 := theta[3] - tgt[3]
		aux_metric = fg1_clamp_i32(i64((i128(e3) * i128(e3)) >> 14))
	} else {
		e0 := theta[0] - tgt[0]
		aux_metric = fg1_clamp_i32(fg1_iabs64(e0) >> 2)
	}
	if world == 4 && (blowup || final_loss > 4000) { status = 2 }
	else if final_loss <= 1200 { status = 1 }
	else { status = 0 }
	fsh = fg1_mix64(u64(u32(theta[0])) | (u64(u32(theta[1])) << 32),
		u64(u32(theta[2])) | (u64(u32(theta[3])) << 32))
	return
}

FG1_F1_Ctx :: struct {
	fx   : ^FG1_Fixture,
	mm_v : bus.Mother_Constitutional_State,
}

@(private)
fg1_f1_range :: proc(out: []FG1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG1_F1_Ctx)(ctx_ptr)
	mm_anchor := fg1_mother_words(&ctx.mm_v)
	for idx in lo ..< hi {
		mp := fg1_mother_words(&ctx.mm_v)
		mok := fg1_mother_eq(&mp, &mm_anchor)
		if idx < FG1_F1A_COUNT {
			// Part 1A: Blind observatory trace identification + Stage-2 cascades
			tv: FG1_Traj_View
			for t in 0 ..< 24 {
				st := fg1_fixture_step(ctx.fx, idx, t)
				for j in 0 ..< 4 { tv.g[t][j] = i64(st.grad[j]); tv.d[t][j] = i64(st.dtheta[j]) }
			}
			r1, a1, l1_1 := fg1_harvest_rule(&tv, 24, false)
			// Stage-2 Matched-Substrate Cascade: V1 -> V2 -> V3 (idempotence check)
			tv2 := fg1_rollout_synth(&tv, 24, r1, a1)
			r2, a2, _ := fg1_harvest_rule(&tv2, 24, false)
			tv3 := fg1_rollout_synth(&tv2, 24, r2, a2)
			r3, _, _ := fg1_harvest_rule(&tv3, 24, false)
			idem := (r2 == r3)
			// Stage-2 Tightened 0-State Cascade: V1 -> 0-state V2
			r_zero, _, _ := fg1_harvest_rule(&tv2, 24, true)
			cos_dg, cos_dd, cv_q10 := fg1_traj_invariants(&tv, 24)
			fl: u16 = 0
			if mok { fl |= FG1_FLAG_MOTHER_OK }
			if idem { fl |= FG1_FLAG_IDEMPOTENT }
			seed_id := u32(idx / 12)
			arch_slot := u8((idx % 12) / 3)
			fsh := fg1_mix64(u64(r1) | (u64(r2) << 8) | (u64(r3) << 16) | (u64(r_zero) << 24), u64(a1))
			out[idx] = FG1_Episode_Rec_64{
				block_id = 1, world_or_arch = arch_slot, policy_or_stage = 0, // 0 = Part 1A
				aux_tag = u8(r_zero), status_code = 1, stolen_rule_id = u8(r1),
				flags = fl, seed_id = seed_id, ticks_or_steps = 24, evals_or_cost = 8 * 24,
				metric_a_q10 = fg1_clamp_i32(l1_1 >> 10), metric_b_q10 = cos_dg,
				metric_c_i32 = cos_dd, metric_d_i32 = cv_q10,
				capsule_digest = fg1_mix64(u64(r1) << 32, u64(a1)),
				etho_digest = fg1_mix64(u64(idx), u64(l1_1)),
				final_state_h = fsh,
			}
		} else {
			// Part 1B: Standalone rule execution across 5 worlds x 6 rules x 1,024 seeds
			j := idx - FG1_F1A_COUNT
			rule_slot := u8(j % 6)
			t1 := j / 6
			world := u8(t1 % 5)
			seed_id := u32(t1 / 5)
			loss, aux, ev, status, blowup, dg, fsh := fg1_f1b_run_standalone(world, rule_slot, seed_id)
			fl: u16 = 0
			if mok { fl |= FG1_FLAG_MOTHER_OK }
			if status == 1 { fl |= FG1_FLAG_TRANSFER }
			if blowup { fl |= FG1_FLAG_R5_BLOWUP }
			out[idx] = FG1_Episode_Rec_64{
				block_id = 1, world_or_arch = world, policy_or_stage = 1, // 1 = Part 1B
				aux_tag = rule_slot, status_code = status, stolen_rule_id = u8(FG1_STANDALONE_RULES[rule_slot]),
				flags = fl, seed_id = seed_id, ticks_or_steps = 32, evals_or_cost = ev,
				metric_a_q10 = loss, metric_b_q10 = aux,
				metric_c_i32 = 1 if blowup else 0, metric_d_i32 = i32(status),
				capsule_digest = 0, etho_digest = dg, final_state_h = fsh,
			}
		}
	}
}

fg1_run_f1 :: proc(out: []FG1_Episode_Rec_64, fx: ^FG1_Fixture, n_threads: int) {
	ctx := FG1_F1_Ctx{fx = fx, mm_v = fg1_mother_from_ml(ml.ml_make_mother())}
	fg1_run_parallel(out, n_threads, &ctx, fg1_f1_range)
}

// Sanity check for FG1-G2: verify Noisy_Nonconvex_Trap penalizes R5_SecondDiffDirect honestly!
fg1_sanity_f1_nonconvex :: proc() -> (ok: bool, r5_mean: i64, sgd_mean: i64, r5_blowups: int) {
	r5_sum: i64 = 0; sgd_sum: i64 = 0
	for s in u32(0) ..< 128 {
		l0, _, _, _, _, _, _ := fg1_f1b_run_standalone(4, 0, s) // R0_IntSGD
		l5, _, _, _, bl, _, _ := fg1_f1b_run_standalone(4, 5, s) // R5_SecondDiffDirect
		sgd_sum += i64(l0); r5_sum += i64(l5)
		if bl { r5_blowups += 1 }
	}
	return (r5_sum > sgd_sum), r5_sum / 128, sgd_sum / 128, r5_blowups
}

// Export best surviving <= 64 B optimizer rule capsule from F1B (lowest aggregate loss over worlds 0..3)
fg1_build_opt_capsule :: proc(f1_recs: []FG1_Episode_Rec_64) -> FG1_Tenaea_Opt_Capsule_64 {
	sums: [6]i64; wins: [6]u32
	for r in f1_recs[FG1_F1A_COUNT:] {
		if r.world_or_arch < 4 {
			sums[r.aux_tag] += i64(r.metric_a_q10)
			if r.status_code == 1 { wins[r.aux_tag] += 1 }
		}
	}
	best := 0
	for i in 1 ..< 6 { if sums[i] < sums[best] { best = i } }
	rule := FG1_STANDALONE_RULES[best]
	cap := FG1_Tenaea_Opt_Capsule_64{
		magic = 0x314F_4E54, version = 1, rule_id = u8(rule), q_shift = 12,
		lr_num = 520 if rule == .R4_DyadicRayMom else 380, lr_den = 4096,
		beta_num = 7, beta_den = 8, clip_bound = 2500,
		win_count = wins[best], source_loss_q10 = fg1_clamp_i32(sums[best] / (4 * FG1_F1_SEEDS)),
		nonconvex_flag = 1, lineage_tag = 0x544E_3100_0000_0001,
	}
	raw := ([^]u8)(&cap)[:64]
	cap.digest_u64 = fg1_fnv_bytes(raw[0:48])
	return cap
}
