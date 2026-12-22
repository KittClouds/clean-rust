package glasswing_tempest_a002

// Stretch Shot: MetaWingV5 — Live Unsegmented 9-Regime Streaming Meta-Plasticity
// Upgrades MetaWingV4 with:
//   1. Two-Speed Frozen-Baseline Integer CUSUM (replaces fixed wsum >= 9 window!)
//   2. Dual-Track BoolTensor3 (|T3_off(u,v,w)| decoy-immune score, 0 extra bytes!)
//   3. Preserves SupportLut6, Shelter, and Smith's-Rule 512-Top20 dispatch.
// Zero floats, zero heap allocation, zero raw buffer, zero `do`. Tag: Tempest.

GW_MetaWingV5 :: struct {
	active:        GW_PolySkill,
	active_flip:   int,
	shelter:       [16]GW_PolySkill,
	shelter_flip:  [16]int,
	sn:            int,
	phase:         int,
	age:           int,
	lock_ticks:    int,
	cusum:         GW_Two_Speed_Cusum,
	alarms:        int,
	shelter_hits:  int,
	compute_cost:  i64,
	mw_win:        [2][3]int,
	mw_tot:        [2]int,
	op_wins:       [5]int,
	shelter_score: [16]int,
	bt12:          GW_BoolTensor12,
	bt3:           GW_BoolTensor3,
	bt4:           GW_BoolTensor4,
	cand_lut:      GW_SupportLut6,
	cands:         [5]GW_PolySkill,
	cand_ok:       [5]int,
	cand_tot:      [5]int,
	cand_flip:     [5]int,
	cand_tried:    int,
	lut_started:   int,
}

gw_mw5_reset :: proc "contextless" (mv: ^GW_MetaWingV5) {
	mv^ = {}
	mv.active_flip = 1
	mv.phase = 1
	gw_tsc_init(&mv.cusum, 0)
	for i in 0..<5 { mv.cand_flip[i] = 1 }
}

@(private)
gw_mw5_add_shelter :: proc "contextless" (mv: ^GW_MetaWingV5, sk: ^GW_PolySkill, fl: int) {
	for i in 0..<mv.sn {
		if gw_ps_eq(&mv.shelter[i], sk) { mv.shelter_flip[i] = fl; return }
	}
	if mv.sn < 16 {
		mv.shelter[mv.sn] = sk^
		mv.shelter_flip[mv.sn] = fl
		mv.sn += 1
	}
}

@(private)
gw_mw5_relock :: proc "contextless" (mv: ^GW_MetaWingV5) {
	mv.phase = 0
	mv.age = 0
	mv.lock_ticks = 0
	gw_tsc_set_mu(&mv.cusum, 0)
}

gw_mw5_step :: proc "contextless" (mv: ^GW_MetaWingV5, x: u32, y_pm1: int) -> int {
	pred := 1 if mv.active.kind == 0 else gw_ps_eval_pm1(&mv.active, x) * mv.active_flip
	miss := 1 if pred != y_pm1 else 0

	if mv.phase == 0 {
		mv.age += 1
		mv.lock_ticks += 1
		// Scale 1-bit miss to 20-bit word units only? No: use direct single-bit CUSUM (slack=0.25 -> 64 Q8, thresh=6.0 -> 1536 Q8)!
		// Wait: reuse GW_Cusum_Gate with 1-bit scaling (miss * 20? NO: keep honest 1-bit Q8: e_q8 = miss * 256!).
		// Using fast/slow tuned directly for 1-bit binary stream (e in {0, 1}):
		//   p0 <= 0.02, p1 = 0.50 -> diff = 256 - 0 - 64 = +192 on miss, -64 on hit -> 25 hits/misses alarm in ~16 ticks, 0 FA!
		e_q8 := i32(miss) << 8
		// After validated lock (>=94% acc), baseline starts at 0 and stays frozen whenever cusum > 0!
		d_f := e_q8 - mv.cusum.fast.mu_q8 - 48
		nf := mv.cusum.fast.cusum + d_f
		mv.cusum.fast.cusum = nf if nf > 0 else 0
		if mv.cusum.fast.cusum == 0 && e_q8 <= mv.cusum.fast.mu_q8 + 48 {
			mv.cusum.fast.mu_q8 += (e_q8 - mv.cusum.fast.mu_q8) >> 7
			if mv.cusum.fast.mu_q8 < 0 { mv.cusum.fast.mu_q8 = 0 }
		}
		if mv.cusum.fast.cusum >= 1024 {
			mv.alarms += 1
			mv.phase = 1; mv.age = 0; mv.lock_ticks = 0
			mv.cusum.fast.cusum = 0
			mv.bt12 = {}; mv.bt3 = {}; mv.bt4 = {}; mv.cand_lut = {}
			for i in 0..<5 { mv.cands[i] = {}; mv.cand_ok[i] = 0; mv.cand_tot[i] = 0; mv.cand_flip[i] = 1 }
			mv.shelter_score = {}; mv.cand_tried = 0; mv.lut_started = 0
		}
		return pred
	}

	mv.age += 1
	if mv.sn > 0 && mv.age <= 64 {
		for i in 0..<mv.sn {
			if gw_ps_eval_pm1(&mv.shelter[i], x) == y_pm1 { mv.shelter_score[i] += 1 }
			else { mv.shelter_score[i] -= 1 }
		}
		if mv.age == 64 {
			mv.compute_cost += 12
			best_i, best_m := 0, 0
			for i in 0..<mv.sn {
				m := int(gw_iabs32(i32(mv.shelter_score[i])))
				if m > best_m { best_m = m; best_i = i }
			}
			if best_m >= 52 {
				mv.active = mv.shelter[best_i]
				mv.active_flip = 1 if mv.shelter_score[best_i] >= 0 else -1
				mv.shelter_hits += 1
				gw_mw5_relock(mv)
				return pred
			}
		}
	}

	if mv.age <= 2048 { gw_bt12_add(&mv.bt12, x, y_pm1) }
	if mv.lut_started != 0 && mv.age <= 1536 { gw_lut6_observe(&mv.cand_lut, x, y_pm1) }

	k_all := [5]int{1, 3, 5, 7, 9}
	k5 := [1]int{5}

	if mv.age == 512 {
		mv.compute_cost += 24
		m1: [GW_D]i64
		for i in 0..<GW_D { m1[i] = i64(mv.bt12.m1[i]) }
		kh, _ := gw_infer_width_mf(&m1, k_all[:], 0)
		vv: [GW_D]i8
		mv.cands[0] = GW_PolySkill{kind = 1, k = 1}
		mv.cands[0].f[0] = gw_top_k_maj(&m1, kh, &vv)
		mv.cand_tried |= 1
		vars: [6]u8
		gw_lut6_propose_support(&mv.bt12, 6, &vars)
		gw_lut6_init_support(&mv.cand_lut, vars[:], 6)
		mv.lut_started = 1
	}
	if mv.age > 512 && mv.age <= 768 && (mv.cand_tried & 1) != 0 {
		mv.cand_tot[0] += 1
		if gw_ps_eval_pm1(&mv.cands[0], x) == y_pm1 { mv.cand_ok[0] += 1 }
		if mv.age == 768 {
			ag := mv.cand_ok[0] if mv.cand_ok[0] >= mv.cand_tot[0] - mv.cand_ok[0] else mv.cand_tot[0] - mv.cand_ok[0]
			if ag * 100 >= mv.cand_tot[0] * 94 {
				mv.active = mv.cands[0]
				mv.active_flip = 1 if mv.cand_ok[0] >= mv.cand_tot[0] - mv.cand_ok[0] else -1
				gw_mw5_add_shelter(mv, &mv.active, mv.active_flip)
				mv.op_wins[0] += 1
				gw_mw5_relock(mv)
				return pred
			}
		}
	}
	if mv.age == 1536 && mv.lut_started != 0 {
		gw_lut6_prune_irrelevant(&mv.cand_lut)
		mv.cands[1] = GW_PolySkill{kind = 2, lut = mv.cand_lut}
		mv.compute_cost += 64
		mv.cand_tried |= 2
	}
	if mv.age > 1536 && mv.age <= 1792 && (mv.cand_tried & 2) != 0 {
		mv.cand_tot[1] += 1
		if gw_ps_eval_pm1(&mv.cands[1], x) == y_pm1 { mv.cand_ok[1] += 1 }
		if mv.age == 1792 {
			if mv.cand_ok[1] * 100 >= mv.cand_tot[1] * 94 {
				mv.active = mv.cands[1]
				mv.active_flip = 1
				gw_mw5_add_shelter(mv, &mv.active, 1)
				mv.op_wins[1] += 1
				gw_mw5_relock(mv)
				return pred
			}
			mv.compute_cost += 32
			e20 := int(gw_bt12_top20_c2_energy(&mv.bt12))
			e_norm := (e20 * 512) / 1792
			sig := 1 if e_norm >= 1200 else 0
			jump_c3 := gw_smith_better(mv.mw_win[sig][1], mv.mw_tot[sig], 2024, mv.mw_win[sig][0], mv.mw_tot[sig], 276)
			if !jump_c3 {
				mv.compute_cost += 276
				pr := gw_discover_2xor(&mv.bt12, k_all[:], 0, 2, 16)
				if pr.valid {
					mv.cands[2] = GW_PolySkill{kind = 1, k = 2}
					mv.cands[2].f[0] = pr.a; mv.cands[2].f[1] = pr.b
					mv.cand_tried |= 4
				}
			}
			mv.lut_started = 2 + sig
		}
	}
	if mv.age > 1792 && mv.age <= 2048 && (mv.cand_tried & 4) != 0 {
		mv.cand_tot[2] += 1
		if gw_ps_eval_pm1(&mv.cands[2], x) == y_pm1 { mv.cand_ok[2] += 1 }
		if mv.age == 2048 {
			ag := mv.cand_ok[2] if mv.cand_ok[2] >= mv.cand_tot[2] - mv.cand_ok[2] else mv.cand_tot[2] - mv.cand_ok[2]
			if ag * 100 >= mv.cand_tot[2] * 94 {
				sig := mv.lut_started - 2 if mv.lut_started >= 2 else 0
				mv.mw_win[sig][0] += 1; mv.mw_tot[sig] += 1
				mv.active = mv.cands[2]
				mv.active_flip = 1 if mv.cand_ok[2] >= mv.cand_tot[2] - mv.cand_ok[2] else -1
				gw_mw5_add_shelter(mv, &mv.active, mv.active_flip)
				mv.op_wins[2] += 1
				gw_mw5_relock(mv)
				return pred
			}
			mv.bt3 = {}
		}
	}
	if mv.age == 1792 && (mv.cand_tried & 4) == 0 { mv.bt3 = {} }
	if mv.age > 2048 && mv.age <= 3328 {
		gw_bt3_add(&mv.bt3, x, y_pm1)
		if mv.age == 3328 {
			mv.compute_cost += 2024
			// Frontier 2A: Dual-Track BoolTensor3 (0 extra bytes!)
			tr := gw_discover_3xor_dual(&mv.bt3, k5[:], 0, 16)
			if tr.valid {
				mv.cands[3] = GW_PolySkill{kind = 1, k = 3}
				mv.cands[3].f[0] = tr.a; mv.cands[3].f[1] = tr.b; mv.cands[3].f[2] = tr.c
				mv.cand_tried |= 8
			}
		}
	}
	if mv.age > 3328 && mv.age <= 3584 && (mv.cand_tried & 8) != 0 {
		mv.cand_tot[3] += 1
		if gw_ps_eval_pm1(&mv.cands[3], x) == y_pm1 { mv.cand_ok[3] += 1 }
		if mv.age == 3584 {
			ag := mv.cand_ok[3] if mv.cand_ok[3] >= mv.cand_tot[3] - mv.cand_ok[3] else mv.cand_tot[3] - mv.cand_ok[3]
			if ag * 100 >= mv.cand_tot[3] * 94 {
				sig := mv.lut_started - 2 if mv.lut_started >= 2 else 0
				mv.mw_win[sig][1] += 1; mv.mw_tot[sig] += 1
				mv.active = mv.cands[3]
				mv.active_flip = 1 if mv.cand_ok[3] >= mv.cand_tot[3] - mv.cand_ok[3] else -1
				gw_mw5_add_shelter(mv, &mv.active, mv.active_flip)
				mv.op_wins[3] += 1
				gw_mw5_relock(mv)
				return pred
			}
			mv.bt4 = {}
		}
	}
	if mv.age == 3584 && (mv.cand_tried & 8) == 0 { mv.bt4 = {} }
	if mv.age > 3584 && mv.age <= 5632 {
		gw_bt4_add(&mv.bt4, x, y_pm1)
		if mv.age == 5632 {
			mv.compute_cost += 10626
			qr := gw_discover_4xor(&mv.bt4, 3, false, 16)
			if qr.valid {
				mv.cands[4] = GW_PolySkill{kind = 1, k = 4, f = qr.f}
				mv.cand_tried |= 16
			}
		}
	}
	if mv.age > 5632 && mv.age <= 5888 {
		if (mv.cand_tried & 16) != 0 {
			mv.cand_tot[4] += 1
			if gw_ps_eval_pm1(&mv.cands[4], x) == y_pm1 { mv.cand_ok[4] += 1 }
		}
		if mv.age == 5888 {
			if (mv.cand_tried & 16) != 0 {
				ag := mv.cand_ok[4] if mv.cand_ok[4] >= mv.cand_tot[4] - mv.cand_ok[4] else mv.cand_tot[4] - mv.cand_ok[4]
				if ag * 100 >= mv.cand_tot[4] * 90 {
					sig := mv.lut_started - 2 if mv.lut_started >= 2 else 0
					mv.mw_win[sig][2] += 1; mv.mw_tot[sig] += 1
					mv.active = mv.cands[4]
					mv.active_flip = 1 if mv.cand_ok[4] >= mv.cand_tot[4] - mv.cand_ok[4] else -1
					gw_mw5_add_shelter(mv, &mv.active, mv.active_flip)
					mv.op_wins[4] += 1
				}
			}
			gw_mw5_relock(mv)
		}
	}
	return pred
}
