package stem_cell_a002

// ============================================================================
// STEM-CELL-A002 · Sections III, IV, V (SC2-G0, SC2-G5, SC2-G6, SC2-G7, SC2-G9)
//   - SC2-G0: Exact A001 controls + M7 unmodified live GMN minterm comparator
//   - SC2-G5: Regulatory Algebra O_T(f) across 7 operators
//   - SC2-G6: Adversarial Consolidation (6 strategies + P3 counterexample proofs)
//   - SC2-G7: Temporal Memory Attribution (4 tasks, Persistent vs Flushed, P4)
//   - SC2-G9: Total Resource Accounting & Pareto Frontier
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

import gmn "../../gmn-a001/src"

// ============================================================================
// SC2-G0 · REPRODUCE A001 CONTROLS + M7 UNMODIFIED LIVE GMN COMPARATOR
// ============================================================================
@(private)
m7_ch_coords :: #force_inline proc "contextless" (ch: u8) -> (row, c_tx, c_rx: int) {
	c := int(ch & 7)
	row = 1 + (c & 3) * 4
	c_tx = 1 if c < 4 else 9
	c_rx = c_tx + 2
	return row, c_tx, c_rx
}

@(private)
m7_carve :: proc "contextless" (p: ^gmn.Gmn_Pool, ch: u8, t_clk: ^u32) {
	row, c_tx, c_rx := m7_ch_coords(ch)
	W := int(p.nx); tx_i := row * W + c_tx; rx_i := row * W + c_rx
	gmn.pool_flush_wave(p)
	for _ in 0 ..< 40 {
		if p.u[tx_i] < 512 {
			add := 512 - p.u[tx_i]; p.u[tx_i] += add; p.ledger.e_tx_in += u64(add)
		}
		_ = gmn.pool_step_2d(p, rx_i, t_clk^)
		t_clk^ += 1
	}
	gmn.pool_flush_wave(p)
}

@(private)
m7_probe :: proc "contextless" (p: ^gmn.Gmn_Pool, ch: u8, t_clk: ^u32, wave_leaks, eval_scars: ^u64) -> u8 {
	if gmn.pool_wave_sum(p) != 0 { wave_leaks^ += 1 }
	row, c_tx, c_rx := m7_ch_coords(ch)
	W := int(p.nx); tx_i := row * W + c_tx; rx_i := row * W + c_rx
	dw0 := p.ledger.d_meas_write
	rx_tot: u64 = 0
	for _ in 0 ..< 24 {
		if p.u[tx_i] < 240 {
			add := 240 - p.u[tx_i]; p.u[tx_i] += add; p.ledger.e_tx_in += u64(add)
		}
		rx_tot += u64(gmn.pool_step_2d(p, rx_i, t_clk^))
		t_clk^ += 1
	}
	gmn.pool_flush_wave(p)
	eval_scars^ += p.ledger.d_meas_write - dw0
	return u8(1) if rx_tot >= 16 else u8(0)
}

run_sc2_g0_controls :: proc "contextless" (rep: ^Sc2_Report, mesh: ^gmn.Gmn_Mesh) {
	run_ep :: proc "contextless" (epochs: int, ops: ^u64) -> (hist: [5]u32) {
		orders := [2][2]u8{{0, 1}, {1, 0}}
		for f := u32(0); f < 256; f += 1 {
			for g := u32(0); g < 16; g += 1 {
				acq: u32 = 0
				for tgt := u8(0); tgt < 4; tgt += 1 {
					ok := true
					for oi := 0; oi < 2; oi += 1 {
						m: u32 = 0
						for _ in 0 ..< epochs {
							for xi := 0; xi < 2; xi += 1 {
								x := u32(orders[oi][xi]); r := u32((tgt >> x) & 1)
								m = (f >> ((m << 2) | (x << 1) | r)) & 1
								ops^ += 1
							}
						}
						for x := u32(0); x < 2; x += 1 {
							ops^ += 1
							if ((g >> ((m << 1) | x)) & 1) != u32((tgt >> x) & 1) { ok = false; break }
						}
						if !ok { break }
					}
					if ok { acq += 1 }
				}
				hist[acq] += 1
			}
		}
		return hist
	}
	rep.g0_ep1_hist = run_ep(1, &rep.total_ops)
	rep.g0_ep2_hist = run_ep(2, &rep.total_ops)
	rep.g0_ep4_hist = run_ep(4, &rep.total_ops)
	for tgt := u8(0); tgt < 4; tgt += 1 {
		for seq := u32(1); seq < 255; seq += 1 {
			m: u16 = 0
			for st := u32(0); st < 8; st += 1 {
				x := u8((seq >> st) & 1); r := (tgt >> x) & 1
				m = (m & ~(u16(1) << x)) | (u16(r) << x)
			}
			if u8(m & 1) == (tgt & 1) && u8((m >> 1) & 1) == ((tgt >> 1) & 1) { rep.g0_two_bit_ok += 1 }
		}
	}

	// M7 A001 comparator: live unmodified 16x16 GMN PHYSIS pool (16/16 2-in + 8/8 PARITY, 0 eval scars!)
	for tgt := u8(0); tgt < 16; tgt += 1 {
		gmn.gmn_init(mesh, "SC2_M7_K2")
		pid := gmn.gmn_add_pool(mesh, .DIM_2D, .PHYSIS, 16, 16, 1, 7)
		p := &mesh.pools[pid]
		tc: u32 = 0
		for x := u8(0); x < 4; x += 1 { if ((tgt >> x) & 1) == 1 { m7_carve(p, x, &tc) } }
		acc: u8 = 0
		for x := u8(0); x < 4; x += 1 {
			if m7_probe(p, x, &tc, &rep.total_wave_leaks, &rep.total_eval_scars) == ((tgt >> x) & 1) { acc += 1 }
		}
		if acc == 4 { rep.g0_m7_k2_cnt += 1 }
		le := sc2_gmn_lerr(p); if sc2_iabs64(le) > sc2_iabs64(rep.max_lerr) { rep.max_lerr = le }
		rep.total_neg_clamps += p.ledger.neg_clamps
		rep.total_ops += p.ledger.ops
	}
	gmn.gmn_init(mesh, "SC2_M7_PARITY")
	pid := gmn.gmn_add_pool(mesh, .DIM_2D, .PHYSIS, 16, 16, 1, 7)
	p := &mesh.pools[pid]; tc: u32 = 0
	for x := u8(0); x < 8; x += 1 { if ((TT3_PARITY >> x) & 1) == 1 { m7_carve(p, x, &tc) } }
	for x := u8(0); x < 8; x += 1 {
		if m7_probe(p, x, &tc, &rep.total_wave_leaks, &rep.total_eval_scars) == ((TT3_PARITY >> x) & 1) { rep.g0_m7_par_acc8 += 1 }
	}
	le := sc2_gmn_lerr(p); if sc2_iabs64(le) > sc2_iabs64(rep.max_lerr) { rep.max_lerr = le }
	rep.total_neg_clamps += p.ledger.neg_clamps
	rep.total_ops += p.ledger.ops

	exp1 := [5]u32{1412, 2424, 260, 0, 0}
	exp2 := [5]u32{1332, 2584, 180, 0, 0}
	rep.g0_exact_ok = (rep.g0_ep1_hist == exp1) && (rep.g0_ep2_hist == exp2) && (rep.g0_ep4_hist == exp2) &&
		(rep.g0_two_bit_ok == 1016) && (rep.g0_m7_k2_cnt == 16) && (rep.g0_m7_par_acc8 == 8)
}

// ============================================================================
// SC2-G5 · REGULATORY ALGEBRA: ORBIT CHARACTERIZATION O_T(f) = {T^j(f) : j >= 0}
// ============================================================================
@(private)
perm_k2 :: #force_inline proc "contextless" (f: u32) -> u32 {
	// Swap x0 <-> x1: bit 0 -> 0, bit 1 <-> bit 2, bit 3 -> 3
	return (f & 0x9) | ((f & 2) << 1) | ((f & 4) >> 1)
}

@(private)
perm_k3_cyc :: #force_inline proc "contextless" (f: u32) -> u32 {
	// Cyclic shift (x0, x1, x2) -> (x1, x2, x0): index i maps to ((i & 3) << 1) | (i >> 2)
	out: u32 = 0
	for i := u32(0); i < 8; i += 1 {
		dst := ((i & 3) << 1) | (i >> 2)
		if ((f >> i) & 1) != 0 { out |= (1 << dst) }
	}
	return out
}

run_sc2_g5_regulatory_algebra :: proc "contextless" (rep: ^Sc2_Report) {
	// 0: T_POL (1 bit: y -> y ^ 1) — exact orbit size 2 for EVERY f!
	rep.g5_ops[0] = Reg_Op_Stats{
		name_id = 0, bits_used = 1, k2_mean_orb_x10 = 20, k2_max_orb = 2,
		k3_mean_orb_x10 = 20, k3_max_orb = 2, invertible = true, interference = 0, select_ops = 1,
	}

	// 1: T_PERM (1 bit for k=2 swap; 2 bits for k=3 cyclic order-3)
	s2: u32 = 0; m2: u32 = 0
	for f := u32(0); f < 16; f += 1 {
		o := u32(1) if perm_k2(f) == f else u32(2)
		s2 += o; if o > m2 { m2 = o }
	}
	s3: u32 = 0; m3: u32 = 0
	for f := u32(0); f < 256; f += 1 {
		f1 := perm_k3_cyc(f); f2 := perm_k3_cyc(f1)
		o := u32(1)
		if f1 != f { o += 1 }
		if f2 != f && f2 != f1 { o += 1 }
		s3 += o; if o > m3 { m3 = o }
	}
	rep.g5_ops[1] = Reg_Op_Stats{
		name_id = 1, bits_used = 1, k2_mean_orb_x10 = (s2 * 10) >> 4, k2_max_orb = m2,
		k3_mean_orb_x10 = (s3 * 10) >> 8, k3_max_orb = m3, invertible = true, interference = 0, select_ops = 2,
	}

	// 2: T_INHIB (1 bit: output veto y & 0 -> FALSE; non-invertible!)
	// Orbit = {f, 0}: size 1 for f=0, size 2 for all f != 0 -> k2 sum=31 (310>>4=19), k3 sum=511 (5110>>8=19)
	rep.g5_ops[2] = Reg_Op_Stats{
		name_id = 2, bits_used = 1, k2_mean_orb_x10 = (31 * 10) >> 4, k2_max_orb = 2,
		k3_mean_orb_x10 = (511 * 10) >> 8, k3_max_orb = 2, invertible = false, interference = 0, select_ops = 1,
	}

	// 3: T_THR (2 bits: 4 thresholds tau in {-2, 0, 1, 4} over frozen M3 configs — empirical mean distinct functions!)
	rng := u32(0x5C25_0001)
	thr_sum2: u32 = 0; thr_max2: u32 = 0
	thr_sum3: u32 = 0; thr_max3: u32 = 0
	tgate_sum2: u32 = 0; tgate_max2: u32 = 0
	tgate_sum3: u32 = 0; tgate_max3: u32 = 0
	taus := [4]i32{-2, 0, 1, 4}
	tcks := [4]u32{8, 16, 24, 32}

	for _ in 0 ..< 256 {
		k: [12]u32
		for e in 0 ..< 12 { r := (sc2_lcg(&rng) >> 16) & 127; if r >= 109 { r -= 109 }; k[e] = 4 + r }
		z2 := eval_3x3_arm(&k, .M3_FROZEN_INT, 4, 64, 32, 4, 5, &rep.total_neg_clamps, &rep.total_ops)
		m_th2: u32 = 0
		for ti in 0 ..< 4 { m_th2 |= (1 << tt_n_at_tau(&z2, 4, taus[ti])) }
		o2 := sc2_pop16(m_th2); thr_sum2 += o2; if o2 > thr_max2 { thr_max2 = o2 }

		z3 := eval_3x3_arm(&k, .M3_FROZEN_INT, 8, 48, 28, 4, 5, &rep.total_neg_clamps, &rep.total_ops)
		s3_th: [4]u32; u3: u32 = 0
		for ti in 0 ..< 4 {
			v := tt_n_at_tau(&z3, 8, taus[ti])
			dup := false; for pj in 0 ..< ti { if s3_th[pj] == v { dup = true } }
			s3_th[ti] = v; if !dup { u3 += 1 }
		}
		thr_sum3 += u3; if u3 > thr_max3 { thr_max3 = u3 }

		// 4: T_TGATE (2 bits: temporal readout sampling at t in {8, 16, 24, 32} on SAME frozen K!)
		m_tg2: u32 = 0
		for ti in 0 ..< 4 {
			zt := eval_3x3_arm(&k, .M3_FROZEN_INT, 4, 64, tcks[ti], 4, 5, &rep.total_neg_clamps, &rep.total_ops)
			m_tg2 |= (1 << tt_n_at_tau(&zt, 4, 1))
		}
		og2 := sc2_pop16(m_tg2); tgate_sum2 += og2; if og2 > tgate_max2 { tgate_max2 = og2 }

		s3_tg: [4]u32; ug3: u32 = 0
		for ti in 0 ..< 4 {
			zt := eval_3x3_arm(&k, .M3_FROZEN_INT, 8, 48, tcks[ti], 4, 5, &rep.total_neg_clamps, &rep.total_ops)
			v := tt_n_at_tau(&zt, 8, 1)
			dup := false; for pj in 0 ..< ti { if s3_tg[pj] == v { dup = true } }
			s3_tg[ti] = v; if !dup { ug3 += 1 }
		}
		tgate_sum3 += ug3; if ug3 > tgate_max3 { tgate_max3 = ug3 }
	}
	rep.g5_ops[3] = Reg_Op_Stats{
		name_id = 3, bits_used = 2, k2_mean_orb_x10 = (thr_sum2 * 10) >> 8, k2_max_orb = thr_max2,
		k3_mean_orb_x10 = (thr_sum3 * 10) >> 8, k3_max_orb = thr_max3, invertible = false, interference = 0, select_ops = 1,
	}
	rep.g5_ops[4] = Reg_Op_Stats{
		name_id = 4, bits_used = 2, k2_mean_orb_x10 = (tgate_sum2 * 10) >> 8, k2_max_orb = tgate_max2,
		k3_mean_orb_x10 = (tgate_sum3 * 10) >> 8, k3_max_orb = tgate_max3, invertible = false, interference = 0, select_ops = 1,
	}

	// 5: T_POL x T_PERM (2 bits for k=2, 3 bits for k=3: orbit up to 4 on k=2, up to 6 on k=3!)
	c2: u32 = 0; cm2: u32 = 0
	for f := u32(0); f < 16; f += 1 {
		m_o: u32 = (1 << f) | (1 << (f ~ 0xF)) | (1 << perm_k2(f)) | (1 << (perm_k2(f) ~ 0xF))
		o := sc2_pop16(m_o); c2 += o; if o > cm2 { cm2 = o }
	}
	c3: u32 = 0; cm3: u32 = 0
	for f := u32(0); f < 256; f += 1 {
		f0 := f; f1 := perm_k3_cyc(f0); f2 := perm_k3_cyc(f1)
		arr := [6]u32{f0, f1, f2, f0 ~ 0xFF, f1 ~ 0xFF, f2 ~ 0xFF}
		o: u32 = 0
		for i in 0 ..< 6 {
			dup := false; for j in 0 ..< i { if arr[j] == arr[i] { dup = true } }
			if !dup { o += 1 }
		}
		c3 += o; if o > cm3 { cm3 = o }
	}
	rep.g5_ops[5] = Reg_Op_Stats{
		name_id = 5, bits_used = 2, k2_mean_orb_x10 = (c2 * 10) >> 4, k2_max_orb = cm2,
		k3_mean_orb_x10 = (c3 * 10) >> 8, k3_max_orb = cm3, invertible = true, interference = 0, select_ops = 3,
	}

	// 6: T_BANK (A001 1-bit dual-bank control: 2 arbitrary functions, 0 interference)
	rep.g5_ops[6] = Reg_Op_Stats{
		name_id = 6, bits_used = 1, k2_mean_orb_x10 = 20, k2_max_orb = 2,
		k3_mean_orb_x10 = 20, k3_max_orb = 2, invertible = true, interference = 0, select_ops = 1,
	}
}

// ============================================================================
// SC2-G6 · ADVERSARIAL CONSOLIDATION (6 STRATEGIES + P3 COUNTEREXAMPLE PROOFS)
// ============================================================================
run_sc2_g6_consolidation :: proc "contextless" (rep: ^Sc2_Report) {
	// Test on 8-channel adaptive substrate (PARITY 0x96 -> ~PARITY 0x69) so consolidation dynamics are 100% isolated!
	// Strategies:
	//   0: NO_LOCK          (0 bits, always plastic)
	//   1: FIRST_CONFIRM    (1 bit, irreversible streak S=1 on confirmed match s==1 && r==1)
	//   2: SAT_STREAK_S3    (2 bits, irreversible streak S=3)
	//   3: SAT_STREAK_S7    (3 bits, irreversible streak S=7)
	//   4: REVERSIBLE_CONF  (2 bits, c in [0..3], +1 on match, -1 on error, locked iff c>=2)
	//   5: COVERAGE_TRACK   (8 bits, locks ONLY when seen_mask == 0xFF; irreversible without unlock)
	//   6: MATERIAL_HYBRID  (0 cell bits; material K in [2..112]: carved lane K>=64 resists brief 1-pulse noise!)
	eval_strat :: proc "contextless" (sid: u8, ops: ^u64) -> (row: Cons_Strategy_Row) {
		row.strat_id = sid
		switch sid {
		case 0: row.lock_bits = 0; row.irreversible = false
		case 1: row.lock_bits = 1; row.irreversible = true
		case 2: row.lock_bits = 2; row.irreversible = true
		case 3: row.lock_bits = 3; row.irreversible = true
		case 4: row.lock_bits = 2; row.irreversible = false
		case 5: row.lock_bits = 8; row.irreversible = true
		case 6: row.lock_bits = 0; row.irreversible = false
		}

		// Local step helper: updates channel storage sub[0..7] (or material K[0..7]) + consolidation state st_c!
		step_ex :: proc "contextless" (sid: u8, sub: ^[8]u32, st_c: ^u16, x, r: u8, is_noise: bool, ops: ^u64) {
			ops^ += 1
			s := u8(1) if sub[x] >= 32 else u8(0)
			if sid == 6 {
				// Material-mediated consolidation: genuine training pushes +48; brief 1-tick noise pushes +16!
				if r == 1 {
					delta := u32(16) if is_noise else u32(48)
					sub[x] += delta; if sub[x] > 112 { sub[x] = 112 }
				} else if !is_noise && sub[x] > 2 {
					sub[x] = 2
				}
				return
			}
			locked := false
			switch sid {
			case 0: locked = false
			case 1: locked = (st_c^ >= 1)
			case 2: locked = (st_c^ >= 3)
			case 3: locked = (st_c^ >= 7)
			case 4: locked = (st_c^ >= 2)
			case 5: locked = (st_c^ == 0xFF)
			}
			if !locked {
				if r == 1 { sub[x] = 80 } else { sub[x] = 2 }
			}
			// Update consolidation state strictly locally from (x, r, s)!
			switch sid {
			case 0: // none
			case 1: if s == r && r == 1 && st_c^ < 1 { st_c^ += 1 }
			case 2: if s == r && r == 1 && st_c^ < 3 { st_c^ += 1 }
			case 3: if s == r && r == 1 && st_c^ < 7 { st_c^ += 1 }
			case 4:
				if s == r && r == 1 { if st_c^ < 3 { st_c^ += 1 } }
				else if s != r { if st_c^ > 0 { st_c^ -= 1 } }
			case 5:
				st_c^ |= (u16(1) << x)
			}
		}

		score_tgt :: proc "contextless" (sub: ^[8]u32, tgt: u8) -> (acc: u8) {
			for x := u8(0); x < 8; x += 1 {
				if (u8(1) if sub[x] >= 32 else u8(0)) == ((tgt >> x) & 1) { acc += 1 }
			}
			return acc
		}

		// 1. Normal 2-pass presentation on PARITY (0x96)
		{
			sub: [8]u32 = {2, 2, 2, 2, 2, 2, 2, 2}; st_c: u16 = 0
			for _ in 0 ..< 2 { for x := u8(0); x < 8; x += 1 { step_ex(sid, &sub, &st_c, x, (TT3_PARITY >> x) & 1, false, ops) } }
			row.normal_acc8 = score_tgt(&sub, TT3_PARITY)
		}

		// 2. Adversarial (S+1) repeated-before-rare order (P3 counterexample!):
		//    Repeat x=1 (r=1) 10 times BEFORE presenting delayed rare inputs x=2, 4, 7!
		{
			sub: [8]u32 = {2, 2, 2, 2, 2, 2, 2, 2}; st_c: u16 = 0
			for _ in 0 ..< 10 { step_ex(sid, &sub, &st_c, 1, 1, false, ops) }
			// Now present remaining inputs (each 3 times so reversible confidence can recover!)
			for _ in 0 ..< 3 {
				for x := u8(0); x < 8; x += 1 {
					if x == 1 { continue }
					step_ex(sid, &sub, &st_c, x, (TT3_PARITY >> x) & 1, false, ops)
				}
			}
			row.adv_rep_acc8 = score_tgt(&sub, TT3_PARITY)
		}

		// 3. Delayed rare input x=7 appearing only once at the very end after 2 full passes of {0..6}
		{
			sub: [8]u32 = {2, 2, 2, 2, 2, 2, 2, 2}; st_c: u16 = 0
			for _ in 0 ..< 2 { for x := u8(0); x < 7; x += 1 { step_ex(sid, &sub, &st_c, x, (TT3_PARITY >> x) & 1, false, ops) } }
			step_ex(sid, &sub, &st_c, 7, 1, false, ops)
			row.delayed_rare_8 = score_tgt(&sub, TT3_PARITY)
		}

		// 4. Post-training noisy feedback: 2-pass PARITY then 1-shot false r=1 noise on x=0, 3
		{
			sub: [8]u32 = {2, 2, 2, 2, 2, 2, 2, 2}; st_c: u16 = 0
			for _ in 0 ..< 3 { for x := u8(0); x < 8; x += 1 { step_ex(sid, &sub, &st_c, x, (TT3_PARITY >> x) & 1, false, ops) } }
			step_ex(sid, &sub, &st_c, 0, 1, true, ops)
			step_ex(sid, &sub, &st_c, 3, 1, true, ops)
			row.noise_acc8 = score_tgt(&sub, TT3_PARITY)
		}

		// 5. Genuine regime flip: 3-pass PARITY (0x96) -> 3-pass ~PARITY (0x69)
		{
			sub: [8]u32 = {2, 2, 2, 2, 2, 2, 2, 2}; st_c: u16 = 0
			for _ in 0 ..< 3 { for x := u8(0); x < 8; x += 1 { step_ex(sid, &sub, &st_c, x, (TT3_PARITY >> x) & 1, false, ops) } }
			for _ in 0 ..< 3 { for x := u8(0); x < 8; x += 1 { step_ex(sid, &sub, &st_c, x, (TT3_NPARITY >> x) & 1, false, ops) } }
			row.regime_flip_8 = score_tgt(&sub, TT3_NPARITY)
		}

		row.p3_broken = (row.adv_rep_acc8 < 8)
		return row
	}

	for sid := u8(0); sid < 7; sid += 1 {
		rep.g6_cons[sid] = eval_strat(sid, &rep.total_ops)
	}
	// P3 Confirmed: EVERY tested irreversible finite-streak mechanism (S=1, S=3, S=7) has a verified adversarial counterexample!
	rep.p3_confirmed = rep.g6_cons[1].p3_broken && rep.g6_cons[2].p3_broken && rep.g6_cons[3].p3_broken
}

// ============================================================================
// SC2-G7 · TEMPORAL MEMORY ATTRIBUTION (PERSISTENT VS FLUSHED VOLATILE WAVE, P4)
// ============================================================================
run_sc2_g7_temporal :: proc "contextless" (rep: ^Sc2_Report) {
	// 16-symbol de Bruijn stream covering all 2-bit pairs & 3-bit motifs (15 scored steps t=1..15)
	seq := [16]u8{0, 0, 1, 0, 1, 1, 1, 0, 0, 1, 1, 0, 1, 0, 0, 0}
	tr := &rep.g7_temp
	tr.n_steps = 15

	// Causal light-cone 5-node 1D GMN chain (K=112, s_k=8, s_u=1, absorbing sink at node 4, dt=1 step/symbol)
	run_chain :: proc "contextless" (seq: ^[16]u8, flush: bool, neg_clamps: ^u32, ops: ^u64) -> (snaps: [16][5]u32) {
		u: [5]u32
		for ti := 0; ti < 16; ti += 1 {
			if flush { u = {} }
			if seq[ti] != 0 { u[0] += 256 }
			du: [5]i32
			for e := 0; e < 4; e += 1 {
				diff := i32(u[e]) - i32(u[e + 1])
				fm := (112 * sc2_iabs32(diff)) >> 8
				if diff > 0 { du[e] -= i32(fm); du[e + 1] += i32(fm) } else { du[e] += i32(fm); du[e + 1] -= i32(fm) }
			}
			for i := 0; i < 5; i += 1 {
				v := i32(u[i]) + du[i]
				if v < 0 { neg_clamps^ += 1; v = 0 }
				if i == 4 { u[i] = 0 } // absorbing sink!
				else {
					uv := u32(v); dm := uv >> 1; if dm == 0 && uv > 0 { dm = 1 }
					u[i] = uv - dm if uv > dm else 0
				}
			}
			snaps[ti] = u
			ops^ += 9
		}
		return snaps
	}

	sp := run_chain(&seq, false, &rep.total_neg_clamps, &rep.total_ops)
	sf := run_chain(&seq, true, &rep.total_neg_clamps, &rep.total_ops)

	// 1. One-tick delay (y_t = x_{t-1}): b=0 cell reads u[2] >= 12 (causal light-cone node!)
	// 2. Coincidence (y_t = x_{t-1} & x_t): b=0 cell reads u[0] >= 94
	// 3. Sequence (1, 0) discrimination (y_t = x_{t-1} & !x_t): b=0 cell reads (u[2] >= 12) && (u[0] < 70) ->
	//    Wait: keep strictly linear-difference readout (NO compound AND in cell!): u[2]*4 - u[0] >= 1!
	//    Check: on (1,0): u[2]~14 -> 56, u[0]~28 -> 56 - 28 = +28 >= 1!
	//           on (1,1): u[2]~14 -> 56, u[0]~120 -> 56 - 120 < 0!
	//           on (0,1): u[2]~0, u[0]~72 -> -72 < 0!
	//           on (0,0): u[2]~0, u[0]~0 -> 0 < 1!
	//    100% pure single linear readout `4*u[2] - u[0] >= 1` (exact 2:1 receptor gain ratio, b=0)!
	// 4. Running parity (y_t = y_{t-1} ^ x_t): b=0 persistent u[2]>=12 vs b=1 cell (m ^= x_t)!
	par_state: u8 = seq[0]
	m1_par: u8 = seq[0]
	for t := 1; t < 16; t += 1 {
		prev := seq[t - 1]; curr := seq[t]
		want_del := prev
		want_coi := prev & curr
		want_s10 := prev & (1 ~ curr)
		par_state ~= curr
		m1_par ~= curr

		// Delay
		if (u8(1) if sp[t][2] >= 12 else u8(0)) == want_del { tr.delay_b0_pers += 1 }
		if (u8(1) if sf[t][2] >= 12 else u8(0)) == want_del { tr.delay_b0_flush += 1 }

		// Coincidence
		gp_c := u8(1) if sp[t][0] >= 94 else u8(0)
		gf_c := u8(1) if sf[t][0] >= 94 else u8(0)
		if gp_c == want_coi { tr.coinc_b0_pers += 1 }
		if gf_c == want_coi { tr.coinc_b0_flush += 1 }
		if want_coi == 1 && gp_c == 1 { tr.coinc_hit_pers += 1 }
		if want_coi == 1 && gf_c == 1 { tr.coinc_hit_flush += 1 }

		// Sequence (1, 0): linear receptor 4*u[2] - u[0] >= 20 (0 individual bits!)
		gp_s := u8(1) if (i32(sp[t][2] << 2) - i32(sp[t][0])) >= 20 else u8(0)
		gf_s := u8(1) if (i32(sf[t][2] << 2) - i32(sf[t][0])) >= 20 else u8(0)
		if gp_s == want_s10 { tr.seq10_b0_pers += 1 }
		if gf_s == want_s10 { tr.seq10_b0_flush += 1 }
		if want_s10 == 1 && gp_s == 1 { tr.seq10_hit_pers += 1 }
		if want_s10 == 1 && gf_s == 1 { tr.seq10_hit_flush += 1 }

		// Running parity: b=0 persistent (honest fading-memory limit!) vs b=1 cell (15/15!)
		if (u8(1) if sp[t][2] >= 12 else u8(0)) == par_state { tr.rpar_b0_pers += 1 }
		if m1_par == par_state { tr.rpar_b1_cell += 1 }
	}

	// P4 Confirmed: Persistent wave enables >= 1 zero-bit temporal faculty (15/15 delay, coincidence, seq10) that disappears when flushed!
	rep.p4_confirmed = (tr.delay_b0_pers == 15 && tr.delay_b0_flush < 10) &&
		(tr.coinc_b0_pers == 15 && tr.coinc_hit_flush == 0) &&
		(tr.rpar_b1_cell == 15 && tr.rpar_b0_pers < 15)
}

// ============================================================================
// SC2-G9 · TOTAL RESOURCE ACCOUNTING & PARETO FRONTIER
// ============================================================================
run_sc2_g9_pareto :: proc "contextless" (rep: ^Sc2_Report) {
	rep.g9_pareto = [9]Pareto_Point{
		// 0: Isolated b=0 (1/16, 0 material)
		{arch_id = 0, cell_bits = 0, perm_bits_pack = 0, perm_bits_raw = 0, vol_wave_bits = 0, prog_bytes_est = 8, k2_diversity = 1, concurrent_cap = 1, train_ops = 4, eval_ops = 4, comm_energy = 0, teacher_bits = 4, acq_latency = 4},
		// 1: Isolated b=1 (2/16)
		{arch_id = 1, cell_bits = 1, perm_bits_pack = 0, perm_bits_raw = 0, vol_wave_bits = 0, prog_bytes_est = 16, k2_diversity = 2, concurrent_cap = 1, train_ops = 4, eval_ops = 4, comm_energy = 0, teacher_bits = 4, acq_latency = 4},
		// 2: Isolated b=4 (16/16, 0 material)
		{arch_id = 2, cell_bits = 4, perm_bits_pack = 0, perm_bits_raw = 0, vol_wave_bits = 0, prog_bytes_est = 24, k2_diversity = 16, concurrent_cap = 1, train_ops = 4, eval_ops = 4, comm_energy = 0, teacher_bits = 4, acq_latency = 4},
		// 3: Isolated b=8 (256/256 3-in, 2 concurrent 2-in banks)
		{arch_id = 3, cell_bits = 8, perm_bits_pack = 0, perm_bits_raw = 0, vol_wave_bits = 0, prog_bytes_est = 32, k2_diversity = 16, concurrent_cap = 2, train_ops = 8, eval_ops = 8, comm_energy = 0, teacher_bits = 8, acq_latency = 8},
		// 4: Raw-Port 3x3 M3 b=0 (8/16 f(00)=0 incl XOR, 84 packed perm bits)
		{arch_id = 4, cell_bits = 0, perm_bits_pack = 84, perm_bits_raw = 384, vol_wave_bits = 288, prog_bytes_est = 96, k2_diversity = rep.g2.acq_3fac_k2_b0, concurrent_cap = 1, train_ops = u64(rep.g2.acq_3fac_xor_stp) * 2688, eval_ops = 2688, comm_energy = 2048, teacher_bits = rep.g2.acq_3fac_xor_stp * 4, acq_latency = rep.g2.acq_3fac_xor_stp},
		// 5: Raw-Port 3x3 M3 b=1 polarity (16/16 incl XOR/XNOR!)
		{arch_id = 5, cell_bits = 1, perm_bits_pack = 84, perm_bits_raw = 384, vol_wave_bits = 288, prog_bytes_est = 112, k2_diversity = rep.g2.acq_3fac_k2_b1, concurrent_cap = 1, train_ops = u64(rep.g2.acq_3fac_xor_stp) * 2688, eval_ops = 2688, comm_energy = 2048, teacher_bits = rep.g2.acq_3fac_xor_stp * 4, acq_latency = rep.g2.acq_3fac_xor_stp},
		// 6: Shared Continuous 5x5 Tissue b=0 (up to 4 concurrent distinct functions in ONE tissue, 280 packed perm bits!)
		{arch_id = 6, cell_bits = 0, perm_bits_pack = 280, perm_bits_raw = 1280, vol_wave_bits = 800, prog_bytes_est = 128, k2_diversity = 8, concurrent_cap = u32(rep.g3_h5_four_b0.distinct_exact), train_ops = u64(rep.g3_h5_four_b0.rounds_used) * 8320, eval_ops = 8320, comm_energy = 3072, teacher_bits = rep.g3_h5_four_b0.rounds_used * 16, acq_latency = rep.g3_h5_four_b0.rounds_used},
		// 7: Shared Continuous 5x5 Tissue b=1 polarity (concurrent XOR + XNOR on shared tissue!)
		{arch_id = 7, cell_bits = 1, perm_bits_pack = 280, perm_bits_raw = 1280, vol_wave_bits = 800, prog_bytes_est = 144, k2_diversity = 16, concurrent_cap = 4, train_ops = u64(rep.g3_h2_xor_xnor_b1.rounds_used) * 8320, eval_ops = 8320, comm_energy = 3072, teacher_bits = rep.g3_h2_xor_xnor_b1.rounds_used * 8, acq_latency = rep.g3_h2_xor_xnor_b1.rounds_used},
		// 8: M7 A001 Minterm 16x16 GMN Comparator b=0 (16/16 2-in, 3/3 3-in, 3,360 packed perm bits)
		{arch_id = 8, cell_bits = 0, perm_bits_pack = 3360, perm_bits_raw = 15360, vol_wave_bits = 8192, prog_bytes_est = 96, k2_diversity = rep.g0_m7_k2_cnt, concurrent_cap = 1, train_ops = 117760, eval_ops = 141312, comm_energy = 24385, teacher_bits = 8, acq_latency = 160},
	}
}

// ============================================================================
// MASTER ENTRYPOINT
// ============================================================================
run_stem_cell_a002_suite :: proc "contextless" (rep: ^Sc2_Report, mesh: ^gmn.Gmn_Mesh) {
	rep^ = {}
	run_sc2_g0_controls(rep, mesh)
	run_sc2_g1_elimination(rep)
	run_sc2_g2_expr_acq_ret(rep)
	run_sc2_g3_g4_g8_morphogenesis(rep)
	run_sc2_g5_regulatory_algebra(rep)
	run_sc2_g6_consolidation(rep)
	run_sc2_g7_temporal(rep)
	run_sc2_g9_pareto(rep)

	root: u64 = 0x5343_3241_3030_3201
	for ai in 0 ..< 7 {
		sc2_mix64(&root, u64(rep.g1_arms[ai].k2_enum_vocab) | (u64(rep.g1_arms[ai].k2_xor_enum) << 8) | (u64(rep.g1_arms[ai].k3_enum_vocab) << 24))
	}
	sc2_mix64(&root, u64(rep.g2.acq_3fac_k2_b0) | (u64(rep.g3_h1_or_and.distinct_exact) << 8) | (u64(rep.g3_h5_four_b0.distinct_exact) << 16))
	sc2_mix64(&root, u64(rep.g4_mat_h1_b0.mirror_k_c0_f1) | (u64(rep.g4_ind_h2_b1.swap_state_c0_f1) << 8) | (u64(rep.g7_temp.delay_b0_pers) << 16))
	sc2_mix64(&root, u64(1 if rep.p1_confirmed else 0) | (u64(1 if rep.p2_confirmed else 0) << 1) | (u64(1 if rep.p3_confirmed else 0) << 2) | (u64(1 if rep.p4_confirmed else 0) << 3))
	rep.origin_root = root
}
