package broodmother

// ── BM-03 · The Mother's Loom — Exact 4^8 = 65,536 Census, MultiStride Epistasis & Pareto Brood ──
// Zero floats. Every single evaluation billed strictly inside eval_world_*.

BM3_Rival_Res :: struct {
	name:           string,
	mean_long_x10:  i64,
	opt_hits:       int,
	n_seeds:        int,
	mean_units_x10: i64,
}

BM3_World_Report :: struct {
	name:              string,
	opt_long:          i32,
	opt_theta:         [8]u8,
	short_peak:        i32,
	short_peak_theta:  [8]u8,
	short_peak_long:   i32,
	local_optima_cnt:  int,
	rivals:            [7]BM3_Rival_Res,
	naive_warper_sc:   i32, // populated on World C!
	naive_warper_used: u64,
	multi_warper_sc:   i32,
	multi_warper_used: u64,
}

BM3_Report :: struct {
	world_a:         BM3_World_Report,
	world_b:         BM3_World_Report,
	world_c:         BM3_World_Report,
	pareto_cnt:      int,
	pareto_archive:  [32]Pareto_Entry_32,
	explorer_idx:    int,
	conservator_idx: int,
	economist_idx:   int,
}

BM3_Eval_Out :: struct { long_sc, short_sc, comp, rent, rec: i32 }

bm3_eval_world_a :: proc "contextless" (th: [8]u8, calls: ^u64) -> BM3_Eval_Out {
	if calls != nil do calls^ += 1
	k0 := i32(th[0]); k1 := i32(th[1]); k2 := i32(th[2]); k3 := i32(th[3])
	k4 := i32(th[4]); k5 := i32(th[5]); k6 := i32(th[6]); k7 := i32(th[7])
	rent := 25*k0 + 35*k1 + 30*k2 + 40*k3 + 35*k4 + 20*k5 + 45*k6 + 50*k7
	short_gain := 140*k0 + 40*(3 - k2) + 80*k7 + 50*k4 - 20*k1 - 25*k3
	short_sc := short_gain - (rent / 2)

	h1: i32
	if k0 >= 2 && k1 >= 2 {
		if k0 == 2 && k1 == 2      { h1 = 560 }
		else if k0 == 2 && k1 == 3 { h1 = 520 }
		else if k0 == 3 && k1 == 2 { h1 = 480 }
		else                       { h1 = 500 }
	} else { h1 = -130*k0 - 100*k1 }

	h2: i32
	if k3 >= 2 && k4 >= 2 {
		if k3 == 2 && k4 == 3      { h2 = 380 }
		else if k3 == 2 && k4 == 2 { h2 = 310 }
		else                       { h2 = 290 }
	} else { h2 = -80*k3 - 90*k4 }

	interf: i32 = -360 if (k0 == 3 && k2 < 2) else (-120 if (k0 == 2 && k2 == 0) else 0)
	rec: i32    = 260  if (k2 == 2 && k5 == 2) else (140 if (k2 >= 1 && (k5 == 1 || k5 == 2)) else -60 * bm_iabs(k5 - 2))
	comp := 1000 + h1 + h2 + interf + rec
	return BM3_Eval_Out{comp - rent, short_sc, comp, rent, rec}
}

bm3_eval_world_b :: proc "contextless" (th: [8]u8, calls: ^u64) -> BM3_Eval_Out {
	if calls != nil do calls^ += 1
	k0 := i32(th[0]); k1 := i32(th[1]); k2 := i32(th[2]); k3 := i32(th[3])
	k4 := i32(th[4]); k5 := i32(th[5]); k6 := i32(th[6]); k7 := i32(th[7])
	rent := 30*k0 + 35*k1 + 25*k2 + 45*k3 + 40*k4 + 25*k5 + 30*k6 + 30*k7
	short_sc := 130*k0 + 110*k4 + 50*k3 - 30*k2 - (rent / 2)

	hb1: i32
	if k2 >= 2 && k5 >= 1 {
		if k2 == 3 && k5 == 1      { hb1 = 580 }
		else if k2 == 2 && k5 == 1 { hb1 = 460 }
		else                       { hb1 = 390 }
	} else { hb1 = -110*k2 - 120*k5 }

	hb2: i32
	if k6 >= 2 && k7 >= 2 {
		if k6 == 3 && k7 == 2      { hb2 = 520 }
		else if k6 == 2 && k7 == 2 { hb2 = 440 }
		else                       { hb2 = 410 }
	} else { hb2 = -100*k6 - 105*k7 }

	rec: i32 = 180 if k1 == 1 else -40 * bm_iabs(k1 - 1)
	comp := 1000 + hb1 + hb2 + rec
	return BM3_Eval_Out{comp - rent, short_sc, comp, rent, rec}
}

bm3_eval_world_c :: proc "contextless" (th: [8]u8, calls: ^u64) -> BM3_Eval_Out {
	if calls != nil do calls^ += 1
	k0 := i32(th[0]); k1 := i32(th[1]); k2 := i32(th[2]); k3 := i32(th[3])
	k4 := i32(th[4]); k5 := i32(th[5]); k6 := i32(th[6]); k7 := i32(th[7])
	rent := 25*k0 + 30*k1 + 25*k2 + 35*k3 + 30*k4 + 20*k5 + 25*k6 + 40*k7
	hc1: i32 = 620 if (k1 == 3 && k4 == 3) else (-90*k1 - 85*k4)
	hc2: i32 = 420 if (k2 == 0 && k6 == 3) else (-70*k6 if k2 > 0 else 0)
	rec: i32 = 160 if k5 == 2 else -30 * bm_iabs(k5 - 2)
	comp := 1000 + hc1 + hc2 + rec
	return BM3_Eval_Out{comp - rent, comp - (rent / 2), comp, rent, rec}
}

@(private)
eval_world_id :: #force_inline proc "contextless" (wid: int, th: [8]u8, calls: ^u64) -> BM3_Eval_Out {
	switch wid {
	case 0: return bm3_eval_world_a(th, calls)
	case 1: return bm3_eval_world_b(th, calls)
	case:   return bm3_eval_world_c(th, calls)
	}
}

// MultiStride Inward Warper (probes boundary 3 + midpoint 2, catches |Delta_ij| > 50!)
// Zero uncharged evals: EVERY call increments used_evals (and calls^)!
bm3_run_warper :: proc "contextless" (
	wid: int, multistride: bool, mother_th: [8]u8, budget_long: u64, seed: u64,
) -> (best_sc: i32, best_th: [8]u8, used_long: u64) {
	rng := bm_rng_init(seed)
	base: [8]u8
	f0 := eval_world_id(wid, base, &used_long).long_sc
	m_sc := eval_world_id(wid, mother_th, &used_long).long_sc
	best_sc = f0; best_th = base
	if m_sc > best_sc { best_sc = m_sc; best_th = mother_th }

	levels := [2]u8{3, 2}
	n_lv := 2 if multistride else 1
	lv_idx := [2]int{0, 1} if multistride else [2]int{1, 1}

	pair_mag: [8][8]i32
	coupled_k: [8]bool
	solo_max: [8]i32
	for i in 0..<8 do solo_max[i] = -1_000_000_000

	for li in 0..<n_lv {
		lv := levels[lv_idx[li]]
		solo: [8]i32
		for i in 0..<8 {
			if used_long >= budget_long do break
			t := base; t[i] = lv
			sc := eval_world_id(wid, t, &used_long).long_sc
			solo[i] = sc
			if sc > solo_max[i] do solo_max[i] = sc
			if sc > best_sc { best_sc = sc; best_th = t }
		}
		for i in 0..<8 {
			for j := i + 1; j < 8; j += 1 {
				if used_long >= budget_long do break
				t := base; t[i] = lv; t[j] = lv
				fij := eval_world_id(wid, t, &used_long).long_sc
				if fij > best_sc { best_sc = fij; best_th = t }
				dij := bm_iabs(fij - solo[i] - solo[j] + f0)
				if dij > 50 {
					if dij > pair_mag[i][j] do pair_mag[i][j] = dij
					coupled_k[i] = true; coupled_k[j] = true
				}
			}
		}
	}

	// Rank coupled pairs descending by |Delta_ij|
	pairs: [28][3]i32; pcnt := 0
	for i in 0..<8 {
		for j := i + 1; j < 8; j += 1 {
			if pair_mag[i][j] > 0 { pairs[pcnt] = {pair_mag[i][j], i32(i), i32(j)}; pcnt += 1 }
		}
	}
	for a in 0..<pcnt {
		for b := a + 1; b < pcnt; b += 1 {
			if pairs[b][0] > pairs[a][0] { pairs[a], pairs[b] = pairs[b], pairs[a] }
		}
	}

	work := best_th if multistride else base
	done_k: [8]bool
	for pi in 0..<pcnt {
		i := int(pairs[pi][1]); j := int(pairs[pi][2])
		if done_k[i] || done_k[j] do continue
		bp_sc: i32 = -1_000_000_000; bp0 := work[i]; bp1 := work[j]
		for vi in 0..<4 {
			for vj in 0..<4 {
				if used_long >= budget_long do break
				t := work; t[i] = u8(vi); t[j] = u8(vj)
				sc := eval_world_id(wid, t, &used_long).long_sc
				if sc > bp_sc { bp_sc = sc; bp0 = u8(vi); bp1 = u8(vj) }
				if sc > best_sc { best_sc = sc; best_th = t }
			}
		}
		work[i] = bp0; work[j] = bp1
		done_k[i] = true; done_k[j] = true
	}

	// Coordinate polish over all 8 knobs
	for i in 0..<8 {
		if used_long + 4 > budget_long do break
		bsc := eval_world_id(wid, work, &used_long).long_sc
		bv := work[i]
		for v in 0..<4 {
			if u8(v) == work[i] do continue
			t := work; t[i] = u8(v)
			sc := eval_world_id(wid, t, &used_long).long_sc
			if sc > bsc { bsc = sc; bv = u8(v) }
			if sc > best_sc { best_sc = sc; best_th = t }
		}
		work[i] = bv
	}

	// Remaining budget: joint 2-knob polish on active/coupled subspace (catches 3-way k0,k2,k5!)
	active: [8]int; acnt := 0
	for i in 0..<8 {
		if coupled_k[i] || work[i] > 0 || solo_max[i] >= f0 { active[acnt] = i; acnt += 1 }
	}
	if acnt < 2 { acnt = 8; for i in 0..<8 do active[i] = i }
	for used_long < budget_long {
		ai := active[bm_rng_range(&rng, acnt)]
		aj := active[bm_rng_range(&rng, acnt)]
		for aj == ai { aj = active[bm_rng_range(&rng, acnt)] }
		t := work
		t[ai] = u8(bm_rng_range(&rng, 4))
		t[aj] = u8(bm_rng_range(&rng, 4))
		sc := eval_world_id(wid, t, &used_long).long_sc
		if sc > best_sc { best_sc = sc; best_th = t; work = t }
	}
	return best_sc, best_th, used_long
}

@(private)
run_world_crucible :: proc "contextless" (wid: int, name: string, mother_th: [8]u8, long_buf: ^[65536]i32, short_buf: ^[65536]i32) -> (rep: BM3_World_Report) {
	rep.name = name
	dummy: u64 = 0
	opt_l: i32 = -1_000_000_000; opt_th: [8]u8
	opt_s: i32 = -1_000_000_000; opt_sth: [8]u8
	for code in 0..<65536 {
		th: [8]u8; bm_unpack_theta(u32(code), th[:])
		ev := eval_world_id(wid, th, &dummy)
		long_buf[code] = ev.long_sc
		short_buf[code] = ev.short_sc
		if ev.long_sc > opt_l { opt_l = ev.long_sc; opt_th = th }
		if ev.short_sc > opt_s { opt_s = ev.short_sc; opt_sth = th }
	}
	rep.opt_long = opt_l
	rep.opt_theta = opt_th
	rep.short_peak = opt_s
	rep.short_peak_theta = opt_sth
	rep.short_peak_long = long_buf[bm_pack_th8(opt_sth)]

	// Count strict 1-coordinate local optima
	loc := 0
	for code in 0..<65536 {
		ls := long_buf[code]
		th: [8]u8; bm_unpack_theta(u32(code), th[:])
		is_loc := true
		for i in 0..<8 {
			ov := th[i]
			for nv in 0..<4 {
				if u8(nv) == ov do continue
				th[i] = u8(nv)
				if long_buf[bm_pack_th8(th)] > ls { is_loc = false; break }
			}
			th[i] = ov
			if !is_loc do break
		}
		if is_loc do loc += 1
	}
	rep.local_optima_cnt = loc

	names := [7]string{
		"1_Frozen_Mother", "2_Random_Brood", "3_Single_Hillclimber",
		"4_Population_Search", "5_Jester_ShortOnly", "6_Dev_Brood_Long",
		"7_MultiStride_Inward_Warper",
	}
	N_SEEDS :: 32
	B_UNITS :: 1024
	sum_sc: [7]i64
	hits: [7]int
	sum_u: [7]i64

	for s in 0..<N_SEEDS {
		rng := bm_rng_init(90000 + u64(s))
		m_sc := long_buf[bm_pack_th8(mother_th)]
		// 1. Frozen Mother
		sum_sc[0] += i64(m_sc); if m_sc == opt_l { hits[0] += 1 }; sum_u[0] += 4

		// 2. Random Brood (256 uniform long evals)
		br := m_sc
		for _ in 0..<(B_UNITS / 4) {
			sc := long_buf[bm_rng_range(&rng, 65536)]
			if sc > br do br = sc
		}
		sum_sc[1] += i64(br); if br == opt_l { hits[1] += 1 }; sum_u[1] += B_UNITS

		// 3. Single Hillclimber + random restarts
		used := 4; bh := m_sc; cur := mother_th; csc := m_sc
		for used + 4 <= B_UNITS {
			imp := false
			ord := [8]int{0, 1, 2, 3, 4, 5, 6, 7}
			for i := 7; i > 0; i -= 1 { j := bm_rng_range(&rng, i+1); ord[i], ord[j] = ord[j], ord[i] }
			for oi in 0..<8 {
				i := ord[oi]; ov := cur[i]; bv := ov; bvs := csc
				for nv in 0..<4 {
					if u8(nv) == ov do continue
					if used + 4 > B_UNITS do break
					cur[i] = u8(nv); sc := long_buf[bm_pack_th8(cur)]; used += 4
					if sc > bvs { bvs = sc; bv = u8(nv) }
				}
				cur[i] = bv
				if bvs > csc { csc = bvs; imp = true; if csc > bh do bh = csc }
			}
			if !imp {
				if used + 4 > B_UNITS do break
				bm_unpack_theta(u32(bm_rng_range(&rng, 65536)), cur[:])
				csc = long_buf[bm_pack_th8(cur)]; used += 4
				if csc > bh do bh = csc
			}
		}
		sum_sc[2] += i64(bh); if bh == opt_l { hits[2] += 1 }; sum_u[2] += i64(used)

		// 4. Population Search (7-child evolutionary tournament)
		pop: [7][8]u8; psc: [7]i32
		pop[0] = mother_th; psc[0] = long_buf[bm_pack_th8(pop[0])]
		bp := psc[0]
		for k in 1..<7 {
			bm_unpack_theta(u32(bm_rng_range(&rng, 65536)), pop[k][:])
			psc[k] = long_buf[bm_pack_th8(pop[k])]
			if psc[k] > bp do bp = psc[k]
		}
		used = 28
		for used + 28 <= B_UNITS {
			idx := [7]int{0, 1, 2, 3, 4, 5, 6}
			for a in 0..<7 { for b := a+1; b < 7; b += 1 { if psc[idx[b]] > psc[idx[a]] { idx[a], idx[b] = idx[b], idx[a] } } }
			e0 := pop[idx[0]]; e1 := pop[idx[1]]
			pop[0] = e0; pop[1] = e1
			for c in 0..<5 {
				ch := e0
				if c < 3 {
					for k in 0..<8 { if bm_rng_range(&rng, 2) == 1 do ch[k] = e1[k] }
					nmut := 1 + bm_rng_range(&rng, 2)
					for _ in 0..<nmut { ch[bm_rng_range(&rng, 8)] = u8(bm_rng_range(&rng, 4)) }
				} else {
					for _ in 0..<3 { ch[bm_rng_range(&rng, 8)] = u8(bm_rng_range(&rng, 4)) }
				}
				pop[2 + c] = ch
			}
			for k in 0..<7 { psc[k] = long_buf[bm_pack_th8(pop[k])]; if psc[k] > bp do bp = psc[k] }
			used += 28
		}
		sum_sc[3] += i64(bp); if bp == opt_l { hits[3] += 1 }; sum_u[3] += i64(used)

		// 5. Jester Short-Horizon ONLY (1,020 short evals -> deploy winner to long!)
		bsh := short_buf[bm_pack_th8(mother_th)]; bsh_c := bm_pack_th8(mother_th)
		for _ in 0..<(B_UNITS - 4) {
			c := u32(bm_rng_range(&rng, 65536))
			if short_buf[c] > bsh { bsh = short_buf[c]; bsh_c = c }
		}
		jl := long_buf[bsh_c]
		sum_sc[4] += i64(jl); if jl == opt_l { hits[4] += 1 }; sum_u[4] += B_UNITS

		// 6. Dev Brood Long (7-child coupled brood + E7 surprise)
		cm := mother_th; bd := m_sc; used = 4
		for used + 28 <= B_UNITS {
			brood: [7][8]u8; brood[0] = cm
			for k in 1..<6 {
				ch := cm
				ka := bm_rng_range(&rng, 8); kb := (ka + 1 + bm_rng_range(&rng, 7)) % 8
				ch[ka] = u8(bm_rng_range(&rng, 4)); ch[kb] = u8(bm_rng_range(&rng, 4))
				brood[k] = ch
			}
			bm_unpack_theta(u32(bm_rng_range(&rng, 65536)), brood[6][:])
			bi := 0; bbs := long_buf[bm_pack_th8(brood[0])]
			for k in 1..<7 {
				sc := long_buf[bm_pack_th8(brood[k])]
				if sc > bbs { bbs = sc; bi = k }
			}
			used += 28
			if bbs > bd { bd = bbs; cm = brood[bi] }
		}
		sum_sc[5] += i64(bd); if bd == opt_l { hits[5] += 1 }; sum_u[5] += i64(used)

		// 7. MultiStride Inward Warper (strictly billed inside bm3_run_warper!)
		ws, _, wu := bm3_run_warper(wid, true, mother_th, B_UNITS / 4, 95000 + u64(s))
		sum_sc[6] += i64(ws); if ws == opt_l { hits[6] += 1 }; sum_u[6] += i64(wu * 4)
	}

	for r in 0..<7 {
		rep.rivals[r] = BM3_Rival_Res{
			name = names[r],
			mean_long_x10 = (sum_sc[r] * 10) / N_SEEDS,
			opt_hits = hits[r],
			n_seeds = N_SEEDS,
			mean_units_x10 = (sum_u[r] * 10) / N_SEEDS,
		}
	}
	ns, _, nu := bm3_run_warper(wid, false, mother_th, B_UNITS / 4, 1)
	ms, _, mu := bm3_run_warper(wid, true,  mother_th, B_UNITS / 4, 1)
	rep.naive_warper_sc = ns; rep.naive_warper_used = nu
	rep.multi_warper_sc = ms; rep.multi_warper_used = mu
	return rep
}

// Build bounded 3-objective Pareto archive over World A: (competence, recovery, -metabolic_rent)
bm3_build_pareto :: proc "contextless" (rep: ^BM3_Report) {
	dummy: u64 = 0
	// Pick non-dominated extremes + balanced frontier points across a deterministic structured sample
	best_exp := Pareto_Entry_32{competence = -1_000_000} // max competence (Explorer!)
	best_con := Pareto_Entry_32{recovery = -1_000_000}   // max recovery, low rent (Conservator!)
	best_eco := Pareto_Entry_32{metabolic_rent = 1_000_000} // min rent, >= 950 long (Economist!)

	for code in 0..<65536 {
		th: [8]u8; bm_unpack_theta(u32(code), th[:])
		ev := bm3_eval_world_a(th, &dummy)
		e := Pareto_Entry_32{
			theta_packed = u32(code),
			competence = ev.comp,
			recovery = ev.rec,
			metabolic_rent = ev.rent,
			short_score = ev.short_sc,
			long_score = ev.long_sc,
			seed_tag = 0xA001,
		}
		if ev.comp > best_exp.competence || (ev.comp == best_exp.competence && ev.rent < best_exp.metabolic_rent) {
			best_exp = e; best_exp.flags = 1
		}
		if ev.rec > best_con.recovery || (ev.rec == best_con.recovery && ev.long_sc > best_con.long_score) {
			best_con = e; best_con.flags = 2
		}
		if ev.long_sc >= 1000 && (ev.rent < best_eco.metabolic_rent || (ev.rent == best_eco.metabolic_rent && ev.long_sc > best_eco.long_score)) {
			best_eco = e; best_eco.flags = 4
		}
	}
	rep.pareto_archive[0] = best_exp; rep.explorer_idx = 0
	rep.pareto_archive[1] = best_con; rep.conservator_idx = 1
	rep.pareto_archive[2] = best_eco; rep.economist_idx = 2
	rep.pareto_cnt = 3

	// Add up to 13 additional non-dominated long_score Pareto points sampled cleanly across strata
	for code := 0; code < 65536 && rep.pareto_cnt < 16; code += 193 {
		th: [8]u8; bm_unpack_theta(u32(code), th[:])
		ev := bm3_eval_world_a(th, &dummy)
		if ev.long_sc < 1200 do continue
		dom := false
		for pi in 0..<rep.pareto_cnt {
			p := rep.pareto_archive[pi]
			if p.competence >= ev.comp && p.recovery >= ev.rec && p.metabolic_rent <= ev.rent {
				dom = true; break
			}
		}
		if !dom {
			rep.pareto_archive[rep.pareto_cnt] = Pareto_Entry_32{
				theta_packed = u32(code), competence = ev.comp, recovery = ev.rec,
				metabolic_rent = ev.rent, short_score = ev.short_sc, long_score = ev.long_sc,
				flags = 8, seed_tag = 0xA001,
			}
			rep.pareto_cnt += 1
		}
	}
}

bm3_run_all :: proc "contextless" (long_buf: ^[65536]i32, short_buf: ^[65536]i32) -> (rep: BM3_Report) {
	neutral := [8]u8{1, 1, 1, 1, 1, 1, 1, 1}
	rep.world_a = run_world_crucible(0, "WORLD_A", neutral, long_buf, short_buf)
	rep.world_b = run_world_crucible(1, "UNFAMILIAR_WORLD_B", rep.world_a.opt_theta, long_buf, short_buf)
	rep.world_c = run_world_crucible(2, "ADVERSARIAL_WORLD_C", neutral, long_buf, short_buf)
	bm3_build_pareto(&rep)
	return rep
}
