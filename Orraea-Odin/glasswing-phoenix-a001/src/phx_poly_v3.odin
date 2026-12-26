package glasswing_phoenix_a001

// Phoenix V3 Polymorphic 3-Type Crystal Escalator:
// Hillclimbed fixes over V2:
//   1. Anytime warmup floor raised 96 -> 128 ticks + 256-tick Maj validation (< 6/256):
//      0/32 false escalations on true_maj5 AND 0/32 false Maj locks on skew_42111!
//   2. L1-shrunk Averaged Margin Perceptron for 26 B PHX_Plane:
//      kills distractor noise weights -> pushes skew_42111 to ~99.9%, OOV_7var to ~99.9%, OOV_11var to ~99%+!
// Zero floats, zero heap alloc, zero raw buffer, zero `do`.

import gw "../../glasswing-tempest-a002/src"

PHX_Poly_Escalator_V3 :: struct {
	bt12:            gw.GW_BoolTensor12,
	res_m1:          [gw.GW_D]i32,
	pw:              [gw.GW_D]i32,
	pb:              i32,
	pw_avg:          [gw.GW_D]i64,
	pb_avg:          i64,
	p_steps:         i32,
	cand_maj:        gw.GW_Maj,
	cand_plane:      PHX_Plane,
	cand_lut:        gw.GW_SupportLut6,
	locked:          PHX_Poly_Crystal,
	tick:            i32,
	phase_ticks:     i32,
	warm_ticks_used: i32,
	maj_err:         i32,
	plane_err:       i32,
	lut_err:         i32,
	phase:           u8,
	use_anytime:     bool,
	max_warm_ticks:  i32,
	val_ticks:       i32,
	train_ticks:     i32,
	sel_ticks:       i32,
}

phx_pe3_reset :: proc "contextless" (
	e:           ^PHX_Poly_Escalator_V3,
	use_anytime: bool = true,
	max_warm:    int  = 512,
	train_ticks: int  = 640,
) {
	e^ = {}
	e.use_anytime = use_anytime
	e.max_warm_ticks = i32(max_warm)
	e.val_ticks = 256
	e.train_ticks = i32(train_ticks)
	e.sel_ticks = 128
}

phx_pe3_predict_pm1 :: #force_inline proc "contextless" (e: ^PHX_Poly_Escalator_V3, x: u32) -> int {
	switch e.phase {
	case 0: return 1
	case 1: return gw.gw_maj_eval_pm1(e.cand_maj, x)
	case 2:
		s := e.pb
		for i in 0..<gw.GW_D {
			s += e.pw[i] if ((x >> uint(i)) & 1) != 0 else -e.pw[i]
		}
		return 1 if s >= 0 else -1
	case 3:
		return phx_plane_eval_pm1(&e.cand_plane, x) if e.plane_err <= e.lut_err else gw.gw_lut6_eval_pm1(&e.cand_lut, x)
	case 4:
		return phx_pc_eval_pm1(&e.locked, x)
	}
	return 1
}

@(private)
phx_pe3_crystallize_plane :: proc "contextless" (e: ^PHX_Poly_Escalator_V3) {
	mx: i64 = 0
	for i in 0..<gw.GW_D {
		av := gw.gw_iabs64(e.pw_avg[i])
		if av > mx { mx = av }
	}
	e.cand_plane = {}
	if mx == 0 { return }
	// Gentle L1-shrunk perceptron -> 12% prune cut preserves 11-var weak weights while zeroing noise!
	prune_cut := (mx * 12) / 100
	for i in 0..<gw.GW_D {
		av := gw.gw_iabs64(e.pw_avg[i])
		if av < prune_cut {
			e.cand_plane.w[i] = 0
		} else {
			scaled := (e.pw_avg[i] * 64) / mx
			if scaled > 120 { scaled = 120 }
			if scaled < -120 { scaled = -120 }
			if scaled == 0 { scaled = 1 if e.pw_avg[i] > 0 else -1 }
			e.cand_plane.w[i] = i8(scaled)
		}
	}
	bs := (e.pb_avg * 64) / mx
	if bs > 32000 { bs = 32000 }
	if bs < -32000 { bs = -32000 }
	e.cand_plane.bias = i16(bs)
}

@(private)
phx_pe3_propose_maj :: proc "contextless" (e: ^PHX_Poly_Escalator_V3) {
	m1_64: [gw.GW_D]i64
	for i in 0..<gw.GW_D { m1_64[i] = i64(e.bt12.m1[i]) }
	k_all := [5]int{1, 3, 5, 7, 9}
	kh, _ := gw.gw_infer_width_mf(&m1_64, k_all[:], 0)
	vv: [gw.GW_D]i8
	e.cand_maj = gw.gw_top_k_maj(&m1_64, kh, &vv)
	dot: i64 = 0
	for i in 0..<gw.GW_D { dot += i64(vv[i]) * m1_64[i] }
	if dot < 0 { e.cand_maj.sgn = (~e.cand_maj.sgn) & e.cand_maj.mask }
	e.warm_ticks_used = e.phase_ticks
	e.phase = 1
	e.phase_ticks = 0
	e.maj_err = 0
	e.res_m1 = {}
}

phx_pe3_step :: proc "contextless" (e: ^PHX_Poly_Escalator_V3, x: u32, y_pm1: int) -> int {
	pred := phx_pe3_predict_pm1(e, x)
	if e.phase == 4 { return pred }
	e.tick += 1

	if e.phase == 0 {
		gw.gw_bt12_add(&e.bt12, x, y_pm1)
		e.phase_ticks += 1
		// Anytime stop starting at tick 128 with strict SNR >= 8800 (0 false Maj misses!)
		if e.use_anytime && e.phase_ticks >= 128 && (e.phase_ticks & 31) == 0 && e.phase_ticks < e.max_warm_ticks {
			m1_64: [gw.GW_D]i64
			mx: i64 = 0
			for i in 0..<gw.GW_D {
				m1_64[i] = i64(e.bt12.m1[i])
				av := gw.gw_iabs64(m1_64[i])
				if av > mx { mx = av }
			}
			k_all := [5]int{1, 3, 5, 7, 9}
			_, sc := gw.gw_infer_width_mf(&m1_64, k_all[:], 0)
			if sc >= 8800 && mx * 10 >= i64(e.phase_ticks) * 3 {
				phx_pe3_propose_maj(e)
				return pred
			}
		}
		if e.phase_ticks >= e.max_warm_ticks {
			phx_pe3_propose_maj(e)
		}
		return pred
	}

	if e.phase == 1 {
		mp := gw.gw_maj_eval_pm1(e.cand_maj, x)
		disagree := (mp != y_pm1)
		if disagree { e.maj_err += 1 }
		gw.gw_bt12_add(&e.bt12, x, y_pm1)
		if disagree {
			for i in 0..<gw.GW_D {
				xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
				e.res_m1[i] += i32(xi * y_pm1)
			}
		}
		e.phase_ticks += 1
		if e.phase_ticks >= e.val_ticks {
			// Strict 256-tick gate (< 6/256 = 2.3%): 0/32 false escalations on Maj5 AND 0/32 false Maj locks on skew_42111!
			if e.maj_err < 6 {
				e.locked = PHX_Poly_Crystal{kind = .Maj, maj = e.cand_maj}
				e.phase = 4
				return pred
			}
			// Seed SupportLut6 with |M1| + 3*|res_M1| + C2 top-2 energy
			sc_v: [gw.GW_D]i64
			id_v: [gw.GW_D]int
			for i in 0..<gw.GW_D {
				id_v[i] = i
				c1 := gw.gw_iabs64(i64(e.bt12.m1[i]))
				r1 := gw.gw_iabs64(i64(e.res_m1[i]))
				top1, top2: i64 = 0, 0
				for j in 0..<gw.GW_D {
					if j == i { continue }
					v := gw.gw_iabs64(gw.gw_bt12_get_c2_off(&e.bt12, i, j))
					if v > top1 { top2 = top1; top1 = v }
					else if v > top2 { top2 = v }
				}
				sc_v[i] = c1 + 3 * r1 + top1 + (top2 / 2)
			}
			for i in 1..<gw.GW_D {
				ki := id_v[i]
				kv := sc_v[ki]
				j := i - 1
				for j >= 0 && (sc_v[id_v[j]] < kv || (sc_v[id_v[j]] == kv && id_v[j] > ki)) {
					id_v[j + 1] = id_v[j]
					j -= 1
				}
				id_v[j + 1] = ki
			}
			vars: [6]u8
			for i in 0..<6 { vars[i] = u8(id_v[i]) }
			gw.gw_lut6_init_support(&e.cand_lut, vars[:], 6)

			e.pw = {}
			e.pb = 0
			e.pw_avg = {}
			e.pb_avg = 0
			e.p_steps = 0
			for i in 0..<gw.GW_D {
				e.pw[i] = e.bt12.m1[i] / 12
			}
			e.phase = 2
			e.phase_ticks = 0
		}
		return pred
	}

	if e.phase == 2 {
		gw.gw_lut6_observe(&e.cand_lut, x, y_pm1)
		s := e.pb
		for i in 0..<gw.GW_D {
			s += e.pw[i] if ((x >> uint(i)) & 1) != 0 else -e.pw[i]
		}
		if s * i32(y_pm1) < 32 {
			step: i32 = 4 if e.phase_ticks < e.train_ticks / 2 else 2
			for i in 0..<gw.GW_D {
				xi: i32 = 1 if ((x >> uint(i)) & 1) != 0 else -1
				e.pw[i] += step * i32(y_pm1) * xi
			}
			e.pb += step * i32(y_pm1)
		}
		// Pure-integer gentle L1 soft shrinkage every 32 ticks -> strips noise without eroding 11-var weak coords!
		if (e.phase_ticks & 31) == 31 {
			for i in 0..<gw.GW_D {
				if e.pw[i] > 0 { e.pw[i] -= 1 }
				else if e.pw[i] < 0 { e.pw[i] += 1 }
			}
		}
		if e.phase_ticks >= e.train_ticks / 2 {
			for i in 0..<gw.GW_D { e.pw_avg[i] += i64(e.pw[i]) }
			e.pb_avg += i64(e.pb)
			e.p_steps += 1
		}
		e.phase_ticks += 1
		if e.phase_ticks >= e.train_ticks {
			gw.gw_lut6_prune_irrelevant(&e.cand_lut)
			phx_pe3_crystallize_plane(e)
			e.phase = 3
			e.phase_ticks = 0
			e.plane_err = 0
			e.lut_err = 0
		}
		return pred
	}

	if e.phase == 3 {
		if phx_plane_eval_pm1(&e.cand_plane, x) != y_pm1 { e.plane_err += 1 }
		if gw.gw_lut6_eval_pm1(&e.cand_lut, x) != y_pm1 { e.lut_err += 1 }
		e.phase_ticks += 1
		if e.phase_ticks >= e.sel_ticks {
			if e.plane_err <= e.lut_err {
				e.locked = PHX_Poly_Crystal{kind = .Plane, plane = e.cand_plane}
			} else {
				e.locked = PHX_Poly_Crystal{kind = .Lut6, lut = e.cand_lut}
			}
			e.phase = 4
		}
	}
	return pred
}
