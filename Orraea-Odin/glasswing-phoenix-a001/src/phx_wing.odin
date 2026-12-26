package glasswing_phoenix_a001

// PhoenixWingV2: L2-cache-resident continually learning multi-output organism (<= 56 KiB).
// Directly imports glasswing-tempest-a002 building blocks (zero edits to a002!) and fixes:
//   1. Global fb_ctx < 0 CUSUM lockout -> committed-output masked CUSUM (unblockable drift detection!)
//   2. Lane-aware drift response -> fast-lane (abrupt) takes clean zero-flush path; slow-lane (ramp) does 1 clean post-ramp mom refresh!
//   3. 1-world `before` amnesia -> 128-crystal, 16-regime Ash-to-Phoenix Vault with 64-tick recall!
//   4. Per-output micro-CUSUM for surgical partial-shift re-wiring without wiping healthy outputs!
//   5. Preserves Dual-Track 10x i8 T3 bank for blind pure3xor_gates discovery.
// Zero floats, zero heap alloc, zero raw buffer, zero oracle, zero `do`.

import gw "../../glasswing-tempest-a002/src"

PHX_WING_MAX_BYTES :: 57344 // 56 KiB hard L2 cache contract ceiling

PHX_WingV2 :: struct {
	mom_t3:           gw.GW_Mom_Or_T3,          // 20,240 B
	pool:             [2]gw.GW_ShortlistPool,   //  8,960 B
	scratch:          gw.GW_TinyScratch,        // 10,120 B
	bt3_single:       gw.GW_BoolTensor3,        //  4,144 B
	vault:            PHX_Crystal_Vault,        //  4,096 B (128 crystals + 16 regimes + probe!)
	bank:             [gw.GW_S]gw.GW_Maj,       //    192 B
	before:           [gw.GW_S]gw.GW_Maj,       //    192 B
	model:            [2][gw.GW_L]gw.GW_Winner, //    240 B
	out_cusum:        [2][gw.GW_L]gw.GW_Cusum_Gate, // 320 B (per-output micro-CUSUM!)
	n_cand:           [2][gw.GW_L]u8,           //     20 B
	bal_ok:           [2][gw.GW_L]bool,         //     20 B
	fb_need:          [2]u16,                   //      4 B
	view_n:           [2]u8,                    //      2 B
	bank_n:           u8,
	before_n:         u8,
	rel_ctx:          i8,
	fb_ctx:           i8,
	fb_out:           i8,
	rel_n:            u8,
	fb_cnt:           u8,
	t3_mode:          u8,
	t3_ctx:           i8,
	t3_cnt:           u16,
	t3_triggers:      u16,
	t3_features_add:  u16,
	age:              i16,
	stable:           i16,
	lock_ticks:       i32,
	shifts:           i16,
	discover:         bool,
	use_cusum:        bool,
	use_vault:        bool,
	use_t3_bank:      bool,
	use_micro_cusum:  bool,
	use_bal_init:     u8,
	use_fb:           u8,
	use_shelter:      u8,
	use_second:       u8,
	stage1_end:       u8,
	commit_at:        u8,
	errD:             i16,
	errL:             i16,
	w:                [20][gw.GW_D]i16,         //    960 B
	cusum:            gw.GW_Two_Speed_Cusum,    //     32 B
	settle:           gw.GW_Settle_Gate,        //     76 B
	calls:            i32,
	self_unbal_flips: i32,
	fb_triggers:      i32,
	cusum_alarms:     i32,
	micro_rewires:    i32,
	relock_count:     i32,
	ramp_refreshes:   i32,
	recent:           [32]u8,
	sum32:            i16,
	pair_samples:     i16,
	rpos:             u8,
	last_lane:        u8,
	ramp_refreshed:   bool,
	vault_probing:    bool,
	bad_fb_streak:    u8,
}
#assert(size_of(PHX_WingV2) <= PHX_WING_MAX_BYTES)

phx_w2_reset :: proc "contextless" (
	pw:              ^PHX_WingV2,
	bal_init:        bool = true,
	enable_fb:       bool = true,
	shelter:         bool = true,
	second:          bool = true,
	use_cusum:       bool = true,
	use_vault:       bool = true,
	use_t3_bank:     bool = true,
	use_micro_cusum: bool = true,
) {
	pw^ = {}
	pw.use_bal_init    = 1 if bal_init else 0
	pw.use_fb          = 1 if enable_fb else 0
	pw.use_shelter     = 1 if shelter else 0
	pw.use_second      = 1 if second else 0
	pw.use_cusum       = use_cusum
	pw.use_vault       = use_vault
	pw.use_t3_bank     = use_t3_bank
	pw.use_micro_cusum = use_micro_cusum
	pw.stage1_end      = 36
	pw.commit_at       = 96
	pw.discover        = true
	pw.rel_ctx         = -1
	pw.fb_ctx          = -1
	pw.fb_out          = -1
	pw.t3_ctx          = -1
	phx_vault_reset(&pw.vault)
	gw.gw_tsc_init(&pw.cusum, 0)
	gw.gw_settle_reset(&pw.settle)
	for c in 0..<2 {
		for j in 0..<gw.GW_L {
			pw.bal_ok[c][j] = bal_init
			// Per-output micro-CUSUM (2-bit output error in {0,1,2}): slack=0.5 (128 Q8), thresh=10.0 (2560 Q8)
			gw.gw_cusum_init(&pw.out_cusum[c][j], 128, 2560, 0)
			for r in 0..<8 {
				pw.model[c][j].y[r] = 4
			}
		}
	}
}

@(private)
phx_w2_eval_bank :: proc "contextless" (pw: ^PHX_WingV2, x: u32) -> u32 {
	u: u32 = 0
	for i in 0..<int(pw.bank_n) {
		u |= u32(gw.gw_maj_eval_bit(pw.bank[i], x)) << uint(i)
	}
	return u
}

@(private)
phx_w2_restart :: proc "contextless" (pw: ^PHX_WingV2) {
	for c in 0..<2 {
		pw.view_n[c] = 0
		pw.fb_need[c] = 0
		for j in 0..<gw.GW_L {
			pw.n_cand[c][j] = 0
			pw.bal_ok[c][j] = (pw.use_bal_init != 0)
			gw.gw_cusum_init(&pw.out_cusum[c][j], 128, 2560, 0)
			for r in 0..<8 {
				pw.model[c][j].y[r] = 4
			}
		}
		pw.pool[c] = {}
	}
	pw.rel_ctx = -1
	pw.fb_ctx = -1
	pw.fb_out = -1
	pw.rel_n = 0
	pw.fb_cnt = 0
	pw.scratch.fb = {}
	pw.stable = 0
	pw.sum32 = 0
	pw.recent = {}
	pw.rpos = 0
}

@(private)
phx_w2_mom_flat :: proc "contextless" (pw: ^PHX_WingV2) -> bool {
	ps := i64(pw.pair_samples)
	if pw.t3_mode != 0 || ps < 200 {
		return false
	}
	mx1: i32 = 0
	for c in 0..<2 {
		for j in 0..<gw.GW_L {
			for ch in 0..<3 {
				for k in 0..<gw.GW_D {
					v := gw.gw_iabs32(i32(pw.mom_t3.mom.s[c][j][ch][k]))
					if v > mx1 { mx1 = v }
				}
			}
		}
	}
	c_other := i64(pw.age) - ps
	c_max := ps if ps >= c_other else c_other
	if c_max > 0 && i64(mx1) * 512 >= c_max * 210 {
		return false
	}
	best_top20: i64 = 0
	for j in 0..<gw.GW_L {
		for ch in 0..<3 {
			top: [20]i32
			for p in 0..<gw.GW_PAIRS {
				v := gw.gw_iabs32(i32(pw.mom_t3.mom.pair[j][ch][p]))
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

@(private)
phx_sort_props :: proc "contextless" (p: []gw.GW_Prop) {
	for i in 1..<len(p) {
		k := p[i]
		j := i - 1
		for j >= 0 && (p[j].score < k.score || (p[j].score == k.score && gw.gw_maj_lt(k.m, p[j].m))) {
			p[j + 1] = p[j]
			j -= 1
		}
		p[j + 1] = k
	}
}

@(private)
phx_w2_grow :: proc "contextless" (pw: ^PHX_WingV2) {
	if pw.t3_mode != 0 {
		return
	}
	p: [96]gw.GW_Prop
	n := gw.gw_tm_propose(&pw.mom_t3.mom, p[:], 96, pw.use_second != 0, true)
	phx_sort_props(p[:n])

	if int(pw.bank_n) >= 18 && phx_w2_mom_flat(pw) {
		return
	}
	d: [gw.GW_S]gw.GW_Maj
	dn := 0
	for j in 0..<n {
		if dn >= 12 { break }
		if !gw.gw_tw_has_in(d[:dn], p[j].m) {
			d[dn] = p[j].m
			dn += 1
		}
	}
	for i in 0..<int(pw.before_n) {
		if dn >= gw.GW_S { break }
		if !gw.gw_tw_has_in(d[:dn], pw.before[i]) {
			d[dn] = pw.before[i]
			dn += 1
		}
	}
	same := (dn == int(pw.bank_n))
	for k in 0..<dn {
		if !gw.gw_tw_has_in(pw.bank[:int(pw.bank_n)], d[k]) {
			same = false
		}
	}
	if !same && dn >= 3 {
		pw.bank = d
		pw.bank_n = u8(dn)
		phx_w2_restart(pw)
	}
}

@(private)
phx_w2_linear :: proc "contextless" (pw: ^PHX_WingV2, x, y: u32) -> u32 {
	res: u32 = 0
	for i in 0..<20 {
		z := 0
		for k in 0..<gw.GW_D {
			z += int(pw.w[i][k]) * (1 if ((x >> uint(k)) & 1) != 0 else -1)
		}
		if z > 0 { res |= u32(1) << uint(i) }
		tg := 1 if ((y >> uint(i)) & 1) != 0 else -1
		if z * tg < 12 {
			for k in 0..<gw.GW_D {
				pw.w[i][k] += i16(tg * (1 if ((x >> uint(k)) & 1) != 0 else -1))
			}
		}
	}
	return res
}

@(private)
phx_w2_seed_pool :: proc "contextless" (pw: ^PHX_WingV2, c: int) {
	for j in 0..<gw.GW_L {
		top: [gw.GW_TOP_F]u8
		tk := gw.gw_rel_top8(&pw.scratch.rel, j, int(pw.bank_n), &top)
		cnt := 0
		for i in 0..<tk {
			for k in (i + 1)..<tk {
				for m in (k + 1)..<tk {
					pw.pool[c].slot[j][cnt] = gw.GW_MiniHist{rows = 0, a = top[i], b = top[k], c = top[m], loss = 0}
					cnt += 1
				}
			}
		}
		pw.n_cand[c][j] = u8(cnt)
	}
	pw.rel_ctx = -1
	pw.rel_n = 0
	pw.scratch.fb = {}
}

@(private)
phx_w2_harvest_t3_bank :: proc "contextless" (pw: ^PHX_WingV2) {
	k5 := [1]int{5}
	cand: [30]gw.GW_Maj
	freq: [30]int
	cscore: [30]int
	cn := 0
	for o in 0..<gw.GW_L {
		gw.gw_t3b_extract_bt3(&pw.mom_t3.t3, o, &pw.bt3_single)
		tr := gw.gw_discover_3xor_dual(&pw.bt3_single, k5[:], 0, 24)
		if !tr.valid { continue }
		fs := [3]gw.GW_Maj{tr.a, tr.b, tr.c}
		for f_in in fs {
			f := f_in
			gw.gw_maj_fix(&f)
			found := -1
			for i in 0..<cn {
				if gw.gw_maj_eq(cand[i], f) { found = i; break }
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
	for i in 1..<cn {
		km, kf, ks := cand[i], freq[i], cscore[i]
		j := i - 1
		for j >= 0 && (freq[j] < kf || (freq[j] == kf && (cscore[j] < ks || (cscore[j] == ks && gw.gw_maj_lt(km, cand[j]))))) {
			cand[j + 1] = cand[j]
			freq[j + 1] = freq[j]
			cscore[j + 1] = cscore[j]
			j -= 1
		}
		cand[j + 1] = km
		freq[j + 1] = kf
		cscore[j + 1] = ks
	}
	d: [gw.GW_S]gw.GW_Maj
	dn := 0
	for i in 0..<cn {
		if dn >= 12 { break }
		if !gw.gw_tw_has_in(d[:dn], cand[i]) {
			d[dn] = cand[i]
			dn += 1
			pw.t3_features_add += 1
		}
	}
	for i in 0..<int(pw.before_n) {
		if dn >= gw.GW_S { break }
		if !gw.gw_tw_has_in(d[:dn], pw.before[i]) {
			d[dn] = pw.before[i]
			dn += 1
		}
	}
	pw.t3_mode = 0
	pw.t3_ctx = -1
	pw.t3_cnt = 0
	pw.mom_t3 = {}
	pw.pair_samples = 0
	pw.bad_fb_streak = 0
	if dn >= 3 {
		pw.bank = d
		pw.bank_n = u8(dn)
		phx_w2_restart(pw)
		pw.discover = false
	}
}

@(private)
phx_w2_enter_drift :: proc "contextless" (pw: ^PHX_WingV2, lane: u8) {
	pw.shifts += 1
	// Archive departing regime into the Ash-to-Phoenix Vault BEFORE overwriting `before`!
	if pw.use_vault && pw.bank_n >= 3 {
		phx_vault_archive_bank(&pw.vault, pw.bank[:], int(pw.bank_n))
		phx_vault_probe_reset(&pw.vault)
		pw.vault_probing = (pw.vault.regime_n > 0)
	}
	pw.before = pw.bank
	pw.before_n = pw.bank_n
	pw.errD = 0
	pw.errL = 0
	phx_w2_restart(pw)
	pw.age = 0
	pw.lock_ticks = 0
	pw.t3_mode = 0
	pw.t3_ctx = -1
	pw.t3_cnt = 0
	pw.mom_t3 = {}
	pw.pair_samples = 0
	pw.bad_fb_streak = 0
	pw.discover = true
	pw.sum32 = 0
	pw.recent = {}
	pw.rpos = 0
	pw.cusum_alarms += 1
	pw.last_lane = lane
	pw.ramp_refreshed = false
	// Lane-aware Settle-Gate:
	//   - Fast lane (lane==1, abrupt shift): zero settle delay, clean immediate re-discovery (preserves 100% pairedEven!)
	//   - Slow lane (lane==2, gradual ramp): enter Plastic_Settling so we can do 1 clean post-ramp moment refresh!
	if lane == 2 {
		gw.gw_settle_enter(&pw.settle, lane)
	} else {
		gw.gw_settle_reset(&pw.settle)
		gw.gw_tsc_set_mu(&pw.cusum, 0)
	}
}

// Predict BEFORE update (zero current-label leakage!).
phx_w2_step :: proc "contextless" (pw: ^PHX_WingV2, x: u32, c: int, y: u32) -> gw.GW_Pred {
	p: gw.GW_Pred
	u := phx_w2_eval_bank(pw, x)
	bn := int(pw.bank_n)

	if bn >= 3 {
		if pw.use_fb != 0 && int(pw.fb_ctx) == c && pw.fb_out >= 0 {
			j := int(pw.fb_out)
			mass, votes: [4]int
			best := 10000
			unk := 0
			kc := 0
			for a in 0..<bn {
				for b in (a + 1)..<bn {
					for d in (b + 1)..<bn {
						rk := int(((u >> uint(a)) & 1) | (((u >> uint(b)) & 1) << 1) | (((u >> uint(d)) & 1) << 2))
						e := int(pw.scratch.fb.loss[kc])
						if pw.bal_ok[c][j] && e == 0 {
							gw.gw_balanced_vote_one(&pw.scratch.fb, kc, rk, &mass)
						}
						if e < best { best = e; votes = {}; unk = 0 }
						if e == best {
							v := gw.gw_fb_get_sym(&pw.scratch.fb, kc, rk)
							if v >= 0 { votes[v] += 1 } else { unk += 1 }
						}
						kc += 1
					}
				}
			}
			tot := mass[0] + mass[1] + mass[2] + mass[3]
			nz, pick := 0, 0
			if pw.bal_ok[c][j] && best == 0 && tot == 0 {
				pw.bal_ok[c][j] = false
				pw.self_unbal_flips += 1
			} else if tot != 0 {
				votes = mass; unk = 0
			}
			for i in 0..<4 {
				if votes[i] != 0 { nz += 1 }
				if votes[i] > votes[pick] { pick = i }
			}
			for o in 0..<gw.GW_L {
				if o == j {
					p.word |= u32(pick) << uint(2 * o)
					if best == 0 && unk == 0 && nz == 1 { p.agreed |= u32(3) << uint(2 * o) }
					if best > 0 { p.missing_hyp |= u32(3) << uint(2 * o) }
				} else {
					z := pw.model[c][o].y[gw.gw_triple_key(&pw.model[c][o].q, u)]
					if z < 4 { p.word |= u32(z) << uint(2 * o) }
				}
			}
			yj := int((y >> uint(2 * j)) & 3)
			kc = 0
			for a in 0..<bn {
				for b in (a + 1)..<bn {
					for d in (b + 1)..<bn {
						rk := int(((u >> uint(a)) & 1) | (((u >> uint(b)) & 1) << 1) | (((u >> uint(d)) & 1) << 2))
						v := gw.gw_fb_get_sym(&pw.scratch.fb, kc, rk)
						if v < 0 { gw.gw_fb_set_sym(&pw.scratch.fb, kc, rk, yj) }
						else if v != yj && pw.scratch.fb.loss[kc] < 255 { pw.scratch.fb.loss[kc] += 1 }
						kc += 1
					}
				}
			}
			for o in 0..<gw.GW_L {
				if o == j { continue }
				m := &pw.model[c][o]
				rk := gw.gw_triple_key(&m.q, u)
				if m.y[rk] >= 4 { m.y[rk] = u8((y >> uint(2 * o)) & 3) }
			}
			pw.fb_cnt += 1
			early_ok := false
			if bn >= 18 && pw.fb_cnt >= 16 {
				n_zero := 0
				z_idx := 0
				for k in 0..<kc {
					if pw.scratch.fb.loss[k] == 0 {
						n_zero += 1
						z_idx = k
						if n_zero > 1 { break }
					}
				}
				if n_zero == 1 {
					filled := 0
					for r in 0..<8 {
						if gw.gw_fb_get_sym(&pw.scratch.fb, z_idx, r) >= 0 { filled += 1 }
					}
					if filled == 8 { early_ok = true }
				}
			}
			fb_limit: u8 = 48 if bn >= 18 else 64
			if early_ok || pw.fb_cnt >= fb_limit {
				bk := 0
				for k in 1..<kc {
					if pw.scratch.fb.loss[k] < pw.scratch.fb.loss[bk] { bk = k }
				}
				idx := 0
				for a in 0..<bn {
					for b in (a + 1)..<bn {
						for d in (b + 1)..<bn {
							if idx == bk { pw.model[c][j].q = gw.GW_Triple{u8(a), u8(b), u8(d)} }
							idx += 1
						}
					}
				}
				for r in 0..<8 {
					sv := gw.gw_fb_get_sym(&pw.scratch.fb, bk, r)
					pw.model[c][j].y[r] = u8(sv) if sv >= 0 else 4
				}
				if pw.scratch.fb.loss[bk] >= 4 && pw.bad_fb_streak < 255 {
					pw.bad_fb_streak += 1
				} else if pw.scratch.fb.loss[bk] == 0 {
					pw.bad_fb_streak = 0
				}
				pw.fb_need[c] &= ~(u16(1) << uint(j))
				gw.gw_cusum_init(&pw.out_cusum[c][j], 128, 2560, 0)
				pw.fb_ctx = -1
				pw.fb_out = -1
				pw.fb_cnt = 0
				pw.scratch.fb = {}
				if pw.use_t3_bank && pw.t3_mode == 0 && !pw.discover && bn >= 3 && bn < 18 && pw.bad_fb_streak >= 3 && pw.t3_triggers < 4 {
					phx_w2_enter_drift(pw, 1)
				}
			}
		} else if pw.view_n[c] >= pw.commit_at {
			for j in 0..<gw.GW_L {
				m := &pw.model[c][j]
				rk := gw.gw_triple_key(&m.q, u)
				if m.y[rk] < 4 { p.word |= u32(m.y[rk]) << uint(2 * j) }
				else { m.y[rk] = u8((y >> uint(2 * j)) & 3) }
			}
			// Per-output autonomous micro-CUSUM (when settled and idle):
			// If a single output drifts while the rest of the world is stable -> surgical re-wiring!
			if pw.use_micro_cusum && pw.use_fb != 0 && !pw.discover && pw.settle.mode == .Locked && pw.lock_ticks >= 64 {
				for j in 0..<gw.GW_L {
					if (pw.fb_need[c] & (u16(1) << uint(j))) != 0 { continue }
					pj := (p.word >> uint(2 * j)) & 3
					yj := (y >> uint(2 * j)) & 3
					ej := gw.gw_pop32(pj ~ yj)
					if gw.gw_cusum_step(&pw.out_cusum[c][j], ej, 16, int(pw.lock_ticks)) {
						pw.fb_need[c] |= u16(1) << uint(j)
						pw.micro_rewires += 1
					}
				}
			}
			if pw.use_fb != 0 && pw.rel_ctx < 0 && pw.fb_ctx < 0 {
				outer: for cc in 0..<2 {
					for j in 0..<gw.GW_L {
						if (pw.fb_need[cc] & (u16(1) << uint(j))) != 0 {
							pw.fb_ctx = i8(cc)
							pw.fb_out = i8(j)
							pw.fb_cnt = 0
							pw.scratch.fb = {}
							break outer
						}
					}
				}
			}
		} else if pw.n_cand[c][0] == 0 {
			if pw.rel_ctx < 0 && pw.fb_ctx < 0 {
				pw.rel_ctx = i8(c); pw.rel_n = 0; pw.scratch.rel = {}
			}
			if int(pw.rel_ctx) == c {
				for j in 0..<gw.GW_L {
					p0, p1, b0, b1 := 0, 0, 0, 0
					for i in 0..<bn {
						zi := 1 if ((u >> uint(i)) & 1) != 0 else -1
						w0 := int(pw.scratch.rel.m1[j][0][i])
						w1 := int(pw.scratch.rel.m1[j][1][i])
						if gw.gw_iabs32(i32(w0)) > gw.gw_iabs32(i32(b0)) { b0 = w0; p0 = 1 if zi * w0 > 0 else 0 }
						if gw.gw_iabs32(i32(w1)) > gw.gw_iabs32(i32(b1)) { b1 = w1; p1 = 1 if zi * w1 > 0 else 0 }
					}
					p.word |= u32(p0 | (p1 << 1)) << uint(2 * j)
				}
				gw.gw_rel_add(&pw.scratch.rel, u, bn, y)
				pw.view_n[c] += 1
				pw.rel_n += 1
				if pw.rel_n == pw.stage1_end { phx_w2_seed_pool(pw, c) }
			} else {
				p.word = 0
			}
		} else {
			for j in 0..<gw.GW_L {
				cnt := int(pw.n_cand[c][j])
				mass, votes: [4]int
				best := 10000
				unk := 0
				for k in 0..<cnt {
					mh := &pw.pool[c].slot[j][k]
					rk := gw.gw_mh_key(mh, u)
					e := int(mh.loss)
					if pw.bal_ok[c][j] && e == 0 {
						gw.gw_balanced_vote_mini(mh, rk, &mass)
					}
					if e < best { best = e; votes = {}; unk = 0 }
					if e == best {
						v := gw.gw_mh_get_sym(mh, rk)
						if v >= 0 { votes[v] += 1 } else { unk += 1 }
					}
				}
				tot := mass[0] + mass[1] + mass[2] + mass[3]
				nz, pick := 0, 0
				if pw.bal_ok[c][j] && best == 0 && tot == 0 {
					pw.bal_ok[c][j] = false
					pw.self_unbal_flips += 1
				} else if tot != 0 {
					votes = mass; unk = 0
				}
				for i in 0..<4 {
					if votes[i] != 0 { nz += 1 }
					if votes[i] > votes[pick] { pick = i }
				}
				p.word |= u32(pick) << uint(2 * j)
				if best == 0 && unk == 0 && nz == 1 && (int(pw.view_n[c]) - int(pw.stage1_end)) >= 20 {
					p.agreed |= u32(3) << uint(2 * j)
				}
				if best > 0 { p.missing_hyp |= u32(3) << uint(2 * j) }
			}
			for j in 0..<gw.GW_L {
				cnt := int(pw.n_cand[c][j])
				yj := int((y >> uint(2 * j)) & 3)
				for k in 0..<cnt {
					mh := &pw.pool[c].slot[j][k]
					rk := gw.gw_mh_key(mh, u)
					v := gw.gw_mh_get_sym(mh, rk)
					if v < 0 { gw.gw_mh_set_sym(mh, rk, yj) }
					else if v != yj && mh.loss < 255 { mh.loss += 1 }
				}
			}
			pw.view_n[c] += 1
			if pw.view_n[c] == pw.commit_at {
				for j in 0..<gw.GW_L {
					cnt := int(pw.n_cand[c][j])
					bk := 0
					for k in 1..<cnt {
						if pw.pool[c].slot[j][k].loss < pw.pool[c].slot[j][bk].loss { bk = k }
					}
					bm := &pw.pool[c].slot[j][bk]
					pw.model[c][j].q = gw.GW_Triple{bm.a, bm.b, bm.c}
					for r in 0..<8 {
						sv := gw.gw_mh_get_sym(bm, r)
						pw.model[c][j].y[r] = u8(sv) if sv >= 0 else 4
					}
					if pw.use_fb != 0 && bm.loss > 0 {
						pw.fb_need[c] |= u16(1) << uint(j)
						pw.fb_triggers += 1
					}
				}
			}
		}
	}

	// Linear hedge fallback while bank < 3 OR early post-shift window OR gradual settling!
	in_hedge := (pw.use_shelter != 0) && (pw.age < 512 || pw.settle.mode == .Plastic_Settling || pw.t3_mode != 0)
	if bn < 3 {
		p.word = phx_w2_linear(pw, x, y)
		p.agreed = 0
	} else if in_hedge {
		raw := phx_w2_linear(pw, x, y)
		proxy := (int(pw.age) >= 32 && int(pw.errD) > 7 * int(pw.age) && int(pw.errL) + 8 < int(pw.errD))
		pw.errD += i16(gw.gw_pop32(p.word ~ y))
		pw.errL += i16(gw.gw_pop32(raw ~ y))
		if proxy || (pw.settle.mode == .Plastic_Settling && pw.view_n[c] < pw.commit_at) {
			p.word = raw; p.agreed = 0; pw.calls += 1
		}
	}

	e := gw.gw_pop32(p.word ~ y)
	pw.sum32 += i16(e) - i16(pw.recent[pw.rpos])
	pw.recent[pw.rpos] = u8(e)
	pw.rpos = (pw.rpos + 1) & 31
	pw.age += 1
	pw.stable += 1

	// Ash-to-Phoenix Vault 64-tick recall probe after a drift!
	if pw.use_vault && pw.vault_probing && pw.discover && pw.t3_mode == 0 {
		phx_vault_probe_observe(&pw.vault, x, y)
		if pw.vault.probe_ticks >= 64 {
			pw.vault_probing = false
			recalled: [gw.GW_S]gw.GW_Maj
			rn, _ := phx_vault_try_recall(&pw.vault, &recalled)
			if rn >= 6 {
				// Merge recalled crystals with `before` (up to GW_S=24) and wake immediately!
				for i in 0..<int(pw.before_n) {
					if rn >= gw.GW_S { break }
					if !gw.gw_tw_has_in(recalled[:rn], pw.before[i]) {
						recalled[rn] = pw.before[i]
						rn += 1
					}
				}
				pw.bank = recalled
				pw.bank_n = u8(rn)
				phx_w2_restart(pw)
			}
		}
	}

	// Live 10x i8 T3 bank mode (pure3xor_gates)
	if pw.t3_mode == 1 {
		if int(pw.t3_ctx) == c {
			gw.gw_t3b_add(&pw.mom_t3.t3, x, y)
			pw.t3_cnt += 1
			if pw.t3_cnt >= 1024 {
				phx_w2_harvest_t3_bank(pw)
			}
		}
		return p
	}

	if pw.discover && pw.age <= 2048 {
		gw.gw_tm_add(&pw.mom_t3.mom, x, c, y, pw.use_second != 0)
		if c == int(pw.mom_t3.mom.pair_ctx) && pw.pair_samples < 32767 {
			pw.pair_samples += 1
		}
	}

	// Slow-lane gradual ramp clean moment refresh:
	// Once 384 ticks have elapsed after a slow-lane alarm (past the noisy ramp center!),
	// if error is still elevated (sum32 > 32), do ONE clean moment-only refresh so 384..896 is pure post-ramp!
	if pw.settle.mode == .Plastic_Settling && !pw.ramp_refreshed && pw.age == 384 && int(pw.sum32) > 32 && pw.t3_mode == 0 {
		pw.ramp_refreshed = true
		pw.ramp_refreshes += 1
		pw.mom_t3 = {}
		pw.pair_samples = 0
		pw.age = 0
		pw.discover = true
		return p
	}

	// Single-point pure-3XOR check at age == 512
	if pw.use_t3_bank && pw.t3_mode == 0 && int(pw.bank_n) < 18 && pw.t3_triggers < 4 {
		no_good_bank := (bn < 3) || (int(pw.sum32) > 32)
		if pw.age == 512 && pw.pair_samples >= 200 && no_good_bank && phx_w2_mom_flat(pw) {
			pw.t3_mode = 1
			pw.t3_ctx = i8(c)
			pw.t3_cnt = 0
			pw.t3_triggers += 1
			pw.mom_t3 = {}
			pw.pair_samples = 0
			return p
		}
	}

	if pw.discover && (pw.age == 512 || pw.age == 1024 || pw.age == 2048) {
		locked_ok := (bn >= 12 && pw.age == 2048 && pw.view_n[0] >= pw.commit_at && pw.view_n[1] >= pw.commit_at && pw.fb_ctx < 0 && int(pw.sum32) <= 128)
		if locked_ok || (bn >= 3 && pw.stable >= 128 && int(pw.sum32) <= 3) {
			pw.discover = false
		} else {
			phx_w2_grow(pw)
		}
	}
	if pw.age == 2048 && pw.settle.mode != .Plastic_Settling {
		pw.discover = false
	}

	// Unblockable Committed-Output Two-Speed CUSUM!
	// NEVER blocked by 1-2 stubborn fallback outputs (`fb_ctx >= 0`)!
	// Computes word error strictly over the committed outputs (`n_ready >= 7 / 10`) and scales cleanly to 20 bits.
	if pw.use_cusum && bn >= 3 {
		if pw.settle.mode == .Plastic_Settling {
			views_settled := (pw.view_n[0] >= pw.commit_at && pw.view_n[1] >= pw.commit_at && pw.fb_ctx < 0)
			_, do_relock, new_mu := gw.gw_settle_observe(&pw.settle, e, 192, 0, 64)
			if do_relock && views_settled && pw.age >= 512 {
				pw.relock_count += 1
				pw.lock_ticks = 0
				pw.discover = false
				gw.gw_tsc_set_mu(&pw.cusum, new_mu)
			} else if do_relock {
				pw.settle.mode = .Plastic_Settling
			} else if pw.t3_mode == 0 && views_settled && pw.age >= 512 && pw.settle.ramp_age >= 1400 {
				mu_cap := (i32(pw.settle.sum64) << 8) / 64
				if mu_cap > 1024 { mu_cap = 1024 }
				pw.settle.mode = .Locked
				pw.settle.ramp_age = 0
				pw.relock_count += 1
				pw.lock_ticks = 0
				pw.discover = false
				gw.gw_tsc_set_mu(&pw.cusum, mu_cap)
			}
		} else {
			// Count how many outputs on context c are committed (not waiting in fb_need and not active fb_out!)
			ready_outs := 0
			e_ready := 0
			if pw.view_n[0] >= pw.commit_at && pw.view_n[1] >= pw.commit_at {
				for j in 0..<gw.GW_L {
					in_fb := ((pw.fb_need[c] & (u16(1) << uint(j))) != 0) || (int(pw.fb_ctx) == c && int(pw.fb_out) == j)
					if !in_fb {
						ready_outs += 1
						pj := (p.word >> uint(2 * j)) & 3
						yj := (y >> uint(2 * j)) & 3
						e_ready += gw.gw_pop32(pj ~ yj)
					}
				}
			}
			// Arm as soon as >= 7/10 outputs are committed AND initial growth settled (age >= 1024 or !discover)!
			if ready_outs >= 7 && (!pw.discover || pw.age >= 1024) {
				e_scaled := (e_ready * gw.GW_L) / ready_outs
				pw.lock_ticks += 1
				alarm, lane := gw.gw_tsc_step(&pw.cusum, e_scaled, 32, int(pw.lock_ticks))
				if alarm {
					phx_w2_enter_drift(pw, lane)
				}
			}
		}
	}
	return p
}
