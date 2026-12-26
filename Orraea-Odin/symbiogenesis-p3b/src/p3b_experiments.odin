package symbiogenesis_p3b

// ============================================================================
// SYMBIOGENESIS-P3B · Experiments A, B, C
//   A: Exact zero-history rewind + 1-bit flip backward avalanche (all 5 rules)
//   B: Direct pal_retrodict vs Fano-only vs HYBRID (Fano -> pal_retrodict!)
//      + Palindromia 0-byte time-reversal detector vs QST-V3 (176 B)
//   C: Repeated 12.5% scattered erasure shocks + rewind recovery stream
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%`.
// ============================================================================

import pal "../../palindromia/src"
import kf  "../../kintsugi-fano/src"
import q3  "../../qst-v3/src"

// Experiment A: exact zero-history rewind, journal replay, and 1-bit-flip avalanche.
p3b_run_avalanche :: proc "contextless" (rule: pal.Rule_Mode, horizon: u32, prev_root: u64) -> (row: P3B_Avalanche_Row) {
	row.rule = rule
	row.horizon = horizon
	row.trials = P3B_SEEDS

	for si in 0..<P3B_SEEDS {
		rng := u64(0xA3B0_0001) + u64(rule) * 0x10000 + u64(horizon) * 0x100 + u64(si) * 0x37
		// Pick a deterministic canonical origin in [0, 12870) using bitmask + subtraction (zero mod!).
		idx := u32(p3b_sm64(&rng) & 0x3FFF)
		for idx >= pal.ORIGIN_COUNT { idx -= pal.ORIGIN_COUNT }
		origin, ok := pal.origin_index_to_planes(idx)
		if !ok { continue }

		cell: pal.Palindromia_Cell_128
		journal: [2]pal.Palindromia_Receipt_64
		pal.cell_init(&cell, origin, pal.VAULT_4X4, rule, 0)
		journal[0] = cell.last
		_ = pal.cell_evolve(&cell, horizon)
		journal[1] = cell.last
		evolved := cell.planes

		// 1. Journal replay (reconstructs tick 0 purely from tick T!).
		if pal.journal_replay(&cell, journal[:]) { row.journal_ok += 1 }

		// 2. Exact zero-history rewind.
		_ = pal.cell_reverse(&cell, horizon)
		if cell.planes == origin && cell.last.tick_u64 == 0 {
			row.exact_rewind += 1
		}

		// 3. Flip ONE random bit at tick=T and rewind!
		flip_plane := p3b_sm64(&rng) & 3
		flip_bit := uint(p3b_sm64(&rng) & 63)
		damaged := evolved
		damaged[flip_plane] ~= u64(1) << flip_bit
		rew := pal.reverse_planes(rule, damaged, u64(horizon), horizon)
		d := u64(pal.distance(rew, origin))
		row.flip1_dist_sum += d
		vault_bad := (rew & ~pal.VAULT_4X4) != {}
		mass_bad := pal.popcount(rew) != pal.ORIGIN_MASS
		if vault_bad { row.flip1_vault_bad += 1 }
		if mass_bad { row.flip1_mass_bad += 1 }
		if vault_bad || mass_bad { row.flip1_caught += 1 }
	}

	row.origin_root = p3b_chain(
		prev_root,
		(u64(rule) << 32) | u64(horizon),
		(u64(row.exact_rewind) << 32) | u64(row.flip1_caught),
		row.flip1_dist_sum,
	)
	return
}

// Experiment B: Compare Fano-only, pal_retrodict-only, and HYBRID (Fano -> pal_retrodict).
// mode_id: 0=ERASE_SCATTER, 1=SCRIBBLE_SCATTER, 2=HOLE_SQUARE, 3=FOREIGN_SWAP
p3b_run_hybrid :: proc "contextless" (rule: pal.Rule_Mode, horizon: u32, mode_id: u8, param: int, prev_root: u64) -> (row: P3B_Hybrid_Row) {
	row.rule = rule
	row.horizon = horizon
	row.mode_id = mode_id
	row.param = param
	row.trials = P3B_SEEDS

	for si in 0..<P3B_SEEDS {
		rng := u64(0xB3B0_0001) + u64(rule) * 0x100000 + u64(mode_id) * 0x10000 + u64(param) * 0x100 + u64(si) * 0x41
		idx := u32(p3b_sm64(&rng) & 0x3FFF)
		for idx >= pal.ORIGIN_COUNT { idx -= pal.ORIGIN_COUNT }
		origin, ok := pal.origin_index_to_planes(idx)
		if !ok { continue }

		evolved := pal.evolve_planes(rule, origin, 0, horizon)
		key_id := u16(p3b_sm64(&rng) & 15)

		// Seal picture + Fano sheet + QST-V3 tracker
		orig_pic: kf.Picture
		s: kf.Sheet
		p3b_fill_and_key(&orig_pic, evolved, key_id, rng)
		kf.draw(&orig_pic, &s)

		tr: q3.Tracker
		ch: q3.Chain
		tr.mode = .PARITY_EITHER
		pre_sig := p3b_sheet_sig16(&s)
		pre_rec: q3.Receipt_64
		for _ in 0..<8 { pre_rec = q3.step(&tr, &ch, pre_sig) }

		// Build a distinct valid FOREIGN donor sheet (different canonical origin + different QST-V3 key!).
		for_idx := idx + 137
		if for_idx >= pal.ORIGIN_COUNT { for_idx -= pal.ORIGIN_COUNT }
		for_origin, _ := pal.origin_index_to_planes(for_idx)
		for_evolved := pal.evolve_planes(rule, for_origin, 0, horizon)
		for_pic: kf.Picture
		for_s: kf.Sheet
		p3b_fill_and_key(&for_pic, for_evolved, (key_id + 5) & 15, rng ~ 0xF02E_1640)
		kf.draw(&for_pic, &for_s)

		// Apply damage
		switch mode_id {
		case 0:
			_ = p3b_hurt_scattered(&s, param, false, &rng)
		case 1:
			_ = p3b_hurt_scattered(&s, param, true, &rng)
		case 2:
			hx := int(p3b_sm64(&rng) & 31)
			hy := int(p3b_sm64(&rng) & 31)
			kf.hurt(&s, .HOLE, hx, hy, param, param, &rng)
		case 3:
			hx := int(p3b_sm64(&rng) & 31)
			hy := int(p3b_sm64(&rng) & 31)
			kf.hurt(&s, .FOREIGN, hx, hy, param, param, &rng, &for_s)
		}

		// 1. Direct pal_retrodict BEFORE Fano heal (raw damaged 32 B Planes!)
		raw_p, raw_er := p3b_unpack_planes(&s)
		po := pal.pal_retrodict(raw_p, raw_er, pal.VAULT_4X4, pal.ORIGIN_MASS, rule, horizon)
		if po.receipt.status == .OK_REVERSED && po.origin == origin {
			row.pal_only_ok += 1
		}
		if (po.receipt.flags & pal.FLAG_NOT_ENUMERATED) != 0 || po.receipt.status == .REFUSED_CORRUPTED {
			row.pal_only_refused += 1
		}

		// 2. Run Fano heal
		end, _ := kf.heal(&s)
		if end == .WHOLE { row.fano_whole += 1 }

		got_p, got_er := p3b_unpack_planes(&s)
		wb, ob := p3b_plane_errors(got_p, got_er, evolved)
		row.fano_wrong_bits += wb
		row.fano_open_bits += ob
		if ob > 0 { row.fano_open_cells += 1 }
		fano_ok := (wb == 0 && ob == 0)
		if fano_ok { row.fano_planes_ok += 1 }

		// 3. Blind rewind (fills any still-erased bits with 0, then reverse_planes!)
		blind_rew := pal.reverse_planes(rule, got_p, u64(horizon), horizon)
		blind_ok := (blind_rew == origin)
		if blind_ok { row.blind_origin_ok += 1 }
		row.blind_err_bits += u64(pal.distance(blind_rew, origin))
		blind_pal_bad := !p3b_is_valid_origin(blind_rew)
		if blind_pal_bad { row.blind_pal_caught += 1 }

		// 4. HYBRID: Pass surviving `got_er` bitmask to pal_retrodict (ZERO ORACLE!)
		//    If got_er is 0, pal_retrodict still checks origin validity (fiber_count == 1 iff valid origin!).
		hy := pal.pal_retrodict(got_p, got_er, pal.VAULT_4X4, pal.ORIGIN_MASS, rule, horizon)
		row.hybrid_cost_sum += u64(hy.receipt.eval_cost)
		if hy.receipt.status == .OK_REVERSED {
			row.hybrid_unique += 1
			if hy.origin == origin { row.hybrid_ok += 1 }
		} else if (hy.receipt.flags & pal.FLAG_NOT_ENUMERATED) != 0 || hy.receipt.status == .REFUSED_CORRUPTED {
			row.hybrid_refused += 1
		} else {
			row.hybrid_ambig += 1
		}

		// 5. Compare detectors on the post-heal state (sheet payload exactness vs original!)
		post_sig := p3b_sheet_sig16(&s)
		post_rec := q3.step(&tr, &ch, post_sig)
		q3_alert := (post_sig != pre_sig) || (post_rec.answer != pre_rec.answer) || post_rec.changed

		// Is the healed sheet exact on the 32 B Planes payload vs the whole 1,024-cell sheet?
		// Note: For FOREIGN 32x32, `got_p == for_evolved` IS a valid evolved origin of `for_origin`,
		// so Palindromia alone checks physical validity (cannot distinguish two valid origins of equal mass!).
		sheet_exact := (end == .WHOLE) && fano_ok
		for ci in 0..<kf.CELLS {
			if !sheet_exact { break }
			c := s[ci]
			if (c.gone & 7) != 0 || c.v[0] != orig_pic[ci][0] || c.v[1] != orig_pic[ci][1] || c.v[2] != orig_pic[ci][2] {
				sheet_exact = false
			}
		}
		if !fano_ok {
			row.non_exact_trials += 1
			if blind_pal_bad { row.pal_caught_ne += 1 }
			if q3_alert { row.q3_caught_ne += 1 }
		} else {
			if blind_pal_bad { row.pal_false_alm += 1 }
			// QST-V3 watches the whole 1,024-cell sheet, so only count as a false alarm if the whole sheet was exact!
			if sheet_exact && q3_alert { row.q3_false_alm += 1 }
		}
	}

	row.origin_root = p3b_chain(
		prev_root,
		(u64(rule) << 32) | (u64(mode_id) << 16) | u64(param),
		(u64(row.fano_planes_ok) << 32) | (u64(row.hybrid_ok) << 16) | u64(row.pal_only_ok),
		(u64(row.pal_caught_ne) << 32) | (u64(row.q3_caught_ne) << 16) | (row.blind_err_bits & 0xFFFF),
	)
	return
}

// Experiment C: Repeated 12.5% scattered erasure shocks across a 64-tick evolving cell (HPP & FEISTEL2X2)!
// Notice: the cell state evolves forward by 1 tick each step (no history stored!), and on every shock
// we compare NO_HEAL vs FANO_ONLY vs FANO_PAL_HYBRID (recovers exact tick=0 origin via pal_retrodict,
// then re-evolves forward to current tick t and repaints the clean Fano sheet!).
// arm_id: 0=NO_HEAL, 1=FANO_ONLY, 2=FANO_PLUS_Q3, 3=FANO_PAL_HYBRID_Q3
p3b_run_stream :: proc "contextless" (rule: pal.Rule_Mode, arm_id: u8, prev_root: u64) -> (row: P3B_Stream_Row) {
	row.arm_id = arm_id
	row.trials = P3B_SEEDS
	use_fano := (arm_id >= 1)
	use_q3 := (arm_id == 2 || arm_id == 3)
	use_pal_hybrid := (arm_id == 3)
	row.total_bytes = u32(size_of(kf.Sheet)) +
		(u32(size_of(q3.Tracker)) if use_q3 else 0) +
		(u32(size_of(pal.Palindromia_Cell_128)) if use_pal_hybrid else 0)

	HORIZON :: 16 // shock at tick 16, 32, 48 -> each shock is checked & rewound to tick 0!
	for si in 0..<P3B_SEEDS {
		// Strictly paired across ALL 4 arms: rng NEVER depends on arm_id!
		rng := u64(0xC3B0_0001) + u64(rule) * 0x10000 + u64(si) * 0x53
		idx := u32(p3b_sm64(&rng) & 0x3FFF)
		for idx >= pal.ORIGIN_COUNT { idx -= pal.ORIGIN_COUNT }
		origin, ok := pal.origin_index_to_planes(idx)
		if !ok { continue }
		key_id := u16(p3b_sm64(&rng) & 15)

		cur_p := origin
		pic: kf.Picture
		s: kf.Sheet
		p3b_fill_and_key(&pic, cur_p, key_id, rng)
		kf.draw(&pic, &s)

		tr: q3.Tracker
		ch: q3.Chain
		tr.mode = .PARITY_EITHER
		pre_sig := p3b_sheet_sig16(&s)
		pre_rec: q3.Receipt_64
		if use_q3 {
			for _ in 0..<8 { pre_rec = q3.step(&tr, &ch, pre_sig) }
		}

		// 64 ticks: shocks at ticks 16, 32, 48 (12.5% scattered erasure!)
		for tk in 1..=64 {
			// Advance the hidden cellular state by 1 reversible Margolus step (truth tracks cur_p).
			truth_p := pal.evolve_planes(rule, origin, 0, u32(tk))
			// Advance sheet's live Planes by 1 tick too (if no residual damage, equals truth_p).
			live_p, live_er := p3b_unpack_planes(&s)
			if live_er == {} {
				next_p := pal.evolve_planes(rule, live_p, u64(tk - 1), 1)
				p3b_fill_and_key(&pic, next_p, key_id, rng ~ u64(tk))
				kf.draw(&pic, &s)
			}

			if tk == HORIZON || tk == 32 || tk == 48 {
				_ = p3b_hurt_scattered(&s, 2, false, &rng)
				row.shocks_tot += 1
				if use_fano {
					end, _ := kf.heal(&s)
					hp, her := p3b_unpack_planes(&s)
					if use_pal_hybrid {
						hy := pal.pal_retrodict(hp, her, pal.VAULT_4X4, pal.ORIGIN_MASS, rule, u32(tk))
						if hy.receipt.status == .OK_REVERSED {
							if hy.origin == origin {
								row.shocks_exact_t0 += 1
							} else {
								row.false_heals += 1
							}
							// Re-evolve clean recovered origin forward to tick `tk` and repaint sheet!
							re_p := pal.evolve_planes(rule, hy.origin, 0, u32(tk))
							p3b_fill_and_key(&pic, re_p, key_id, rng ~ u64(tk))
							kf.draw(&pic, &s)
						}
					} else {
						rew := pal.reverse_planes(rule, hp, u64(tk), u32(tk))
						if her == {} && rew == origin {
							row.shocks_exact_t0 += 1
						} else if end == .WHOLE && rew != origin {
							row.false_heals += 1
						}
						if use_q3 && her == {} && rew != origin && end == .WHOLE {
							sig := p3b_sheet_sig16(&s)
							rec := q3.step(&tr, &ch, sig)
							if sig != pre_sig || rec.answer != pre_rec.answer || rec.changed {
								row.q3_caught_fh += 1
							}
							if !p3b_is_valid_origin(rew) { row.pal_caught_fh += 1 }
						}
					}
				} else {
					hp, her := p3b_unpack_planes(&s)
					if her == {} && pal.reverse_planes(rule, hp, u64(tk), u32(tk)) == origin {
						row.shocks_exact_t0 += 1
					}
				}
			}

			// Evaluate whether the current live state rewinds cleanly to `origin`!
			cp, cer := p3b_unpack_planes(&s)
			row.ticks_tot += 1
			if cer == {} && cp == truth_p {
				row.origin_ok_ticks += 1
			}
		}
	}

	row.origin_root = p3b_chain(
		prev_root,
		(u64(rule) << 8) | u64(arm_id),
		(row.origin_ok_ticks << 32) | row.shocks_exact_t0,
		(row.false_heals << 32) | (row.pal_caught_fh << 16) | row.q3_caught_fh,
	)
	return
}
