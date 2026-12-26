package holotsugi_aegis

// ============================================================================
// HOLOTSUGI-AEGIS · Complete Scaling & Adversarial Safety Verification Suite
//   Suite A: Dyadic-T Scaling Ladder (m=3..10, 8x4 through 1024x512)
//   Suite B: 1024x512 (64 KiB) Random Erasure Ceiling Sweep (85%..96%)
//   Suite C: 1024x512 (64 KiB) Bit-Flipping Cliff & Zero-Miscorrection Audit
//            (RAW_1024 vs AEGIS_SEAL_96B across 28%..45% + Adversarial 45,568-bit swap!)
//   Suite D: Simultaneous Mixed Damage (Erasures + Bit-Flips Together)
//   Suite E: PLOTKIN_50_RM10 Exhaustive d=262,144 Proof + 45%/47% Rescue +
//            131,071-bit Adversarial Attack Survival!
//   Suite F: KERDOCK_20 (Live boundary/src + walshveil/src) 33% Heal,
//            40% FWHT Rescue & Adversarial Swap Refusal!
//
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations!
// ============================================================================

import "core:math/bits"
import bnd "../../boundary/src"

// Static reusable workspaces (zero stack overflow, zero heap alloc!).
@(private)
g_scratch: Mend_Scratch
@(private)
g_orig: Sheet_1024
@(private)
g_recv: Sheet_1024
@(private)
g_lost: Sheet_1024
@(private)
g_out: Sheet_1024

// Helper: corrupt exact `count` distinct cells (zero div/mod via upper-32 mul-shift!).
// For fast uniform sampling on 524,288 cells, pick random cell index `(rng & 0x7FFFF)` with bitmap dedup!
@(private)
fill_random_mask :: proc "contextless" (dst: ^Sheet_1024, count: u32, rng: ^u64) {
	dst^ = {}
	if count >= AEGIS_N {
		for y in 0..<AEGIS_H {
			for i in 0..<AEGIS_WORDS { dst[y][i] = ~u64(0) }
		}
		return
	}
	// If count > N/2, sample the complement (N - count) and invert — always O(min(count, N-count))!
	invert := (count > (AEGIS_N >> 1))
	target := (u32(AEGIS_N) - count) if invert else count
	placed: u32 = 0
	for placed < target {
		idx := u32(aegis_sm64(rng) & 0x7_FFFF)
		y := idx >> 10
		w := (idx >> 6) & 15
		b := u64(1) << (idx & 63)
		if (dst[y][w] & b) == 0 {
			dst[y][w] |= b
			placed += 1
		}
	}
	if invert {
		for y in 0..<AEGIS_H {
			for i in 0..<AEGIS_WORDS { dst[y][i] = ~dst[y][i] }
		}
	}
}

@(private)
apply_xor_mask :: proc "contextless" (dst, src, mask: ^Sheet_1024) {
	for y in 0..<AEGIS_H {
		for i in 0..<AEGIS_WORDS {
			dst[y][i] = src[y][i] ~ mask[y][i]
		}
	}
}

// ----------------------------------------------------------------------------
// Suite A: Scaling Ladder m=3..10 (8x4 up to 1024x512)
// ----------------------------------------------------------------------------
Scale_Ladder_Row :: struct {
	m:           u8,
	scales:      u8,
	degree_j:    u8,
	wrap_ok:     bool,
	w:           u32,
	h:           u32,
	n_cells:     u32,
	sheet_bytes: u32,
	wt_e0:       u32,
	fib_pred:    u32,
	broken_all:  u32,
}

@(private)
run_small_scale_row :: proc "contextless" (m: u8) -> (row: Scale_Ladder_Row) {
	w := u32(1) << m
	h := w >> 1
	row.m = m
	row.w = w
	row.h = h
	row.n_cells = w * h
	row.sheet_bytes = row.n_cells >> 3
	row.scales = m - 1
	row.degree_j = 4 * (m - 1)
	// Exact Fibonacci formula 2^(m-1) * F_{m+1}
	fa: u32 = 1; fb: u32 = 1
	for _ in 0..<int(m - 1) {
		fc := fa + fb
		fa = fb
		fb = fc
	}
	row.fib_pred = (u32(1) << (m - 1)) * fb

	if m == 10 {
		r0: Row_1024
		r0[0] = 1
		row.wrap_ok = sow_1024(&r0, &g_orig)
		row.wt_e0 = sheet_popcount(&g_orig)
		row.broken_all = broken_all_dyadic(&g_orig)
		return
	}
	// Generic bit-parallel row buffer for m in 3..9 (w <= 512 -> up to 8 u64 words!)
	n_words := int(w >> 6)
	if n_words == 0 { n_words = 1 }
	rows_buf: [256][8]u64
	cur: [8]u64
	cur[0] = 1
	mask_last: u64 = (~u64(0)) if w >= 64 else ((u64(1) << w) - 1)
	step_gen :: proc "contextless" (r: ^[8]u64, w: u32, nw: int, mlast: u64) -> (out: [8]u64) {
		if nw == 1 {
			v := r[0] & mlast
			l := ((v << 1) | (v >> (w - 1))) & mlast
			g := (v >> 1) | ((v & 1) << (w - 1))
			out[0] = (l ~ v ~ g) & mlast
			return
		}
		for i in 0..<nw {
			w0 := r[i]
			wp := r[(i - 1) & (nw - 1)]
			wn := r[(i + 1) & (nw - 1)]
			l := (w0 << 1) | (wp >> 63)
			g := (w0 >> 1) | (wn << 63)
			out[i] = l ~ w0 ~ g
		}
		return
	}
	wt: u32 = 0
	for y in 0..<int(h) {
		rows_buf[y] = cur
		for i in 0..<n_words { wt += u32(bits.count_ones(cur[i])) }
		cur = step_gen(&cur, w, n_words, mask_last)
	}
	row.wt_e0 = wt
	row.wrap_ok = (cur[0] == 1)
	for i in 1..<n_words { if cur[i] != 0 { row.wrap_ok = false } }

	// Verify all m-1 Dyadic-T scales == 0!
	brk: u32 = 0
	for si in 0..<int(m - 1) {
		s := uint(1) << uint(si)
		for y in 0..<int(h) {
			ym := (y + int(s)) & int(h - 1)
			if n_words == 1 {
				v := rows_buf[y][0] & mask_last
				l := ((v << s) | (v >> (uint(w) - s))) & mask_last
				g := (v >> s) | ((v & ((u64(1) << s) - 1)) << (uint(w) - s))
				b := (l ~ v ~ g ~ rows_buf[ym][0]) & mask_last
				brk += u32(bits.count_ones(b))
			} else {
				w_sh := int(s >> 6) & (n_words - 1)
				b_sh := s & 63
				for i in 0..<n_words {
					v := rows_buf[y][i]
					l: u64
					g: u64
					if b_sh == 0 {
						l = rows_buf[y][(i - w_sh) & (n_words - 1)]
						g = rows_buf[y][(i + w_sh) & (n_words - 1)]
					} else {
						inv := 64 - b_sh
						l = (rows_buf[y][(i - w_sh) & (n_words - 1)] << b_sh) |
						    (rows_buf[y][(i - w_sh - 1) & (n_words - 1)] >> inv)
						g = (rows_buf[y][(i + w_sh) & (n_words - 1)] >> b_sh) |
						    (rows_buf[y][(i + w_sh + 1) & (n_words - 1)] << inv)
					}
					b := l ~ v ~ g ~ rows_buf[ym][i]
					brk += u32(bits.count_ones(b))
				}
			}
		}
	}
	row.broken_all = brk
	return
}

// ----------------------------------------------------------------------------
// Complete Report Struct for all Suites A..F
// ----------------------------------------------------------------------------
Erasure_Row :: struct {
	pct:        u8,
	trials:     u8,
	healed_ok:  u8,
	false_fill: u8,
	lost_cells: u32,
	beats_sum:  u32,
}

Flip_Row :: struct {
	pct:            u8,
	trials:         u8,
	raw_ok:         u8,
	raw_miscorr:    u8,
	seal_ok:        u8,
	seal_miscorr:   u8,
	seal_refused:   u8,
	flip_cells:     u32,
	iters_sum:      u32,
}

Mixed_Row :: struct {
	erase_pct: u8,
	flip_pct:  u8,
	trials:    u8,
	healed_ok: u8,
	miscorr:   u8,
	iters_sum: u32,
}

Aegis_Suite_Report :: struct {
	ladder:                [8]Scale_Ladder_Row, // m = 3..10
	erasures:              [6]Erasure_Row,      // 85, 90, 92, 94, 95, 96%
	flips:                 [8]Flip_Row,         // 28, 30, 32, 34, 35, 36, 40, 45%
	mixed:                 [3]Mixed_Row,        // (20,15), (30,15), (40,10)
	// Adversarial 45,568-bit Rule-150 codeword swap attack!
	adv_swap_trials:       u32,
	adv_swap_raw_fooled:   u32, // RAW_1024 has broken==0 (expected honest limit of raw linear code!)
	adv_swap_seal_caught:  u32, // AEGIS_SEAL_96B catches 100% via SHA-256!
	adv_swap_k20_caught:   u32, // KERDOCK_20 catches 100% via algebraic coset check!
	// Mode 3: PLOTKIN_50_RM10
	rm_min_d:              u32,
	rm_max_w:              u32,
	rm_exact_half_cnt:     u32,
	rm_45pct_ok:           u32,
	rm_45pct_tot:          u32,
	rm_47pct_ok:           u32,
	rm_47pct_tot:          u32,
	rm_adv131k_ok:         u32,
	rm_adv131k_tot:        u32,
	rm_adv131k_unique:     u32,
	// Mode 4: KERDOCK_20
	k20_33pct_ok:          u32,
	k20_33pct_tot:         u32,
	k20_40pct_ok:          u32,
	k20_40pct_tot:         u32,
	k20_40pct_miscorr:     u32,
	// Oracle cross-check samples (exported for independent Python verification!)
	sample_payload_96:     [96]u8,
	sample_tag_32:         [32]u8,
	sample_row0_u64_0:     u64,
	sample_row1_u64_0:     u64,
	sample_row256_u64_0:   u64,
	sample_rm_val:         u16,
	sample_rm_row0_u64_0:  u64,
	sample_k20_val:        u32,
	sample_k20_row0_u64_0: u64,
	final_receipt_root:    u64,
}

run_full_aegis_suite :: proc() -> (rep: Aegis_Suite_Report) {
	root: u64 = 0x4841_4501_2026_1225

	// Suite A: Scaling Ladder m=3..10
	for idx in 0..<8 {
		m := u8(3 + idx)
		rep.ladder[idx] = run_small_scale_row(m)
		root = aegis_chain(root, u64(m), u64(rep.ladder[idx].wt_e0), u64(rep.ladder[idx].broken_all))
	}

	// Build deterministic sample payload for Suite B, C, D & oracle export!
	rng := u64(0xAE61_5001_CAFE_BABE)
	for i in 0..<96 { rep.sample_payload_96[i] = u8(aegis_sm64(&rng) & 0xFF) }
	tag, sow_ok := sow_aegis_seal(&rep.sample_payload_96, &g_orig)
	assert(sow_ok)
	rep.sample_tag_32 = tag
	rep.sample_row0_u64_0 = g_orig[0][0]
	rep.sample_row1_u64_0 = g_orig[1][0]
	rep.sample_row256_u64_0 = g_orig[256][0]

	// Suite B: 1024x512 Random Erasure Ceiling Sweep (4 seeds per level = 24 sheets!)
	e_pcts := [6]u8{85, 90, 92, 94, 95, 96}
	for ei in 0..<6 {
		pct := e_pcts[ei]
		// Exact integer cells = (524288 * pct) / 100 without `/` -> use exact precomputed table!
		e_cells := [6]u32{445_644, 471_859, 482_344, 492_830, 498_073, 503_316}
		lost_n := e_cells[ei]
		er := Erasure_Row{pct = pct, trials = 4, lost_cells = lost_n}
		for si in 0..<4 {
			srng := u64(0xE2A5_0001) + u64(ei) * 1009 + u64(si) * 65537
			fill_random_mask(&g_lost, lost_n, &srng)
			// Zero lost cells in recv so healer CANNOT cheat by reading erased bits!
			for y in 0..<AEGIS_H {
				for i in 0..<AEGIS_WORDS { g_recv[y][i] = g_orig[y][i] &~ g_lost[y][i] }
			}
			pay, rcpt := heal_and_read_aegis_seal(&g_recv, &g_lost, &g_out, &g_scratch, true)
			er.beats_sum += u32(rcpt.iters)
			if Safety_Status(rcpt.status) == .CERTIFIED_AUTHENTIC {
				if sheet_equal(&g_out, &g_orig) && pay == rep.sample_payload_96 {
					er.healed_ok += 1
				} else {
					er.false_fill += 1
				}
			}
		}
		rep.erasures[ei] = er
		root = aegis_chain(root, u64(pct), u64(er.healed_ok), u64(er.false_fill))
	}

	// Suite C: 1024x512 Bit-Flipping Cliff & Zero-Miscorrection Audit (RAW_1024 vs AEGIS_SEAL_96B)
	f_pcts := [8]u8{28, 30, 32, 34, 35, 36, 40, 45}
	f_cells := [8]u32{146_800, 157_286, 167_772, 178_257, 183_500, 188_743, 209_715, 235_929}
	for fi in 0..<8 {
		fr := Flip_Row{pct = f_pcts[fi], trials = 4, flip_cells = f_cells[fi]}
		for si in 0..<4 {
			srng := u64(0xF119_0001) + u64(fi) * 2027 + u64(si) * 131071
			fill_random_mask(&g_lost, f_cells[fi], &srng)
			apply_xor_mask(&g_recv, &g_orig, &g_lost)
			// 1) RAW_1024 check
			_, rc_raw := heal_and_read_raw1024(&g_recv, nil, &g_out, &g_scratch)
			fr.iters_sum += u32(rc_raw.iters)
			if Safety_Status(rc_raw.status) == .CERTIFIED_SOUND {
				if sheet_equal(&g_out, &g_orig) { fr.raw_ok += 1 } else { fr.raw_miscorr += 1 }
			}
			// 2) AEGIS_SEAL_96B check
			pay, rc_seal := heal_and_read_aegis_seal(&g_recv, nil, &g_out, &g_scratch)
			if Safety_Status(rc_seal.status) == .CERTIFIED_AUTHENTIC {
				if sheet_equal(&g_out, &g_orig) && pay == rep.sample_payload_96 {
					fr.seal_ok += 1
				} else {
					fr.seal_miscorr += 1
				}
			} else {
				fr.seal_refused += 1
			}
		}
		rep.flips[fi] = fr
		root = aegis_chain(root, u64(fr.pct), u64(fr.seal_ok), u64(fr.seal_miscorr))
	}

	// Suite D: Simultaneous Mixed Damage (Erasures + Bit-Flips Together!)
	m_specs := [3][4]u32{
		{20, 15, 104_857, 78_643},
		{30, 15, 157_286, 78_643},
		{40, 10, 209_715, 52_428},
	}
	for mi in 0..<3 {
		mr := Mixed_Row{erase_pct = u8(m_specs[mi][0]), flip_pct = u8(m_specs[mi][1]), trials = 4}
		for si in 0..<4 {
			srng := u64(0x31ED_0001) + u64(mi) * 3037 + u64(si) * 19997
			fill_random_mask(&g_lost, m_specs[mi][2], &srng)
			// Flip cells strictly OUTSIDE erased mask!
			g_scratch.aux_lost = {}
			placed: u32 = 0
			for placed < m_specs[mi][3] {
				idx := u32(aegis_sm64(&srng) & 0x7_FFFF)
				y := idx >> 10; w := (idx >> 6) & 15; b := u64(1) << (idx & 63)
				if (g_lost[y][w] & b) == 0 && (g_scratch.aux_lost[y][w] & b) == 0 {
					g_scratch.aux_lost[y][w] |= b
					placed += 1
				}
			}
			for y in 0..<AEGIS_H {
				for i in 0..<AEGIS_WORDS {
					g_recv[y][i] = (g_orig[y][i] ~ g_scratch.aux_lost[y][i]) &~ g_lost[y][i]
				}
			}
			pay, rc := heal_and_read_aegis_seal(&g_recv, &g_lost, &g_out, &g_scratch, false)
			mr.iters_sum += u32(rc.iters)
			if Safety_Status(rc.status) == .CERTIFIED_AUTHENTIC {
				if sheet_equal(&g_out, &g_orig) && pay == rep.sample_payload_96 {
					mr.healed_ok += 1
				} else {
					mr.miscorr += 1
				}
			}
		}
		rep.mixed[mi] = mr
		root = aegis_chain(root, u64(mi), u64(mr.healed_ok), u64(mr.miscorr))
	}

	// Adversarial 45,568-bit Rule-150 Codeword Swap Attack!
	// XOR a single-bit legal Rule-150 sheet (weight = 45,568, broken == 0!) onto a sealed sheet!
	gen := bnd.bnd_kerdock_build_gen()
	rep.adv_swap_trials = 8
	for si in 0..<8 {
		// 1) Attack AEGIS_SEAL_96B with legal single-bit Rule-150 shift (broken == 0!)
		g_recv = g_orig
		flip_row: Row_1024
		flip_row[si & 15] = u64(1) << uint((si * 7) & 63)
		add_1024(&g_recv, &flip_row) // exact legal Rule-150 codeword, 45,568 bits flipped!
		_, r_raw := heal_and_read_raw1024(&g_recv, nil, &g_out, &g_scratch)
		if Safety_Status(r_raw.status) == .CERTIFIED_SOUND && !sheet_equal(&g_out, &g_orig) {
			rep.adv_swap_raw_fooled += 1
		}
		_, r_seal := heal_and_read_aegis_seal(&g_recv, nil, &g_out, &g_scratch)
		if Safety_Status(r_seal.status) == .REFUSED_TAMPERED {
			rep.adv_swap_seal_caught += 1
		}
		// 2) Attack KERDOCK_20 with the same legal single-bit Rule-150 shift!
		k_val := u32(0x12345 + si * 7919) & 0xF_FFFF
		_ = sow_kerdock20(&gen, k_val, &g_recv)
		add_1024(&g_recv, &flip_row)
		_, r_k20 := heal_and_read_kerdock20(&gen, &g_recv, nil, &g_out, &g_scratch)
		if Safety_Status(r_k20.status) == .REFUSED_TAMPERED {
			rep.adv_swap_k20_caught += 1
		}
	}
	root = aegis_chain(root, u64(rep.adv_swap_seal_caught), u64(rep.adv_swap_k20_caught), u64(rep.adv_swap_raw_fooled))

	// Suite E: PLOTKIN_50_RM10 Exhaustive Proof (d == 262,144 exact!) + 45%/47% Rescue + 131,071 Adversarial!
	rep.rm_min_d, rep.rm_max_w, rep.rm_exact_half_cnt = rm10_verify_exhaustive_distance(&g_scratch)
	rep.sample_rm_val = 0x5A3 // 11-bit test value
	_ = sow_rm10(rep.sample_rm_val, &g_orig)
	rep.sample_rm_row0_u64_0 = g_orig[0][0]

	rep.rm_45pct_tot = 4
	rep.rm_47pct_tot = 4
	rep.rm_adv131k_tot = 4
	for si in 0..<4 {
		v_true := u16((0x155 + si * 317) & 0x7FF)
		_ = sow_rm10(v_true, &g_orig)

		// 45% random flips (235,929 wrong cells!)
		r45 := u64(0x9045_0001) + u64(si) * 9973
		fill_random_mask(&g_lost, 235_929, &r45)
		apply_xor_mask(&g_recv, &g_orig, &g_lost)
		vd45, rc45 := heal_and_read_rm10(&g_recv, nil, &g_out, &g_scratch)
		if (Safety_Status(rc45.status) == .CERTIFIED_SOUND || Safety_Status(rc45.status) == .CERTIFIED_UNIQUE) && vd45 == v_true {
			rep.rm_45pct_ok += 1
		}

		// 47% random flips (246,415 wrong cells — 3% shy of pure coin-flip static!)
		r47 := u64(0x9047_0001) + u64(si) * 10007
		fill_random_mask(&g_lost, 246_415, &r47)
		apply_xor_mask(&g_recv, &g_orig, &g_lost)
		vd47, rc47 := heal_and_read_rm10(&g_recv, nil, &g_out, &g_scratch)
		if (Safety_Status(rc47.status) == .CERTIFIED_SOUND || Safety_Status(rc47.status) == .CERTIFIED_UNIQUE) && vd47 == v_true {
			rep.rm_47pct_ok += 1
		}

		// Worst-case ADVERSARIAL attack: flip the EXACT FIRST 131,071 differing bits toward the nearest rival codeword!
		rival := v_true ~ 1 // differs in EXACTLY 262,144 cells!
		_ = sow_rm10(rival, &g_scratch.aux_lost) // temporarily hold rival sheet
		g_recv = g_orig
		flipped_adv: u32 = 0
		outer_adv: for y in 0..<AEGIS_H {
			for wi in 0..<AEGIS_WORDS {
				diff := g_orig[y][wi] ~ g_scratch.aux_lost[y][wi]
				for diff != 0 {
					tz := bits.count_trailing_zeros(diff)
					bit := u64(1) << tz
					g_recv[y][wi] ~= bit
					diff &= diff - 1
					flipped_adv += 1
					if flipped_adv >= AEGIS_RM_T { break outer_adv } // 131,071 exact!
				}
			}
		}
		vda, rca := heal_and_read_rm10(&g_recv, nil, &g_out, &g_scratch)
		if vda == v_true && Safety_Status(rca.status) == .CERTIFIED_UNIQUE {
			rep.rm_adv131k_ok += 1
			rep.rm_adv131k_unique += 1
		}
	}
	root = aegis_chain(root, u64(rep.rm_min_d), u64(rep.rm_47pct_ok), u64(rep.rm_adv131k_unique))

	// Suite F: KERDOCK_20 (Live boundary/src + Live walshveil/src)
	rep.sample_k20_val = 0xABCDE
	_ = sow_kerdock20(&gen, rep.sample_k20_val, &g_orig)
	rep.sample_k20_row0_u64_0 = g_orig[0][0]
	rep.k20_33pct_tot = 4
	rep.k20_40pct_tot = 4
	for si in 0..<4 {
		kv := u32(0x13579 + si * 49157) & 0xF_FFFF
		_ = sow_kerdock20(&gen, kv, &g_orig)

		// 33% random flips (173,015 wrong cells -> local Dyadic-T + live Kerdock FWHT verify!)
		r33 := u64(0x0203_3001) + u64(si) * 6007
		fill_random_mask(&g_lost, 173_015, &r33)
		apply_xor_mask(&g_recv, &g_orig, &g_lost)
		vk33, rk33 := heal_and_read_kerdock20(&gen, &g_recv, nil, &g_out, &g_scratch)
		if vk33 == kv && Safety_Status(rk33.status) == .CERTIFIED_AUTHENTIC {
			rep.k20_33pct_ok += 1
		}

		// 40% random flips (209,715 wrong cells -> past Dyadic-T cliff -> Stage 2 512-coset live FWHT rescue!)
		r40 := u64(0x0204_0001) + u64(si) * 7001
		fill_random_mask(&g_lost, 209_715, &r40)
		apply_xor_mask(&g_recv, &g_orig, &g_lost)
		vk40, rk40 := heal_and_read_kerdock20(&gen, &g_recv, nil, &g_out, &g_scratch)
		if Safety_Status(rk40.status) == .CERTIFIED_SOUND || Safety_Status(rk40.status) == .CERTIFIED_AUTHENTIC {
			if vk40 == kv { rep.k20_40pct_ok += 1 } else { rep.k20_40pct_miscorr += 1 }
		}
	}
	root = aegis_chain(root, u64(rep.k20_33pct_ok), u64(rep.k20_40pct_ok), u64(rep.sample_k20_val))
	rep.final_receipt_root = root
	return
}
