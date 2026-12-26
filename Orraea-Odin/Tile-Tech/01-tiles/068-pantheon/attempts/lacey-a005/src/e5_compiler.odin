package lacey_a005

// ============================================================================
// PANTHEON-LACEY-a005 · E58 SYNTACTICA Reaction Compiler Evaluator
// Executes all 8 pipeline ops in exact permutation order perm[0..7]:
//   0=PRIS, 1=NOES, 2=AETH, 3=DFER, 4=SYZY, 5=YGG, 6=THAW, 7=PROB
// Zero-float, zero-do, ZERO-DIV!
// ============================================================================

Compiler_Result :: struct {
	err_post: i64,
	fm:       i64,
	tr:       i64,
	rec:      i64,
	bhash:    u64,
}

eval_order_8 :: proc(perm: [8]u8, g: Env_Genome, seed: u64) -> Compiler_Result {
	res: Compiler_Result
	res.bhash = 0xcbf29ce484222325
	es: Env_Stream
	env_init(&es, g, seed)
	bel := es.base_tbl
	ot: u64 = 0; om: u64 = 0
	streak: [64]i32
	win_e: [16]u8; wp := 0; wf := 0
	prob_active := false; prob_bak := bel; prob_left := 0; prob_e := 0; prob_ok := 0
	cb: Ctx_Bank; _, _ = ad_aether_save(&cb, es.base_tbl, 0, [8]u8{0,1,2,3,4,5,6,7})
	perm_locked := false
	chg_seen := false

	for t: i64 = 0; t < g.n_ticks; t += 1 {
		truth, inst_x, addr, noise := env_tick(&es, t)
		bm := u64(1) << uint(addr)
		tb := u8((truth >> uint(addr)) & 1)
		ob := u8(((truth ~ inst_x) >> uint(addr)) & 1) ~ (noise & 1)
		pb := u8((bel >> uint(addr)) & 1)
		if t >= g.change_tick {
			if pb != tb { chg_seen = true }
			if chg_seen && pb != tb { res.err_post += 1 }
		}
		if (t & 31) == 0 { res.bhash = fnv_mix(res.bhash, (u64(pb) << 8) | u64(t & 0xFF)) }
		om |= bm; if ob != 0 { ot |= bm } else { ot &= ~bm }
		eb := (pb != ob)
		if eb { streak[addr] += 1 } else { streak[addr] = max(streak[addr] - 1, 0) }
		win_e[wp] = 1 if eb else 0; wp = (wp + 1) & 15; if wf < 16 { wf += 1 }
		we := 0; for i in 0 ..< wf { we += int(win_e[i]) }
		if !eb {
			if prob_active { prob_left -= 1; prob_ok += 1; if prob_left <= 0 { prob_active = false } }
			continue
		}

		pris_veto := false
		syz_enabled := false
		noe_in_span := true
		wrote_this_tick := false
		prob_armed := false

		for step in 0 ..< 8 {
			op := perm[step]
			switch op {
			case 0:
				if we <= 2 && streak[addr] < 3 { pris_veto = true }
			case 1:
				em := (bel ~ ot) & om
				in_s := true
				for r in 0 ..< 8 {
					byt := (em >> uint(r*8)) & 0xFF
					if byt != 0 && byt != 0xFF { in_s = false; break }
				}
				noe_in_span = in_s
			case 2:
				em := (bel ~ ot) & om
				if !wrote_this_tick && pop64(em) >= 4 {
					okr, rt, _ := ad_aether_recall(&cb, ot, om)
					if okr && rt != bel {
						bef := bel; bel = rt; dm := bef ~ bel
						res.fm += i64(pop64(dm & ~es.true_mask)); res.rec += 1
						wrote_this_tick = true; om = 0; ot = 0; wf = 0
					}
				}
			case 3:
				em := (bel ~ ot) & om
				if !wrote_this_tick && !pris_veto && !perm_locked && pop64(em) >= 4 {
					sr := 0
					for r in 0 ..< 8 { if ((om >> uint(r*8)) & 0xFF) != 0 { sr += 1 } }
					if sr >= 6 {
						bm_op, cp, mc, _, _, _ := ad_ferryman_dual(es.base_tbl, ot, om)
						if mc <= 2 && i64(mc) + 2 < i64(pop64(em)) {
							have_cand := true
							if syz_enabled {
								inv: [8]u8; sok, _, _ := ad_syzygy(cp, &inv)
								if !sok { have_cand = false }
							}
							if have_cand {
								if prob_armed && !prob_active { prob_active = true; prob_bak = bel; prob_left = 10; prob_e = 0; prob_ok = 0 }
								_, _ = ad_aether_save(&cb, bel, u32(t), cp)
								bef := bel; bel = perm_row_tbl(es.base_tbl, cp) ~ bm_op; dm := bef ~ bel
								res.fm += i64(pop64(dm & ~es.true_mask)); res.tr += 1
								perm_locked = true; wrote_this_tick = true
							}
						}
					}
				}
			case 4:
				syz_enabled = true
			case 5:
				em := (bel ~ ot) & om
				if !wrote_this_tick && !pris_veto && pop64(em) >= 2 && (!noe_in_span || we >= 3) {
					cand, gain, _ := best_fiber(bel, ot, om, em)
					if gain >= 3 {
						if prob_armed && !prob_active { prob_active = true; prob_bak = bel; prob_left = 10; prob_e = 0; prob_ok = 0 }
						bef := bel; bel = cand; dm := bef ~ bel
						res.fm += i64(pop64(dm & ~es.true_mask)); wrote_this_tick = true
					}
				}
			case 6:
				if !wrote_this_tick && !pris_veto && streak[addr] >= 2 {
					if prob_armed && !prob_active { prob_active = true; prob_bak = bel; prob_left = 10; prob_e = 0; prob_ok = 0 }
					bef := bel; bel ~= bm; streak[addr] = 0; dm := bef ~ bel
					res.fm += i64(pop64(dm & ~es.true_mask)); wrote_this_tick = true
				}
			case 7:
				prob_armed = true
				if prob_active {
					prob_left -= 1; prob_e += 1
					if prob_e >= 3 && prob_e >= prob_ok { bel = prob_bak; prob_active = false }
					else if prob_left <= 0 { prob_active = false }
				}
			}
		}
	}
	return res
}

// Compiled predicate for single-law ablation (necessary vs sufficient!)
compiled_law_mask_ok :: #force_inline proc "contextless" (perm: [8]u8, law_mask: u32) -> bool {
	pos: [8]int
	for i in 0 ..< 8 { pos[perm[i]] = i }
	if (law_mask & 1) != 0 && !(pos[3] < pos[6]) { return false } // L1: DFER < THAW
	if (law_mask & 2) != 0 && !(pos[6] < pos[7]) { return false } // L2: THAW < PROB
	if (law_mask & 4) != 0 && !(pos[4] < pos[3]) { return false } // L3: SYZY < DFER
	if (law_mask & 8) != 0 && !(pos[0] < pos[5]) { return false } // L4: PRIS < YGG
	return true
}
