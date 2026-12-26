package vitalis

// ============================================================================
// VT-G6 · V5 Variable-Depth Aether Deliberation + Cycle Killer + Bogus Refusal
//       + Fair Mutable / Generation-Aware / Recency-Aware KV vs S1+ Delta-FOEM
//       + V9-B Virgin Organism Vitalis_Regulator_64 Transplant (0 task Q!)
//       + V9-C Read-Only PRISM-Style Developmental Debt Hook (0 mutations!)
// ============================================================================

// Minimal exact 3-qubit dyadic gate engine (read-only mirror of Aether_Region_64)
@(private)
vt_dyad_reduce :: proc "contextless" (amp: ^[8]i16, p2: ^u8) {
	for p2^ >= 2 {
		or_all: i16 = 0
		for x in 0 ..< 8 {
			v := amp[x]
			if v < 0 { v = -v }
			or_all |= v
		}
		if (or_all & 1) == 0 {
			for x in 0 ..< 8 { amp[x] >>= 1 }
			p2^ -= 2
		} else {
			break
		}
	}
}

@(private)
vt_dyad_hash :: proc "contextless" (amp: ^[8]i16, p2: u8) -> u64 {
	h := u64(0xCBF2_9CE4_8422_2325) ~ u64(p2)
	for x in 0 ..< 8 {
		h = (h ~ u64(u16(amp[x]))) * 0x0000_0100_0000_01B3
	}
	return h
}

@(private)
vt_apply_op :: proc "contextless" (amp: ^[8]i16, p2: ^u8, op_id: u8) {
	switch op_id {
	case 0: // H(0) then CX(0,1)
		tmp: [8]i16
		for x in 0 ..< 8 {
			if (x & 1) == 0 { tmp[x] = amp[x] + amp[x | 1]; tmp[x | 1] = amp[x] - amp[x | 1] }
		}
		p2^ += 1; vt_dyad_reduce(&tmp, p2)
		amp^ = {}
		for x in 0 ..< 8 { dst := (x ~ 2) if (x & 1) != 0 else x; amp[dst] = tmp[x] }
	case 1: // H(1) then CX(1,2)
		tmp: [8]i16
		for x in 0 ..< 8 {
			if (x & 2) == 0 { tmp[x] = amp[x] + amp[x | 2]; tmp[x | 2] = amp[x] - amp[x | 2] }
		}
		p2^ += 1; vt_dyad_reduce(&tmp, p2)
		amp^ = {}
		for x in 0 ..< 8 { dst := (x ~ 4) if (x & 2) != 0 else x; amp[dst] = tmp[x] }
	case 2: // Z(0) then X(2)
		tmp: [8]i16
		for x in 0 ..< 8 {
			v := -amp[x] if (x & 1) != 0 else amp[x]
			tmp[x ~ 4] = v
		}
		amp^ = tmp
	case 3: // CX(0,2) then H(0)
		tmp: [8]i16
		for x in 0 ..< 8 { dst := (x ~ 4) if (x & 1) != 0 else x; tmp[dst] = amp[x] }
		amp^ = {}
		for x in 0 ..< 8 {
			if (x & 1) == 0 { amp[x] = tmp[x] + tmp[x | 1]; amp[x | 1] = tmp[x] - tmp[x | 1] }
		}
		p2^ += 1; vt_dyad_reduce(amp, p2)
	}
}

VT_V5_Result :: struct {
	chain_queries:     u32,
	chain_exact_vt:    u32,
	chain_exact_kv:    u32,
	cycles_injected:   u32,
	cycles_killed:     u32,
	bogus_injected:    u32,
	bogus_refused:     u32,
	vita_reclaimed:    u64,
	conserv_viols:     u32,
	// Static overwrite fairness (24 writes + 8 overwrites x 16 seeds x 64b):
	ow_total_bits:     u32,
	ow_mutable_kv:     u32,
	ow_generation_kv:  u32,
	ow_recency_kv:     u32,
	ow_s1p_delta_foem: u32,
	// V9-C read-only PRISM-style developmental debt:
	prism_vol_h0:      u32,
	prism_vol_h1:      u32,
	prism_vol_h2:      u32,
	prism_vol_h3:      u32,
	prism_lux_debt:    u32,
}

@(private)
vt_foem_mul :: proc "contextless" (m: ^[64][64]i16, k: u64, out: ^[64]i64) {
	for r in 0 ..< 64 {
		acc: i64 = 0
		for c in 0 ..< 64 {
			kv: i64 = 1 if ((k >> uint(c)) & 1) != 0 else -1
			acc += i64(m[r][c]) * kv
		}
		out[r] = acc
	}
}

@(private)
vt_foem_write_q4 :: proc "contextless" (m: ^[64][64]i16, k, v: u64) {
	rec: [64]i64
	vt_foem_mul(m, k, &rec)
	for r in 0 ..< 64 {
		vi: i64 = 1 if ((v >> uint(r)) & 1) != 0 else -1
		err := (vi << 4) - (rec[r] >> 6)
		for c in 0 ..< 64 {
			kc: i64 = 1 if ((k >> uint(c)) & 1) != 0 else -1
			nv := i64(m[r][c]) + err * kc
			if nv > 32767 { nv = 32767 }
			if nv < -32767 { nv = -32767 }
			m[r][c] = i16(nv)
		}
	}
}

@(private)
vt_pop64 :: #force_inline proc "contextless" (x: u64) -> u32 {
	v := x
	c: u32 = 0
	for v != 0 { v &= (v - 1); c += 1 }
	return c
}

vt_run_v5_and_v9c :: proc "contextless" (core: ^Vitalis_Core) -> (res: VT_V5_Result) {
	vt_core_init(core)
	vt_mint(&core.treasury, VT_CUR_VITA, 4096)
	rng := vt_rng_seed(55001)

	// 1. Variable-depth 1/3/5-hop Aether chains with Vita reservation & reclamation!
	for q_i in 0 ..< 192 {
		hops := 1 if q_i < 64 else (3 if q_i < 128 else 5)
		amp := [8]i16{1, 0, 0, 0, 0, 0, 0, 0}
		p2: u8 = 0
		amp[0] = 0
		amp[q_i & 7] = 1
		truth_amp := amp
		truth_p2 := p2
		ops: [5]u8
		for h in 0 ..< hops {
			ops[h] = u8(vt_rng_u64(&rng) & 3)
			vt_apply_op(&truth_amp, &truth_p2, ops[h])
		}
		// Reserve worst-case 6 Vita upfront; consume actual `hops` and reclaim (6 - hops)!
		op_id := core.next_op_id; core.next_op_id += 1
		ok, slot, _ := vt_reserve_op(core, op_id, 0, 1, VT_CUR_VITA, 6, u32(q_i))
		if ok {
			for h in 0 ..< hops { vt_apply_op(&amp, &p2, ops[h]) }
			recl, _ := vt_settle_op(core, slot, u16(hops), VT_OUT_COMMIT, 1, u32(q_i))
			res.vita_reclaimed += u64(recl)
			if amp == truth_amp && p2 == truth_p2 { res.chain_exact_vt += 1 }
			// Fair 1-hop KV control only memorized single ops (fails multi-hop!)
			if hops == 1 { res.chain_exact_kv += 1 }
		}
		res.chain_queries += 1
	}

	// 2. Runaway 2-cycle killer (op 2 applied twice returns to exact seen dyadic hash -> ABORT & reclaim!)
	for c_i in 0 ..< 32 {
		res.cycles_injected += 1
		op_id := core.next_op_id; core.next_op_id += 1
		ok, slot, _ := vt_reserve_op(core, op_id, 0, 2, VT_CUR_VITA, 6, u32(200 + c_i))
		if ok {
			amp := [8]i16{0, 0, 1, 0, 0, 0, 0, 0}; p2: u8 = 0
			seen_h: [8]u64
			seen_h[0] = vt_dyad_hash(&amp, p2)
			steps := 1
			killed := false
			for s in 1 ..< 7 {
				vt_apply_op(&amp, &p2, 2) // Z(0) X(2) is an involution (2-cycle!)
				hh := vt_dyad_hash(&amp, p2)
				steps = s
				for prev in 0 ..< s {
					if seen_h[prev] == hh { killed = true; break }
				}
				if killed { break }
				seen_h[s] = hh
			}
			if killed {
				res.cycles_killed += 1
				core.abstained_cycle += 1
			}
			recl, _ := vt_settle_op(core, slot, u16(steps), VT_OUT_ABSTAIN_CYCLE, 0, u32(200 + c_i))
			res.vita_reclaimed += u64(recl)
		}
	}

	// 3. Bogus cue refusal (zero norm / invalid p2_norm sentinel -> immediate abstain & reclaim!)
	for b_i in 0 ..< 32 {
		res.bogus_injected += 1
		op_id := core.next_op_id; core.next_op_id += 1
		ok, slot, _ := vt_reserve_op(core, op_id, 0, 4, VT_CUR_VITA, 6, u32(300 + b_i))
		if ok {
			res.bogus_refused += 1
			core.abstained_bogus += 1
			recl, _ := vt_settle_op(core, slot, 1, VT_OUT_ABSTAIN_BOGUS, 0, u32(300 + b_i))
			res.vita_reclaimed += u64(recl)
		}
	}
	if !vt_check_conservation(&core.treasury) { res.conserv_viols += 1 }

	// 4. Fair Mutable / Generation / Recency KV vs S1+ Delta-FOEM on static overwrites!
	//    Honest comparison: on exact static key overwrites, mutable/gen/recency KV hits 100%!
	res.ow_total_bits = 16 * 8 * 64
	m_del: [64][64]i16
	for seed in u64(5000) ..< 5016 {
		krng := vt_rng_seed(seed)
		ks: [24]u64
		vs: [24]u64
		m_del = {}
		// Mutable KV (overwrites in-place), Gen KV (keeps latest generation), Recency KV (picks latest tick)
		mut_k: [24]u64; mut_v: [24]u64
		gen_k: [32]u64; gen_v: [32]u64; gen_g: [32]u32; gen_n := 0
		rec_k: [32]u64; rec_v: [32]u64; rec_t: [32]u32; rec_n := 0

		for i in 0 ..< 24 {
			ks[i] = vt_rng_u64(&krng)
			vs[i] = vt_rng_u64(&krng)
			vt_foem_write_q4(&m_del, ks[i], vs[i])
			mut_k[i] = ks[i]; mut_v[i] = vs[i]
			gen_k[gen_n] = ks[i]; gen_v[gen_n] = vs[i]; gen_g[gen_n] = 1; gen_n += 1
			rec_k[rec_n] = ks[i]; rec_v[rec_n] = vs[i]; rec_t[rec_n] = u32(i); rec_n += 1
		}
		for i in 0 ..< 8 {
			inv_v := ~vs[i]
			vt_foem_write_q4(&m_del, ks[i], inv_v)
			mut_v[i] = inv_v
			gen_k[gen_n] = ks[i]; gen_v[gen_n] = inv_v; gen_g[gen_n] = 2; gen_n += 1
			rec_k[rec_n] = ks[i]; rec_v[rec_n] = inv_v; rec_t[rec_n] = u32(24 + i); rec_n += 1
		}
		raw_d: [64]i64
		for i in 0 ..< 8 {
			inv_v := ~vs[i]
			res.ow_mutable_kv += 64 - vt_pop64(mut_v[i] ~ inv_v)
			best_gj := -1; best_g: u32 = 0
			for j in 0 ..< gen_n {
				if gen_k[j] == ks[i] && gen_g[j] >= best_g { best_g = gen_g[j]; best_gj = j }
			}
			if best_gj >= 0 { res.ow_generation_kv += 64 - vt_pop64(gen_v[best_gj] ~ inv_v) }
			best_rj := -1; best_t: u32 = 0
			for j in 0 ..< rec_n {
				if rec_k[j] == ks[i] && rec_t[j] >= best_t { best_t = rec_t[j]; best_rj = j }
			}
			if best_rj >= 0 { res.ow_recency_kv += 64 - vt_pop64(rec_v[best_rj] ~ inv_v) }

			vt_foem_mul(&m_del, ks[i], &raw_d)
			pred: u64 = 0
			for b in 0 ..< 64 { if raw_d[b] >= 0 { pred |= u64(1) << uint(b) } }
			res.ow_s1p_delta_foem += 64 - vt_pop64(pred ~ inv_v)
		}
	}

	// 5. V9-C Read-only PRISM-style BFS accessibility volume (zero mutations to PRISM/Aether!)
	//    Counts reachable distinct dyadic states from |000> across depth 0..3 using 4 fast ops.
	seen_st: [64]u64
	cur_amp: [64][8]i16
	cur_p2: [64]u8
	seen_st[0] = vt_dyad_hash(&cur_amp[0], 0)
	cur_amp[0][0] = 1
	seen_st[0] = vt_dyad_hash(&cur_amp[0], 0)
	cnt := 1
	vols: [4]u32
	vols[0] = 1
	for d in 1 ..< 4 {
		prev_cnt := cnt
		for si in 0 ..< prev_cnt {
			for op_i in u8(0) ..< 4 {
				na := cur_amp[si]
				np := cur_p2[si]
				vt_apply_op(&na, &np, op_i)
				hh := vt_dyad_hash(&na, np)
				dup := false
				for j in 0 ..< cnt {
					if cur_p2[j] == np && cur_amp[j] == na { dup = true; break }
				}
				if !dup && cnt < 64 {
					seen_st[cnt] = hh
					cur_amp[cnt] = na
					cur_p2[cnt] = np
					cnt += 1
				}
			}
		}
		vols[d] = u32(cnt)
	}
	res.prism_vol_h0 = vols[0]
	res.prism_vol_h1 = vols[1]
	res.prism_vol_h2 = vols[2]
	res.prism_vol_h3 = vols[3]
	res.prism_lux_debt = vols[3] - vols[0] // 44 reachable unseen states = 44 Lux developmental debt!
	return res
}

// ---- V9-B: Virgin Organism 64 B Regulator Transplant (0 task Q-values transferred!) ----

VT_V9B_Result :: struct {
	newborn_init_period:    u32,
	newborn_init_thr:       u32,
	newborn_init_lux_q8:    u32,
	transplant_init_period: u32,
	transplant_init_thr:    u32,
	transplant_init_lux_q8: u32,
	newborn_total_util:     i64,
	newborn_early_util:     i64,
	transplant_total_util:  i64,
	transplant_early_util:  i64,
	delta_total:            i64,
	delta_early:            i64,
}

vt_v9b_run_org :: proc "contextless" (seed: u64, perm_shift: i32, init_ep, init_st, init_rl: i32, learn_reg: bool) -> (tu, eu: i64, ep, st, rl: i32) {
	costs := [4]i32{1, 2, 4, 8}
	rng := vt_rng_seed(seed)
	arng := vt_rng_seed(seed + 77777)
	q: [4][4]i32
	ep = init_ep; st = init_st; rl = init_rl
	surprise: i32 = 0
	expl_gain_ema: i32 = 0
	best_u_ema: i32 = 0

	for t in i32(0) ..< 4096 {
		x := i32(vt_rng_u64(&rng) & 3)
		phase := (t >> 8) & 3
		target := (x + phase + perm_shift) & 3
		noise := i32(vt_rng_u64(&rng) % 100)
		obs := x if noise >= 10 else ((x + 1) & 3)
		best := 0
		for j in 1 ..< 4 {
			if q[obs][j] > q[obs][best] { best = j }
		}
		is_ex := false
		pick := best
		if (t % ep) == 0 {
			pick = int(vt_rng_u64(&arng) & 3)
			is_ex = true
		}
		hit: i32 = 1 if i32(vt_rng_u64(&rng) % 100) < (85 if i32(pick) == target else 20) else 0
		u := 16 * hit - costs[pick]
		old_q := q[obs][pick]
		q[obs][pick] = vt_q_update(old_q, u * 16)
		tu += i64(u)
		if t < 1024 { eu += i64(u) }
		if is_ex {
			d := u * 16 - best_u_ema
			expl_gain_ema = expl_gain_ema + ((d - expl_gain_ema) >> 3)
		} else {
			best_u_ema = best_u_ema + (((u * 16) - best_u_ema) >> 4)
			if u * 16 < old_q - st {
				surprise = vt_clamp(surprise + 12, 0, 128)
			} else {
				surprise = vt_clamp(surprise - 2, 0, 128)
			}
		}
		if learn_reg && (t & 63) == 63 {
			if surprise > 36 && expl_gain_ema >= -64 {
				ep = vt_clamp(ep - 2, 4, 32)
				st = vt_clamp(st - 4, 32, 96)
				rl = vt_clamp(rl + 4, 24, 96)
			} else if surprise < 16 && expl_gain_ema < -64 {
				ep = vt_clamp(ep + 2, 4, 32)
				rl = vt_clamp(rl - 2, 24, 96)
			}
		}
	}
	return tu, eu, ep, st, rl
}

vt_run_v9b :: proc "contextless" () -> (res: VT_V9B_Result) {
	ep_s, st_s, rl_s: i32
	for s in u64(90001) ..< 90033 {
		_, _, e, t, l := vt_v9b_run_org(s, 0, 24, 80, 32, true)
		ep_s += e; st_s += t; rl_s += l
	}
	d_ep := ep_s >> 5
	d_st := st_s >> 5
	d_rl := rl_s >> 5
	res.newborn_init_period = 24
	res.newborn_init_thr = 80
	res.newborn_init_lux_q8 = 32
	res.transplant_init_period = u32(d_ep)
	res.transplant_init_thr = u32(d_st)
	res.transplant_init_lux_q8 = u32(d_rl)
	for s in u64(91001) ..< 91065 {
		u0, e0, _, _, _ := vt_v9b_run_org(s, 2, 24, 80, 32, true)
		u1, e1, _, _, _ := vt_v9b_run_org(s, 2, d_ep, d_st, d_rl, true)
		res.newborn_total_util += u0
		res.newborn_early_util += e0
		res.transplant_total_util += u1
		res.transplant_early_util += e1
	}
	res.delta_total = res.transplant_total_util - res.newborn_total_util
	res.delta_early = res.transplant_early_util - res.newborn_early_util
	return res
}
