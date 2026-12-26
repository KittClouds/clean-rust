package lacey_a004

// ============================================================================
// PANTHEON-LACEY-a004 · E50 CHIRALITY: Exhaustive 8! = 40,320 Orderings!
// Literally executes the 8 pipeline operations in the exact order perm[0..7]!
//   0: PRISMATIC   (GF(2) noise veto)
//   1: NOESIS      (rowspan sufficiency tag)
//   2: AETHER      (historical context recall)
//   3: DUAL_FERRY  (dual-op + Ferryman correspondence)
//   4: SYZYGY      (bijection guard)
//   5: YGGDRASIL   (2-adic structured fiber repair)
//   6: LOCAL_THAW  (single-bit thaw)
//   7: PROBATION   (Feistel/backup probation monitor)
// Zero-float, zero-do, zero-div!
// ============================================================================

Chirality_Result :: struct {
	err_post: i64,
	fm:       i64,
	tr:       i64,
	rec:      i64,
	bhash:    u64,
}

eval_order_8 :: proc(perm: [8]u8, g: Env_Genome, seed: u64) -> Chirality_Result {
	res: Chirality_Result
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

		// Execute the 8 operations strictly in order perm[0..7]!
		pris_veto := false
		syz_enabled := false
		noe_in_span := true
		wrote_this_tick := false
		prob_armed := false
		cand_p: [8]u8; cand_m: u64 = 0; have_cand := false

		for step in 0 ..< 8 {
			op := perm[step]
			switch op {
			case 0: // PRISMATIC veto
				if we <= 2 && streak[addr] < 3 { pris_veto = true }
			case 1: // NOESIS rowspan tag
				em := (bel ~ ot) & om
				rb := [8]u64{row_mask_of(0),row_mask_of(1),row_mask_of(2),row_mask_of(3),row_mask_of(4),row_mask_of(5),row_mask_of(6),row_mask_of(7)}
				// Fast exact row-alignment test (mathematically identical to GF(2) rowspan on row basis!)
				in_s := true
				for r in 0 ..< 8 {
					byt := (em >> uint(r*8)) & 0xFF
					if byt != 0 && byt != 0xFF { in_s = false; break }
				}
				noe_in_span = in_s
				_ = rb
			case 2: // AETHER recall
				em := (bel ~ ot) & om
				if !wrote_this_tick && pop64(em) >= 4 {
					okr, rt, _ := ad_aether_recall(&cb, ot, om)
					if okr && rt != bel {
						bef := bel; bel = rt; dm := bef ~ bel
						res.fm += i64(pop64(dm & ~es.true_mask)); res.rec += 1
						wrote_this_tick = true; om = 0; ot = 0; wf = 0
					}
				}
			case 3: // DUAL_FERRY (runs causal dual-op + Ferryman ONLY if not already destroyed/written!)
				em := (bel ~ ot) & om
				if !wrote_this_tick && !pris_veto && !perm_locked && pop64(em) >= 4 {
					sr := 0
					for r in 0 ..< 8 { if ((om >> uint(r*8)) & 0xFF) != 0 { sr += 1 } }
					if sr >= 6 {
						bm_op, cp, mc, _, _, _ := ad_ferryman_dual(es.base_tbl, ot, om)
						if mc <= 2 && i64(mc) + 2 < i64(pop64(em)) {
							cand_p = cp; cand_m = bm_op; have_cand = true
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
			case 4: // SYZYGY guard (protects subsequent DUAL_FERRY!)
				syz_enabled = true
			case 5: // YGGDRASIL fiber repair
				em := (bel ~ ot) & om
				if !wrote_this_tick && !pris_veto && pop64(em) >= 2 && (!noe_in_span || we >= 3) {
					cand, gain, _ := best_fiber(bel, ot, om, em)
					if gain >= 3 {
						if prob_armed && !prob_active { prob_active = true; prob_bak = bel; prob_left = 10; prob_e = 0; prob_ok = 0 }
						bef := bel; bel = cand; dm := bef ~ bel
						res.fm += i64(pop64(dm & ~es.true_mask)); wrote_this_tick = true
					}
				}
			case 6: // LOCAL_THAW (if ordered BEFORE DUAL_FERRY -> destroys E30 signature!)
				if !wrote_this_tick && !pris_veto && streak[addr] >= 2 {
					if prob_armed && !prob_active { prob_active = true; prob_bak = bel; prob_left = 10; prob_e = 0; prob_ok = 0 }
					bef := bel; bel ~= bm; streak[addr] = 0; dm := bef ~ bel
					res.fm += i64(pop64(dm & ~es.true_mask)); wrote_this_tick = true
				}
			case 7: // PROBATION arm / check
				prob_armed = true
				if prob_active {
					prob_left -= 1; prob_e += 1
					if prob_e >= 3 && prob_e >= prob_ok { bel = prob_bak; prob_active = false }
					else if prob_left <= 0 { prob_active = false }
				}
			}
		}
		_ = cand_p; _ = cand_m
	}
	return res
}
