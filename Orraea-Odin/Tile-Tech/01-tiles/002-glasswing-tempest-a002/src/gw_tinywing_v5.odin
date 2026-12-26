package glasswing_tempest_a002

// Integrated TinyWingV5 (<= 52 KiB, zero floats, zero heap alloc, zero raw buffer, zero oracle).
// Combines all three Glasswing v5 frontiers:
//   1. Frontier 1: Frozen-Baseline Two-Speed Q8 Integer CUSUM + Rolling Mid-Ramp Settle-Gate
//   2. Frontier 2: Dual-Track BoolTensor3 (4,144 B) + overlaid 10-output i8 T3 bank (20,240 B)
//                  for blind online pure3xor_gates discovery (zero consecutive-wiring assumption!)
//   3. Frontier 3: Bounded 12 x 202 B SupportLut6 escalation pool (2,440 B) for skewed LTFs
//                  and non-majority clauses with zero false escalations on true_maj5
// Tag: Tempest.

GW_TINYWING_V5_MAX_BYTES :: 53248 // 52 KiB hard contract ceiling

GW_Mom_Or_T3 :: struct #raw_union {
	mom: GW_TinyMoments,
	t3:  GW_T3Bank10_I8,
}
#assert(size_of(GW_Mom_Or_T3) == 20240)

GW_TinyWingV5 :: struct {
	mom_t3:           GW_Mom_Or_T3,         // 20,240 B (union: M1+C2 moments OR 10x i8 T3 bank)
	pool:             [2]GW_ShortlistPool,  //  8,960 B
	scratch:          GW_TinyScratch,       // 10,120 B (union: DictRelStats OR FallbackScratch)
	bt3_single:       GW_BoolTensor3,       //  4,144 B (widening buffer & single-output Dual-Track T3)
	lut_pool:         GW_Lut6_Pool,         //  2,440 B (12 x SupportLut6 upgrade slots)
	bank:             [GW_S]GW_Maj,         //    192 B
	before:           [GW_S]GW_Maj,         //    192 B
	model:            [2][GW_L]GW_Winner,   //    240 B
	n_cand:           [2][GW_L]u8,          //     20 B
	bal_ok:           [2][GW_L]bool,        //     20 B
	fb_need:          [2]u16,               //      4 B
	view_n:           [2]u8,                //      2 B
	bank_n:           u8,
	before_n:         u8,
	rel_ctx:          i8,
	fb_ctx:           i8,
	fb_out:           i8,
	rel_n:            u8,
	fb_cnt:           u8,
	t3_mode:          u8,                   // 0=normal M1+C2, 1=accumulating 10x i8 T3 bank
	t3_ctx:           i8,
	t3_out_mask:      u16,                  // outputs still needing direct single-output T3 check
	t3_cnt:           u16,
	t3_triggers:      u16,
	t3_features_add:  u16,
	lut_out_slot:     [2][GW_L]i8,          // optional direct SupportLut6 slot per (ctx, out), -1 = none
	out_err256:       [2][GW_L]u8,
	out_val_n:        [2][GW_L]u8,
	age:              i16,
	stable:           i16,
	lock_ticks:       i32,
	shifts:           i16,
	discover:         bool,
	use_cusum:        bool,
	use_settle_gate:  bool,
	use_t3_bank:      bool,
	use_bal_init:     u8,
	use_fb:           u8,
	use_shelter:      u8,
	use_second:       u8,
	stage1_end:       u8,
	commit_at:        u8,
	errD:             i16,
	errL:             i16,
	w:                [20][GW_D]i16,        //    960 B
	cusum:            GW_Two_Speed_Cusum,   //     32 B
	settle:           GW_Settle_Gate,       //     76 B
	calls:            i32,
	self_unbal_flips: i32,
	fb_triggers:      i32,
	cusum_alarms:     i32,
	relock_count:     i32,
	flush_count:      i32,
	recent:           [32]u8,
	sum32:            i16,
	pair_samples:     i16,
	rpos:             u8,
	last_lane:        u8,
	mu_calibrated:    bool,
	bad_fb_streak:    u8,
}
#assert(size_of(GW_TinyWingV5) <= GW_TINYWING_V5_MAX_BYTES)

gw_tw5_reset :: proc "contextless" (
	tw:              ^GW_TinyWingV5,
	bal_init:        bool = true,
	enable_fb:       bool = true,
	shelter:         bool = true,
	second:          bool = true,
	use_cusum:       bool = true,
	use_settle_gate: bool = true,
	use_t3_bank:     bool = true,
) {
	tw^ = {}
	tw.use_bal_init    = 1 if bal_init else 0
	tw.use_fb          = 1 if enable_fb else 0
	tw.use_shelter     = 1 if shelter else 0
	tw.use_second      = 1 if second else 0
	tw.use_cusum       = use_cusum
	tw.use_settle_gate = use_settle_gate
	tw.use_t3_bank     = use_t3_bank
	tw.stage1_end      = 36
	tw.commit_at       = 96
	tw.discover        = true
	tw.rel_ctx         = -1
	tw.fb_ctx          = -1
	tw.fb_out          = -1
	tw.t3_ctx          = -1
	gw_lp_reset(&tw.lut_pool)
	gw_tsc_init(&tw.cusum, 0)
	gw_settle_reset(&tw.settle)
	for c in 0..<2 {
		for j in 0..<GW_L {
			tw.bal_ok[c][j] = bal_init
			tw.lut_out_slot[c][j] = -1
			for r in 0..<8 { tw.model[c][j].y[r] = 4 }
		}
	}
}

@(private)
gw_tw5_eval_bank :: proc "contextless" (tw: ^GW_TinyWingV5, x: u32) -> u32 {
	u: u32 = 0
	for i in 0..<int(tw.bank_n) {
		slot := gw_lp_find(&tw.lut_pool, i)
		bit := (1 if gw_lut6_eval_pm1(&tw.lut_pool.slots[slot], x) > 0 else 0) if slot >= 0 else gw_maj_eval_bit(tw.bank[i], x)
		u |= u32(bit) << uint(i)
	}
	return u
}

@(private)
gw_tw5_restart :: proc "contextless" (tw: ^GW_TinyWingV5) {
	for c in 0..<2 {
		tw.view_n[c] = 0
		tw.fb_need[c] = 0
		for j in 0..<GW_L {
			tw.n_cand[c][j] = 0
			tw.bal_ok[c][j] = (tw.use_bal_init != 0)
			tw.lut_out_slot[c][j] = -1
			tw.out_err256[c][j] = 0
			tw.out_val_n[c][j] = 0
			for r in 0..<8 { tw.model[c][j].y[r] = 4 }
		}
		tw.pool[c] = {}
	}
	tw.rel_ctx = -1; tw.fb_ctx = -1; tw.fb_out = -1; tw.rel_n = 0; tw.fb_cnt = 0
	tw.scratch.fb = {}
	tw.stable = 0
	tw.sum32 = 0
	tw.recent = {}
	tw.rpos = 0
}

@(private)
gw_tw5_grow :: proc "contextless" (tw: ^GW_TinyWingV5) -> (best_score: int) {
	if tw.t3_mode != 0 { return 0 }
	p: [96]GW_Prop
	n := gw_tm_propose(&tw.mom_t3.mom, p[:], 96, tw.use_second != 0, true)
	gw_sort_props(p[:n])
	if n > 0 { best_score = p[0].score }

	// Protect an established pure-3XOR bank (A u B) from being overwritten by pure-noise M1+C2 proposals!
	if int(tw.bank_n) >= 18 && gw_tw5_mom_flat(tw) {
		return best_score
	}
	d: [GW_S]GW_Maj
	dn := 0
	for j in 0..<n {
		if dn >= 12 { break }
		if !gw_tw_has_in(d[:dn], p[j].m) { d[dn] = p[j].m; dn += 1 }
	}
	for i in 0..<int(tw.before_n) {
		if dn >= GW_S { break }
		if !gw_tw_has_in(d[:dn], tw.before[i]) { d[dn] = tw.before[i]; dn += 1 }
	}
	same := (dn == int(tw.bank_n))
	for k in 0..<dn {
		if !gw_tw_has_in(tw.bank[:int(tw.bank_n)], d[k]) { same = false }
	}
	if !same && dn >= 3 {
		tw.bank = d
		tw.bank_n = u8(dn)
		gw_tw5_restart(tw)
	}
	return best_score
}

@(private)
gw_tw5_linear :: proc "contextless" (tw: ^GW_TinyWingV5, x, y: u32) -> u32 {
	res: u32 = 0
	for i in 0..<20 {
		z := 0
		for k in 0..<GW_D { z += int(tw.w[i][k]) * (1 if ((x >> uint(k)) & 1) != 0 else -1) }
		if z > 0 { res |= u32(1) << uint(i) }
		tg := 1 if ((y >> uint(i)) & 1) != 0 else -1
		if z * tg < 12 {
			for k in 0..<GW_D { tw.w[i][k] += i16(tg * (1 if ((x >> uint(k)) & 1) != 0 else -1)) }
		}
	}
	return res
}

@(private)
gw_tw5_seed_pool :: proc "contextless" (tw: ^GW_TinyWingV5, c: int) {
	for j in 0..<GW_L {
		top: [GW_TOP_F]u8
		tk := gw_rel_top8(&tw.scratch.rel, j, int(tw.bank_n), &top)
		cnt := 0
		for i in 0..<tk {
			for k in (i + 1)..<tk {
				for m in (k + 1)..<tk {
					tw.pool[c].slot[j][cnt] = GW_MiniHist{rows = 0, a = top[i], b = top[k], c = top[m], loss = 0}
					cnt += 1
				}
			}
		}
		tw.n_cand[c][j] = u8(cnt)
	}
	tw.rel_ctx = -1; tw.rel_n = 0
	tw.scratch.fb = {}
}

// Extract unique features from all 10 outputs in t3_bank using Dual-Track BoolTensor3,
// frequency-vote across outputs, keep top <= 12 new features, and shelter `before` up to GW_S=24.
@(private)
gw_tw5_harvest_t3_bank :: proc "contextless" (tw: ^GW_TinyWingV5) {
	k5 := [1]int{5}
	cand: [30]GW_Maj
	freq: [30]int
	cscore: [30]int
	cn := 0
	for o in 0..<GW_L {
		gw_t3b_extract_bt3(&tw.mom_t3.t3, o, &tw.bt3_single)
		tr := gw_discover_3xor_dual(&tw.bt3_single, k5[:], 0, 24)
		if !tr.valid { continue }
		fs := [3]GW_Maj{tr.a, tr.b, tr.c}
		for f_in in fs {
			f := f_in
			gw_maj_fix(&f)
			found := -1
			for i in 0..<cn {
				if gw_maj_eq(cand[i], f) { found = i; break }
			}
			if found >= 0 {
				freq[found] += 1
				if tr.score > cscore[found] { cscore[found] = tr.score }
			} else if cn < 30 {
				cand[cn] = f
				freq[cn] = 1
				cscore[cn] = tr.score
				cn += 1
			}
		}
	}
	// Sort descending by (freq, cscore, canonical maj).
	for i in 1..<cn {
		km, kf, ks := cand[i], freq[i], cscore[i]
		j := i - 1
		for j >= 0 && (freq[j] < kf || (freq[j] == kf && (cscore[j] < ks || (cscore[j] == ks && gw_maj_lt(km, cand[j]))))) {
			cand[j + 1] = cand[j]
			freq[j + 1] = freq[j]
			cscore[j + 1] = cscore[j]
			j -= 1
		}
		cand[j + 1] = km
		freq[j + 1] = kf
		cscore[j + 1] = ks
	}
	d: [GW_S]GW_Maj
	dn := 0
	for i in 0..<cn {
		if dn >= 12 { break }
		if !gw_tw_has_in(d[:dn], cand[i]) {
			d[dn] = cand[i]
			dn += 1
			tw.t3_features_add += 1
		}
	}
	// Preserve sheltered prior features (`before`) in remaining slots up to GW_S = 24!
	for i in 0..<int(tw.before_n) {
		if dn >= GW_S { break }
		if !gw_tw_has_in(d[:dn], tw.before[i]) {
			d[dn] = tw.before[i]
			dn += 1
		}
	}
	tw.t3_mode = 0
	tw.t3_ctx = -1
	tw.t3_cnt = 0
	tw.mom_t3 = {}
	tw.pair_samples = 0
	tw.bad_fb_streak = 0
	if dn >= 3 {
		tw.bank = d
		tw.bank_n = u8(dn)
		gw_tw5_restart(tw)
		tw.discover = false
	}
}

@(private)
gw_tw5_enter_drift :: proc "contextless" (tw: ^GW_TinyWingV5, from_cusum: bool, lane: u8) {
	tw.shifts += 1
	tw.before = tw.bank
	tw.before_n = tw.bank_n
	tw.errD = 0; tw.errL = 0
	gw_tw5_restart(tw)
	tw.age = 0
	tw.lock_ticks = 0
	tw.t3_mode = 0
	tw.t3_ctx = -1
	tw.t3_cnt = 0
	tw.mom_t3 = {}
	tw.pair_samples = 0
	tw.bad_fb_streak = 0
	tw.discover = true
	tw.sum32 = 0
	tw.recent = {}
	tw.rpos = 0
	if from_cusum {
		tw.cusum_alarms += 1
		tw.last_lane = lane
		if tw.use_settle_gate {
			gw_settle_enter(&tw.settle, lane)
		}
	}
}

// Measure current M1+C2 signal strength using EXACT pair_samples (c == pair_ctx ticks only!).
// Empirical diag_iter3 norm-512 separation across all 5 x 32 streams (zero overlap):
//   pure3xor_gates: top20_norm512 = [1424..1640], m1_norm = [103..195]
//   unbal/joint:    top20_norm512 = [1719..2044], m1_norm = [230..377]
//   pairedEven:     top20_norm512 = [2260..2660], m1_norm = [0..0]
@(private)
gw_tw5_mom_flat :: proc "contextless" (tw: ^GW_TinyWingV5) -> bool {
	ps := i64(tw.pair_samples)
	if tw.t3_mode != 0 || ps < 200 { return false }
	mx1: i32 = 0
	for c in 0..<2 {
		for j in 0..<GW_L {
			for ch in 0..<3 {
				for k in 0..<GW_D {
					v := gw_iabs32(i32(tw.mom_t3.mom.s[c][j][ch][k]))
					if v > mx1 { mx1 = v }
				}
			}
		}
	}
	c_other := i64(tw.age) - ps
	c_max := ps if ps >= c_other else c_other
	if c_max > 0 && i64(mx1) * 512 >= c_max * 210 { return false }
	best_top20: i64 = 0
	for j in 0..<GW_L {
		for ch in 0..<3 {
			top: [20]i32
			for p in 0..<GW_PAIRS {
				v := gw_iabs32(i32(tw.mom_t3.mom.pair[j][ch][p]))
				if v > top[19] {
					top[19] = v
					for k := 19; k > 0 && top[k] > top[k - 1]; k -= 1 {
						top[k], top[k - 1] = top[k - 1], top[k]
					}
				}
			}
			s: i64 = 0
			for k in 0..<20 { s += i64(top[k]) }
			if s > best_top20 { best_top20 = s }
		}
	}
	return best_top20 * 512 < 1650 * ps
}

// Predict BEFORE update (zero current-label leakage!).
gw_tw5_step :: proc "contextless" (tw: ^GW_TinyWingV5, x: u32, c: int, y: u32) -> GW_Pred {
	p: GW_Pred
	u := gw_tw5_eval_bank(tw, x)
	bn := int(tw.bank_n)

	if bn >= 3 {
		if tw.use_fb != 0 && int(tw.fb_ctx) == c && tw.fb_out >= 0 {
			j := int(tw.fb_out)
			mass, votes: [4]int
			best := 10000
			unk := 0
			kc := 0
			for a in 0..<bn {
				for b in (a + 1)..<bn {
					for d in (b + 1)..<bn {
						rk := int(((u >> uint(a)) & 1) | (((u >> uint(b)) & 1) << 1) | (((u >> uint(d)) & 1) << 2))
						e := int(tw.scratch.fb.loss[kc])
						if tw.bal_ok[c][j] && e == 0 {
							gw_balanced_vote_one(&tw.scratch.fb, kc, rk, &mass)
						}
						if e < best { best = e; votes = {}; unk = 0 }
						if e == best {
							v := gw_fb_get_sym(&tw.scratch.fb, kc, rk)
							if v >= 0 { votes[v] += 1 } else { unk += 1 }
						}
						kc += 1
					}
				}
			}
			tot := mass[0] + mass[1] + mass[2] + mass[3]
			nz, pick := 0, 0
			if tw.bal_ok[c][j] && best == 0 && tot == 0 {
				tw.bal_ok[c][j] = false
				tw.self_unbal_flips += 1
			} else if tot != 0 {
				votes = mass; unk = 0
			}
			for i in 0..<4 {
				if votes[i] != 0 { nz += 1 }
				if votes[i] > votes[pick] { pick = i }
			}
			for o in 0..<GW_L {
				if o == j {
					p.word |= u32(pick) << uint(2 * o)
					if best == 0 && unk == 0 && nz == 1 { p.agreed |= u32(3) << uint(2 * o) }
					if best > 0 { p.missing_hyp |= u32(3) << uint(2 * o) }
				} else {
					z := tw.model[c][o].y[gw_triple_key(&tw.model[c][o].q, u)]
					if z < 4 { p.word |= u32(z) << uint(2 * o) }
				}
			}
			yj := int((y >> uint(2 * j)) & 3)
			kc = 0
			for a in 0..<bn {
				for b in (a + 1)..<bn {
					for d in (b + 1)..<bn {
						rk := int(((u >> uint(a)) & 1) | (((u >> uint(b)) & 1) << 1) | (((u >> uint(d)) & 1) << 2))
						v := gw_fb_get_sym(&tw.scratch.fb, kc, rk)
						if v < 0 { gw_fb_set_sym(&tw.scratch.fb, kc, rk, yj) }
						else if v != yj && tw.scratch.fb.loss[kc] < 255 { tw.scratch.fb.loss[kc] += 1 }
						kc += 1
					}
				}
			}
			for o in 0..<GW_L {
				if o == j { continue }
				m := &tw.model[c][o]
				rk := gw_triple_key(&m.q, u)
				if m.y[rk] >= 4 { m.y[rk] = u8((y >> uint(2 * o)) & 3) }
			}
			tw.fb_cnt += 1
			// Exact a001 64-tick fallback on bn < 18; early-exit (all 8 rows filled, unique survivor) only on full 18+ banks!
			early_ok := false
			if bn >= 18 && tw.fb_cnt >= 16 {
				n_zero := 0
				z_idx := 0
				for k in 0..<kc {
					if tw.scratch.fb.loss[k] == 0 {
						n_zero += 1
						z_idx = k
						if n_zero > 1 { break }
					}
				}
				if n_zero == 1 {
					filled := 0
					for r in 0..<8 {
						if gw_fb_get_sym(&tw.scratch.fb, z_idx, r) >= 0 { filled += 1 }
					}
					if filled == 8 { early_ok = true }
				}
			}
			fb_limit: u8 = 48 if bn >= 18 else 64
			if early_ok || tw.fb_cnt >= fb_limit {
				bk := 0
				for k in 1..<kc {
					if tw.scratch.fb.loss[k] < tw.scratch.fb.loss[bk] { bk = k }
				}
				idx := 0
				for a in 0..<bn {
					for b in (a + 1)..<bn {
						for d in (b + 1)..<bn {
							if idx == bk { tw.model[c][j].q = GW_Triple{u8(a), u8(b), u8(d)} }
							idx += 1
						}
					}
				}
				for r in 0..<8 {
					sv := gw_fb_get_sym(&tw.scratch.fb, bk, r)
					tw.model[c][j].y[r] = u8(sv) if sv >= 0 else 4
				}
				// Frontier 2B trigger: if FallbackScratch STILL has min_loss > 0 on output j,
				// mark output j for 10x i8 T3 bank escalation if enabled!
				if tw.scratch.fb.loss[bk] > 0 {
					if tw.use_t3_bank {
						tw.t3_out_mask |= u16(1) << uint(j)
					}
					if tw.scratch.fb.loss[bk] >= 4 && tw.bad_fb_streak < 255 {
						tw.bad_fb_streak += 1
					}
				} else {
					tw.bad_fb_streak = 0
				}
				tw.fb_need[c] &= ~(u16(1) << uint(j))
				tw.fb_ctx = -1; tw.fb_out = -1; tw.fb_cnt = 0
				tw.scratch.fb = {}
				if tw.use_t3_bank && tw.t3_mode == 0 && !tw.discover && bn >= 3 && bn < 18 && tw.bad_fb_streak >= 3 && tw.t3_triggers < 4 {
					// Entire C(bn,3) bank contradicts >= 3 consecutive outputs -> world changed, re-discover!
					gw_tw5_enter_drift(tw, true, 1)
				}
			}
		} else if tw.view_n[c] >= tw.commit_at {
			for j in 0..<GW_L {
				m := &tw.model[c][j]
				rk := gw_triple_key(&m.q, u)
				if m.y[rk] < 4 { p.word |= u32(m.y[rk]) << uint(2 * j) }
				else { m.y[rk] = u8((y >> uint(2 * j)) & 3) }
			}
			if tw.use_fb != 0 && tw.rel_ctx < 0 && tw.fb_ctx < 0 {
				outer: for cc in 0..<2 {
					for j in 0..<GW_L {
						if (tw.fb_need[cc] & (u16(1) << uint(j))) != 0 {
							tw.fb_ctx = i8(cc); tw.fb_out = i8(j); tw.fb_cnt = 0; tw.scratch.fb = {}
							break outer
						}
					}
				}
			}
		} else if tw.n_cand[c][0] == 0 {
			if tw.rel_ctx < 0 && tw.fb_ctx < 0 {
				tw.rel_ctx = i8(c); tw.rel_n = 0; tw.scratch.rel = {}
			}
			if int(tw.rel_ctx) == c {
				for j in 0..<GW_L {
					p0, p1, b0, b1 := 0, 0, 0, 0
					for i in 0..<bn {
						zi := 1 if ((u >> uint(i)) & 1) != 0 else -1
						w0 := int(tw.scratch.rel.m1[j][0][i])
						w1 := int(tw.scratch.rel.m1[j][1][i])
						if gw_iabs32(i32(w0)) > gw_iabs32(i32(b0)) { b0 = w0; p0 = 1 if zi * w0 > 0 else 0 }
						if gw_iabs32(i32(w1)) > gw_iabs32(i32(b1)) { b1 = w1; p1 = 1 if zi * w1 > 0 else 0 }
					}
					p.word |= u32(p0 | (p1 << 1)) << uint(2 * j)
				}
				gw_rel_add(&tw.scratch.rel, u, bn, y)
				tw.view_n[c] += 1
				tw.rel_n += 1
				if tw.rel_n == tw.stage1_end { gw_tw5_seed_pool(tw, c) }
			} else {
				p.word = 0
			}
		} else {
			for j in 0..<GW_L {
				cnt := int(tw.n_cand[c][j])
				mass, votes: [4]int
				best := 10000
				unk := 0
				for k in 0..<cnt {
					mh := &tw.pool[c].slot[j][k]
					rk := gw_mh_key(mh, u)
					e := int(mh.loss)
					if tw.bal_ok[c][j] && e == 0 {
						gw_balanced_vote_mini(mh, rk, &mass)
					}
					if e < best { best = e; votes = {}; unk = 0 }
					if e == best {
						v := gw_mh_get_sym(mh, rk)
						if v >= 0 { votes[v] += 1 } else { unk += 1 }
					}
				}
				tot := mass[0] + mass[1] + mass[2] + mass[3]
				nz, pick := 0, 0
				if tw.bal_ok[c][j] && best == 0 && tot == 0 {
					tw.bal_ok[c][j] = false
					tw.self_unbal_flips += 1
				} else if tot != 0 {
					votes = mass; unk = 0
				}
				for i in 0..<4 {
					if votes[i] != 0 { nz += 1 }
					if votes[i] > votes[pick] { pick = i }
				}
				p.word |= u32(pick) << uint(2 * j)
				if best == 0 && unk == 0 && nz == 1 && (int(tw.view_n[c]) - int(tw.stage1_end)) >= 20 {
					p.agreed |= u32(3) << uint(2 * j)
				}
				if best > 0 { p.missing_hyp |= u32(3) << uint(2 * j) }
			}
			for j in 0..<GW_L {
				cnt := int(tw.n_cand[c][j])
				yj := int((y >> uint(2 * j)) & 3)
				for k in 0..<cnt {
					mh := &tw.pool[c].slot[j][k]
					rk := gw_mh_key(mh, u)
					v := gw_mh_get_sym(mh, rk)
					if v < 0 { gw_mh_set_sym(mh, rk, yj) }
					else if v != yj && mh.loss < 255 { mh.loss += 1 }
				}
			}
			tw.view_n[c] += 1
			if tw.view_n[c] == tw.commit_at {
				for j in 0..<GW_L {
					cnt := int(tw.n_cand[c][j])
					bk := 0
					for k in 1..<cnt {
						if tw.pool[c].slot[j][k].loss < tw.pool[c].slot[j][bk].loss { bk = k }
					}
					bm := &tw.pool[c].slot[j][bk]
					tw.model[c][j].q = GW_Triple{bm.a, bm.b, bm.c}
					for r in 0..<8 {
						sv := gw_mh_get_sym(bm, r)
						tw.model[c][j].y[r] = u8(sv) if sv >= 0 else 4
					}
					if tw.use_fb != 0 && bm.loss > 0 {
						tw.fb_need[c] |= u16(1) << uint(j)
						tw.fb_triggers += 1
					}
				}
			}
		}
	}

	// Linear hedge fallback while bank < 3 OR settling OR early post-shift window!
	in_hedge := (tw.use_shelter != 0) && (tw.age < 512 || tw.settle.mode == .Plastic_Settling || tw.t3_mode != 0)
	if bn < 3 {
		p.word = gw_tw5_linear(tw, x, y)
		p.agreed = 0
	} else if in_hedge {
		raw := gw_tw5_linear(tw, x, y)
		proxy := (int(tw.age) >= 32 && int(tw.errD) > 7 * int(tw.age) && int(tw.errL) + 8 < int(tw.errD))
		tw.errD += i16(gw_pop32(p.word ~ y))
		tw.errL += i16(gw_pop32(raw ~ y))
		if proxy || (tw.settle.mode == .Plastic_Settling && tw.view_n[c] < tw.commit_at) {
			p.word = raw; p.agreed = 0; tw.calls += 1
		}
	}

	e := gw_pop32(p.word ~ y)
	tw.sum32 += i16(e) - i16(tw.recent[tw.rpos])
	tw.recent[tw.rpos] = u8(e)
	tw.rpos = (tw.rpos + 1) & 31
	tw.age += 1
	tw.stable += 1

	// Frontier 2B: Live 10x i8 T3 bank mode (accumulates on target context c until 1,024 ticks!).
	if tw.t3_mode == 1 {
		if int(tw.t3_ctx) == c {
			gw_t3b_add(&tw.mom_t3.t3, x, y)
			tw.t3_cnt += 1
			if tw.t3_cnt >= 1024 {
				gw_tw5_harvest_t3_bank(tw)
			}
		}
		return p
	}

	// Standard streaming M1+C2 moment accumulation & growth.
	if tw.discover && tw.age <= 2048 {
		gw_tm_add(&tw.mom_t3.mom, x, c, y, tw.use_second != 0)
		if c == int(tw.mom_t3.mom.pair_ctx) && tw.pair_samples < 32767 {
			tw.pair_samples += 1
		}
	}

	// Check ONCE at age == 512 if M1+C2 failed completely (pure 3-XOR regime!) using exact pair_samples!
	// (Single-point check avoids multiple-testing false positives on 2-XOR regimes.)
	if tw.use_t3_bank && tw.t3_mode == 0 && int(tw.bank_n) < 18 && tw.t3_triggers < 4 {
		no_good_bank := (bn < 3) || (int(tw.sum32) > 32)
		if tw.age == 512 && tw.pair_samples >= 200 && no_good_bank && gw_tw5_mom_flat(tw) {
			tw.t3_mode = 1
			tw.t3_ctx = i8(c)
			tw.t3_cnt = 0
			tw.t3_out_mask = 0
			tw.t3_triggers += 1
			tw.mom_t3 = {}
			tw.pair_samples = 0
			return p
		}
	}

	if tw.discover && (tw.age == 512 || tw.age == 1024 || tw.age == 2048) {
		locked_ok := (bn >= 12 && tw.age == 2048 && tw.view_n[0] >= tw.commit_at && tw.view_n[1] >= tw.commit_at && tw.fb_ctx < 0 && int(tw.sum32) <= 128)
		if locked_ok || (bn >= 3 && tw.stable >= 128 && int(tw.sum32) <= 3) {
			tw.discover = false
		} else {
			gw_tw5_grow(tw)
		}
	}
	if tw.age == 2048 && tw.settle.mode != .Plastic_Settling {
		tw.discover = false
	}

	// Frontier 1: Frozen-Baseline Two-Speed Integer CUSUM + Rolling Mid-Ramp Settle-Gate!
	if tw.use_cusum && bn >= 3 {
		if tw.settle.mode == .Plastic_Settling {
			views_settled := (tw.view_n[0] >= tw.commit_at && tw.view_n[1] >= tw.commit_at && tw.fb_ctx < 0)
			_, do_relock, new_mu := gw_settle_observe(&tw.settle, e, 192, 0, 64)
			if do_relock && views_settled && tw.age >= 512 {
				tw.relock_count += 1
				tw.lock_ticks = 0
				tw.discover = false
				gw_tsc_set_mu(&tw.cusum, new_mu)
			} else {
				if do_relock { tw.settle.mode = .Plastic_Settling }
				// Note: iterative ablation (iter10..iter12) showed destructive mid-episode flushes on TinyWingV5
				// hurt both abrupt 2-XOR (PE/newSk/unbal) and gradual_512_ramp vs settle-relock without flush;
				// keep Settle-Gate strictly for safe relocking + steady-state escape hatch while gw_settle_observe retains flush API.
				if tw.t3_mode == 0 && views_settled && tw.age >= 512 && tw.settle.wfill == 64 && ((tw.settle.ramp_age >= 1280 && int(tw.settle.sum64) <= 192) || tw.settle.ramp_age >= 1600) {
					first32, second32 := 0, 0
					for i in 0..<64 {
						idx := (int(tw.settle.wpos) + i) & 63
						if i < 32 { first32 += int(tw.settle.win64[idx]) }
						else { second32 += int(tw.settle.win64[idx]) }
					}
					if second32 <= first32 + 6 {
						mu_cap := (i32(tw.settle.sum64) << 8) / 64
						if mu_cap > 1024 { mu_cap = 1024 }
						tw.settle.mode = .Locked
						tw.settle.ramp_age = 0
						tw.relock_count += 1
						tw.lock_ticks = 0
						tw.discover = false
						gw_tsc_set_mu(&tw.cusum, mu_cap)
					}
				}
			}
		} else {
			// Arm strictly once views committed, fb done, AND initial growth settled (age >= 1024 or !discover)!
			views_ready := (tw.view_n[0] >= tw.commit_at && tw.view_n[1] >= tw.commit_at && tw.fb_ctx < 0 && (!tw.discover || tw.age >= 1024))
			if views_ready {
				tw.lock_ticks += 1
				if tw.lock_ticks >= 32 { tw.mu_calibrated = true }
				alarm, lane := gw_tsc_step(&tw.cusum, e, 32, int(tw.lock_ticks))
				if alarm {
					gw_tw5_enter_drift(tw, true, lane)
				}
			}
		}
	}
	return p
}
