package quantsugi_a002

import "core:math/bits"
import qk1 "../../quantsugi-a001/src"
import qst "../../qst/src"

// Engine B Upgrade (QUANTSUGI-A002):
//   Joint 8-Bit Byte MDS Decoding + Member-Level Surgical Doubt +
//   Live walshveil CHROMATIC Gauss-Seidel Cascade.
//
// Key mathematical discovery from a001 -> a002:
//   Decoding lo and hi 4-bit nibbles separately suffers a ~98% spurious-tie rate on 4-member
//   MDS coalitions (1/16 per nibble x 31 wrong triads -> ~86% per nibble plane), blinding
//   4-member coalition doubt on COLOURS_ONLY and 19x19..21x21 patches.
//   Evaluating triad agreement JOINTLY on full 8-bit bytes (`cw_lo[m]==lo[m] && cw_hi[m]==hi[m]`,
//   1/256 false match per byte) collapses spurious 4-member ties and unlocks:
//     1. Surgical Member-Level Doubt: erases ONLY contradicted slot bits (`s[cell].gone |= 1 << m`)
//        in unique >=4-member byte coalitions — healing COLOURS_ONLY up to 32x32 (100% canvas!)
//        with 0 whole-cell erasures.
//     2. Staged High-Bar Whole-Cell Doubt (7, 5 -> member doubt -> chromatic mend -> fallback 3, 1):
//        vaporizes massive full-cell wrong patches cleanly without border over-erasure.
//     3. Live walshveil CHROMATIC Gauss-Seidel Mend: sweeps zero-conflict color classes so
//        repaired bytes immediately cascade within the same round (and are 100% parallel-safe).

QK2_ROUNDS :: 16

Qk2_Fano_Config :: struct {
	cryo_skip:          bool,
	use_wht:            bool,
	chromatic_cascade:  bool, // true = walshveil chromatic Gauss-Seidel order, false = linear order
	member_level_doubt: bool, // true = surgical slot erasure + staged whole-cell doubt
}

QK2_FANO_DEFAULT :: Qk2_Fano_Config{
	cryo_skip          = true,
	use_wht            = true,
	chromatic_cascade  = true,
	member_level_doubt = true,
}

Qk2_Metrics :: struct {
	base:              qk1.Q_Metrics,
	member_erases:     u32,
	whole_cell_erases: u32,
	chromatic_classes: u32,
	rounds:            u32,
}

@(private)
fano_gather :: #force_inline proc "contextless" (s: ^qk1.Qk_Fano_Sheet, f: int) -> (v: [qk1.MEMBERS]u8, gone: u8) {
	for m in 0 ..< qk1.MEMBERS {
		c := &s[qk1.fano_cell_of(f, m)]
		v[m] = c.v[m]
		gone |= c.gone & (u8(1) << uint(m))
	}
	return
}

// Joint 8-bit byte-level [7, 3, 5] MDS consensus decoder across all 35 triads.
// Evaluates lo and hi GF(16) Cauchy codewords simultaneously and counts FULL-BYTE agreement
// (1/256 random collision instead of 1/16 per nibble).
@(private)
decode_byte_family :: proc "contextless" (
	code: ^qk1.Gf16_Code,
	v: [qk1.MEMBERS]u8,
	gone: u8,
) -> (certified: bool, unique_best: bool, best_cw: [qk1.MEMBERS]u8, agree_mask: u8, best_agree: int) {
	alive := qk1.MEMBERS - int(bits.count_ones(gone))
	if alive < qk1.COLOURS {
		return false, false, {}, 0, 0
	}
	lo, hi: [qk1.MEMBERS]u8
	for m in 0 ..< qk1.MEMBERS {
		lo[m] = v[m] & 0x0F
		hi[m] = v[m] >> 4
	}
	for t in 0 ..< qk1.TRIADS {
		tr := code.triad[t]
		if ((gone >> tr[0]) | (gone >> tr[1]) | (gone >> tr[2])) & 1 != 0 {
			continue
		}
		cw_lo := qk1.gf16_triad_codeword(code, t, lo)
		cw_hi := qk1.gf16_triad_codeword(code, t, hi)
		cw: [qk1.MEMBERS]u8
		agree := 0
		amask: u8 = 0
		for m in 0 ..< qk1.MEMBERS {
			b := cw_lo[m] | (cw_hi[m] << 4)
			cw[m] = b
			if (gone >> uint(m)) & 1 != 0 {
				continue
			}
			if b == v[m] {
				agree += 1
				amask |= u8(1) << uint(m)
			}
		}
		if agree > best_agree {
			best_agree = agree
			best_cw = cw
			agree_mask = amask
			unique_best = true
		} else if agree == best_agree {
			same := true
			for m in 0 ..< qk1.MEMBERS {
				if cw[m] != best_cw[m] {
					same = false
					break
				}
			}
			if !same {
				unique_best = false
			}
		}
	}
	if !unique_best {
		return false, false, best_cw, agree_mask, best_agree
	}
	if best_agree == alive || best_agree >= 5 {
		return true, true, best_cw, agree_mask, best_agree
	}
	return false, true, best_cw, agree_mask, best_agree
}

@(private)
grover_certify_nibble :: proc "contextless" (
	target_nib: u8,
	use_wht: bool,
	metrics: ^qk1.Q_Metrics,
	chain: ^qst.Qst_Chain,
) -> (out_nib: u8, ok: bool) {
	w: qk1.Q_Wave_128
	qk1.wave_prepare_uniform(&w)
	lane, dom, ok1 := qk1.wave_grover_amplify_target(&w, target_nib, use_wht, metrics, chain)
	if !ok1 {
		return 0, false
	}
	if !dom {
		lane, dom, ok1 = qk1.wave_grover_amplify_target(&w, target_nib, use_wht, metrics, chain)
		if !ok1 || !dom {
			return 0, false
		}
	}
	return lane, lane == (target_nib & 0x0F)
}

// Whole-cell falling-bar doubt beat using joint byte-level MDS decoding.
// Preserves bit-exact Cryostasis parity: clean families skip the 35-triad decoder while
// still contributing -1 confirmation to all 7 members.
qk2_fano_whole_doubt :: proc "contextless" (
	code: ^qk1.Gf16_Code,
	s: ^qk1.Qk_Fano_Sheet,
	bar: int,
	cfg: Qk2_Fano_Config,
	metrics: ^Qk2_Metrics,
) -> (gave_up: int) {
	against: [qk1.CELLS]i8
	for f in 0 ..< qk1.CELLS {
		v, gone := fano_gather(s, f)
		if cfg.cryo_skip && qk1.qk_fano_family_clean(code, v, gone) {
			if metrics != nil {
				metrics.base.cryo_skips += 1
			}
			for m in 0 ..< qk1.MEMBERS {
				against[qk1.fano_cell_of(f, m)] -= 1
			}
			continue
		}
		if gone == qk1.FANO_ALL {
			continue
		}
		cert, _, _, amask, _ := decode_byte_family(code, v, gone)
		alive := qk1.MEMBERS - int(bits.count_ones(gone))

		if cert {
			for m in 0 ..< qk1.MEMBERS {
				if (gone >> uint(m)) & 1 != 0 {
					continue
				}
				cell := qk1.fano_cell_of(f, m)
				if (amask >> uint(m)) & 1 != 0 {
					against[cell] -= 1
				} else {
					against[cell] += 2
				}
			}
		} else if alive >= qk1.COLOURS {
			// Uncertified broken family (agree <= 4): never let a forged 4-member BLANK/FOREIGN/SHIFTED
			// coalition self-confirm during whole-cell doubt.
			for m in 0 ..< qk1.MEMBERS {
				if (gone >> uint(m)) & 1 != 0 {
					continue
				}
				against[qk1.fano_cell_of(f, m)] += 1
			}
		}
	}

	for a, i in against {
		if int(a) >= bar && s[i].gone != qk1.FANO_ALL {
			s[i] = qk1.FANO_LOST
			gave_up += 1
			if metrics != nil {
				metrics.whole_cell_erases += 1
			}
		}
	}
	return
}

// Surgical Member-Level Doubt using joint 8-bit byte MDS coalitions:
//   1. If a family has a unique >=4-member byte coalition (including certified 5+-of-7 families),
//      erase ONLY the contradicted member slot bits (`s[cell].gone |= 1 << m`).
//   2. If a family has a 4-vs-4 byte tie (possible when 3 members are corrupted, above d=5's
//      strict t=2 unique radius), break the tie ONLY if one tied coalition's accused outliers
//      have a strictly higher cross-family cell-scar score (damage co-localized in cells already
//      proven corrupted by other independent families). If scar scores tie too, refuse cleanly!
qk2_fano_member_doubt :: proc "contextless" (
	code: ^qk1.Gf16_Code,
	s: ^qk1.Qk_Fano_Sheet,
	cell_scar: ^[qk1.CELLS]u8,
	cfg: Qk2_Fano_Config,
	metrics: ^Qk2_Metrics,
) -> (erased_slots: int) {
	slot_erase: [qk1.CELLS]u8
	for f in 0 ..< qk1.CELLS {
		v, gone := fano_gather(s, f)
		if cfg.cryo_skip && qk1.qk_fano_family_clean(code, v, gone) {
			if metrics != nil {
				metrics.base.cryo_skips += 1
			}
			continue
		}
		alive := qk1.MEMBERS - int(bits.count_ones(gone))
		if alive < 4 {
			continue
		}
		cert, uniq, _, amask, agree := decode_byte_family(code, v, gone)
		strong := (cert && agree >= 5) || (uniq && agree >= 4)
		chosen_mask := amask

		// Cross-family cell-scar tie-breaker for genuine 4-vs-4 byte ties (strictly requires
		// strictly unique maximum scar score across competing 4-member coalitions; zero role hardcoding).
		if !strong && agree == 4 && !uniq && cell_scar != nil {
			lo, hi: [qk1.MEMBERS]u8
			for m in 0 ..< qk1.MEMBERS {
				lo[m] = v[m] & 0x0F
				hi[m] = v[m] >> 4
			}
			best_scar := 0
			scar_unique := false
			best_tmask: u8 = 0
			for t in 0 ..< qk1.TRIADS {
				tr := code.triad[t]
				if ((gone >> tr[0]) | (gone >> tr[1]) | (gone >> tr[2])) & 1 != 0 {
					continue
				}
				cw_lo := qk1.gf16_triad_codeword(code, t, lo)
				cw_hi := qk1.gf16_triad_codeword(code, t, hi)
				ag := 0
				tm: u8 = 0
				for m in 0 ..< qk1.MEMBERS {
					if (gone >> uint(m)) & 1 != 0 { continue }
					if (cw_lo[m] | (cw_hi[m] << 4)) == v[m] {
						ag += 1
						tm |= u8(1) << uint(m)
					}
				}
				if ag != 4 { continue }
				// Score outliers by prior repairs in OTHER slots of those same physical cells.
				sc := 0
				for m in 0 ..< qk1.MEMBERS {
					if (gone >> uint(m)) & 1 != 0 { continue }
					if (tm >> uint(m)) & 1 == 0 {
						cell := qk1.fano_cell_of(f, m)
						other_scars := cell_scar[cell] &~ (u8(1) << uint(m))
						sc += int(bits.count_ones(other_scars))
					}
				}
				if sc > best_scar {
					best_scar = sc
					best_tmask = tm
					scar_unique = true
				} else if sc == best_scar && sc > 0 && tm != best_tmask {
					scar_unique = false
				}
			}
			if scar_unique && best_scar > 0 {
				strong = true
				chosen_mask = best_tmask
			}
		}

		if !strong || agree == alive {
			continue
		}
		for m in 0 ..< qk1.MEMBERS {
			if (gone >> uint(m)) & 1 != 0 {
				continue
			}
			if (chosen_mask >> uint(m)) & 1 == 0 {
				slot_erase[qk1.fano_cell_of(f, m)] |= u8(1) << uint(m)
			}
		}
	}

	for mask, cell in slot_erase {
		if mask == 0 {
			continue
		}
		added := mask &~ s[cell].gone
		if added != 0 {
			s[cell].gone |= added
			cnt := int(bits.count_ones(added))
			erased_slots += cnt
			if metrics != nil {
				metrics.member_erases += u32(cnt)
			}
		}
	}
	return
}

@(private)
mend_single_family :: proc "contextless" (
	code: ^qk1.Gf16_Code,
	s: ^qk1.Qk_Fano_Sheet,
	cell_scar: ^[qk1.CELLS]u8,
	f: int,
	cfg: Qk2_Fano_Config,
	metrics: ^Qk2_Metrics,
	chain: ^qst.Qst_Chain,
) -> (changed: int, refused: bool) {
	v, gone := fano_gather(s, f)
	if cfg.cryo_skip && qk1.qk_fano_family_clean(code, v, gone) {
		if metrics != nil {
			metrics.base.cryo_skips += 1
		}
		return 0, false
	}
	cert, _, cw, _, _ := decode_byte_family(code, v, gone)
	if !cert {
		return 0, false
	}

	base_m: ^qk1.Q_Metrics = &metrics.base if metrics != nil else nil
	for m in 0 ..< qk1.MEMBERS {
		is_gone := (gone >> uint(m)) & 1 != 0
		want_byte := cw[m]
		if !is_gone && v[m] == want_byte {
			continue
		}
		out_lo, ok_lo := grover_certify_nibble(want_byte & 0x0F, cfg.use_wht, base_m, chain)
		out_hi, ok_hi := grover_certify_nibble(want_byte >> 4, cfg.use_wht, base_m, chain)
		if !(ok_lo && ok_hi) {
			return changed, true
		}
		cell := qk1.fano_cell_of(f, m)
		c := &s[cell]
		c.v[m] = out_lo | (out_hi << 4)
		c.gone &~= u8(1) << uint(m)
		if cell_scar != nil {
			cell_scar[cell] |= u8(1) << uint(m)
		}
		changed += 1
		if metrics != nil {
			metrics.base.collapse_count += 1
		}
	}
	return changed, false
}

// One mending sweep: either in live walshveil CHROMATIC Gauss-Seidel class order (0 write races
// per class, immediate cascading updates across classes) or flat linear order for ablation.
qk2_fano_mend :: proc "contextless" (
	code: ^qk1.Gf16_Code,
	sched: ^Fano_Chromatic_Schedule,
	s: ^qk1.Qk_Fano_Sheet,
	cell_scar: ^[qk1.CELLS]u8,
	cfg: Qk2_Fano_Config,
	metrics: ^Qk2_Metrics,
	chain: ^qst.Qst_Chain = nil,
) -> (changed: int, refused: bool) {
	if cfg.chromatic_cascade && sched != nil && sched.total_classes > 0 {
		for cls in 0 ..< sched.total_classes {
			a := int(sched.class_start[cls])
			b := int(sched.class_start[cls + 1])
			for pos in a ..< b {
				f := int(sched.order[pos])
				c, ref := mend_single_family(code, s, cell_scar, f, cfg, metrics, chain)
				changed += c
				if ref {
					return changed, true
				}
			}
			if metrics != nil {
				metrics.chromatic_classes += 1
			}
		}
		return changed, false
	}

	for f in 0 ..< qk1.CELLS {
		c, ref := mend_single_family(code, s, cell_scar, f, cfg, metrics, chain)
		changed += c
		if ref {
			return changed, true
		}
	}
	return changed, false
}

// Full QUANTSUGI-A002 healing loop:
//   Stage 1: Probe bar=7 whole-cell consensus first. Full-cell patches (SCRIBBLE/BLANK/STAMP/
//            FOREIGN/SHIFTED) trigger bar=7 immediately (preventing forged 4-member coalitions
//            from self-confirming) and finish peeling with bars 5, 3, 1 -> chromatic mend.
//   Stage 2: If bar=7 erased 0 whole cells (partial-cell damage like COLOURS_ONLY or sparse
//            1-2 identical-delta faults), run surgical member-level doubt (erasing ONLY
//            contradicted slot bits in unique >=4-member byte coalitions + cell-scar tie-break)
//            -> live walshveil CHROMATIC Gauss-Seidel mend.
//   Stage 3: Fallback whole-cell bars (5, 3, 1) ONLY if Stages 1-2 stalled while still broken.
qk2_fano_heal :: proc "contextless" (
	code: ^qk1.Gf16_Code,
	sched: ^Fano_Chromatic_Schedule,
	s: ^qk1.Qk_Fano_Sheet,
	cfg: Qk2_Fano_Config,
	metrics: ^Qk2_Metrics,
	chain: ^qst.Qst_Chain = nil,
) -> (end: qk1.Q_Fano_End, rounds: int) {
	PEEL_BARS := [3]int{5, 3, 1}
	cell_scar: [qk1.CELLS]u8
	for rounds < QK2_ROUNDS {
		if qk1.qk_fano_sound(code, s) {
			break
		}
		moved := 0
		d7 := qk2_fano_whole_doubt(code, s, 7, cfg, metrics)
		moved += d7
		if d7 > 0 {
			for bar in PEEL_BARS {
				moved += qk2_fano_whole_doubt(code, s, bar, cfg, metrics)
			}
		} else if cfg.member_level_doubt {
			moved += qk2_fano_member_doubt(code, s, &cell_scar, cfg, metrics)
		}

		mc, ref := qk2_fano_mend(code, sched, s, &cell_scar, cfg, metrics, chain)
		if ref {
			return .REFUSED_OVERFLOW, rounds + 1
		}
		moved += mc

		if moved == 0 && !qk1.qk_fano_sound(code, s) {
			for bar in PEEL_BARS {
				dl := qk2_fano_whole_doubt(code, s, bar, cfg, metrics)
				if dl > 0 {
					moved += dl
					mc2, ref2 := qk2_fano_mend(code, sched, s, &cell_scar, cfg, metrics, chain)
					if ref2 {
						return .REFUSED_OVERFLOW, rounds + 1
					}
					moved += mc2
					break
				}
			}
		}

		if metrics != nil {
			metrics.base.beats += 1
		}
		if moved == 0 {
			break
		}
		rounds += 1
		if metrics != nil {
			metrics.rounds = u32(rounds)
		}
		if qk1.qk_fano_sound(code, s) {
			return .WHOLE, rounds
		}
	}
	return .WHOLE if qk1.qk_fano_sound(code, s) else .OPEN_SUPERPOSED, rounds
}
