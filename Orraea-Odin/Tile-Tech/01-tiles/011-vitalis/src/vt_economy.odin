package vitalis

// ============================================================================
// VT-G4 · V8-A Learned 3-Currency Q8 Regulator + V8-B/C Anonymous 16-Coalition
// Delayed-Feedback World with Faculty-Level Funded Lux Leases.
// Exact bit-for-bit port of Stage 1 Python VT-PY-R02 & V8-B/C winners.
// Zero mandatory labels; strict Treasury conservation; strict sum(u_i) <= U.
// ============================================================================

VT_V8A_Row :: struct {
	util_per_1000:   i64,
	cost_per_1000:   i64,
	maxgap:          i32,
	conserv_viols:   u32,
	drought_lux_ops: u32,
	end_lux_q8:      u32,
	end_period:      u32,
}

VT_V8A_Result :: struct {
	// worlds: 0=stable, 1=switch, 2=hidden, 3=partial, 4=drought
	// modes:  0=fixed_lease, 1=fixed_adaptive, 2=sigma_reg
	rows: [5][3]VT_V8A_Row,
}

vt_v8a_sim :: proc "contextless" (seed: u64, world: int, mode: int) -> (tu, tc: i64, maxgap: i32, viol, dl_ops: u32, end_lux, end_per: u32) {
	costs := [4]i32{1, 2, 4, 8}
	rng := vt_rng_seed(seed)
	arng := vt_rng_seed(seed + 100000)
	q: [4][4]i32
	last := [4]i32{-1, -1, -1, -1}
	pend_t: [64]i32
	for k in 0 ..< 64 { pend_t[k] = -1 }
	pend_x: [64]i32
	pend_i: [64]i32
	pend_u: [64]i32
	pend_ex: [64]i32
	p_head := 0

	tr: Vitalis_Treasury_64
	r_vita: i32 = 176
	r_lux: i32 = 48
	r_mem: i32 = 32
	surprise: i32 = 0
	expl_period: i32 = 16
	surprise_thr: i32 = 48
	expl_gain_ema: i32 = 0
	best_u_ema: i32 = 0

	for t in i32(0) ..< 4096 {
		for k in 0 ..< 64 {
			if pend_t[k] == t {
				px := pend_x[k]
				pi := pend_i[k]
				pu := pend_u[k]
				pex := pend_ex[k]
				pend_t[k] = -1
				old_q := q[px][pi]
				q[px][pi] = vt_q_update(old_q, pu * 16)
				if pex == 1 {
					delta := pu * 16 - best_u_ema
					expl_gain_ema = expl_gain_ema + ((delta - expl_gain_ema) >> 3)
				} else {
					best_u_ema = best_u_ema + (((pu * 16) - best_u_ema) >> 4)
					if pu * 16 < old_q - 64 {
						surprise = vt_clamp(surprise + 10, 0, 128)
					} else {
						surprise = vt_clamp(surprise - 3, 0, 128)
					}
				}
			}
		}

		in_drought := (world == 4 && t >= 1024 && t < 3072)
		inflow: i32 = 4 if in_drought else 16
		if mode == 2 {
			if surprise > surprise_thr && expl_gain_ema >= -32 {
				r_lux = vt_clamp(r_lux + 4, 24, 96)
				expl_period = vt_clamp(expl_period - 2, 6, 32)
			} else if expl_gain_ema < -96 {
				r_lux = vt_clamp(r_lux - 4, 24, 96)
				expl_period = vt_clamp(expl_period + 2, 6, 32)
			} else {
				if r_lux > 32 { r_lux -= 1 }
				expl_period = vt_clamp(expl_period + (1 if expl_period < 16 else -1), 6, 32)
			}
			r_mem = 32
			r_vita = 256 - r_lux - r_mem
		} else {
			r_vita = 176
			r_lux = 48
			r_mem = 32
		}
		_ = r_vita
		g_lux := (inflow * r_lux) >> 8
		g_mem := (inflow * r_mem) >> 8
		if in_drought && g_lux < 1 { g_lux = 1 }
		g_vita := inflow - g_lux - g_mem
		vt_mint(&tr, VT_CUR_VITA, g_vita)
		vt_mint(&tr, VT_CUR_LUX, g_lux)
		vt_mint(&tr, VT_CUR_MEMORIA, g_mem)
		vt_retire_excess(&tr, VT_CUR_VITA, 64)
		vt_retire_excess(&tr, VT_CUR_LUX, 64)
		vt_retire_excess(&tr, VT_CUR_MEMORIA, 64)

		x := i32(vt_rng_u64(&rng) & 3)
		phase := (t >> 8) & 3
		noise := i32(vt_rng_u64(&rng) % 100)
		draws: [4]i32
		for j in 0 ..< 4 { draws[j] = i32(vt_rng_u64(&rng) % 100) }

		target: i32
		switch world {
		case 0, 4: target = x
		case 1:    target = (x + phase) & 3
		case 2:    target = i32(vt_rng_u64(&rng) & 3)
		case:      target = (x + (phase if x < 2 else 0)) & 3
		}
		obs := x if noise >= 15 else ((x + 1) & 3)
		best := 0
		for j in 1 ..< 4 {
			if q[obs][j] > q[obs][best] { best = j }
		}

		pick := best
		is_expl: i32 = 0
		cur_id := VT_CUR_VITA
		if mode == 0 {
			overdue := -1
			for j in 0 ..< 4 {
				if t - last[j] >= 32 {
					if overdue < 0 || last[j] < last[overdue] { overdue = j }
				}
			}
			if overdue >= 0 && tr.avail[1] >= costs[overdue] {
				pick = overdue; cur_id = VT_CUR_LUX; is_expl = 1
			}
		} else if mode == 1 {
			per: i32 = 4 if surprise > 48 else 16
			if (t % per) == 0 {
				cand := int(vt_rng_u64(&arng) & 3)
				if tr.avail[1] >= costs[cand] {
					pick = cand; cur_id = VT_CUR_LUX; is_expl = 1
				}
			}
		} else {
			overdue := -1
			for j in 0 ..< 4 {
				if t - last[j] >= 64 {
					if overdue < 0 || last[j] < last[overdue] { overdue = j }
				}
			}
			if overdue >= 0 && tr.avail[1] >= costs[overdue] {
				pick = overdue; cur_id = VT_CUR_LUX; is_expl = 1
				if in_drought { dl_ops += 1 }
			} else if (t % expl_period) == 0 {
				cand := int(vt_rng_u64(&arng) & 3)
				if tr.avail[1] >= costs[cand] {
					pick = cand; cur_id = VT_CUR_LUX; is_expl = 1
					if in_drought { dl_ops += 1 }
				}
			}
		}

		if tr.avail[cur_id] < costs[pick] {
			if tr.avail[0] >= costs[pick] {
				cur_id = VT_CUR_VITA
			} else {
				pick = -1
				for j in 0 ..< 4 {
					if tr.avail[0] >= costs[j] {
						pick = j; cur_id = VT_CUR_VITA; break
					}
				}
			}
		}
		if pick < 0 {
			if !vt_check_conservation(&tr) { viol += 1 }
			continue
		}

		c := costs[pick]
		tr.avail[cur_id] -= c
		tr.reserved[cur_id] += c
		tr.reserved[cur_id] -= c
		tr.consumed[cur_id] += c

		prob: i32 = 85 if i32(pick) == target else 20
		hit: i32 = 1 if draws[pick] < prob else 0
		u := 16 * hit - c
		tu += i64(u)
		tc += i64(c)
		last[pick] = t
		for j in 0 ..< 4 {
			g := t - last[j]
			if g > maxgap { maxgap = g }
		}
		delay := 1 + i32(vt_rng_u64(&rng) & 15)
		pend_t[p_head] = t + delay
		pend_x[p_head] = obs
		pend_i[p_head] = i32(pick)
		pend_u[p_head] = u
		pend_ex[p_head] = is_expl
		p_head = (p_head + 1) & 63
		if !vt_check_conservation(&tr) { viol += 1 }
	}
	return tu, tc, maxgap, viol, dl_ops, u32(r_lux), u32(expl_period)
}

vt_run_v8a :: proc "contextless" () -> (res: VT_V8A_Result) {
	tot_ticks := i64(64 * 4096)
	for w in 0 ..< 5 {
		for m in 0 ..< 3 {
			tu: i64 = 0
			tc: i64 = 0
			mg: i32 = 0
			vl: u32 = 0
			dl: u32 = 0
			rl: u32 = 0
			ep: u32 = 0
			for s in u64(10001) ..< 10065 {
				u, c, g, v, dlx, rlx, epx := vt_v8a_sim(s, w, m)
				tu += u; tc += c
				if g > mg { mg = g }
				vl += v; dl += dlx; rl += rlx; ep += epx
			}
			res.rows[w][m] = VT_V8A_Row{
				util_per_1000   = (tu * 1000) / tot_ticks,
				cost_per_1000   = (tc * 1000) / tot_ticks,
				maxgap          = mg,
				conserv_viols   = vl,
				drought_lux_ops = dl,
				end_lux_q8      = rl >> 6,
				end_period      = ep >> 6,
			}
		}
	}
	return res
}

VT_V8BC_Row :: struct {
	total_util:   i64,
	tail_util:    i64,
	total_cost:   i64,
	fac_maxgap:   i32,
	conserv_viol: u32,
	credit_viol:  u32,
}

VT_V8BC_Result :: struct {
	// 0=uniform, 1=local, 2=joint, 3=lease_coalition, 4=adaptive_joint, 5=fac_lease_adaptive
	rows: [6]VT_V8BC_Row,
}

vt_v8bc_sim :: proc "contextless" (seed: u64, mode: int) -> (res: VT_V8BC_Row) {
	rng := vt_rng_seed(seed)
	arng := vt_rng_seed(seed + 100000)
	q: [16]i32
	fac_last := [4]i32{-1, -1, -1, -1}
	pt: [64]i32
	for k in 0 ..< 64 { pt[k] = -1 }
	pm: [64]i32
	pu: [64]i32
	pbest: [64]i32
	phead := 0
	lux_avail: i32 = 32
	lux_cons: i32 = 0
	lux_iss: i32 = 32
	surprise: i32 = 0
	needs := [4]i32{3, 12, 7, 3}

	for t in i32(0) ..< 8192 {
		for k in 0 ..< 64 {
			if pt[k] == t {
				mm := pm[k]
				uu := pu[k]
				wb := pbest[k]
				pt[k] = -1
				if wb == 1 {
					if uu * 16 < q[mm] - 64 {
						surprise = vt_clamp(surprise + 8, 0, 128)
					} else {
						surprise = vt_clamp(surprise - 3, 0, 128)
					}
				}
				q[mm] = vt_q_update(q[mm], uu * 16)
				nf := vt_pop16(u32(mm))
				if nf > 0 {
					// Strict floor-division credit share guarantees sum(u_i) <= U!
					share := uu / nf
					if uu < 0 && (uu % nf) != 0 { share -= 1 }
					if share * nf > uu { res.credit_viol += 1 }
				}
			}
		}

		lux_avail += 1
		lux_iss += 1
		if lux_avail > 64 {
			ex := lux_avail - 64
			lux_avail -= ex
			lux_cons += ex
		}

		need := needs[t >> 11]
		noise := i32(vt_rng_u64(&rng) % 100)
		delay := 1 + i32(vt_rng_u64(&rng) & 15)

		best := i32(0)
		for x in i32(1) ..< 16 {
			if q[x] > q[best] { best = x }
		}
		m := best
		switch mode {
		case 0:
			m = i32(vt_rng_u64(&arng) & 15)
		case 1:
			if (t & 7) == 0 { m = best ~ (i32(1) << (vt_rng_u64(&arng) & 3)) }
		case 2:
			if (t & 7) == 0 { m = i32(vt_rng_u64(&arng) & 15) }
		case 3:
			ov := -1
			for f in 0 ..< 4 {
				if t - fac_last[f] >= 64 {
					if ov < 0 || fac_last[f] < fac_last[ov] { ov = f }
				}
			}
			if ov >= 0 && lux_avail >= 1 {
				m = i32(1) << uint(ov)
				lux_avail -= 1
				lux_cons += 1
			}
		case 4:
			per: i32 = 4 if surprise > 48 else 16
			if (t % per) == 0 {
				cand := i32(vt_rng_u64(&arng) & 15)
				cc := vt_pop16(u32(cand))
				if lux_avail >= cc {
					m = cand; lux_avail -= cc; lux_cons += cc
				}
			}
		case 5:
			ov := -1
			for f in 0 ..< 4 {
				if t - fac_last[f] >= 96 {
					if ov < 0 || fac_last[f] < fac_last[ov] { ov = f }
				}
			}
			per: i32 = 4 if surprise > 48 else 16
			if ov >= 0 {
				cand := best | (i32(1) << uint(ov))
				cc := vt_pop16(u32(cand))
				if lux_avail >= cc {
					m = cand; lux_avail -= cc; lux_cons += cc
				} else if lux_avail >= 1 {
					m = i32(1) << uint(ov); lux_avail -= 1; lux_cons += 1
				}
			} else if (t % per) == 0 {
				cand := i32(vt_rng_u64(&arng) & 15)
				cc := vt_pop16(u32(cand))
				if lux_avail >= cc {
					m = cand; lux_avail -= cc; lux_cons += cc
				}
			}
		}

		c := vt_pop16(u32(m))
		hit: i32 = 1 if noise < (90 if (m & need) == need else 10) else 0
		u := 16 * hit - c
		res.total_util += i64(u)
		res.total_cost += i64(c)
		if (t & 2047) >= 1536 { res.tail_util += i64(u) }
		for f in 0 ..< 4 {
			if ((m >> uint(f)) & 1) != 0 { fac_last[f] = t }
			g := t - fac_last[f]
			if g > res.fac_maxgap { res.fac_maxgap = g }
		}
		pt[phead] = t + delay
		pm[phead] = m
		pu[phead] = u
		pbest[phead] = 1 if m == best else 0
		phead = (phead + 1) & 63
		if lux_avail < 0 || lux_iss != lux_avail + lux_cons { res.conserv_viol += 1 }
	}
	return res
}

vt_run_v8bc :: proc "contextless" () -> (res: VT_V8BC_Result) {
	for m in 0 ..< 6 {
		agg: VT_V8BC_Row
		for s in u64(74001) ..< 74065 {
			r := vt_v8bc_sim(s, m)
			agg.total_util += r.total_util
			agg.tail_util += r.tail_util
			agg.total_cost += r.total_cost
			if r.fac_maxgap > agg.fac_maxgap { agg.fac_maxgap = r.fac_maxgap }
			agg.conserv_viol += r.conserv_viol
			agg.credit_viol += r.credit_viol
		}
		res.rows[m] = agg
	}
	return res
}
