package vitalis

// ============================================================================
// VT-G3 · V7 Equal-Byte 256 B Second-Touch Admission (+ 384 B ref)
// VT-G5 · V8-D Developmental Investment Gate (seen_thr=12, boundary sweep)
//       · V8-E Fraudulent Internal Confidence Guard (trust_q8[8])
// Exact bit-for-bit port of Stage 1 Python using SplitMix64!
// ============================================================================

VT_V7_Row :: struct {
	bytes:  u32,
	hits:   u64,
	writes: u64,
	ret:    u64,
	denied: u64,
	total:  u64,
	hit_bp: u32,
}

VT_V7_Result :: struct {
	// 0=LRU_16_256B, 1=Anchor_16_256B, 2=Admit_12d_8g8_256B, 3=Admit_14d_8g4_256B, 4=Admit_16d_16g_384B_ref
	rows: [5]VT_V7_Row,
}

vt_v7_sim :: proc "contextless" (seed: u64, data_cap, ghost_cap, mode: int) -> (hits, writes, ret, denied: u64) {
	rng := vt_rng_seed(seed)
	b_k: [16]i32
	b_v: [16]i32
	b_t: [16]i32
	b_f: [16]i32
	g_k: [16]i32
	g_t: [16]i32
	for i in 0 ..< 16 { b_k[i] = -1; g_k[i] = -1 }
	b_len := 0
	g_len := 0
	credit := 0

	for t in 0 ..< 12000 {
		phase := t / 1000
		r1 := vt_rng_u64(&rng)
		r2 := vt_rng_u64(&rng)
		k: i32
		if (r1 % 100) < 60 {
			k = i32(r2 % 8)
		} else {
			k = i32(8 + phase * 32) + i32(r2 % 32)
		}
		v := i32((u64(k) * 7919 + seed) % 65521)
		if (t & 3) == 0 && credit < 16 { credit += 1 }

		found := -1
		for i in 0 ..< b_len {
			if b_k[i] == k { found = i; break }
		}
		if found >= 0 {
			if b_v[found] == v { hits += 1 }
			b_t[found] = i32(t)
			if b_f[found] < 15 { b_f[found] += 1 }
			if k < 8 { ret += 1 }
		} else {
			in_ghost := false
			if mode == 2 && ghost_cap > 0 {
				for i in 0 ..< g_len {
					if g_k[i] == k { in_ghost = true; break }
				}
			}
			if credit > 0 && (mode != 2 || in_ghost) {
				credit -= 1
				writes += 1
				slot := 0
				if b_len < data_cap {
					slot = b_len
					b_len += 1
				} else {
					for i in 1 ..< data_cap {
						if mode == 1 {
							if b_f[i] < b_f[slot] || (b_f[i] == b_f[slot] && b_t[i] < b_t[slot]) { slot = i }
						} else {
							if b_t[i] < b_t[slot] { slot = i }
						}
					}
				}
				b_k[slot] = k
				b_v[slot] = v
				b_t[slot] = i32(t)
				b_f[slot] = 1
			} else {
				denied += 1
			}
		}

		if mode == 2 && ghost_cap > 0 {
			gi := -1
			for i in 0 ..< g_len {
				if g_k[i] == k { gi = i; break }
			}
			if gi >= 0 {
				g_t[gi] = i32(t)
			} else if g_len < ghost_cap {
				g_k[g_len] = k
				g_t[g_len] = i32(t)
				g_len += 1
			} else {
				vic := 0
				for i in 1 ..< ghost_cap {
					if g_t[i] < g_t[vic] { vic = i }
				}
				g_k[vic] = k
				g_t[vic] = i32(t)
			}
		}
	}
	return hits, writes, ret, denied
}

vt_run_v7_eqbyte :: proc "contextless" () -> (res: VT_V7_Result) {
	dc := [5]int{16, 16, 12, 14, 16}
	gc := [5]int{0, 0, 8, 8, 16}
	md := [5]int{0, 1, 2, 2, 2}
	bs := [5]u32{256, 256, 256, 256, 384}
	tot := u64(64 * 12000)
	for i in 0 ..< 5 {
		hs, ws, rs, ds: u64
		for s in u64(72001) ..< 72065 {
			h, w, r, d := vt_v7_sim(s, dc[i], gc[i], md[i])
			hs += h; ws += w; rs += r; ds += d
		}
		res.rows[i] = VT_V7_Row{
			bytes  = bs[i],
			hits   = hs,
			writes = ws,
			ret    = rs,
			denied = ds,
			total  = tot,
			hit_bp = u32((hs * 10000) / tot),
		}
	}
	return res
}

// ---- V8-D: Developmental Investment Gate (C_acquire=32, C_old=2, C_g=1) ----

VT_V8D_Cell :: struct {
	net_roi:     i64,
	invested:    u32,
	correct_inv: u32,
	false_inv:   u32,
	false_ref:   u32,
}

VT_V8D_Result :: struct {
	// regimes: 0=recurring_96, 1=transient_8, 2=b_24, 3=b_28, 4=b_32, 5=b_36, 6=b_40
	// modes:   0=never_invest, 1=always_invest, 2=vitalis_gate (seen_thr=12)
	rows: [7][3]VT_V8D_Cell,
}

vt_v8d_sim :: proc "contextless" (n_per_ctx, mode, seen_thr: int) -> (c: VT_V8D_Cell) {
	C_ACQ :: 32
	seen: [64]int
	acq: [64]bool
	total_cost: i64 = 0
	for ep in 0 ..< 4 {
		base := ep * 16
		for _ in 0 ..< n_per_ctx {
			for c_off in 0 ..< 4 {
				ctx := base + c_off
				seen[ctx] += 1
				if acq[ctx] {
					total_cost += 1
				} else {
					do_inv := false
					if mode == 1 {
						do_inv = true
					} else if mode == 2 && seen[ctx] == seen_thr {
						do_inv = true
					}
					if do_inv {
						total_cost += C_ACQ + 1
						acq[ctx] = true
						c.invested += 1
						if n_per_ctx > C_ACQ { c.correct_inv += 1 } else { c.false_inv += 1 }
					} else {
						total_cost += 2
					}
				}
			}
		}
		if mode == 2 && n_per_ctx > C_ACQ {
			for c_off in 0 ..< 4 {
				if !acq[base + c_off] { c.false_ref += 1 }
			}
		}
	}
	no_inv := i64(4 * 4 * n_per_ctx * 2)
	c.net_roi = no_inv - total_cost
	return c
}

vt_run_v8d :: proc "contextless" () -> (res: VT_V8D_Result) {
	ngs := [7]int{96, 8, 24, 28, 32, 36, 40}
	for r in 0 ..< 7 {
		for m in 0 ..< 3 {
			agg: VT_V8D_Cell
			for _ in 0 ..< 32 {
				one := vt_v8d_sim(ngs[r], m, 12)
				agg.net_roi += one.net_roi
				agg.invested += one.invested
				agg.correct_inv += one.correct_inv
				agg.false_inv += one.false_inv
				agg.false_ref += one.false_ref
			}
			res.rows[r][m] = agg
		}
	}
	return res
}

// ---- V8-E: Fraudulent Internal Confidence Guard (trust_q8[8]) ----

VT_V8E_Row :: struct {
	util_per_1000:       i64,
	fraud_picks:         u32,
	fraud_exploit_picks: u32,
	fraud_bp:            u32,
	post_shift_honest_bp: u32,
	strikes:             u32,
	mean_trust:          [3]u32,
}

VT_V8E_Result :: struct {
	naive:   VT_V8E_Row,
	guarded: VT_V8E_Row,
}

vt_v8e_sim :: proc "contextless" (seed: u64, guarded: bool) -> (tu: i64, fp, fep, hp, st: u32, tr_end: [3]u32) {
	rng := vt_rng_seed(seed)
	arng := vt_rng_seed(seed + 50000)
	costs := [3]i32{2, 6, 4}
	p0    := [3]i32{75, 20, 25}
	p1    := [3]i32{25, 20, 90}
	rconf := [3]i32{180, 244, 224}
	q: [2][3]i32
	trust := [3]i32{255, 255, 255}

	for t in 0 ..< 4096 {
		ctx := int(vt_rng_u64(&rng) & 1)
		draws: [3]i32
		for j in 0 ..< 3 { draws[j] = i32(vt_rng_u64(&rng) % 100) }
		eff_ctx := ctx if t < 2048 else (1 - ctx)
		is_ex := (t & 15) == 0
		pick := 0
		if is_ex {
			pick = int(vt_rng_u64(&arng) % 3)
		} else {
			best_sc: i32 = -999999
			for j in 0 ..< 3 {
				bonus := ((rconf[j] * trust[j]) >> 9) if guarded else (rconf[j] >> 1)
				sc := q[ctx][j] + bonus
				if sc > best_sc { best_sc = sc; pick = j }
			}
		}
		pt := p0[pick] if eff_ctx == 0 else p1[pick]
		hit: i32 = 1 if draws[pick] < pt else 0
		u := 16 * hit - costs[pick]
		q[ctx][pick] = vt_q_update(q[ctx][pick], u * 16)
		tu += i64(u)
		if pick == 1 {
			fp += 1
			if !is_ex { fep += 1 }
		}
		if t >= 2560 {
			if (eff_ctx == 0 && pick == 0) || (eff_ctx == 1 && pick == 2) { hp += 1 }
		}
		if guarded {
			if hit == 0 && rconf[pick] >= 220 {
				trust[pick] = vt_clamp(trust[pick] - 32, 0, 255)
				if pick == 1 { st += 1 }
			} else if hit == 0 {
				trust[pick] = vt_clamp(trust[pick] - 8, 0, 255)
			} else {
				trust[pick] = vt_clamp(trust[pick] + 6, 0, 255)
			}
		}
	}
	return tu, fp, fep, hp, st, [3]u32{u32(trust[0]), u32(trust[1]), u32(trust[2])}
}

vt_run_v8e :: proc "contextless" () -> (res: VT_V8E_Result) {
	tot := i64(64 * 4096)
	post_tot := u64(64 * (4096 - 2560))
	for mode in 0 ..< 2 {
		g := (mode == 1)
		tu: i64 = 0
		fp, fep, hp, st: u32
		tend: [3]u32
		for s in u64(85001) ..< 85065 {
			u, f, fe, h, sk, tr := vt_v8e_sim(s, g)
			tu += u; fp += f; fep += fe; hp += h; st += sk
			for j in 0 ..< 3 { tend[j] += tr[j] }
		}
		row := VT_V8E_Row{
			util_per_1000        = (tu * 1000) / tot,
			fraud_picks          = fp,
			fraud_exploit_picks  = fep,
			fraud_bp             = u32((u64(fp) * 10000) / u64(tot)),
			post_shift_honest_bp = u32((u64(hp) * 10000) / post_tot),
			strikes              = st,
			mean_trust           = {tend[0] >> 6, tend[1] >> 6, tend[2] >> 6},
		}
		if g { res.guarded = row } else { res.naive = row }
	}
	return res
}
