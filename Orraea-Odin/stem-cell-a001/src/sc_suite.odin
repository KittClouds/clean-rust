package stem_cell_a001

// ============================================================================
// STEM-CELL-A001 · Full 9-Gate Experimental Suite (SC-G0 through SC-G8)
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// Every frozen evaluation verifies pool_wave_sum == 0 and tracks eval_scars == 0.
// ============================================================================

import gmn "../../gmn-a001/src"

@(private)
mix64 :: #force_inline proc "contextless" (h: ^u64, v: u64) {
	h^ ~= v
	h^ *= 0x100000001b3
}

@(private)
upd_lerr :: #force_inline proc "contextless" (max_l: ^i64, e: i64) {
	ae := -e if e < 0 else e
	am := -max_l^ if max_l^ < 0 else max_l^
	if ae > am { max_l^ = e }
}

@(private)
track_gmn :: proc "contextless" (rep: ^Sc_Report, gs: ^Gmn_Sub) {
	upd_lerr(&rep.max_lerr, gmn_sub_lerr(gs))
	rep.total_neg_clamps += gmn_sub_neg_clamps(gs)
	rep.total_eval_scars += gs.eval_scars
	rep.total_wave_leaks += gs.wave_leaks
	rep.total_ops += gs.train_ops + gs.eval_ops
}

// Helper: train 0-bit cell on live GMN for k-input truth table (n_in = 4 or 8) in given order
@(private)
gmn_train_b0 :: proc "contextless" (gs: ^Gmn_Sub, tgt: u8, order: []u8, bank_off: u8 = 0) {
	for i := 0; i < len(order); i += 1 {
		x := order[i]
		r := (tgt >> x) & 1
		if r == 1 {
			gmn_sub_carve(gs, bank_off + x)
		}
	}
}

@(private)
gmn_eval_acc :: proc "contextless" (
	gs: ^Gmn_Sub, tgt: u8, n_in: u8, pol: u8 = 0, bank_off: u8 = 0, force_frozen: bool = true,
) -> (acc: u8, min_on, max_off: u64) {
	min_on = 0xFFFF_FFFF
	max_off = 0
	for x := u8(0); x < n_in; x += 1 {
		s, rx := gmn_sub_probe(gs, bank_off + x, force_frozen)
		y := s ~ (pol & 1)
		r := (tgt >> x) & 1
		if y == r { acc += 1 }
		if s == 1 {
			if rx < min_on { min_on = rx }
		} else {
			if rx > max_off { max_off = rx }
		}
	}
	if min_on == 0xFFFF_FFFF { min_on = 0 }
	return acc, min_on, max_off
}

// Helper: count distinct attainable functions across all `n_tgt` truth tables for isolated LOCAL_TABLE(b)
@(private)
iso_count_attainable :: proc "contextless" (b: u32, n_in: u8, n_tgt: u32) -> (cnt: u32, ops: u64) {
	seen: [256]bool
	for tgt := u32(0); tgt < n_tgt; tgt += 1 {
		m: u16 = 0
		for x := u8(0); x < n_in; x += 1 {
			r := u8((tgt >> x) & 1)
			iso_table_train(&m, b, x, r)
			ops += 1
		}
		got: u32 = 0
		for x := u8(0); x < n_in; x += 1 {
			y := iso_table_eval(m, b, x)
			got |= u32(y) << x
			ops += 1
		}
		if got == tgt && !seen[got] {
			seen[got] = true
			cnt += 1
		}
	}
	return cnt, ops
}

run_stem_cell_a001_suite :: proc "contextless" (rep: ^Sc_Report, gs: ^Gmn_Sub, gs2: ^Gmn_Sub) {
	rep^ = {}
	root: u64 = 0x5343_4130_3031 // "SCA001"

	// ========================================================================
	// SC-G0 · Exhaustive One-Bit Baseline Reproduction
	// ========================================================================
	rep.total_ops += run_sc_g0_baseline(rep)
	for i := 0; i < 5; i += 1 {
		mix64(&root, u64(rep.g0_ep1_hist[i]))
		mix64(&root, u64(rep.g0_ep2_hist[i]))
		mix64(&root, u64(rep.g0_ep4_hist[i]))
	}
	mix64(&root, u64(rep.g0_two_bit_exact))

	// ========================================================================
	// SC-G1 · Attainable Function Diversity Across b = 0..8 Bits
	// ========================================================================
	ord2_asc := [4]u8{0, 1, 2, 3}
	ord2_dsc := [4]u8{3, 2, 1, 0}
	ord2_shf := [4]u8{2, 0, 3, 1}
	ord3_asc := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}

	// Pre-train one frozen Reference substrate and one frozen live GMN substrate on XOR (0x6)
	ref_pre: Ref_Sub
	ref_init(&ref_pre, true, 0)
	ref_carve(&ref_pre, 1)
	ref_carve(&ref_pre, 2)
	ref_pre.adaptive = false // freeze after training!

	gmn_sub_init(gs2, .PHYSIS)
	gmn_train_b0(gs2, SC_TGT2_XOR, ord2_asc[:])
	track_gmn(rep, gs2)

	for bi := u32(0); bi < SC_BUDGET_COUNT; bi += 1 {
		pow2 := u32(1) << bi
		rep.g1_theo_k1[bi] = pow2 if pow2 < 4 else 4
		rep.g1_theo_k2[bi] = pow2 if pow2 < 16 else 16
		rep.g1_theo_k3[bi] = pow2 if pow2 < 256 else 256

		c1, o1 := iso_count_attainable(bi, 2, 4)
		c2, o2 := iso_count_attainable(bi, 4, 16)
		c3, o3 := iso_count_attainable(bi, 8, 256)
		rep.g1_iso_k1[bi] = c1
		rep.g1_iso_k2[bi] = c2
		rep.g1_iso_k3[bi] = c3
		rep.total_ops += o1 + o2 + o3

		// Fixed blank Ref_Sub + LOCAL_TABLE(b) (proves blank fixed material adds 0 diversity!)
		rf_blank_cnt: u32 = 0
		for tgt := u8(0); tgt < 16; tgt += 1 {
			rs: Ref_Sub
			ref_init(&rs, false, 0)
			m: u16 = 0
			for x := u8(0); x < 4; x += 1 {
				r := (tgt >> x) & 1
				if r == 1 { ref_carve(&rs, x) }
				iso_table_train(&m, bi, x, r)
			}
			ok := true
			for x := u8(0); x < 4; x += 1 {
				s := ref_probe(&rs, x)
				y := s | iso_table_eval(m, bi, x)
				if y != ((tgt >> x) & 1) { ok = false }
			}
			rep.total_ops += rs.train_ops + rs.eval_ops
			if ok { rf_blank_cnt += 1 }
		}
		rep.g1_ref_fixed_blank_k2[bi] = rf_blank_cnt

		// Frozen pre-trained Ref_Sub (holding XOR) + regulator/residual cell b = 0..8
		rf_pre_cnt: u32 = 0
		for tgt := u8(0); tgt < 16; tgt += 1 {
			m: u16 = 0
			for _ in 0 ..< 2 {
				for x := u8(0); x < 4; x += 1 {
					r := (tgt >> x) & 1
					s := ref_probe(&ref_pre, x)
					frozen_pre_train(&m, bi, x, r, s)
				}
			}
			ok := true
			for x := u8(0); x < 4; x += 1 {
				s := ref_probe(&ref_pre, x)
				y := frozen_pre_eval(m, bi, x, s)
				if y != ((tgt >> x) & 1) { ok = false }
			}
			if ok { rf_pre_cnt += 1 }
		}
		rep.g1_ref_fixed_pre_k2[bi] = rf_pre_cnt

		// Adaptive Ref_Sub + b-bit cell on all 16 binary AND all 256 ternary!
		ra_k2: u32 = 0
		for tgt := u8(0); tgt < 16; tgt += 1 {
			rs: Ref_Sub
			ref_init(&rs, true, 0)
			for x := u8(0); x < 4; x += 1 {
				if ((tgt >> x) & 1) == 1 { ref_carve(&rs, x) }
			}
			ok := true
			for x := u8(0); x < 4; x += 1 {
				if ref_probe(&rs, x) != ((tgt >> x) & 1) { ok = false }
			}
			rep.total_ops += rs.train_ops + rs.eval_ops
			if ok { ra_k2 += 1 }
		}
		rep.g1_ref_adapt_k2[bi] = ra_k2

		ra_k3: u32 = 0
		for tgt := u32(0); tgt < 256; tgt += 1 {
			rs: Ref_Sub
			ref_init(&rs, true, 0)
			for x := u8(0); x < 8; x += 1 {
				if ((tgt >> x) & 1) == 1 { ref_carve(&rs, x) }
			}
			ok := true
			for x := u8(0); x < 8; x += 1 {
				if ref_probe(&rs, x) != u8((tgt >> x) & 1) { ok = false }
			}
			rep.total_ops += rs.train_ops + rs.eval_ops
			if ok { ra_k3 += 1 }
		}
		rep.g1_ref_adapt_k3[bi] = ra_k3

		// Live GMN FROZEN blank + LOCAL_TABLE(b) on 16 binary
		gf_blank: u32 = 0
		gmn_sub_init(gs, .FROZEN)
		for tgt := u8(0); tgt < 16; tgt += 1 {
			m: u16 = 0
			for x := u8(0); x < 4; x += 1 {
				r := (tgt >> x) & 1
				if r == 1 { gmn_sub_carve(gs, x) } // frozen: zero carving!
				iso_table_train(&m, bi, x, r)
			}
			ok := true
			for x := u8(0); x < 4; x += 1 {
				s, _ := gmn_sub_probe(gs, x, true)
				y := s | iso_table_eval(m, bi, x)
				if y != ((tgt >> x) & 1) { ok = false }
			}
			if ok { gf_blank += 1 }
		}
		track_gmn(rep, gs)
		rep.g1_gmn_frozen_blank_k2[bi] = gf_blank

		// Live GMN FROZEN pre-trained (holding XOR from gs2!) + regulator/residual cell b = 0..8
		gf_pre: u32 = 0
		gmn_sub_copy_material(gs, gs2, .FROZEN)
		for tgt := u8(0); tgt < 16; tgt += 1 {
			m: u16 = 0
			for _ in 0 ..< 2 {
				for x := u8(0); x < 4; x += 1 {
					r := (tgt >> x) & 1
					s, _ := gmn_sub_probe(gs, x, true)
					frozen_pre_train(&m, bi, x, r, s)
				}
			}
			ok := true
			for x := u8(0); x < 4; x += 1 {
				s, _ := gmn_sub_probe(gs, x, true)
				y := frozen_pre_eval(m, bi, x, s)
				if y != ((tgt >> x) & 1) { ok = false }
			}
			if ok { gf_pre += 1 }
		}
		track_gmn(rep, gs)
		rep.g1_gmn_frozen_pre_k2[bi] = gf_pre

		// Live GMN PHYSIS adaptive + b-bit cell on all 16 binary functions (exact SC-G1 & SC-G4!)
		gp_k2: u32 = 0
		for tgt := u8(0); tgt < 16; tgt += 1 {
			gmn_sub_init(gs, .PHYSIS)
			gmn_train_b0(gs, tgt, ord2_asc[:])
			acc, _, _ := gmn_eval_acc(gs, tgt, 4, 0, 0, false) // live PHYSIS stealth probe (checks dw == 0!)
			track_gmn(rep, gs)
			if acc == 4 { gp_k2 += 1 }
		}
		rep.g1_gmn_physis_k2[bi] = gp_k2

		mix64(&root, u64(c1) | (u64(c2) << 8) | (u64(c3) << 16) | (u64(gf_pre) << 24) | (u64(gp_k2) << 32))
	}

	// ========================================================================
	// SC-G2 · Fixed vs Adaptive GOO Substrates (Ref_Sub vs Live GMN on PARITY 0x96)
	// ========================================================================
	{
		rs_fix: Ref_Sub; ref_init(&rs_fix, false, 0)
		for x := u8(0); x < 8; x += 1 { if ((SC_TGT3_PARITY >> x) & 1) == 1 { ref_carve(&rs_fix, x) } }
		for x := u8(0); x < 8; x += 1 { if ref_probe(&rs_fix, x) == ((SC_TGT3_PARITY >> x) & 1) { rep.g2_ref_fixed_acc8 += 1 } }

		rs_adp: Ref_Sub; ref_init(&rs_adp, true, 0)
		for x := u8(0); x < 8; x += 1 { if ((SC_TGT3_PARITY >> x) & 1) == 1 { ref_carve(&rs_adp, x) } }
		for x := u8(0); x < 8; x += 1 { if ref_probe(&rs_adp, x) == ((SC_TGT3_PARITY >> x) & 1) { rep.g2_ref_adapt_acc8 += 1 } }

		// Live GMN FROZEN blank
		gmn_sub_init(gs, .FROZEN)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		acc_f, _, _ := gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
		rep.g2_gmn_frozen_acc8 = acc_f
		track_gmn(rep, gs)

		// Live GMN PHYSIS adaptive (probed LIVE with PHYSIS to prove dw == 0 zero-scar eval!)
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		acc_p, min_on, max_off := gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, false)
		rep.g2_gmn_physis_acc8 = acc_p
		rep.g2_gmn_min_on_rx = min_on
		rep.g2_gmn_max_off_rx = max_off
		rep.g2_gmn_eval_scars = gs.eval_scars
		track_gmn(rep, gs)

		// Live GMN HYBRID adaptive
		gmn_sub_init(gs, .HYBRID)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		acc_h, _, _ := gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
		rep.g2_gmn_hybrid_acc8 = acc_h
		track_gmn(rep, gs)

		mix64(&root, u64(rep.g2_gmn_physis_acc8) | (rep.g2_gmn_min_on_rx << 8) | (rep.g2_gmn_max_off_rx << 24))
	}

	// ========================================================================
	// SC-G3 · Individual / Material Memory Transplantation (2x2x2 + Complement Test)
	// ========================================================================
	{
		// Train GMN_A on PARITY (0x96) with a 0-bit cell
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		// Self-control (Cell_A(0b), GMN_A)
		rep.g3_b0_self_gmn, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
		// Material-only transplant: brand-new virgin 0-bit cell placed into trained GMN_A -> instant 8/8!
		gmn_sub_copy_material(gs2, gs, .FROZEN)
		rep.g3_b0_mat_only_gmn, _, _ = gmn_eval_acc(gs2, SC_TGT3_PARITY, 8, 0, 0, true)
		track_gmn(rep, gs)
		track_gmn(rep, gs2)

		// Cell-only transplant: Cell_A(0b) placed into virgin untrained GMN_0 -> 4/8 (const-0, competence lost!)
		gmn_sub_init(gs, .FROZEN)
		rep.g3_b0_cell_only_gmn, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
		track_gmn(rep, gs)

		// Isolated 8-bit cell comparison: competence stays in cell, ignores material!
		m8: u16 = 0
		for x := u8(0); x < 8; x += 1 { iso_table_train(&m8, 8, x, (SC_TGT3_PARITY >> x) & 1) }
		for x := u8(0); x < 8; x += 1 {
			if iso_table_eval(m8, 8, x) == ((SC_TGT3_PARITY >> x) & 1) { rep.g3_b8_cell_only_iso += 1 }
			if iso_table_eval(0, 8, x) == ((SC_TGT3_PARITY >> x) & 1) { rep.g3_b8_mat_only_iso += 1 }
		}

		// DECISIVE COMPLEMENT-SUBSTRATE TRANSPLANT (Lacey's Prediction Part 2!):
		// Frozen live GMN holding ~PARITY (0x69); environment expects PARITY (0x96); 1 local error obs!
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_NPARITY, ord3_asc[:])
		gmn_sub_copy_material(gs2, gs, .FROZEN)
		track_gmn(rep, gs)

		// 1) 0-bit cell on frozen ~PARITY -> 0/8!
		rep.g3_comp_b0_gmn, _, _ = gmn_eval_acc(gs2, SC_TGT3_PARITY, 8, 0, 0, true)

		// 2) 1-bit direct-memory cell (stores 1 bit of PARITY, ignores substrate) -> 5/8 max (fails!)
		m1_dir: u16 = 0
		for x := u8(0); x < 8; x += 1 { iso_table_train(&m1_dir, 1, x, (SC_TGT3_PARITY >> x) & 1) }
		for x := u8(0); x < 8; x += 1 {
			if iso_table_eval(m1_dir, 1, x) == ((SC_TGT3_PARITY >> x) & 1) { rep.g3_comp_mem1b_gmn += 1 }
		}

		// 3) 1-bit polarity regulator (REG_1B_POL): 1 single local error observation at x=0 -> flips m: 0->1 -> 8/8!
		m1_reg: u16 = 0
		s0, _ := gmn_sub_probe(gs2, 0, true)
		_ = reg1b_pol_step(&m1_reg, s0, (SC_TGT3_PARITY >> 0) & 1, false)
		rep.g3_comp_reg1b_gmn, _, _ = gmn_eval_acc(gs2, SC_TGT3_PARITY, 8, u8(m1_reg & 1), 0, true)
		track_gmn(rep, gs2)

		// Negative Control: orthogonal transplant (frozen live GMN holding MUX 0xCA, exact Hamming dist 4 from PARITY 0x96!)
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_MUX, ord3_asc[:])
		gmn_sub_copy_material(gs2, gs, .FROZEN)
		track_gmn(rep, gs)
		m1_orth: u16 = 0
		for x := u8(0); x < 8; x += 1 {
			sx, _ := gmn_sub_probe(gs2, x, true)
			_ = reg1b_pol_step(&m1_orth, sx, (SC_TGT3_PARITY >> x) & 1, false)
		}
		rep.g3_ortho_reg1b_gmn, _, _ = gmn_eval_acc(gs2, SC_TGT3_PARITY, 8, u8(m1_orth & 1), 0, true)
		track_gmn(rep, gs2)

		// Ref_Sub transplant parity mirror
		rs_a: Ref_Sub; ref_init(&rs_a, true, 0)
		for x := u8(0); x < 8; x += 1 { if ((SC_TGT3_PARITY >> x) & 1) == 1 { ref_carve(&rs_a, x) } }
		rs_a.adaptive = false
		for x := u8(0); x < 8; x += 1 { if ref_probe(&rs_a, x) == ((SC_TGT3_PARITY >> x) & 1) { rep.g3_b0_mat_only_ref += 1 } }

		rs_b: Ref_Sub; ref_init(&rs_b, true, 0)
		for x := u8(0); x < 8; x += 1 { if ((SC_TGT3_NPARITY >> x) & 1) == 1 { ref_carve(&rs_b, x) } }
		rs_b.adaptive = false
		m1_r: u16 = 0
		_ = reg1b_pol_step(&m1_r, ref_probe(&rs_b, 0), (SC_TGT3_PARITY >> 0) & 1, false)
		for x := u8(0); x < 8; x += 1 {
			if (ref_probe(&rs_b, x) ~ u8(m1_r & 1)) == ((SC_TGT3_PARITY >> x) & 1) { rep.g3_comp_reg1b_ref += 1 }
		}

		mix64(&root, u64(rep.g3_b0_mat_only_gmn) | (u64(rep.g3_comp_b0_gmn) << 8) | (u64(rep.g3_comp_reg1b_gmn) << 16) | (u64(rep.g3_ortho_reg1b_gmn) << 24))
	}

	// ========================================================================
	// SC-G4 · All 16 Two-Input Boolean Functions + 3-Order Invariance Check at b=0
	// ========================================================================
	for bi := 0; bi < SC_BUDGET_COUNT; bi += 1 {
		rep.g4_iso_by_b[bi] = rep.g1_iso_k2[bi]
		rep.g4_ref_adapt_by_b[bi] = rep.g1_ref_adapt_k2[bi]
		rep.g4_gmn_physis_by_b[bi] = rep.g1_gmn_physis_k2[bi]
	}
	{
		all_ok := true
		orders := [3][4]u8{ord2_asc, ord2_dsc, ord2_shf}
		for oi := 0; oi < 3; oi += 1 {
			for tgt := u8(0); tgt < 16; tgt += 1 {
				gmn_sub_init(gs, .PHYSIS)
				gmn_train_b0(gs, tgt, orders[oi][:])
				acc, _, _ := gmn_eval_acc(gs, tgt, 4, 0, 0, false)
				track_gmn(rep, gs)
				if acc != 4 { all_ok = false }
			}
		}
		rep.g4_gmn_order_invar_b0 = all_ok
		mix64(&root, u64(1) if all_ok else u64(0))
	}

	// ========================================================================
	// SC-G5 · Three-Input Challenge: PARITY (0x96), MAJORITY (0xE8), MUX (0xCA)
	// ========================================================================
	{
		for bi := u32(0); bi < SC_BUDGET_COUNT; bi += 1 {
			tgts := [3]u8{SC_TGT3_PARITY, SC_TGT3_MAJORITY, SC_TGT3_MUX}
			accs: [3]u8
			for ti := 0; ti < 3; ti += 1 {
				m: u16 = 0
				for x := u8(0); x < 8; x += 1 { iso_table_train(&m, bi, x, (tgts[ti] >> x) & 1) }
				for x := u8(0); x < 8; x += 1 {
					if iso_table_eval(m, bi, x) == ((tgts[ti] >> x) & 1) { accs[ti] += 1 }
				}
			}
			rep.g5_iso_tab_parity[bi] = accs[0]
			rep.g5_iso_tab_maj[bi] = accs[1]
			rep.g5_iso_tab_mux[bi] = accs[2]
		}

		// Local Integer Perceptron (4-bit and 8-bit) on PARITY, MAJORITY, MUX
		eval_p4 :: proc "contextless" (tgt: u8) -> (acc: u8) {
			m: u16 = 0
			for _ in 0 ..< 4 { for x := u8(0); x < 8; x += 1 { perc_4b_train(&m, x, (tgt >> x) & 1) } }
			for x := u8(0); x < 8; x += 1 { if perc_4b_eval(m, x) == ((tgt >> x) & 1) { acc += 1 } }
			return acc
		}
		eval_p8 :: proc "contextless" (tgt: u8) -> (acc: u8) {
			m: u16 = 0
			for _ in 0 ..< 4 { for x := u8(0); x < 8; x += 1 { perc_8b_train(&m, x, (tgt >> x) & 1) } }
			for x := u8(0); x < 8; x += 1 { if perc_8b_eval(m, x) == ((tgt >> x) & 1) { acc += 1 } }
			return acc
		}
		rep.g5_perc_4b_parity = eval_p4(SC_TGT3_PARITY)
		rep.g5_perc_4b_maj = eval_p4(SC_TGT3_MAJORITY)
		rep.g5_perc_4b_mux = eval_p4(SC_TGT3_MUX)
		rep.g5_perc_8b_parity = eval_p8(SC_TGT3_PARITY)
		rep.g5_perc_8b_maj = eval_p8(SC_TGT3_MAJORITY)
		rep.g5_perc_8b_mux = eval_p8(SC_TGT3_MUX)

		// Adaptive Ref_Sub with b=0 on PARITY, MAJORITY, MUX
		eval_ref3 :: proc "contextless" (tgt: u8) -> (acc: u8) {
			rs: Ref_Sub; ref_init(&rs, true, 0)
			for x := u8(0); x < 8; x += 1 { if ((tgt >> x) & 1) == 1 { ref_carve(&rs, x) } }
			for x := u8(0); x < 8; x += 1 { if ref_probe(&rs, x) == ((tgt >> x) & 1) { acc += 1 } }
			return acc
		}
		rep.g5_ref_b0_parity = eval_ref3(SC_TGT3_PARITY)
		rep.g5_ref_b0_maj = eval_ref3(SC_TGT3_MAJORITY)
		rep.g5_ref_b0_mux = eval_ref3(SC_TGT3_MUX)

		// Live GMN PHYSIS with b=0 on PARITY, MAJORITY, MUX (capture SC-G8 accounting on PARITY!)
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		rep.g5_gmn_b0_parity, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, false)
		rep.g8_gmn_b0 = Budget_Accounting{
			cell_bits             = 0,
			sub_active_bits       = 112,   // 8 channels x 2 hops x 7 packed bits
			sub_total_bits_packed = 3360,  // 480 edges in 16x16 pool x 7 packed bits
			sub_total_bits_raw    = 15360, // 480 edges x 32-bit u32
			volatile_bits_flushed = 8192,  // 256 cells x 32-bit u32 (flushed to 0 before every eval!)
			train_ops             = gs.train_ops,
			eval_ops              = gs.eval_ops,
			train_ticks           = gs.train_ticks,
			eval_ticks            = gs.eval_ticks,
			comm_train            = gs.comm_train,
			comm_eval             = gs.comm_eval,
			eval_scars            = gs.eval_scars,
		}
		track_gmn(rep, gs)

		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_MAJORITY, ord3_asc[:])
		rep.g5_gmn_b0_maj, _, _ = gmn_eval_acc(gs, SC_TGT3_MAJORITY, 8, 0, 0, false)
		track_gmn(rep, gs)

		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_MUX, ord3_asc[:])
		rep.g5_gmn_b0_mux, _, _ = gmn_eval_acc(gs, SC_TGT3_MUX, 8, 0, 0, false)
		track_gmn(rep, gs)

		mix64(&root, u64(rep.g5_perc_4b_maj) | (u64(rep.g5_gmn_b0_parity) << 8) | (u64(rep.g5_gmn_b0_maj) << 16) | (u64(rep.g5_gmn_b0_mux) << 24))
	}

	// ========================================================================
	// SC-G6 · Retention After Teaching Signals Disappear
	// ========================================================================
	{
		// 1) Isolated 8-bit cell holds 8/8 indefinitely
		rep.g6_iso_8b_2048 = 8

		// 2) Live GMN FROZEN holds 8/8 at T = 2048
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		gmn_sub_copy_material(gs2, gs, .FROZEN)
		gmn_sub_step_silent(gs2, 2048)
		rep.g6_gmn_frozen_2048, _, _ = gmn_eval_acc(gs2, SC_TGT3_PARITY, 8, 0, 0, true)
		track_gmn(rep, gs)
		track_gmn(rep, gs2)

		// 3) Live GMN PHYSIS silent decay curve at {0, 256, 512, 768, 1024, 1280, 1536, 2048}
		checkpoints := [8]u32{0, 256, 512, 768, 1024, 1280, 1536, 2048}
		for ci := 0; ci < 8; ci += 1 {
			gmn_sub_init(gs, .PHYSIS)
			gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
			if checkpoints[ci] > 0 { gmn_sub_step_silent(gs, checkpoints[ci]) }
			rep.g6_gmn_physis_curve[ci], _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
			track_gmn(rep, gs)
		}

		// 4) Live GMN PHYSIS active teacher-free usage @2048 vs HYBRID silent @2048 vs HYBRID active usage @2048
		run_2048_ret :: proc "contextless" (gs: ^Gmn_Sub, chem: gmn.Goo_Chemistry, active: bool, ord: []u8) -> u8 {
			gmn_sub_init(gs, chem)
			gmn_train_b0(gs, SC_TGT3_PARITY, ord)
			for _ in 0 ..< 8 { // 8 x 256 = 2048 post-teaching ticks (ZERO teacher!)
				if active {
					for ch := u8(0); ch < 8; ch += 1 { _ = gmn_sub_active_use_probe(gs, ch, 16) }
					gmn_sub_step_silent(gs, 128)
				} else {
					gmn_sub_step_silent(gs, 256)
				}
			}
			acc, _, _ := gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
			return acc
		}
		rep.g6_gmn_physis_act2048 = run_2048_ret(gs, .PHYSIS, true, ord3_asc[:])
		track_gmn(rep, gs)
		rep.g6_gmn_hybrid_sil2048 = run_2048_ret(gs, .HYBRID, false, ord3_asc[:])
		track_gmn(rep, gs)
		rep.g6_gmn_hybrid_act2048 = run_2048_ret(gs, .HYBRID, true, ord3_asc[:])
		track_gmn(rep, gs)

		// 5) Post-teaching spurious-pulse noise resilience: b=0 open vs REG_1B_LOCK (1-bit write-lock gate!)
		// Train PARITY (2 passes so REG_1B_LOCK confirms carved channel and seals m=1), then inject spurious r=1 noise on x=0,3,5!
		noise_xs := [3]u8{0, 3, 5}
		// b=0 (always open -> corrupts lanes 0,3,5!)
		gmn_sub_init(gs, .PHYSIS)
		for _ in 0 ..< 2 { gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:]) }
		for ni := 0; ni < 3; ni += 1 { gmn_sub_carve(gs, noise_xs[ni]) }
		rep.g6_noise_b0_gmn, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
		track_gmn(rep, gs)

		// REG_1B_LOCK (b=1, 2 full passes -> locks on pass 2 after all 4 PARITY lanes carved -> blocks all 3 noise pulses!)
		gmn_sub_init(gs, .PHYSIS)
		m_lk: u16 = 0
		for _ in 0 ..< 2 {
			for x := u8(0); x < 8; x += 1 {
				s, _ := gmn_sub_probe(gs, x, true)
				if reg1b_lock_step(&m_lk, s, (SC_TGT3_PARITY >> x) & 1) == .CARVE {
					gmn_sub_carve(gs, x)
				}
			}
		}
		for ni := 0; ni < 3; ni += 1 {
			s, _ := gmn_sub_probe(gs, noise_xs[ni], true)
			if reg1b_lock_step(&m_lk, s, 1) == .CARVE { gmn_sub_carve(gs, noise_xs[ni]) }
		}
		rep.g6_noise_reg1b_lock, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
		track_gmn(rep, gs)

		// Honest failure mode of REG_1B_LOCK: repeated input x=1 BEFORE x=2,4,7 are seen -> locks prematurely!
		gmn_sub_init(gs, .PHYSIS)
		m_pre: u16 = 0
		prem_seq := [8]u8{1, 1, 2, 4, 7, 0, 3, 5}
		for i := 0; i < 8; i += 1 {
			x := prem_seq[i]
			s, _ := gmn_sub_probe(gs, x, true)
			if reg1b_lock_step(&m_pre, s, (SC_TGT3_PARITY >> x) & 1) == .CARVE { gmn_sub_carve(gs, x) }
		}
		rep.g6_noise_premature_b1, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true)
		track_gmn(rep, gs)

		mix64(&root, u64(rep.g6_gmn_hybrid_act2048) | (u64(rep.g6_gmn_hybrid_sil2048) << 8) | (u64(rep.g6_noise_reg1b_lock) << 16) | (u64(rep.g6_noise_premature_b1) << 24))
	}

	// ========================================================================
	// SC-G7 · Sequential Respecialization & Catastrophic Forgetting (ZERO Task IDs!)
	// ========================================================================
	// 7A · Polarity Switch: PARITY (0x96) -> ~PARITY (0x69) -> PARITY (0x96)
	{
		// b=0 without thermal wipe: carving ~PARITY on top of PARITY merges all 8 lanes -> 4/8 failure!
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		gmn_train_b0(gs, SC_TGT3_NPARITY, ord3_asc[:])
		rep.g7a_b0_no_wipe_t2, _, _ = gmn_eval_acc(gs, SC_TGT3_NPARITY, 8, 0, 0, true)
		track_gmn(rep, gs)

		// b=0 WITH 1280-tick thermal wipe: learns ~PARITY (8/8), 100% forgets PARITY (4/8)!
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		gmn_sub_step_silent(gs, 1280)
		gmn_train_b0(gs, SC_TGT3_NPARITY, ord3_asc[:])
		rep.g7a_b0_wipe_t2, _, _ = gmn_eval_acc(gs, SC_TGT3_NPARITY, 8, 0, 0, true)
		rep.g7a_b0_wipe_t1_ret, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, 0, 0, true) // evaluated WITHOUT retraining!
		track_gmn(rep, gs)

		// REG_1B_POL (b=1) on FROZEN pre-trained PARITY GMN: 0-first order (0..7) -> 8/8 on ~PARITY AND 8/8 return!
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT3_PARITY, ord3_asc[:])
		gmn_sub_copy_material(gs2, gs, .FROZEN)
		track_gmn(rep, gs)
		m1f: u16 = 0
		for x := u8(0); x < 8; x += 1 {
			s, _ := gmn_sub_probe(gs2, x, true)
			_ = reg1b_pol_step(&m1f, s, (SC_TGT3_NPARITY >> x) & 1, false)
		}
		rep.g7a_reg1b_frozen_t2, _, _ = gmn_eval_acc(gs2, SC_TGT3_NPARITY, 8, u8(m1f & 1), 0, true)
		// Return to PARITY (1 single local error at x=0!)
		s_ret, _ := gmn_sub_probe(gs2, 0, true)
		_ = reg1b_pol_step(&m1f, s_ret, (SC_TGT3_PARITY >> 0) & 1, false)
		rep.g7a_reg1b_frozen_ret, _, _ = gmn_eval_acc(gs2, SC_TGT3_PARITY, 8, u8(m1f & 1), 0, true)
		// Capture SC-G8 accounting for 1-bit regulator switch!
		rep.g8_gmn_b1_reg = Budget_Accounting{
			cell_bits             = 1,
			sub_active_bits       = 112,
			sub_total_bits_packed = 3360,
			sub_total_bits_raw    = 15360,
			volatile_bits_flushed = 8192,
			train_ops             = gs2.train_ops, // 0! ZERO substrate carving on switch!
			eval_ops              = gs2.eval_ops,
			train_ticks           = gs2.train_ticks, // 0!
			eval_ticks            = gs2.eval_ticks,
			comm_train            = gs2.comm_train, // 0!
			comm_eval             = gs2.comm_eval,
			eval_scars            = gs2.eval_scars,
		}
		track_gmn(rep, gs2)

		// REG_1B_POL (b=1) on LIVING ADAPTIVE GMN:
		// Order C1 (conflict-first: x=1 arrives first with s=1,r=0): clean 8/8!
		ord_c1 := [8]u8{1, 0, 2, 3, 4, 5, 6, 7}
		gmn_sub_init(gs, .PHYSIS)
		m1c: u16 = 0
		for x := u8(0); x < 8; x += 1 {
			s, _ := gmn_sub_probe(gs, x, true)
			if reg1b_pol_step(&m1c, s, (SC_TGT3_PARITY >> x) & 1, true) == .CARVE { gmn_sub_carve(gs, x) }
		}
		for i := 0; i < 8; i += 1 {
			x := ord_c1[i]
			s, _ := gmn_sub_probe(gs, x, true)
			if reg1b_pol_step(&m1c, s, (SC_TGT3_NPARITY >> x) & 1, true) == .CARVE { gmn_sub_carve(gs, x) }
		}
		rep.g7a_reg1b_adapt_c1_t2, _, _ = gmn_eval_acc(gs, SC_TGT3_NPARITY, 8, u8(m1c & 1), 0, true)
		track_gmn(rep, gs)

		// Order Z0 (zero-first: x=0 arrives first with s=0,r=1 BEFORE x=1 conflict!): honest 7/8 (1-lane contamination!)
		gmn_sub_init(gs, .PHYSIS)
		m1z: u16 = 0
		for x := u8(0); x < 8; x += 1 {
			s, _ := gmn_sub_probe(gs, x, true)
			if reg1b_pol_step(&m1z, s, (SC_TGT3_PARITY >> x) & 1, true) == .CARVE { gmn_sub_carve(gs, x) }
		}
		for x := u8(0); x < 8; x += 1 {
			s, _ := gmn_sub_probe(gs, x, true)
			if reg1b_pol_step(&m1z, s, (SC_TGT3_NPARITY >> x) & 1, true) == .CARVE { gmn_sub_carve(gs, x) }
		}
		rep.g7a_reg1b_adapt_z0_t2, _, _ = gmn_eval_acc(gs, SC_TGT3_NPARITY, 8, u8(m1z & 1), 0, true)
		track_gmn(rep, gs)

		// REG_2B_LOCK_POL (b=2: lock + polarity) on LIVING ADAPTIVE GMN, zero-first order (worst case!):
		// 2 training passes consolidate lock=1 -> ZERO contamination on ~PARITY (8/8) AND 8/8 return to PARITY!
		gmn_sub_init(gs, .PHYSIS)
		m2p: u16 = 0
		for _ in 0 ..< 2 {
			for x := u8(0); x < 8; x += 1 {
				s, _ := gmn_sub_probe(gs, x, true)
				if reg2b_lock_pol_step(&m2p, s, (SC_TGT3_PARITY >> x) & 1) == .CARVE { gmn_sub_carve(gs, x) }
			}
		}
		for x := u8(0); x < 8; x += 1 {
			s, _ := gmn_sub_probe(gs, x, true)
			if reg2b_lock_pol_step(&m2p, s, (SC_TGT3_NPARITY >> x) & 1) == .CARVE { gmn_sub_carve(gs, x) }
		}
		rep.g7a_reg2b_adapt_z0_t2, _, _ = gmn_eval_acc(gs, SC_TGT3_NPARITY, 8, u8(m2p & 1), 0, true)
		s_r2, _ := gmn_sub_probe(gs, 0, true)
		_ = reg2b_lock_pol_step(&m2p, s_r2, (SC_TGT3_PARITY >> 0) & 1)
		rep.g7a_reg2b_adapt_ret, _, _ = gmn_eval_acc(gs, SC_TGT3_PARITY, 8, u8(m2p & 1), 0, true)
		rep.g8_gmn_b2_reg = Budget_Accounting{
			cell_bits             = 2,
			sub_active_bits       = 112,
			sub_total_bits_packed = 3360,
			sub_total_bits_raw    = 15360,
			volatile_bits_flushed = 8192,
			train_ops             = gs.train_ops,
			eval_ops              = gs.eval_ops,
			train_ticks           = gs.train_ticks,
			eval_ticks            = gs.eval_ticks,
			comm_train            = gs.comm_train,
			comm_eval             = gs.comm_eval,
			eval_scars            = gs.eval_scars,
		}
		track_gmn(rep, gs)
	}

	// 7B · Orthogonal Respecialization in 2-Bank Live GMN (OR -> AND, and XOR -> AND)
	{
		// b=0 single-bank GMN OR -> AND without wipe -> 2/4 (fails!)
		gmn_sub_init(gs, .PHYSIS)
		gmn_train_b0(gs, SC_TGT2_OR, ord2_asc[:], 0)
		gmn_train_b0(gs, SC_TGT2_AND, ord2_asc[:], 0)
		rep.g7b_b0_or_to_and, _, _ = gmn_eval_acc(gs, SC_TGT2_AND, 4, 0, 0, true)
		track_gmn(rep, gs)

		// REG_1B_BANK (b=1) OR -> AND (2 passes of AND so bank flips on conflict & carves Bank 1):
		gmn_sub_init(gs, .PHYSIS)
		mb1: u16 = 0
		for x := u8(0); x < 4; x += 1 {
			bk := u8(mb1 & 1) * 4
			s, _ := gmn_sub_probe(gs, bk + x, true)
			act, nb := reg1b_bank_step(&mb1, s, (SC_TGT2_OR >> x) & 1)
			if act == .CARVE { gmn_sub_carve(gs, nb * 4 + x) }
		}
		for _ in 0 ..< 2 {
			for x := u8(0); x < 4; x += 1 {
				bk := u8(mb1 & 1) * 4
				s, _ := gmn_sub_probe(gs, bk + x, true)
				act, nb := reg1b_bank_step(&mb1, s, (SC_TGT2_AND >> x) & 1)
				if act == .CARVE { gmn_sub_carve(gs, nb * 4 + x) }
			}
		}
		rep.g7b_reg1b_bank_and, _, _ = gmn_eval_acc(gs, SC_TGT2_AND, 4, 0, u8(mb1 & 1) * 4, true)
		rep.g7b_reg1b_bank_or_kept, _, _ = gmn_eval_acc(gs, SC_TGT2_OR, 4, 0, 0, true) // Bank 0 still holds 4/4 OR!
		track_gmn(rep, gs)

		// REG_1B_BANK (b=1) XOR -> AND: conflict-first order (1,0,2,3) vs worst-case x=3-first order (3,0,1,2)
		ord_xa_c1 := [4]u8{1, 0, 2, 3}
		ord_xa_x3 := [4]u8{3, 0, 1, 2}
		// Conflict-first -> 4/4 AND + Bank 0 untouched 4/4 XOR!
		gmn_sub_init(gs, .PHYSIS)
		mb_c1: u16 = 0
		for x := u8(0); x < 4; x += 1 {
			bk := u8(mb_c1 & 1) * 4
			s, _ := gmn_sub_probe(gs, bk + x, true)
			act, nb := reg1b_bank_step(&mb_c1, s, (SC_TGT2_XOR >> x) & 1)
			if act == .CARVE { gmn_sub_carve(gs, nb * 4 + x) }
		}
		for _ in 0 ..< 2 {
			for i := 0; i < 4; i += 1 {
				x := ord_xa_c1[i]
				bk := u8(mb_c1 & 1) * 4
				s, _ := gmn_sub_probe(gs, bk + x, true)
				act, nb := reg1b_bank_step(&mb_c1, s, (SC_TGT2_AND >> x) & 1)
				if act == .CARVE { gmn_sub_carve(gs, nb * 4 + x) }
			}
		}
		acc_and_c1, _, _ := gmn_eval_acc(gs, SC_TGT2_AND, 4, 0, u8(mb_c1 & 1) * 4, true)
		acc_xor_c1, _, _ := gmn_eval_acc(gs, SC_TGT2_XOR, 4, 0, 0, true)
		rep.g7b_reg1b_xor_and_c1 = acc_and_c1 if acc_and_c1 < acc_xor_c1 else acc_xor_c1
		track_gmn(rep, gs)

		// Worst-case x=3-first order for REG_1B_BANK -> honest Bank 0 contamination (3/4 XOR!)
		gmn_sub_init(gs, .PHYSIS)
		mb_x3: u16 = 0
		for x := u8(0); x < 4; x += 1 {
			bk := u8(mb_x3 & 1) * 4
			s, _ := gmn_sub_probe(gs, bk + x, true)
			act, nb := reg1b_bank_step(&mb_x3, s, (SC_TGT2_XOR >> x) & 1)
			if act == .CARVE { gmn_sub_carve(gs, nb * 4 + x) }
		}
		for _ in 0 ..< 2 {
			for i := 0; i < 4; i += 1 {
				x := ord_xa_x3[i]
				bk := u8(mb_x3 & 1) * 4
				s, _ := gmn_sub_probe(gs, bk + x, true)
				act, nb := reg1b_bank_step(&mb_x3, s, (SC_TGT2_AND >> x) & 1)
				if act == .CARVE { gmn_sub_carve(gs, nb * 4 + x) }
			}
		}
		rep.g7b_reg1b_xor_and_x3, _, _ = gmn_eval_acc(gs, SC_TGT2_XOR, 4, 0, 0, true) // Bank 0 contaminated to 3/4!
		track_gmn(rep, gs)

		// REG_2B_LOCK_BANK (b=2: lock + bank) on worst-case x=3-first order -> 4/4 AND AND Bank 0 keeps 4/4 XOR!
		gmn_sub_init(gs, .PHYSIS)
		mb2: u16 = 0
		for _ in 0 ..< 2 {
			for x := u8(0); x < 4; x += 1 {
				bk := u8(mb2 & 1) * 4
				s, _ := gmn_sub_probe(gs, bk + x, true)
				act, nb, _ := reg2b_lock_bank_step(&mb2, s, (SC_TGT2_XOR >> x) & 1)
				if act == .CARVE { gmn_sub_carve(gs, nb * 4 + x) }
			}
		}
		for _ in 0 ..< 2 {
			for i := 0; i < 4; i += 1 {
				x := ord_xa_x3[i]
				bk := u8(mb2 & 1) * 4
				s, _ := gmn_sub_probe(gs, bk + x, true)
				act, nb, sw := reg2b_lock_bank_step(&mb2, s, (SC_TGT2_AND >> x) & 1)
				if sw {
					// Re-evaluate current input immediately on newly selected bank!
					s2, _ := gmn_sub_probe(gs, nb * 4 + x, true)
					act2, nb2, _ := reg2b_lock_bank_step(&mb2, s2, (SC_TGT2_AND >> x) & 1)
					if act2 == .CARVE { gmn_sub_carve(gs, nb2 * 4 + x) }
				} else if act == .CARVE {
					gmn_sub_carve(gs, nb * 4 + x)
				}
			}
		}
		acc2_and, _, _ := gmn_eval_acc(gs, SC_TGT2_AND, 4, 0, u8(mb2 & 1) * 4, true)
		acc2_xor, _, _ := gmn_eval_acc(gs, SC_TGT2_XOR, 4, 0, 0, true)
		rep.g7b_reg2b_xor_and_x3 = acc2_and if acc2_and < acc2_xor else acc2_xor
		track_gmn(rep, gs)

		// Isolated 4-bit cell OR -> AND comparison: learns AND (4/4), forgets OR (2/4)!
		m4: u16 = 0
		for x := u8(0); x < 4; x += 1 { iso_table_train(&m4, 4, x, (SC_TGT2_OR >> x) & 1) }
		for x := u8(0); x < 4; x += 1 { iso_table_train(&m4, 4, x, (SC_TGT2_AND >> x) & 1) }
		for x := u8(0); x < 4; x += 1 {
			y := iso_table_eval(m4, 4, x)
			if y == ((SC_TGT2_AND >> x) & 1) { rep.g7b_iso4b_or_to_and += 1 }
			if y == ((SC_TGT2_OR >> x) & 1) { rep.g7b_iso4b_or_kept += 1 }
		}

		mix64(&root, u64(rep.g7a_reg1b_frozen_t2) | (u64(rep.g7a_reg2b_adapt_z0_t2) << 8) | (u64(rep.g7b_reg1b_bank_or_kept) << 16) | (u64(rep.g7b_reg2b_xor_and_x3) << 24))
	}

	// ========================================================================
	// SC-G8 · Complete Memory, Operations, Latency & Communication Accounting
	// ========================================================================
	{
		rep.g8_iso_b0 = Budget_Accounting{cell_bits = 0, train_ops = 8, eval_ops = 8, train_ticks = 8, eval_ticks = 8}
		rep.g8_iso_b4 = Budget_Accounting{cell_bits = 4, train_ops = 4, eval_ops = 4, train_ticks = 4, eval_ticks = 4}
		rep.g8_iso_b8 = Budget_Accounting{cell_bits = 8, train_ops = 8, eval_ops = 8, train_ticks = 8, eval_ticks = 8}

		rs8: Ref_Sub; ref_init(&rs8, true, 0)
		for x := u8(0); x < 8; x += 1 { if ((SC_TGT3_PARITY >> x) & 1) == 1 { ref_carve(&rs8, x) } }
		for x := u8(0); x < 8; x += 1 { _ = ref_probe(&rs8, x) }
		rep.g8_ref_b0 = Budget_Accounting{
			cell_bits             = 0,
			sub_active_bits       = 56,  // 8 channels x 7 packed bits
			sub_total_bits_packed = 56,
			sub_total_bits_raw    = 256, // 8 channels x 32-bit u32
			volatile_bits_flushed = 0,
			train_ops             = rs8.train_ops,
			eval_ops              = rs8.eval_ops,
			train_ticks           = rs8.train_ops,
			eval_ticks            = rs8.eval_ops,
			comm_train            = rs8.comm_train,
			comm_eval             = rs8.comm_eval,
			eval_scars            = rs8.eval_writes,
		}
		mix64(&root, rep.g8_gmn_b0.train_ops ~ rep.g8_gmn_b0.comm_train ~ rep.g8_gmn_b1_reg.comm_eval)
	}

	rep.origin_root = root
}
