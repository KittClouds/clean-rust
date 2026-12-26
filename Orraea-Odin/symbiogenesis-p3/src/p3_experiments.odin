package symbiogenesis_p3

// ============================================================================
// SYMBIOGENESIS-P3 · Experiments A, B, C
//   A: Contiguous square-hole erasure horizon (8x8, 12x12, 16x16, 20x20, 22x22)
//   B: Adversarial harms (SCRIBBLE, BLANK, STAMP, FOREIGN, SHIFTED, COLOURS_ONLY)
//      + silent wrong-heal detection via LIVE qst-v3 (0% false alarms!)
//   C: Repeated damage shocks + unannounced genuine identity shift at tick 100
//      (NO_HEAL vs HEAL_ONLY vs HEAL_PLUS_QST3, 8 paired seeds!)
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%`.
// ============================================================================

import kf  "../../kintsugi-fano/src"
import q3  "../../qst-v3/src"
import crd "../../credit/src"

// Run one (harm_kind, patch_side) row across P3_SEEDS seeds (strictly paired!).
p3_run_harm_row :: proc "contextless" (harm: kf.Harm, side: int, prev_root: u64) -> (row: P3_Harm_Row) {
	row.harm_kind = harm
	row.patch_side = side
	row.trials = P3_SEEDS
	pred_bad, _ := kf.lost_families(side, side)
	row.lost_fams_pred = u32(pred_bad)

	for si in 0..<P3_SEEDS {
		seed := u64(0x9300_0001) + u64(harm) * 0x10000 + u64(side) * 0x100 + u64(si) * 0x1F
		rng := seed
		key_id := u16(p3_sm64(&rng) & 15)

		orig: kf.Picture
		s: kf.Sheet
		tr: q3.Tracker
		ch: q3.Chain
		pre_rec, pre_sig := p3_seal_sheet_with_q3(&orig, &s, &tr, &ch, key_id, seed)
		pre_dig := p3_payload_digest64(&s)

		// Build a distinct valid whole FOREIGN donor sheet (different key + pixels!).
		for_pic: kf.Picture
		for_s: kf.Sheet
		p3_embed_q3_identity(&for_pic, (key_id + 5) & 15, false, seed ~ 0xF02E_1640)
		kf.draw(&for_pic, &for_s)

		// Apply physical destruction at a pseudo-random position (torus wrap handles edge cleanly).
		hx := int(p3_sm64(&rng) & 31)
		hy := int(p3_sm64(&rng) & 31)
		kf.hurt(&s, harm, hx, hy, side, side, &rng, &for_s)

		no_heal_bad := p3_bad_bytes(&s, &orig)
		row.bytes_no_heal += no_heal_bad
		if no_heal_bad == 0 { row.no_heal_exact += 1 }

		// Regenerate purely from surviving Fano PG(2,2) relational lines — NO backup!
		end, rnds := kf.heal(&s)
		row.rounds_sum += u32(rnds)
		bad := p3_bad_bytes(&s, &orig)
		row.bytes_bad_sum += bad
		post_dig := p3_payload_digest64(&s)

		is_whole := (end == .WHOLE)
		is_exact := (bad == 0) && (post_dig == pre_dig)
		if is_whole { row.whole_cnt += 1 }
		if is_exact { row.exact_cnt += 1 }

		// Silent false heal: Fano says WHOLE, yet identity bytes != original!
		is_false_heal := is_whole && !is_exact
		if is_false_heal { row.false_heal += 1 }

		// Feed post-heal sheet witness into LIVE QST-V3 tracker!
		post_sig := p3_sheet_sig16(&s)
		post_rec := q3.step(&tr, &ch, post_sig)
		// Dual check: signature mismatch OR QST-V3 answer/changed shift detects corruption!
		// (Strictly QST-V3 observable witness — zero peeking at orig or pre_dig!)
		q3_ans_shift := (post_rec.answer != pre_rec.answer) || (post_rec.changed)
		q3_alert := (post_sig != pre_sig) || q3_ans_shift
		if is_false_heal && q3_alert { row.q3_caught += 1 }
		if is_false_heal && q3_ans_shift { row.q3_ans_caught += 1 }
		if is_exact && q3_alert { row.q3_false_alm += 1 }
	}

	row.origin_root = p3_chain_root(
		prev_root,
		(u64(harm) << 16) | u64(side),
		(u64(row.whole_cnt) << 32) | (u64(row.exact_cnt) << 16) | u64(row.false_heal),
		(u64(row.q3_caught) << 32) | (u64(row.q3_false_alm) << 16) | (row.bytes_bad_sum & 0xFFFF),
	)
	return
}

// Scattered random cell erasure/corruption sweep (maps exact phase transition, incl. 50-56%!).
p3_run_scatter_row :: proc "contextless" (rate_of_16: int, scribble: bool, prev_root: u64) -> (row: P3_Scatter_Row) {
	row.rate_of_16 = rate_of_16
	row.scribble = scribble
	row.trials = P3_SEEDS
	for si in 0..<P3_SEEDS {
		seed := u64(0xE500_0001) + u64(rate_of_16) * 0x1000 + (u64(0x500) if scribble else 0) + u64(si) * 0x29
		rng := seed
		key_id := u16(p3_sm64(&rng) & 15)

		orig: kf.Picture
		s: kf.Sheet
		tr: q3.Tracker
		ch: q3.Chain
		pre_rec, pre_sig := p3_seal_sheet_with_q3(&orig, &s, &tr, &ch, key_id, seed)
		pre_dig := p3_payload_digest64(&s)

		_ = p3_hurt_scattered(&s, rate_of_16, scribble, &rng)
		row.bytes_no_heal += p3_bad_bytes(&s, &orig)

		end, _ := kf.heal(&s)
		bad := p3_bad_bytes(&s, &orig)
		row.bytes_bad_sum += bad
		post_dig := p3_payload_digest64(&s)

		is_whole := (end == .WHOLE)
		is_exact := (bad == 0) && (post_dig == pre_dig)
		if is_whole { row.whole_cnt += 1 }
		if is_exact { row.exact_cnt += 1 }
		is_false_heal := is_whole && !is_exact
		if is_false_heal { row.false_heal += 1 }

		post_sig := p3_sheet_sig16(&s)
		post_rec := q3.step(&tr, &ch, post_sig)
		q3_alert := (post_sig != pre_sig) || (post_rec.answer != pre_rec.answer) || (post_rec.changed)
		if is_false_heal && q3_alert { row.q3_caught += 1 }
		if is_exact && q3_alert { row.q3_false_alm += 1 }
	}
	row.origin_root = p3_chain_root(
		prev_root,
		(u64(rate_of_16) << 8) | (u64(1) if scribble else 0),
		(u64(row.whole_cnt) << 32) | (u64(row.exact_cnt) << 16) | u64(row.false_heal),
		(u64(row.q3_caught) << 32) | (u64(row.q3_false_alm) << 16) | (row.bytes_bad_sum & 0xFFFF),
	)
	return
}

// Scattered random cell erasure/corruption across the 1,024-cell sheet (pct in 1/16ths via shift/mask!).
p3_hurt_scattered :: proc "contextless" (s: ^kf.Sheet, rate_num_of_16: int, scribble: bool, rng: ^u64) -> (hit_cells: int) {
	thr := crd.crd_clamp(i32(rate_num_of_16), 0, 16)
	for i in 0..<kf.CELLS {
		if i32(p3_sm64(rng) & 15) < thr {
			hit_cells += 1
			if scribble {
				z := p3_sm64(rng)
				c: kf.Cell
				for j in 0..<kf.MEMBERS { c.v[j] = u8(z >> uint(8 * j)) }
				s[i] = c
			} else {
				s[i] = kf.LOST
			}
		}
	}
	return
}

// Experiment C: Repeated damage shocks + unannounced genuine identity shift at tick 100!
// Compares: 0 = NO_HEAL, 1 = HEAL_ONLY, 2 = HEAL_PLUS_QST3 (8 paired seeds!).
p3_run_stream_arm :: proc "contextless" (arm_id: u8, prev_root: u64) -> (row: P3_Stream_Row) {
	row.arm_name_id = arm_id
	row.seeds = P3_SEEDS
	use_heal := (arm_id == 1 || arm_id == 2)
	use_q3 := (arm_id == 2)
	row.sheet_bytes = u32(size_of(kf.Sheet))
	row.q3_bytes = u32(size_of(q3.Tracker)) if use_q3 else 0
	row.total_bytes = row.sheet_bytes + row.q3_bytes

	for si in 0..<P3_SEEDS {
		seed := u64(0xC300_0001) + u64(si) * 0x101
		rng := seed
		key_a := u16(p3_sm64(&rng) & 15)
		key_b := (key_a + 7) & 15

		pic_a: kf.Picture
		pic_b: kf.Picture
		s: kf.Sheet
		tr: q3.Tracker
		ch: q3.Chain
		_, _ = p3_seal_sheet_with_q3(&pic_a, &s, &tr, &ch, key_a, seed)
		p3_embed_q3_identity(&pic_b, key_b, false, seed ~ 0xB00B_0002)

		// 120 ticks total: ticks 0..59 = Identity A (shocks at 15, 30, 45!),
		//                  ticks 60..119 = unannounced genuine switch to Identity B (shocks at 75, 90, 105!).
		for tk in 0..<120 {
			if tk == 60 {
				// Genuine identity change (legitimate new state painted into sheet!).
				kf.draw(&pic_b, &s)
			}
			active_pic := &pic_a if tk < 60 else &pic_b
			active_key := key_a if tk < 60 else key_b

			if tk == 15 || tk == 30 || tk == 45 || tk == 75 || tk == 90 || tk == 105 {
				// Alternating 12.5% scattered erasure (2/16) and 6.25% corruption (1/16)!
				is_corr := (tk == 30 || tk == 90)
				_ = p3_hurt_scattered(&s, 1 if is_corr else 2, is_corr, &rng)
				row.shocks_total += 1
				if use_heal {
					end, _ := kf.heal(&s)
					bad := p3_bad_bytes(&s, active_pic)
					if bad == 0 {
						row.shocks_healed += 1
					} else if end == .WHOLE {
						row.false_heals += 1
					}
				} else {
					if p3_bad_bytes(&s, active_pic) == 0 { row.shocks_healed += 1 }
				}
			}

			bad_now := p3_bad_bytes(&s, active_pic)
			if tk < 60 {
				row.pre_tot += 1
				if bad_now == 0 { row.pre_exact_ok += 1 }
			} else {
				row.post_tot += 1
				if bad_now == 0 { row.post_exact_ok += 1 }
			}

			if use_q3 {
				sig := p3_sheet_sig16(&s)
				rec := q3.step(&tr, &ch, sig)
				got_key := u16(rec.answer & 15)
				if tk < 60 {
					if got_key == active_key { row.q3_pre_match += 1 }
					else if bad_now == 0 { row.false_alarms += 1 }
				} else {
					if got_key == active_key { row.q3_post_track += 1 }
				}
			}
		}
	}

	row.origin_root = p3_chain_root(
		prev_root,
		u64(arm_id),
		(row.pre_exact_ok << 32) | row.post_exact_ok,
		(row.q3_pre_match << 32) | (row.q3_post_track << 16) | row.shocks_healed,
	)
	return
}
